-- Guild sharing: each copy of this addon tells the guild's other copies what
-- the character being played can make, over the guild's addon channel. A
-- member only has to have the addon on; whoever uploads to the website then
-- carries what their copy has heard.
--
-- Only the character being played is sent. The game stamps every message
-- with its sender, so nobody can send a list in another character's name.
-- /gh share off stops this copy sending anything; it goes on listening.
--
-- Messages, on the prefix below, guild channel only, fields split by tabs:
--   H <addon version>                              sent once after login
--   S <profession> <skill> <max> <count> <sum> <scanned>
--                                                  what the sender has
--   W <character> <profession>                     send me that list
--   B <profession> <n> <tid> <skill> <max> <scanned>
--                                                  a list of n packets follows
--   D <profession> <i> <tid> <ids>                 packet i of that list
--   P <profession>,<profession>                    all the sender has
-- A recipe id is a spell id in base 36, or "i" and an item id in base 36
-- when the game named the recipe by the item it makes.
--
-- A summary is short and sent freely. A full list is sent only when a
-- listener holds a different one, and at most once a minute however many
-- ask. What is heard is saved beside OneForAll's lists:
--   MankriksFluffersDB.guilds["Guild - Realm"].heard["Name"]["Alchemy"]
--     = { from = "guildhall", at = <scanned>, heard, skill, max,
--         recipes = { spell ids }, items = { item ids }, sum }

local _, shared = ...
local say = shared.say
local log = shared.log

-- The number is the format: a copy that speaks another format uses another
-- prefix, and the two never see each other's messages.
local PREFIX = "MFGH1"
-- The values OneForAll uses on the same servers.
local GAP = 0.35
local MAX_LENGTH = 240
local RETRIES = 3
-- A list with no packet for this long is given up on; the old one stays.
local IDLE_SECONDS = 10
-- How often summaries, and one profession's full list, may be sent.
local SUMMARY_EVERY = 60
local LIST_EVERY = 60
-- Item ids are kept apart from spell ids by adding this.
local ITEM = 100000000
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function me() return shared.unitName("player") end

-- True when this copy may send: in a guild, and not switched off.
local function on()
    return MankriksFluffersDB ~= nil and MankriksFluffersDB.share ~= false and
               shared.guildRecord() ~= nil
end

local function after(seconds, fn)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, fn) end
end

local function between(low, high) return low + math.random() * (high - low) end

local function base36(n)
    local text = ""
    repeat
        local digit = n % 36
        text = DIGITS:sub(digit + 1, digit + 1) .. text
        n = (n - digit) / 36
    until n == 0
    return text
end

-- The same for sender and listener, so a listener can tell whether the list
-- it holds is the one the sender has.
local function checksum(ids)
    local sum = 0
    for _, id in ipairs(ids) do sum = (sum * 31 + id) % 2147483647 end
    return sum
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------

-- One queue for everything sent, a message at a time.
local queue, pumping = {}, false
-- This session, for /gh status: messages handed to the game, how many of
-- them the game echoed back (so they did reach the guild channel), and
-- messages heard from guildmates.
local sentCount, echoed, heardCount = 0, 0, 0

local function transmit(text)
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or
                     SendAddonMessage
    if type(send) ~= "function" then return true end
    local ok, result = pcall(send, PREFIX, text, "GUILD")
    -- A client says it throttled the message with false, or a number other
    -- than 0. Anything else went out, or never will.
    if not ok then return true end
    return not (result == false or (type(result) == "number" and result ~= 0))
end

