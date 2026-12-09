-- Guild professions: what the addon learns about the guild's other
-- characters, so that one person uploading covers everyone.
--
-- Two sources, neither of which needs the other player to have this addon
-- (Share.lua adds a third, from those who do):
--
--   The game's own guild profession list. It names every character with a
--   profession, online or not, but no recipes, and in the Forever client no
--   level either: every level in it is 1.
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
local log = shared.log

---------------------------------------------------------------------------
-- The game's guild profession list
---------------------------------------------------------------------------

-- In the Forever client the list is whole as soon as offline members are
-- shown and its headers are opened. In case another client takes a moment
-- over it, a read that is short of what the headers say is tried again, on
-- the game's own update events and once a second, for this long.
local WAIT_SECONDS = 30

-- The read in progress: { done, deadline, opened, hidOffline, began }, or nil.
local waiting
-- Why the last read was not saved, for /gh scan and /gh status.
local problem

-- Opens every collapsed header, noting which in `opened` so they can be
-- closed again and the client left as it was found.
local function openHeaders(opened)
    if type(ExpandGuildTradeSkillHeader) ~= "function" then return end
    local ids = {}
    for i = 1, GetNumGuildTradeSkill() or 0 do
        local id, isCollapsed, _, header = GetGuildTradeSkillInfo(i)
        if type(header) == "string" and header ~= "" and isCollapsed then
            ids[#ids + 1] = id
        end
    end
    for _, id in ipairs(ids) do
        opened[id] = true
        ExpandGuildTradeSkillHeader(id)
    end
end

local function closeHeaders(opened)
    if type(CollapseGuildTradeSkillHeader) ~= "function" then return end
    for id in pairs(opened) do CollapseGuildTradeSkillHeader(id) end
end

-- The list only names offline members while the roster is showing them.
-- The roster scan cannot be relied on for that: the Forever client hands it
-- the whole roster either way, so it never has to switch them on. Returns
-- true when this switched them on, and so has to switch them off again.
local function showOffline()
    if type(GetGuildRosterShowOffline) ~= "function" or
        type(SetGuildRosterShowOffline) ~= "function" then return false end
    -- Set even when the client says they are showing already. The setting
    -- is remembered between sessions, but after a fresh login the profession
    -- list holds only online members until it is set again, while the client
    -- goes on answering that it is on.
    local hidden = not GetGuildRosterShowOffline()
    SetGuildRosterShowOffline(true)
    return hidden
end

local function putBack(opened, hidOffline)
    closeHeaders(opened)
    if hidOffline then SetGuildRosterShowOffline(false) end
end

-- One look at the list. A header row names a profession and says how many
-- characters have it; the rows under it are those characters. Returns the
-- professions listed and the members, or nil and what was short.
local function read()
    local listed, members = {}, {}
    local current, expected, got, short
    local function close()
        if current and got ~= expected and not short then
            short = current .. " lists " .. expected .. ", " .. got .. " shown"
        end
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
    if short then return nil, short end
    if #listed == 0 then return nil, "the game listed no professions" end
    return listed, members
end

-- Reads the list and saves it when it is complete: the website takes a
-- profession missing from a list as dropped, so a short one is never saved.
-- Returns the number of entries saved, or nil.
local function attempt(guild)
    local listed, members = read()
    if not listed then
        problem = members
        return nil
    end
    problem = nil
    log("Guild professions saved: " .. #members .. " entries in " ..
            #listed .. " professions" ..
            (waiting and (", after waiting " .. (time() - waiting.began) ..
                " seconds") or "") .. ".")
    guild.professions = {
        at = time(),
        by = shared.unitName("player"),
        listed = listed,
        members = members
    }
    return #members
end

-- Just after login the game can hold a short list for longer than a read
-- waits. A read that gave up is tried again later, this many times.
local LATER_SECONDS = 30
local laterLeft = 2

local function finish(saved)
    local was = waiting
    waiting = nil
    if was then
        putBack(was.opened, was.hidOffline)
        was.done(saved, problem)
    end
    if saved then
        laterLeft = 2
    elseif was and laterLeft > 0 then
        laterLeft = laterLeft - 1
        log("Guild professions: gave up after " .. WAIT_SECONDS ..
                " seconds (" .. tostring(problem) .. "). Trying again in " ..
                LATER_SECONDS .. " seconds.")
        C_Timer.After(LATER_SECONDS, function()
            if not waiting then shared.scanGuildProfessions() end
        end)
    elseif was then
        log("Guild professions: gave up (" .. tostring(problem) ..
                "). The next roster scan tries again.")
        laterLeft = 2
    end
end

-- Another look while a read is in progress; gives up once it has waited
-- long enough.
local function retry()
    if not waiting then return end
    local guild = shared.guildRecord()
    if not guild then return finish(nil) end
    openHeaders(waiting.opened)
    local saved = attempt(guild)
    if saved or time() >= waiting.deadline then finish(saved) end
end
shared.retryGuildProfessions = retry

-- Asks the server for the roster and the guild's professions again. Showing
-- offline members changes what the client is willing to list, but the list
-- it holds may only change when the server next answers, and the server
-- answers a roster request at most every ten seconds.
local function ask()
    if shared.requestRoster then shared.requestRoster() end
    if type(QueryGuildRecipes) == "function" then pcall(QueryGuildRecipes) end
end

local function tick()
    retry()
    if not waiting then return end
    local waited = time() - waiting.began
    if waited > 0 and waited % 6 == 0 then
        log("Guild professions: still short after " .. waited ..
                " seconds (" .. tostring(problem) .. ", " ..
                (GetNumGuildTradeSkill() or 0) .. " rows); asking the server again.")
        ask()
    end
    C_Timer.After(1, tick)
end

-- Saves every guild character's professions, showing offline members for
-- the read and putting that back after. Calls `done` when it has ended: with
-- the number of entries saved, or with nil and why not.
function shared.scanGuildProfessions(done)
    done = done or function() end
    -- Asked again while still waiting: one more look, and the first caller
    -- hears how it ends.
    if waiting then return retry() end
    local guild = shared.guildRecord()
    if not guild or type(GetNumGuildTradeSkill) ~= "function" or
        type(GetGuildTradeSkillInfo) ~= "function" then return done(nil) end

    local hidOffline = showOffline()
    local opened = {}
    openHeaders(opened)
    local saved = attempt(guild)
    -- Without a timer there is no telling when to give up waiting.
    if saved or not (C_Timer and C_Timer.After) then
        putBack(opened, hidOffline)
        return done(saved, problem)
    end
    log("Guild professions: the game's list is short (" .. tostring(problem) ..
            ", " .. (GetNumGuildTradeSkill() or 0) .. " rows). Offline members " ..
            (hidOffline and "were hidden; now showing them" or
                "were already showing") .. ". Waiting up to " .. WAIT_SECONDS ..
            " seconds for the rest.")
    waiting = {
        done = done,
        deadline = time() + WAIT_SECONDS,
        began = time(),
        opened = opened,
        hidOffline = hidOffline
    }
    ask()
    C_Timer.After(1, tick)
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
shared.onRoster = onRoster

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
    -- What this addon's own copies send says more (a level, when it was
    -- read), so a list from one of them is kept.
    local known = guild.heard[who][profession]
    if known and known.from == "guildhall" then return end
    guild.heard[who][profession] = {
        from = "oneforall",
        at = time(),
        recipes = sorted(set)
    }
    log("OneForAll: heard " .. who .. "'s " .. profession .. ", " ..
            #guild.heard[who][profession].recipes .. " recipes.")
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
    local ours, theirs = 0, 0
    for _, professions in pairs(guild.heard or {}) do
        local ourCopy, oneForAll = false, false
        for _, list in pairs(professions) do
            if list.from == "guildhall" then
                ourCopy = true
            else
                oneForAll = true
            end
        end
        if ourCopy then
            ours = ours + 1
        elseif oneForAll then
            theirs = theirs + 1
        end
    end
    if waiting then say("guild professions: reading the game's list now…") end
    say("guild professions " ..
            (scan and ("saved " .. ago(scan.at) .. " (" .. #scan.members ..
                " entries)") or "not saved yet") ..
            (problem and (", a later read came up short (" .. problem ..
                ") and will be tried again") or "") ..
            "; heard from " .. ours .. " character(s) with this addon and " ..
            theirs .. " with OneForAll.")
end
