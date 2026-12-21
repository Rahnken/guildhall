-- Death rolling: two players roll in turn, each from 1 to the number the
-- other just rolled, starting from a number the challenger picks (the
-- stake in gold unless they say otherwise). Whoever rolls 1 loses and owes
-- the other the stake.
--
-- A game starts with a challenge to a named player, or an open one that
-- the first taker plays:
--
--   in a party or raid   the rolls are real /roll, which the group sees
--                        wherever its players are. A player without the
--                        addon can play: they accept by typing the first
--                        /roll, and the challenger's copy tells them in
--                        chat what to roll next.
--   between guildmates   who are not grouped, each player's copy of the
--                        addon makes their roll and sends it to the other.
--                        Both need the addon, and a roll made this way is
--                        only as honest as the copy that made it.
--
-- There is no timer: a game waits for its players, and either can cancel
-- it, which owes nothing.
--
-- Copies talk on the addon channel under PREFIX, fields split by tabs:
--
--   C <id> <stake> <named|open> <top>   a challenge (whisper, group or
--                                   guild); <top> is where the rolls start
--   A <id>                          "I accept" (whisper to the challenger)
--   S <id> <stake> <roll|addon> <top>   "you are in": the game starts
--   T <id>                          the challenge is taken, or withdrawn
--   D <id>                          "no thanks" to a named challenge
--   R <id> <roll> <from>            a roll made by the addon
--   X <id>                          the game is cancelled
--   F <id> <winner> <loser> <stake> <when>   a finished game, to the guild
--
-- Finished games are kept in SavedVariables, for the guild's table here
-- and for the website later:
--
--   guild.deathRolls.games = { {id, winner, loser, stake, at}, ... }

local _, shared = ...
local say = shared.say

local DeathRoll = {}
shared.deathRoll = DeathRoll

local PREFIX = "GHDR1"
-- /roll goes no higher than this.
local LEAST, MOST = 2, 1000000 -- where the rolls may start
local LEAST_STAKE = 1
local KEEP = 500