local function pump()
    pumping = false
    local item = queue[1]
    if not item then return end
    local fighting = type(InCombatLockdown) == "function" and
                         InCombatLockdown()
    if not on() then
        queue = {}
        return
    elseif fighting then
        if not item.held then
            item.held = true
            log("Sharing: in combat, holding " .. #queue .. " message(s).")
        end
    else
        item.tries = item.tries + 1
        local went = transmit(item.text)
        if went then
            sentCount = sentCount + 1
        elseif item.tries > RETRIES then
            log("Sharing: the game refused a message " .. item.tries ..
                    " times; dropped it.")
        elseif item.tries == 1 then
            log("Sharing: the game is throttling; trying again.")
        end
        if went or item.tries > RETRIES then table.remove(queue, 1) end
    end
    if queue[1] then
        pumping = true
        -- Nothing is sent in combat: look again when it may be over.
        after(fighting and 2 or GAP, pump)
    end
end

local function send(...)
    if not on() or not (C_Timer and C_Timer.After) then return end
    queue[#queue + 1] = {text = table.concat({...}, "\t"), tries = 0}
    if not pumping then
        pumping = true
        after(0, pump)
    end
end

-- The played character's professions, by name in order.
local function mine()
    local character = shared.characterRecord and shared.characterRecord()
    local names = {}
    for name in pairs(character and character.professions or {}) do
        if shared.PROFESSIONS[name] then names[#names + 1] = name end
    end
    table.sort(names)
    return names, character and character.professions or {}
end

-- A profession's recipes as numbers in order: a spell id, or an item id
-- plus ITEM. A recipe the game gave no id for cannot be sent.
local function numbers(profession)
    local set, list = {}, {}
    for _, id in pairs(profession.recipes or {}) do
        if type(id) == "string" then
            local kind, n = id:match("^(%a+):(%d+)$")
            n = tonumber(n or "")
            if n and n > 0 and n < ITEM then
                set[kind == "item" and n + ITEM or n] = true
            end
        end
    end
    for n in pairs(set) do list[#list + 1] = n end
    table.sort(list)
    return list
end

local function summary(name, profession)
    local list = numbers(profession)
    send("S", name, profession.skill or 0, profession.max or 0, #list,
         checksum(list), profession.scannedAt or time())
end

local lastSummaries = 0
local function sendSummaries()
    local names, professions = mine()
    lastSummaries = time()
    log("Sharing: telling the guild about " ..
            (#names > 0 and table.concat(names, ", ") or "no professions") ..
            ".")
    for _, name in ipairs(names) do summary(name, professions[name]) end
    -- Even with none: a listener then forgets the ones it held.
    send("P", table.concat(names, ","))
end

local listSent = {}
local function sendList(name)
    local _, professions = mine()
    local profession = professions[name]
    if not profession then return end
    if listSent[name] and time() - listSent[name] < LIST_EVERY then return end
    listSent[name] = time()
    local list = numbers(profession)
    local tid = base36(math.random(36, 1295))
    local packets, line = {}, nil
    for _, n in ipairs(list) do
        local token = n >= ITEM and ("i" .. base36(n - ITEM)) or base36(n)
        -- Room is left for the packet's own header.
        if line and #line + #token + 1 > MAX_LENGTH - #name - 16 then
            packets[#packets + 1] = line
            line = nil
        end
        line = line and (line .. "," .. token) or token
    end
    if line then packets[#packets + 1] = line end
    log("Sharing: sending the " .. name .. " list, " .. #list ..
            " recipes in " .. #packets .. " message(s).")
    send("B", name, #packets, tid, profession.skill or 0, profession.max or 0,
         profession.scannedAt or time())
    for i, ids in ipairs(packets) do send("D", name, i, tid, ids) end
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

-- Lists arriving: ["name\tprofession"] = { tid, need, got, have, set, last,
-- skill, max, at }
local transfers = {}
-- When somebody last asked for a list, so that one request serves everyone.
local wanted = {}
-- The newest addon version another copy has said it is.
local newest

local function number(text)
    local n = tonumber(text or "")
    if n and n >= 0 and n == math.floor(n) then return n end
end

local function save(guild, who, name, set, skill, max, at)
    local recipes, items, all = {}, {}, {}
    for n in pairs(set) do all[#all + 1] = n end
    table.sort(all)
    for _, n in ipairs(all) do
        if n >= ITEM then
            items[#items + 1] = n - ITEM
        else
            recipes[#recipes + 1] = n
        end
    end
    guild.heard = guild.heard or {}
    guild.heard[who] = guild.heard[who] or {}
    guild.heard[who][name] = {
        from = "guildhall",
        -- When the sender read it, by their clock; never later than now.
        at = math.min(at > 0 and at or time(), time()),
        heard = time(),
        skill = skill,
        max = max,
        recipes = recipes,
        items = items,
        sum = checksum(all)
    }
    log("Sharing: saved " .. who .. "'s " .. name ..
            (skill > 0 and (" " .. skill) or "") .. ", " .. #all ..
            " recipes.")
end

local function readIds(text, set)
    for token in text:gmatch("[^,]+") do
        local item = token:sub(1, 1) == "i"
        local n = tonumber(item and token:sub(2) or token, 36)
        if n and n > 0 and n < ITEM and n == math.floor(n) then
            set[item and n + ITEM or n] = true
        end
    end
end

local function versionNumber(text)
    local a, b, c = tostring(text or ""):match("^(%d+)%.(%d+)%.?(%d*)")
    if not a then return 0 end
    return tonumber(a) * 1000000 + tonumber(b) * 1000 + (tonumber(c) or 0)
end

local answering = false
local function heardMessage(message, sender)
    local guild = shared.guildRecord()
    if not guild or type(message) ~= "string" or type(sender) ~= "string" then
        return
    end
    local who = shared.shortName(sender)
    if who == me() then
        echoed = echoed + 1
        return
    end
    if not shared.onRoster(guild, who) then return end
    heardCount = heardCount + 1
    local f = {}
    for field in (message .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = field end
    local kind = f[1]

    if kind == "H" then
        log("Sharing: " .. who .. " is online with the addon (version " ..
                tostring(f[2]) .. ").")
        if versionNumber(f[2]) > versionNumber(newest) then newest = f[2] end
        -- Tell the newcomer what this character has, unless that was just
        -- said. The wait keeps a guild full of copies from all answering in
        -- the same instant.
        if on() and not answering and time() - lastSummaries >= SUMMARY_EVERY then
            answering = true
            after(between(3, 10), function()
                answering = false
                if on() then sendSummaries() end
            end)
        end
        return
    elseif kind == "W" then
        local name = f[3]
        if f[2] == me() then
            log("Sharing: " .. who .. " asked for the " .. tostring(name) ..
                    " list.")
            if on() and name then sendList(name) end
        elseif f[2] and name then
            wanted[f[2] .. "\t" .. name] = time()
        end
        return
    elseif kind == "P" then
        local has = {}
        for name in (f[2] or ""):gmatch("[^,]+") do has[name] = true end
        for name, record in pairs(guild.heard and guild.heard[who] or {}) do
            if record.from == "guildhall" and not has[name] then
                guild.heard[who][name] = nil
            end
        end
        return
    end

    local name = f[2]
    if not name or not shared.PROFESSIONS[name] then return end
    local key = who .. "\t" .. name
    if kind == "S" then
        local skill, max, count, sum, at = number(f[3]), number(f[4]),
                                           number(f[5]), number(f[6]),
                                           number(f[7])
        if not (skill and max and count and sum and at) then return end
        local known = guild.heard and guild.heard[who] and guild.heard[who][name]
        if known and known.from == "guildhall" and known.sum == sum and
            #known.recipes + #known.items == count then
            -- The same list as before: only the level can be new.
            known.skill, known.max = skill, max
            known.at, known.heard = math.min(at, time()), time()
            log("Sharing: " .. who .. "'s " .. name .. " " .. skill ..
                    " is the list already held.")
        elseif count == 0 then
            save(guild, who, name, {}, skill, max, at)
        elseif on() then
            -- Ask for it, unless it is on its way or somebody else asks
            -- first.
            after(between(1, 4), function()
                if transfers[key] or not on() then return end
                if wanted[key] and time() - wanted[key] < LIST_EVERY then
                    return
                end
                wanted[key] = time()
                log("Sharing: asking " .. who .. " for the " .. name ..
                        " list (" .. count .. " recipes).")
                send("W", who, name)
            end)
        end
    elseif kind == "B" then
        local need, tid = number(f[3]), f[4]
        local skill, max, at = number(f[5]), number(f[6]), number(f[7])
        if not (need and tid and skill and max and at) then return end
        transfers[key] = nil
        if need == 0 then
            save(guild, who, name, {}, skill, max, at)
        else
            transfers[key] = {
                tid = tid, need = need, got = 0, have = {}, set = {},
                last = time(), skill = skill, max = max, at = at
            }
        end
    elseif kind == "D" then
        local index, tid, ids = number(f[3]), f[4], f[5]
        local transfer = transfers[key]
        if not transfer or not index or not ids or transfer.tid ~= tid or
            index < 1 or index > transfer.need or transfer.have[index] then
            return
        end
        if time() - transfer.last > IDLE_SECONDS then
            transfers[key] = nil
            log("Sharing: " .. who .. "'s " .. name ..
                    " list stalled; kept what was held.")
            return
        end
        transfer.have[index], transfer.last = true, time()
        transfer.got = transfer.got + 1
        readIds(ids, transfer.set)
        if transfer.got >= transfer.need then
            transfers[key] = nil
            save(guild, who, name, transfer.set, transfer.skill, transfer.max,
                 transfer.at)
        end
    end
end

---------------------------------------------------------------------------
-- Hooks into the rest of the addon
---------------------------------------------------------------------------

-- Listens on this prefix as well as OneForAll's, and says hello once.
local listen, addonMessage = shared.listen, shared.addonMessage
local greeted = false
function shared.listen()
    if listen then listen() end
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or
                         RegisterAddonMessagePrefix
    if type(register) == "function" then pcall(register, PREFIX) end
    -- Without a timer nothing can be sent; try again at the next loading
    -- screen.
    if greeted or not (C_Timer and C_Timer.After) then return end
    greeted = true
    -- Not at once: the guild is not known yet, and a whole raid logging in
    -- together should not all speak in the same second.
    log("Sharing: saying hello to the guild in 10 to 20 seconds.")
    after(between(10, 20), function()
        if not on() then
            log("Sharing: not started (off, or no guild yet).")
            return
        end
        local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or
                             GetAddOnMetadata
        local ok, version = pcall(metadata, "MankriksFluffers", "Version")
        send("H", ok and type(version) == "string" and version or "?")
        sendSummaries()
    end)
end

function shared.addonMessage(prefix, message, channel, sender)
    if prefix == PREFIX then
        if channel == "GUILD" then heardMessage(message, sender) end
    elseif addonMessage then
        addonMessage(prefix, message, channel, sender)
    end
end

-- A level or a recipe of the played character is new: tell the guild, once
-- the changes have stopped coming.
local changing = false
function shared.shareChanged()
    if changing or not greeted then return end
    changing = true
    after(5, function()
        changing = false
        if on() then sendSummaries() end
    end)
end

-- A line for /gh status.
function shared.shareStatus()
    if not shared.guildRecord() then return end
    say("sharing this character's professions with the guild: " ..
            (MankriksFluffersDB.share ~= false and
                "on (/gh share off stops it)." or "off (/gh share on)."))
    say("this session: " .. sentCount .. " message(s) sent to the guild's " ..
            "addon channel, " .. echoed .. " seen arriving there, " ..
            heardCount .. " heard from guildmates' copies" ..
            (#queue > 0 and (", " .. #queue .. " waiting to go") or "") .. ".")
    if versionNumber(newest) > versionNumber(MankriksFluffersDB.addonVersion) then
        say("a guildmate has version " .. newest ..
                " of this addon; yours is " ..
                tostring(MankriksFluffersDB.addonVersion) .. ".")
    end
end

local function spellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if type(GetSpellInfo) == "function" then return (GetSpellInfo(id)) end
end

-- /gh who <text>: who in the guild can make something, from what this copy
-- has heard and what this character knows.
local function who(text)
    local guild = shared.guildRecord()
    text = (text or ""):lower():match("^%s*(.-)%s*$")
    if not guild then return say("this character is not in a guild.") end
    if #text < 3 then return say("/gh who <part of a recipe's name>") end
    local online = {}
    for _, member in ipairs(guild.roster or {}) do
        online[member.name] = member.online
    end
    -- found[recipe] = { "Name (Alchemy 300)", ... }
    local found, order = {}, {}
    local function note(recipe, character, profession, skill)
        if type(recipe) ~= "string" or not recipe:lower():find(text, 1, true) then
            return
        end
        if not found[recipe] then
            found[recipe] = {}
            order[#order + 1] = recipe
        end
        local level = (skill or 0) > 0 and (" " .. skill) or ""
        found[recipe][#found[recipe] + 1] =
            character .. " (" .. profession .. level ..
                (online[character] and ", online" or "") .. ")"
    end
    local names, professions = mine()
    for _, name in ipairs(names) do
        for recipe in pairs(professions[name].recipes or {}) do
            note(recipe, me(), name, professions[name].skill)
        end
    end
    for character, lists in pairs(guild.heard or {}) do
        if character ~= me() then
            for name, list in pairs(lists) do
                for _, id in ipairs(list.recipes or {}) do
                    note(spellName(id), character, name, list.skill)
                end
                for _, id in ipairs(list.items or {}) do
                    note(type(GetItemInfo) == "function" and
                             (GetItemInfo(id)) or nil, character, name,
                         list.skill)
                end
            end
        end
    end
    if #order == 0 then
        return say("nobody this addon has heard from can make \"" .. text ..
                       "\". The website knows more.")
    end
    table.sort(order)
    for i = 1, math.min(#order, 6) do
        local makers = found[order[i]]
        table.sort(makers)
        local shown = {}
        for n = 1, math.min(#makers, 5) do shown[n] = makers[n] end
        say(order[i] .. ": " .. table.concat(shown, ", ") ..
                (#makers > 5 and (" and " .. (#makers - 5) .. " more") or "") ..
                ".")
    end
    if #order > 6 then
        say((#order - 6) .. " more recipes match; add to the name.")
    end
end

-- /gh share [on|off] and /gh who <text>.
function shared.shareCommand(command, rest)
    if command == "who" then return who(rest) end
    local choice = (rest or ""):lower():match("^%s*(%S*)")
    if choice == "off" then
        MankriksFluffersDB.share = false
        queue = {}
    elseif choice == "on" then
        MankriksFluffersDB.share = nil
        if greeted then sendSummaries() end
    end
    shared.shareStatus()
end
