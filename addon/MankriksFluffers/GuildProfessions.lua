-- Guild professions: what the addon learns about the guild's other
-- characters, so that one person uploading covers everyone.
--
-- Two sources, neither of which needs the other player to have this addon:
--
--   The game's own guild profession list. It names every character with a
--   profession and their skill level, online or not, but no recipes.
--     MankriksFluffersDB.guilds["Guild - Realm"].professions
--       = { at, by, listed = { "Alchemy", ... },
--           members = { { name, profession, skill }, ... } }
--
--   OneForAll. Guild members who use it send the recipes they know to the
--   guild over the addon channel (prefix OFAPR). This only listens; it never
--   sends anything on OneForAll's prefix.
--     MankriksFluffersDB.guilds["Guild - Realm"].heard["Name"]["Alchemy"]
--       = { from = "oneforall", at, recipes = { spell ids, sorted } }

local _, shared = ...
local say = shared.say

---------------------------------------------------------------------------
-- The game's guild profession list
---------------------------------------------------------------------------

-- Reads the whole list and saves it, but only a complete one: the website
-- takes a profession missing from a list as dropped. Offline members must be
-- showing, which the roster scan sees to before it calls this. Returns the
-- number of entries saved, or nil when nothing was.
function shared.scanGuildProfessions()
    if type(GetNumGuildTradeSkill) ~= "function" or
        type(GetGuildTradeSkillInfo) ~= "function" then return nil end
    local guild = shared.guildRecord()
    if not guild then return nil end

    -- A collapsed header hides its members. Open them all for the read and
    -- close them again after, so the client is left as it was found.
    local collapsed = {}
    for i = 1, GetNumGuildTradeSkill() or 0 do
        local id, isCollapsed, _, header = GetGuildTradeSkillInfo(i)
        if type(header) == "string" and header ~= "" and isCollapsed then
            collapsed[#collapsed + 1] = id
        end
    end
    if #collapsed > 0 and type(ExpandGuildTradeSkillHeader) ~= "function" then
        return nil
    end
    for _, id in ipairs(collapsed) do ExpandGuildTradeSkillHeader(id) end

    -- A header row names a profession and says how many characters have it;
    -- the rows under it are those characters.
    local listed, members, complete = {}, {}, true
    local current, expected, got
    local function close()
        if current and got ~= expected then complete = false end
    end
    for i = 1, GetNumGuildTradeSkill() or 0 do
        local _, _, _, header, _, _, players, name, fullName, _, _, _, skill =
            GetGuildTradeSkillInfo(i)
        if type(header) == "string" and header ~= "" then
            close()
            current, expected, got = header, players or 0, 0
            if shared.PROFESSIONS[header] then
                listed[#listed + 1] = header
            end
        elseif current then
            local who = (type(fullName) == "string" and fullName ~= "") and
                            fullName or name
            if type(who) == "string" and who ~= "" then
                got = got + 1
                if shared.PROFESSIONS[current] then
                    members[#members + 1] = {
                        name = shared.shortName(who),
                        profession = current,
                        skill = skill or 0
                    }
                end
            end
        end
    end
    close()

    if type(CollapseGuildTradeSkillHeader) == "function" then
        for _, id in ipairs(collapsed) do CollapseGuildTradeSkillHeader(id) end
    end
    if not complete or #listed == 0 then return nil end

    guild.professions = {
        at = time(),
        by = shared.unitName("player"),
        listed = listed,
        members = members
    }
    return #members
end

---------------------------------------------------------------------------
-- Recipes heard from OneForAll
---------------------------------------------------------------------------

local OFA_PREFIX = "OFAPR"
-- A list comes in several messages; one that has not all arrived in this
-- long is given up on, and what was saved before stays.
local TRANSFER_SECONDS = 10

-- Lists being received: ["name\tprofession"] = { tid, need, got, have, set, at }
local transfers = {}

local function onRoster(guild, who)
    -- Before the first roster scan there is nothing to check against; the
    -- website drops anyone who is not in the guild in any case.
    if type(guild.roster) ~= "table" then return true end
    for _, member in ipairs(guild.roster) do
        if member.name == who then return true end
    end
    return false
end

local function sorted(set)
    local list = {}
    for id in pairs(set) do list[#list + 1] = id end
    table.sort(list)
    return list
end

-- Spell ids in base 36, separated by commas, into `set`.
local function readIds(text, set)
    for token in text:gmatch("[^,]+") do
        local id = tonumber(token, 36)
        if id and id > 0 and id < 100000000 and id == math.floor(id) then
            set[id] = true
        end
    end
end

local function save(guild, who, profession, set)
    guild.heard = guild.heard or {}
    guild.heard[who] = guild.heard[who] or {}
    guild.heard[who][profession] = {
        from = "oneforall",
        at = time(),
        recipes = sorted(set)
    }
end

-- One OneForAll guild message. The forms, fields split by tabs:
--   H <session>                    hello; nothing to record
--   P <profession>,<profession>    the sender's professions: others are dropped
--   B <profession> #<n>.<tid>      a list of n packets follows
--   D <profession> #<i>.<tid>,<ids>   packet i of that list
--   D <profession> <ids>           before OneForAll 6.1: added to the list
local function oneForAll(message, sender)
    local guild = shared.guildRecord()
    if not guild or type(message) ~= "string" or type(sender) ~= "string" then
        return
    end
    local who = shared.shortName(sender)
    if who == shared.unitName("player") or not onRoster(guild, who) then
        return
    end
    local kind, profession, data = message:match("^(%a)\t?([^\t]*)\t?(.*)$")
    if kind == "P" then
        local has = {}
        for name in profession:gmatch("[^,]+") do has[name] = true end
        for name, record in pairs(guild.heard and guild.heard[who] or {}) do
            if record.from == "oneforall" and not has[name] then
                guild.heard[who][name] = nil
            end
        end
        return
    end
    if (kind ~= "B" and kind ~= "D") or not shared.PROFESSIONS[profession] then
        return
    end
    local key = who .. "\t" .. profession
    if kind == "B" then
        local need, tid = data:match("^#(%d+)%.(%w+)")
        need = tonumber(need or "")
        if not need then return end
        transfers[key] = nil
        if need == 0 then
            save(guild, who, profession, {})
        else
            transfers[key] = {
                tid = tid, need = need, got = 0, have = {}, set = {},
                at = time()
            }
        end
        return
    end
    local index, tid, ids = data:match("^#(%d+)%.(%w+),(.*)$")
    index = tonumber(index or "")
    if not index then
        -- An old sender: no count to wait for, so add to what is saved.
        local set = {}
        local known = guild.heard and guild.heard[who] and
                          guild.heard[who][profession]
        if known and known.from == "oneforall" then
            for _, id in ipairs(known.recipes or {}) do set[id] = true end
        end
        readIds(data, set)
        if next(set) then save(guild, who, profession, set) end
        return
    end
    local transfer = transfers[key]
    if not transfer or transfer.tid ~= tid or index < 1 or
        index > transfer.need or transfer.have[index] then return end
    if time() - transfer.at > TRANSFER_SECONDS then
        transfers[key] = nil
        return
    end
    transfer.have[index] = true
    transfer.got = transfer.got + 1
    readIds(ids, transfer.set)
    if transfer.got >= transfer.need then
        transfers[key] = nil
        save(guild, who, profession, transfer.set)
    end
end

-- Asks the game for OneForAll's guild messages. A prefix can be registered
-- by more than one addon.
function shared.listen()
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or
                         RegisterAddonMessagePrefix
    if type(register) == "function" then pcall(register, OFA_PREFIX) end
end

-- CHAT_MSG_ADDON, passed on by the main file.
function shared.addonMessage(prefix, message, channel, sender)
    if prefix == OFA_PREFIX and channel == "GUILD" then
        oneForAll(message, sender)
    end
end

-- Forgets what was heard about characters who have left the guild. Called
-- when a full roster has just been saved.
function shared.pruneHeard()
    local guild = shared.guildRecord()
    if not guild or type(guild.heard) ~= "table" then return end
    for who in pairs(guild.heard) do
        if not onRoster(guild, who) then guild.heard[who] = nil end
    end
end

-- A line for /gh status.
function shared.guildProfessionStatus(ago)
    local guild = shared.guildRecord()
    if not guild then return end
    local scan = guild.professions
    local heard = 0
    for _, professions in pairs(guild.heard or {}) do
        if next(professions) then heard = heard + 1 end
    end
    say("guild professions " ..
            (scan and ("saved " .. ago(scan.at) .. " (" .. #scan.members ..
                " entries)") or "not saved yet") .. "; recipes heard from " ..
            heard .. " character(s) with OneForAll.")
end