local function key(name) return shared.shortName(name):lower() end
local function first(name) return key(name):match("^(%S+)") or "" end
-- Two names for one player: the game gives a surname in some places and
-- not in others.
local function same(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    return key(a) == key(b) or first(a) == first(b)
end
local function me() return shared.unitName("player") end

-- Used when the character is in no guild: kept until /reload.
local loose = {}

local function store()
    local guild = shared.guildRecord()
    local kept = loose
    if guild then
        guild.deathRolls = guild.deathRolls or {}
        kept = guild.deathRolls
    end
    kept.games = kept.games or {}
    return kept
end

-- "1,250g".
local function gold(amount)
    local text = tostring(math.floor(amount or 0))
    local grouped = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (grouped:gsub("^,", "")) .. "g"
end
DeathRoll.gold = gold

---------------------------------------------------------------------------
-- Who is where, and talking to them
---------------------------------------------------------------------------

local function groupChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end

-- True when this player is in the same party or raid.
local function grouped(name)
    if IsInRaid and IsInRaid() and GetRaidRosterInfo then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            if same((GetRaidRosterInfo(i)), name) then return true end
        end
        return false
    end
    for i = 1, 4 do
        if same(shared.unitName("party" .. i), name) then return true end
    end
    return false
end

-- How each player was last heard from, to whisper them back the same way.
local heardAs = {}

-- Characters here have surnames and the game does not say how to whisper
-- one, so each way of writing the name is tried in turn: when the game
-- answers "No player named ..." that way is crossed off and the whisper
-- goes out again the next way.
local bad, waiting = {}, {}
local function forms(name)
    local full = shared.shortName(name)
    local given, rest = full:match("^(%S+)%s+(.+)$")
    if not given then return {full} end
    return {given, full, given .. "-" .. rest:gsub("%s+", ""),
            given .. rest:gsub("%s+", "")}
end
local function address(name)
    local heard = heardAs[key(name)] or heardAs[first(name)]
    if heard and not bad[heard:lower()] then return heard end
    for _, form in ipairs(forms(name)) do
        if not bad[form:lower()] then return form end
    end
end

-- The guild's own name for this player when they are a member, however
-- the name was typed: in full, or the first name alone. A full match is
-- taken over a first-name one.
local function guildmate(name)
    if not name or not GetNumGuildMembers or not GetGuildRosterInfo then
        return nil
    end
    local loose
    for i = 1, GetNumGuildMembers() or 0 do
        local member = GetGuildRosterInfo(i)
        if type(member) == "string" then
            if key(member) == key(name) then
                return shared.shortName(member)
            end
            if not loose and first(member) == first(name) and
                (key(member) == first(member) or key(name) == first(name)) then
                loose = shared.shortName(member)
            end
        end
    end
    return loose
end

-- The made-up game: nothing is sent, said or kept.
local demo = false

-- /gh dr debug: while it is on, everything this file sends, hears and
-- makes of a roll is printed, and the last 300 lines are kept in the saved
-- file (MankriksFluffersDB.deathRollDebug) to read after a /reload.
local function debugging()
    return MankriksFluffersDB and MankriksFluffersDB.deathRollDebugOn
end
local function show(value)
    if type(value) == "string" then return '"' .. value:gsub("\t", " | ") .. '"' end
    return tostring(value)
end
local function debug(...)
    if not debugging() then return end
    local parts = {...}
    for i, part in ipairs(parts) do
        parts[i] = type(part) == "string" and part or show(part)
    end
    local line = table.concat(parts, " ")
    local kept = MankriksFluffersDB.deathRollDebug or {}
    MankriksFluffersDB.deathRollDebug = kept
    kept[#kept + 1] = (type(date) == "function" and date("%H:%M:%S ") or "") ..
                          line
    while #kept > 300 do table.remove(kept, 1) end
    say("|cff9ca3afdr debug:|r " .. line)
end

-- Sends the whisper again once the game says nobody goes by that name.
local function retry(to, name, again)
    local list = waiting[to:lower()] or {name = name}
    waiting[to:lower()] = list
    list[#list + 1] = again
end

local function send(channel, target, ...)
    if demo then return end
    local out = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if type(out) ~= "function" or not channel then return end
    local parts = {...}
    for i, part in ipairs(parts) do parts[i] = tostring(part) end
    local body, to = table.concat(parts, "\t"), nil
    local member = channel == "WHISPER" and guildmate(target)
    if channel == "WHISPER" then
        debug("is", show(target), "a guildmate?", show(member or false),
              "| roster holds", show(GetNumGuildMembers and
                                         GetNumGuildMembers() or 0))
    end
    if member then
        -- A guildmate is reached through the guild's own channel, which
        -- needs no whisper: only the copy it names takes it.
        channel, body = "GUILD", "W\t" .. member .. "\t" .. body
    elseif channel == "WHISPER" then
        to = address(target)
        if not to then
            debug("no way left to whisper", show(target))
            return
        end
        local again = {...}
        retry(to, target, function() send("WHISPER", target, (unpack or table.unpack)(again)) end)
    end
    local ok, result, code = pcall(out, PREFIX, body, channel, to)
    debug("sent", show(body), "on", channel,
          to and ("to " .. show(to) .. " (asked for " .. show(target) .. ")") or
              "", "-> ok", show(ok), "result", show(result), show(code))
end

-- Says a line where the other player will read it: the group's chat when
-- they are in it, a whisper otherwise.
local function tell(name, text)
    if demo or not SendChatMessage then return end
    local channel = name and grouped(name) and groupChannel() or nil
    local to = not channel and name and address(name) or nil
    debug("said", show(text), "on",
          channel or (to and ("WHISPER to " .. show(to)) or "nothing"),
          "grouped with them:", show(name and grouped(name)))
    if channel then
        pcall(SendChatMessage, text, channel)
    elseif to then
        retry(to, name, function() tell(name, text) end)
        pcall(SendChatMessage, text, "WHISPER", nil, to)
    end
end

-- "No player named 'X' is currently playing."
local function nobody(text)
    local words = type(ERR_CHAT_PLAYER_NOT_FOUND_S) == "string" and
                      ERR_CHAT_PLAYER_NOT_FOUND_S or
                      "No player named '%s' is currently playing."
    local pattern = "^" ..
                        words:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
            :gsub("%%s", "(.+)") .. "$"
    local to = text:match(pattern)
    if not to then return false end
    local list = waiting[to:lower()]
    if not list then return bad[to:lower()] or false end
    waiting[to:lower()] = nil
    bad[to:lower()] = true
    debug("the game knows nobody as", show(to), "| next way to write",
          show(list.name), "is", show(address(list.name)))
    if address(list.name) then
        for _, again in ipairs(list) do again() end
    else
        -- Every way failed: they are most likely offline. Start afresh
        -- next time.
        for _, form in ipairs(forms(list.name)) do bad[form:lower()] = nil end
        say("could not whisper " .. shared.shortName(list.name) ..
                ": they may be offline.")
    end
    return true
end

---------------------------------------------------------------------------
-- The game
---------------------------------------------------------------------------

-- The game this player is in, or nil:
--   id, stake
--   host      who challenged; guest: who took it (nil while it is open)
--   state     "offered" (waiting for a taker), "asked" (this player has
--             accepted and waits to hear), "playing", "over"
--   scope     "named", "group" or "guild": who the challenge went to
--   mode      "roll" for real /roll, "addon" for rolls the addon makes
--   current   the next roll is from 1 to this
--   turn      whose roll it is
--   peer      true when the other player has the addon
--   rolls     {name, roll, from}, oldest first
--   loser, winner   once it is over
local game
-- Challenges this player could take, by id: {id, from, stake, scope}.
local offers = {}

function DeathRoll.game() return game end
function DeathRoll.offers()
    local list = {}
    for id, offer in pairs(offers) do
        -- A challenge nobody took is forgotten after ten minutes.
        if time() - offer.at > 600 then
            offers[id] = nil
        else
            list[#list + 1] = offer
        end
    end
    table.sort(list, function(a, b) return a.at > b.at end)
    return list
end

local function busy() return game and game.state ~= "over" end

local function other(name)
    return same(name, game.host) and game.guest or game.host
end

local function mine(name) return same(name, me()) end

-- A finished game is written down, once, whoever tells of it.
local function keep(id, winner, loser, stake, at)
    local kept = store()
    for _, had in ipairs(kept.games) do if had.id == id then return false end end
    kept.games[#kept.games + 1] = {
        id = id, winner = winner, loser = loser, stake = stake, at = at
    }
    while #kept.games > KEEP do table.remove(kept.games, 1) end
    return true
end

local function finish(loser)
    local winner = other(loser)
    game.state, game.loser, game.winner, game.turn = "over", loser, winner, nil
    say(loser .. " rolled 1 and owes " .. winner .. " " .. gold(game.stake) ..
            ".")
    if demo then return end
    if not game.peer and mine(game.host) then
        tell(game.guest, loser .. " rolled 1 and owes " .. winner .. " " ..
                 gold(game.stake) .. ".")
    end
    local at = time()
    keep(game.id, shared.shortName(winner), shared.shortName(loser), game.stake,
         at)
    if IsInGuild and IsInGuild() then
        send("GUILD", nil, "F", game.id, shared.shortName(winner),
             shared.shortName(loser), game.stake, at)
    end
    if shared.log then
        shared.log("Death roll: " .. winner .. " beat " .. loser .. " for " ..
                       gold(game.stake) .. ".")
    end
end

local pretend

-- A roll in the game, however it was made.
local function apply(name, roll)
    game.rolls[#game.rolls + 1] = {
        name = shared.shortName(name), roll = roll, from = game.current
    }
    if roll <= 1 then
        finish(name)
    else
        game.current = roll
        game.turn = other(name)
        -- A player without the addon is told what to roll.
        if not demo and not game.peer and mine(game.host) and
            same(game.turn, game.guest) then
            tell(game.guest, shared.shortName(name) .. " rolled " .. roll ..
                     ". " .. shared.shortName(game.guest) .. ": /roll " .. roll)
        end
        if demo and not mine(game.turn) then pretend() end
    end
    DeathRoll.refresh()
end

local function begin(mode, peer)
    game.state, game.mode, game.peer = "playing", mode, peer
    game.current, game.rolls = game.top or game.stake, {}
    -- The player who took the challenge rolls first.
    game.turn = game.guest
end

-- What the game says when someone rolls, as a pattern.
local rollPattern
local function rollWords()
    if not rollPattern then
        local text = type(RANDOM_ROLL_RESULT) == "string" and
                         RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
        text = text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
        text = text:gsub("%%s", "(.+)")
        text = text:gsub("%%d", "(%%d+)")
        rollPattern = "^" .. text .. "$"
    end
    return rollPattern
end

-- A system message: a real /roll that belongs to the game is taken down.
-- A roll from 1 to the stake also takes a challenge made to the group or
-- to that player, so someone without the addon can accept.
function DeathRoll.heard(text)
    if demo or type(text) ~= "string" then return end
    if nobody(text) or not game then return end
    local name, roll, low, high = text:match(rollWords())
    roll, low, high = tonumber(roll), tonumber(low), tonumber(high)
    if debugging() and (name or text:find("%d+%D+%d+%D+%d+")) then
        debug("system line", show(text), "read as name", show(name), "roll",
              show(roll), "from", show(low), "to", show(high), "| pattern",
              show(rollWords()), "| game:", game.state, show(game.mode),
              "turn", show(game.turn), "next from", show(game.current), "stake",
              show(game.stake), "host", show(game.host), "guest",
              show(game.guest), "| I am", show(me()))
    end
    if not name or not roll or low ~= 1 then return end
    if game.state == "offered" and mine(game.host) and game.scope ~= "guild" and
        high == (game.top or game.stake) and not mine(name) and
        (not game.guest or same(game.guest, name)) then
        game.guest = shared.shortName(name)
        begin("roll", false)
        if game.scope == "group" then
            send(groupChannel(), nil, "T", game.id)
        end
        apply(name, roll)
        return
    end
    if game.state == "playing" and game.mode == "roll" and
        same(name, game.turn) and high == game.current then apply(name, roll) end
end

---------------------------------------------------------------------------
-- What a player does
---------------------------------------------------------------------------

-- "500g", or "2g, rolling from 1,000" when the two differ.
local function terms(stake, top)
    if not top or top == stake then return gold(stake) end
    return gold(stake) .. ", rolling from " .. (gold(top):gsub("g$", ""))
end

-- Challenges `target` for `stake` gold; without a target, the group this
-- player is in, or with `scope` "guild" or outside a group, the guild.
-- The rolls start from `top`, or from the stake when none is given.
function DeathRoll.challenge(stake, target, scope, top)
    stake = math.floor(tonumber(stake) or 0)
    top = math.floor(tonumber(top) or 0)
    if top == 0 then top = stake end
    if busy() then
        say("you are in a death roll already. /gh dr cancel ends it.")
        return false
    end
    if stake < LEAST_STAKE or stake > MOST then
        say("the stake is from " .. LEAST_STAKE .. " to " .. gold(MOST) ..
                " of gold.")
        return false
    end
    if top < LEAST or top > MOST then
        say("the rolls start from " .. LEAST .. " to " ..
                (gold(MOST):gsub("g$", "")) .. ": give a number to roll " ..
                "from as well as the stake.")
        return false
    end
    if target and target ~= "" then
        if mine(target) then
            say("you cannot death roll yourself.")
            return false
        end
        scope = "named"
    else
        target = nil
        if scope ~= "guild" and groupChannel() then
            scope = "group"
        elseif IsInGuild and IsInGuild() then
            scope = "guild"
        else
            say("name a player, or join a group or a guild to offer an " ..
                    "open death roll.")
            return false
        end
    end
    demo = false
    game = {
        id = first(me()) .. "-" .. time() .. "-" .. math.random(1000, 9999),
        stake = stake, top = top, current = top, host = me(), guest = target,
        state = "offered", scope = scope, rolls = {}
    }
    if scope == "named" then
        send("WHISPER", target, "C", game.id, stake, "named", top)
        tell(target, "Death roll for " .. terms(stake, top) .. "? " ..
                 shared.shortName(target) .. ": /roll " .. top ..
                 " to accept. Whoever rolls 1 owes the other " .. gold(stake) ..
                 ".")
        say("you challenged " .. target .. " for " .. terms(stake, top) .. ".")
    elseif scope == "group" then
        send(groupChannel(), nil, "C", game.id, stake, "open", top)
        pcall(SendChatMessage, "Death roll for " .. terms(stake, top) ..
                  ", first taker: /roll " .. top ..
                  " to accept. Whoever rolls 1 owes the other " .. gold(stake) ..
                  ".", groupChannel())
        say("you offered the group a death roll for " .. terms(stake, top) ..
                ".")
    else
        send("GUILD", nil, "C", game.id, stake, "open", top)
        say("you offered the guild a death roll for " .. terms(stake, top) ..
                ". Guildmates with the addon can take it.")
    end
    DeathRoll.show()
    return true
end

-- Takes a challenge: the one given, the one from `from`, or the newest.
function DeathRoll.accept(from)
    if busy() then
        say("you are in a death roll already.")
        return false
    end
    local offer
    for _, have in ipairs(DeathRoll.offers()) do
        if not offer and (not from or from == "" or same(have.from, from)) then
            offer = have
        end
    end
    if not offer then
        say("no death roll to accept.")
        return false
    end
    demo = false
    game = {
        id = offer.id, stake = offer.stake, top = offer.top,
        current = offer.top,
        host = offer.from, guest = me(), state = "asked", scope = offer.scope,
        rolls = {}
    }
    offers[offer.id] = nil
    send("WHISPER", offer.from, "A", offer.id)
    DeathRoll.show()
    return true
end

function DeathRoll.decline(from)
    for id, offer in pairs(offers) do
        if not from or from == "" or same(offer.from, from) then
            if offer.scope == "named" then
                send("WHISPER", offer.from, "D", id)
            end
            offers[id] = nil
        end
    end
    DeathRoll.refresh()
end

-- This player's roll, when it is their turn.
function DeathRoll.roll()
    if not game or game.state ~= "playing" then
        say("no death roll is being played.")
        return false
    end
    if not mine(game.turn) then
        say("it is " .. tostring(game.turn) .. "'s roll.")
        return false
    end
    if game.mode == "roll" then
        if type(RandomRoll) == "function" then RandomRoll(1, game.current) end
    else
        local roll, from = math.random(1, game.current), game.current
        send("WHISPER", other(me()), "R", game.id, roll, from)
        say("you roll " .. roll .. " (1-" .. from .. ").")
        apply(me(), roll)
    end
    return true
end

-- Ends the game or withdraws the challenge; nothing is owed.
function DeathRoll.cancel()
    if not game then return end
    if game.state == "over" then
        game = nil
    else
        local there = other(me())
        if game.state == "offered" and game.scope ~= "named" then
            send(game.scope == "guild" and "GUILD" or groupChannel(), nil, "T",
                 game.id)
        elseif there then
            send("WHISPER", there, game.state == "offered" and "T" or "X",
                 game.id)
            if not game.peer and game.state ~= "asked" then
                tell(there, "The death roll is off: nothing is owed.")
            end
        end
        say("the death roll is off: nothing is owed.")
        game, demo = nil, false
    end
    DeathRoll.refresh()
end

---------------------------------------------------------------------------
-- Hearing other copies
---------------------------------------------------------------------------

function DeathRoll.message(message, channel, sender)
    debug("heard", show(message), "on", show(channel), "from", show(sender),
          "| I am", show(me()), "| game:",
          game and (game.state .. " id " .. show(game.id) .. " host " ..
              show(game.host) .. " guest " .. show(game.guest) .. " turn " ..
              show(game.turn)) or "none")
    if type(message) ~= "string" or type(sender) ~= "string" then return end
    if key(sender) == key(me()) then return end
    local parts = {}
    for part in (message .. "\t"):gmatch("(.-)\t") do parts[#parts + 1] = part end
    local kind, id = parts[1], parts[2]
    local from = shared.shortName(sender)
    if kind == "W" then
        -- Meant for one guildmate: taken as the whisper it stands in for.
        local full = parts[2] and key(parts[2]) ~= first(parts[2])
        if channel ~= "GUILD" or not parts[2] or
            (full and key(me()) ~= first(me()) and key(parts[2]) ~= key(me())) or
            not same(parts[2], me()) then
            return
        end
        table.remove(parts, 1)
        table.remove(parts, 1)
        kind, id, channel = parts[1], parts[2], "WHISPER"
    else
        heardAs[key(from)], heardAs[first(from)] = sender, sender
    end
    if kind == "F" then
        -- A finished game, told to the guild by one of its two players.
        local winner, loser = parts[3], parts[4]
        local stake, at = tonumber(parts[5]), tonumber(parts[6])
        if channel == "GUILD" and winner and loser and stake and at and
            (same(from, winner) or same(from, loser)) then
            if keep(id, winner, loser, stake, at) then DeathRoll.refresh() end
        end
        return
    end
    if kind == "C" then
        local stake = tonumber(parts[3])
        if not stake or stake < LEAST_STAKE or stake > MOST then return end
        local top = tonumber(parts[5]) or stake
        if top < LEAST or top > MOST then return end
        local named = parts[4] == "named"
        if named ~= (channel == "WHISPER") then return end
        offers[id] = {
            id = id, from = from, stake = stake, top = top, at = time(),
            scope = named and "named" or (channel == "GUILD" and "guild" or "group")
        }
        say(from .. (named and " challenges you to" or " offers") ..
                " a death roll for " .. terms(stake, top) ..
                ". /gh dr accept takes it.")
        -- A challenge to this player by name opens the tab.
        if named then DeathRoll.show() else DeathRoll.refresh() end
        return
    end
    if kind == "T" then
        if offers[id] then offers[id] = nil end
        if game and game.id == id and game.state == "asked" then
            say("that death roll is no longer on offer.")
            game = nil
        end
        DeathRoll.refresh()
        return
    end
    -- The rest are between the two players of this copy's game.
    if not game or game.id ~= id or channel ~= "WHISPER" then
        -- Someone took a challenge this copy no longer offers.
        if kind == "A" then send("WHISPER", from, "T", id) end
        return
    end
    if kind == "A" then
        if game.state ~= "offered" or not mine(game.host) or
            (game.guest and not same(game.guest, from)) then
            send("WHISPER", from, "T", id)
            return
        end
        game.guest = from
        begin(grouped(from) and "roll" or "addon", true)
        send("WHISPER", from, "S", id, game.stake, game.mode, game.top)
        if game.scope ~= "named" then
            send(game.scope == "guild" and "GUILD" or groupChannel(), nil, "T", id)
        end
        say(from .. " took your death roll. They roll first.")
    elseif kind == "S" then
        if game.state ~= "asked" or not same(game.host, from) then return end
        game.stake = tonumber(parts[3]) or game.stake
        game.top = tonumber(parts[5]) or game.top or game.stake
        begin(parts[4] == "roll" and "roll" or "addon", true)
        say("the death roll with " .. from .. " is on. You roll first.")
    elseif kind == "D" then
        if game.state == "offered" and same(game.guest, from) then
            say(from .. " declined the death roll.")
            game = nil
        end
    elseif kind == "X" then
        if same(other(me()), from) then
            say(from .. " called the death roll off: nothing is owed.")
            game = nil
        end
    elseif kind == "R" then
        local roll, top = tonumber(parts[3]), tonumber(parts[4])
        if game.state == "playing" and game.mode == "addon" and
            same(game.turn, from) and roll and top == game.current and roll >= 1 and
            roll <= top and roll == math.floor(roll) then
            say(from .. " rolls " .. roll .. " (1-" .. top .. ").")
            apply(from, roll)
            return
        end
    end
    DeathRoll.refresh()
end

-- Listens on this prefix as well as the others'.
local listen, addonMessage = shared.listen, shared.addonMessage
function shared.listen()
    if listen then listen() end
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or
                         RegisterAddonMessagePrefix
    if type(register) == "function" then
        local ok, result = pcall(register, PREFIX)
        debug("registered", PREFIX, "-> ok", show(ok), "result", show(result))
    else
        debug("this client has no way to register", PREFIX)
    end
end

function shared.addonMessage(prefix, message, channel, sender)
    if prefix == PREFIX then
        DeathRoll.message(message, channel, sender)
    elseif addonMessage then
        addonMessage(prefix, message, channel, sender)
    end
end

---------------------------------------------------------------------------
-- /gh dr demo
---------------------------------------------------------------------------

local DEMO_NAME = "Aldric Vane"

-- The made-up player rolls a moment after this player does.
function pretend()
    local id = game.id
    local function roll()
        if not game or game.id ~= id or game.state ~= "playing" or
            mine(game.turn) then return end
        local made = math.random(1, game.current)
        say(DEMO_NAME .. " rolls " .. made .. " (1-" .. game.current .. ").")
        apply(DEMO_NAME, made)
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(1.2, roll)
    else
        roll()
    end
end

-- A game against a made-up player, to try the tab alone. Nothing is sent
-- or said to anyone and the game is not kept.
function DeathRoll.demo(stake, top)
    if busy() and not demo then
        say("finish or cancel your death roll first.")
        return
    end
    stake = math.floor(tonumber(stake) or 1000)
    stake = math.max(LEAST_STAKE, math.min(MOST, stake))
    top = math.max(LEAST, math.min(MOST, math.floor(tonumber(top) or stake)))
    demo = true
    game = {
        id = "demo-" .. time(), stake = stake, top = top, host = DEMO_NAME,
        guest = me(),
        scope = "named", rolls = {}
    }
    begin("addon", true)
    say("death roll demo against " .. DEMO_NAME .. " for " ..
            terms(stake, top) ..
            ": nothing is sent and nothing is kept. You roll first.")
    DeathRoll.show()
end

function DeathRoll.demoing() return demo end

---------------------------------------------------------------------------
-- The guild's table
---------------------------------------------------------------------------

-- Everyone with a finished game, best first: {name, won, lost, net}, `net`
-- the gold won less the gold lost.
function DeathRoll.table()
    local byName, list = {}, {}
    local function row(name)
        local have = byName[key(name)]
        if not have then
            have = {name = name, won = 0, lost = 0, net = 0}
            byName[key(name)] = have
            list[#list + 1] = have
        end
        return have
    end
    for _, played in ipairs(store().games) do
        local winner, loser = row(played.winner), row(played.loser)
        winner.won, winner.net = winner.won + 1, winner.net + played.stake
        loser.lost, loser.net = loser.lost + 1, loser.net - played.stake
    end
    table.sort(list, function(a, b)
        if a.net ~= b.net then return a.net > b.net end
        if a.won ~= b.won then return a.won > b.won end
        return a.name < b.name
    end)
    return list
end

-- The newest finished games, newest first.
function DeathRoll.recent(count)
    local games, list = store().games, {}
    for i = #games, math.max(1, #games - (count or 6) + 1), -1 do
        list[#list + 1] = games[i]
    end
    return list
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

local window
local WIDTH, LINE = shared.tabs.WIDTH, 20
local OFFER_LINES, ROLL_LINES, TABLE_LINES, RECENT_LINES = 4, 6, 8, 5

-- The line at the top of the tab.
function DeathRoll.summary()
    if not game then
        return "Set a stake, then challenge a player or make an open offer."
    end
    local there = shared.shortName(tostring(other(me()) or "anyone"))
    if game.state == "offered" then
        return "Waiting for " ..
                   (game.guest and shared.shortName(game.guest) or
                       (game.scope == "guild" and "a guildmate" or
                           "someone in the group")) .. " to take " ..
                   terms(game.stake, game.top) .. "."
    elseif game.state == "asked" then
        return "Waiting to hear from " .. there .. "."
    elseif game.state == "over" then
        return shared.shortName(game.loser) .. " rolled 1 and owes " ..
                   shared.shortName(game.winner) .. " " .. gold(game.stake) .. "."
    end
    return (mine(game.turn) and "Your roll" or (there .. "'s roll")) .. ": 1 to " ..
               game.current .. ". " .. gold(game.stake) .. " at stake" ..
               (demo and " (demo)" or "") .. "."
end

local function build(parent)
    local style = shared.style
    local f = CreateFrame("Frame", "MankriksFluffersDeathRoll", parent)
    f:SetSize(WIDTH, 300)
    f.status = style.text(f, style.BODY)
    f.status:SetPoint("TOPLEFT", 12, -10)
    f.status:SetWidth(WIDTH - 24)
    f.status:SetJustifyH("LEFT")

    local function label(text, x)
        local l = style.text(f, style.SMALL, style.MUTED)
        l:SetPoint("TOPLEFT", x, -40)
        l:SetText(text)
        return l
    end
    local function input(x, width, numbers)
        local box = CreateFrame("EditBox", nil, f)
        style.input(box)
        box:SetPoint("TOPLEFT", x, -36)
        box:SetSize(width, 20)
        box:SetAutoFocus(false)
        if numbers and box.SetNumeric then box:SetNumeric(true) end
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        return box
    end
    local function button(text, width, onClick)
        local b = style.button(f, text, width)
        b:SetScript("OnClick", function()
            onClick()
            DeathRoll.refresh()
        end)
        return b
    end
    label("Stake", 12)
    f.stake = input(52, 54, true)
    label("Roll from", 114)
    f.top = input(176, 54, true)
    label("Player", 238)
    f.player = input(284, 92)
    local function stake() return tonumber(f.stake:GetText()) or 0 end
    -- Left empty, the rolls start from the stake.
    local function top() return tonumber(f.top:GetText()) end
    f.challenge = button("Challenge", 84, function()
        local name = f.player:GetText()
        if type(name) ~= "string" or name == "" then
            name = (UnitIsPlayer and UnitIsPlayer("target")) and
                       shared.unitName("target") or nil
        end
        if not name or name == "" then
            say("type a player's name or target one; Open offers it to " ..
                    "your group or guild.")
            return
        end
        DeathRoll.challenge(stake(), name, nil, top())
    end)
    f.challenge:SetPoint("TOPLEFT", 384, -34)
    f.open = button("Open", 54, function()
        DeathRoll.challenge(stake(), nil, nil, top())
    end)
    f.open:SetPoint("TOPLEFT", 474, -34)
    f.guild = button("Guild", 54, function()
        DeathRoll.challenge(stake(), nil, "guild", top())
    end)
    f.guild:SetPoint("TOPLEFT", 534, -34)

    f.rules = {}
    for i = 1, 4 do f.rules[i] = style.rule(f, WIDTH - 24) end
    local function heading()
        local h = style.text(f, style.HEADING, style.GOLD)
        h:SetWidth(WIDTH - 24)
        h:SetJustifyH("LEFT")
        return h
    end
    local function lines(count, size, colour)
        local made = {}
        for i = 1, count do
            made[i] = style.text(f, size or style.BODY, colour)
            made[i]:SetWidth(WIDTH - 24)
            made[i]:SetJustifyH("LEFT")
            if made[i].SetWordWrap then made[i]:SetWordWrap(false) end
        end
        return made
    end

    -- Challenges to take.
    f.offersHeading = heading()
    f.offersHeading:SetText("Challenges")
    f.offers = {}
    for i = 1, OFFER_LINES do
        local row = {text = style.text(f, style.BODY)}
        row.text:SetJustifyH("LEFT")
        row.accept = button("Accept", 70, function()
            if row.offer then DeathRoll.accept(row.offer.from) end
        end)
        row.decline = button("Decline", 70, function()
            if row.offer then DeathRoll.decline(row.offer.from) end
        end)
        f.offers[i] = row
    end

    -- The game being played.
    f.gameHeading = heading()
    f.number = style.text(f, 30, style.GOLD)
    f.turn = style.text(f, style.BODY)
    f.roll = button("Roll", 90, function() DeathRoll.roll() end)
    f.cancel = button("Cancel", 90, function() DeathRoll.cancel() end)
    f.rolls = lines(ROLL_LINES, style.SMALL, style.MUTED)

    f.tableHeading = heading()
    f.tableHeading:SetText("Guild table")
    f.table = lines(TABLE_LINES)
    f.recentHeading = heading()
    f.recentHeading:SetText("Recent games")
    f.recent = lines(RECENT_LINES, style.SMALL)

    f.demo = button("Demo", 70, function()
        DeathRoll.demo(stake() >= LEAST_STAKE and stake() or nil, top())
    end)
    f.demo:SetPoint("BOTTOMLEFT", 12, 12)
    f.close = button("Close", 70, function() shared.tabs.hide() end)
    f.close:SetPoint("BOTTOMRIGHT", -12, 12)
    return f
end

local function place(widget, x, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", x, -y)
    widget:Show()
end

local function draw(f)
    local style = shared.style
    local y = 68
    for _, rule in ipairs(f.rules) do rule:Hide() end
    local ruled = 0
    local function part()
        ruled = ruled + 1
        y = y + 6
        place(f.rules[ruled], 12, y)
        y = y + 8
    end

    -- Offering is for when no game is on.
    local free = not busy()
    for _, b in ipairs({f.challenge, f.open, f.guild}) do
        if b.SetLook then b:SetLook(free) end
    end

    local offered = DeathRoll.offers()
    f.offersHeading:Hide()
    for i, row in ipairs(f.offers) do
        local offer = offered[i]
        row.offer = offer
        if offer then
            if i == 1 then
                part()
                place(f.offersHeading, 12, y)
                y = y + LINE + 4
            end
            place(row.text, 12, y + 4)
            row.text:SetText(offer.from .. "  |c" .. style.GOLD_CODE ..
                                 terms(offer.stake, offer.top) .. "|r  |c" ..
                                 style.MUTED_CODE ..
                                 (offer.scope == "named" and "to you" or
                                     ("open to the " .. offer.scope)) .. "|r")
            place(row.accept, WIDTH - 164, y)
            place(row.decline, WIDTH - 88, y)
            y = y + 28
        else
            row.text:Hide()
            row.accept:Hide()
            row.decline:Hide()
        end
    end

    for _, widget in ipairs({f.gameHeading, f.number, f.turn, f.roll, f.cancel}) do
        widget:Hide()
    end
    for _, text in ipairs(f.rolls) do text:Hide() end
    if game then
        part()
        place(f.gameHeading, 12, y)
        f.gameHeading:SetText(shared.shortName(game.host) .. " vs " ..
                                  (game.guest and shared.shortName(game.guest) or
                                      "?") .. "  " .. gold(game.stake))
        y = y + LINE + 6
        if game.state == "playing" or game.state == "over" then
            place(f.number, 12, y)
            f.number:SetText(game.state == "over" and "1" or
                                 tostring(game.current))
            place(f.turn, 130, y + 8)
            f.turn:SetText(game.state == "over" and
                               (shared.shortName(game.winner) .. " wins " ..
                                   gold(game.stake)) or
                               (mine(game.turn) and "Your roll" or
                                   ("Waiting for " .. shared.shortName(game.turn))))
        end
        if game.state == "playing" and mine(game.turn) then
            place(f.roll, WIDTH - 200, y + 4)
        end
        place(f.cancel, WIDTH - 104, y + 4)
        f.cancel:SetText(game.state == "over" and "Clear" or "Cancel")
        y = y + 40
        local shown = 0
        for i = #game.rolls, math.max(1, #game.rolls - ROLL_LINES + 1), -1 do
            shown = shown + 1
            local rolled = game.rolls[i]
            place(f.rolls[shown], 12, y)
            f.rolls[shown]:SetText(rolled.name .. " rolled " .. rolled.roll ..
                                       " (1-" .. rolled.from .. ")")
            y = y + 16
        end
    end

    part()
    place(f.tableHeading, 12, y)
    y = y + LINE + 4
    local standings = DeathRoll.table()
    for i, text in ipairs(f.table) do
        local row = standings[i]
        if row then
            place(text, 12, y)
            text:SetText(i .. ".  " .. row.name .. "  |c" .. style.MUTED_CODE ..
                             row.won .. " won, " .. row.lost .. " lost|r  " ..
                             (row.net >= 0 and "|cff4ade80+" or "|cfff87171-") ..
                             gold(math.abs(row.net)) .. "|r")
            y = y + LINE
        else
            text:Hide()
        end
    end
    if #standings == 0 then
        place(f.table[1], 12, y)
        f.table[1]:SetText("|c" .. style.MUTED_CODE ..
                               "No games yet. Finished games between " ..
                               "guildmates with the addon show here.|r")
        y = y + LINE
    end

    local recent = DeathRoll.recent(RECENT_LINES)
    f.recentHeading:Hide()
    for i, text in ipairs(f.recent) do
        local played = recent[i]
        if played then
            if i == 1 then
                part()
                place(f.recentHeading, 12, y)
                y = y + LINE + 4
            end
            place(text, 12, y)
            text:SetText(played.winner .. " beat " .. played.loser .. " for " ..
                             gold(played.stake))
            y = y + 17
        else
            text:Hide()
        end
    end
    shared.tabs.size("deathroll", y + 12 + 46)
end

function DeathRoll.refresh()
    if not window then return end
    window.status:SetText(DeathRoll.summary())
    local ok, problem = pcall(draw, window)
    if not ok and not window.failed then
        window.failed = true
        say("the death roll tab could not be drawn (" .. tostring(problem) ..
                "). /gh dr roll, accept and cancel still work from chat.")
    end
end

shared.tabs.add({
    key = "deathroll",
    label = "Death roll",
    place = 4,
    build = function(parent)
        window = build(parent)
        return window
    end,
    refresh = function() DeathRoll.refresh() end
})

function DeathRoll.show()
    if shared.tabs.show("deathroll") then return end
    if not DeathRoll.windowFailed then
        DeathRoll.windowFailed = true
        say("the death roll tab could not be made on this client. /gh dr " ..
                "<stake> <player>, accept, roll and cancel work from chat.")
    end
end

---------------------------------------------------------------------------
-- /gh dr debug
---------------------------------------------------------------------------

-- Turns the printing on or off ("on", "off"), empties the kept lines
-- ("clear"), and says how this client names things.
function DeathRoll.debug(word)
    local db = MankriksFluffersDB
    if not db then return end
    if word == "clear" then
        db.deathRollDebug = nil
        say("death roll debug lines cleared.")
        return
    end
    if word == "off" then
        db.deathRollDebugOn = nil
        say("death roll debug is off. " ..
                #(db.deathRollDebug or {}) .. " lines are kept in the saved " ..
                "file; /gh dr debug clear empties them.")
        return
    end
    db.deathRollDebugOn = true
    say("death roll debug is on. /gh dr debug off stops it.")
    local registered = C_ChatInfo and C_ChatInfo.IsAddonMessagePrefixRegistered or
                           IsAddonMessagePrefixRegistered
    local first_, surname = UnitName("player")
    debug("I am", show(me()), "| UnitName gives", show(first_), show(surname),
          "| short", show(shared.shortName(me())), "| whispered as",
          show(address(me())))
    debug("prefix", PREFIX, "registered:",
          show(type(registered) == "function" and registered(PREFIX) or
                   "cannot tell"), "| C_ChatInfo.SendAddonMessage",
          show(C_ChatInfo and C_ChatInfo.SendAddonMessage ~= nil),
          "| SendAddonMessage", show(SendAddonMessage ~= nil))
    debug("in guild", show(IsInGuild and IsInGuild()), "| group channel",
          show(groupChannel()), "| roll line", show(RANDOM_ROLL_RESULT))
    if UnitExists and UnitExists("target") then
        local name, more = UnitName("target")
        debug("target: UnitName gives", show(name), show(more), "| grouped",
              show(grouped(shared.unitName("target"))), "| whispered as",
              show(address(shared.unitName("target"))))
    end
    for i = 1, 4 do
        local name, more = UnitName("party" .. i)
        if name then debug("party" .. i, show(name), show(more)) end
    end
    debug("game:",
          game and (game.state .. " " .. show(game.mode) .. " host " ..
              show(game.host) .. " guest " .. show(game.guest) .. " turn " ..
              show(game.turn) .. " next from " .. show(game.current)) or "none")
end

---------------------------------------------------------------------------
-- /gh dr
---------------------------------------------------------------------------

function DeathRoll.command(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local word, more = rest:match("^(%S*)%s*(.*)$")
    local lower = word:lower()
    if rest == "" then
        DeathRoll.show()
    elseif tonumber(word) then
        -- /gh dr 2 1000 Name: 2g at stake, rolling from 1000.
        local top, name = more:match("^(%d+)%s+(.+)$")
        DeathRoll.challenge(word, name or more, nil, top)
    elseif lower == "open" then
        local stake, where = more:match("^(%S*)%s*(.*)$")
        local top, after = where:match("^(%d+)%s*(.*)$")
        if top then where = after end
        DeathRoll.challenge(stake, nil,
                            where:lower() == "guild" and "guild" or nil, top)
    elseif lower == "accept" then
        DeathRoll.accept(more)
    elseif lower == "decline" then
        DeathRoll.decline(more)
    elseif lower == "roll" then
        DeathRoll.roll()
    elseif lower == "cancel" then
        DeathRoll.cancel()
    elseif lower == "demo" then
        local stake, top = more:match("^(%S*)%s*(%S*)$")
        DeathRoll.demo(stake ~= "" and stake or nil, top ~= "" and top or nil)
    elseif lower == "debug" then
        DeathRoll.debug(more:lower())
    else
        say("/gh dr opens the death roll tab. /gh dr <stake> <player> " ..
                "challenges them; /gh dr open <stake> offers it to your " ..
                "group, and /gh dr open <stake> guild to the guild. A " ..
                "second number after the stake is where the rolls start: " ..
                "/gh dr 2 1000 <player>. /gh dr " ..
                "accept, decline, roll and cancel; /gh dr demo plays a " ..
                "made-up player.")
    end
    DeathRoll.refresh()
end
