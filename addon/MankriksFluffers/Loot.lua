-- Loot: master loot that works like the game's Need and Greed. The master
-- looter's copy of the addon runs the rolls and hands items out; every
-- other copy in the raid shows the same drops, with buttons to roll.
--
-- When the master looter opens a corpse, the items at or above the loot
-- threshold are listed in a window on their screen and sent to the raid's
-- other copies, which open the same list. Items are rolled for one at a
-- time, because a roll in chat does not say what it is for:
--
--   Roll     the looter picks an item and presses Roll. The raid is told,
--            a countdown starts, and each raider presses Main spec, Off
--            spec, Vendor or Pass. A press makes that player's game roll
--            for real, so everyone sees it: /roll 100 for main spec,
--            /roll 99 for off spec, /roll 98 to take it to sell. Someone
--            without the addon types the same. A first roll is the one
--            that counts.
--   Result   when the countdown ends, or everyone has answered, the rolls
--            are listed in chat best first: main spec beats off spec beats
--            vendor, and the higher roll wins within each. A tie for first
--            is rolled again by those tied.
--   Give     the looter presses Give to hand the item to the winner, or
--            clicks a roller first to pick them instead. Keep takes it
--            themselves.
--
-- Some items are not rolled for:
--   a hard reserve for a player   goes to that player
--   a hard reserve for the guild  the looter keeps it or hands it on
--   a profession recipe           the looter is shown who in the raid has
--                                 the profession and whether they know it,
--                                 and picks; "Vendor" puts it to a vendor
--                                 roll when nobody needs it
--
-- Hard reserves are by item name, set before the raid:
--   /gh loot reserve [Item] Player     shift-click the item, or type its name
--   /gh loot reserve Item = Player
--   /gh loot reserve Item = guild      (or no player at all)
--   /gh loot unreserve Item
--   /gh loot reserves                  lists them; "post" tells the raid,
--                                      "clear" forgets them all
--
-- Messages between copies, on the prefix below, in the raid or party
-- channel, fields split by tabs. Only the master looter's are listened to.
--   I <list> <place> <of> <kind> <for> <link>   an item on the corpse
--   S <list> <place> <seconds> <tiers> <only> <link>
--                                               rolling for it has started
--   E <list> <place> <winner> <how> <roll>      rolling is over
--   G <list> <place> <to> <how> <roll>          it has been handed out
--   X <list> <place>                            it was looted another way
--   P <list> <place>                            (from a raider) I pass
--
-- Who got what is kept in SavedVariables by the looter's copy:
--   MankriksFluffersDB.guilds["Guild - Realm"].loot.given
--     = { {item, id, to, how, roll, at, by, event}, ... }
--   how: "reserve", "guild", "ms", "os", "vendor", "recipe" or "pick"
-- /gh loot report shows the latest raid's list to copy out; with "raid" or
-- "guild" it is said in that chat.

local _, shared = ...
local say = shared.say

local Loot = {}
shared.loot = Loot

-- The number is the format, as in Share.lua.
local PREFIX = "GHLT1"
-- What a roll out of each number means, and which wins over which.
local TIER = {[100] = "ms", [99] = "os", [98] = "vendor"}
local BOUND = {ms = 100, os = 99, vendor = 98}
local RANK = {ms = 1, os = 2, vendor = 3}
local WORDS = {
    ms = "main spec", os = "off spec", vendor = "vendor", reserve = "reserved",
    guild = "guild reserve", recipe = "recipe"
}
-- The countdown, in seconds: what it starts as and what it can be set to.
local SECONDS, LEAST, MOST = 30, 10, 120
-- At most this many handed-out items are kept.
local KEEP_GIVEN = 500
-- Items given within this long of the newest one are the same raid night.
local NIGHT = 12 * 60 * 60
-- A chat message holds 255 characters.
local MESSAGE = 240

local function key(name) return shared.shortName(name):lower() end
local function first(name) return key(name):match("^(%S+)") or "" end
-- Two names for one player: the game gives a surname in some places and
-- not in others.
local function same(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    return key(a) == key(b) or first(a) == first(b)
end
local function me() return shared.unitName("player") end

-- The entry of a table keyed by key(name) that is this player's.
local function entry(set, name)
    if not set then return nil end
    if set[key(name)] ~= nil then return set[key(name)] end
    for other, value in pairs(set) do
        if first(other) == first(name) then return value end
    end
end

-- Used when the character is in no guild: kept until /reload.
local loose = {}

-- Where reserves and handed-out loot are kept.
local function store()
    local guild = shared.guildRecord()
    local loot = loose
    if guild then
        guild.loot = guild.loot or {}
        loot = guild.loot
    end
    loot.reserves = loot.reserves or {}
    loot.given = loot.given or {}
    return loot, guild
end

-- /gh loot demo: made-up drops and a made-up raid to try the window with,
-- alone. While it is on nothing is sent to anyone, what would be said to
-- the raid is printed for this player only, and nothing handed out is kept.
local demo

local function seconds()
    local set = MankriksFluffersDB and MankriksFluffersDB.lootSeconds
    return type(set) == "number" and set or SECONDS
end

---------------------------------------------------------------------------
-- The group
---------------------------------------------------------------------------

local function leads()
    return (UnitIsGroupLeader and UnitIsGroupLeader("player")) or
               (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
end

-- Says a line to the raid or party; alone, in this player's own chat.
-- `loud` makes it a raid warning when this player may send one.
local function tell(text, loud)
    if demo then
        say("demo: " .. text)
        return
    end
    local channel
    if IsInRaid and IsInRaid() then
        channel = (loud and leads()) and "RAID_WARNING" or "RAID"
    elseif IsInGroup and IsInGroup() then
        channel = "PARTY"
    end
    if channel and SendChatMessage then
        pcall(SendChatMessage, text, channel)
    else
        say(text)
    end
end

-- Everyone in the group: {name, online, looter}. `real` is for asking who
-- is truly here while the demo's raid stands in.
local function group(real)
    if demo and not real then return demo.members end
    local list = {}
    if IsInRaid and IsInRaid() and GetRaidRosterInfo then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local name, rank, _, _, _, class, _, online, _, _, isLooter =
                GetRaidRosterInfo(i)
            if type(name) == "string" and name ~= "" then
                list[#list + 1] = {
                    name = name,
                    online = online ~= false,
                    looter = isLooter and true or false,
                    leader = rank == 2,
                    class = class
                }
            end
        end
        return list
    end
    local function classOf(unit)
        return UnitClass and select(2, UnitClass(unit)) or nil
    end
    list[1] = {
        name = me(),
        online = true,
        class = classOf("player"),
        leader = UnitIsGroupLeader and UnitIsGroupLeader("player") and true or
            false
    }
    for i = 1, 4 do
        local name = shared.unitName("party" .. i)
        if type(name) == "string" and name ~= "" then
            list[#list + 1] = {
                name = name,
                online = true,
                class = classOf("party" .. i),
                leader = UnitIsGroupLeader and UnitIsGroupLeader("party" .. i) and
                    true or false
            }
        end
    end
    return list
end

-- Who hands the loot out: the master looter, or where the game does not
-- say, the group's leader.
local function masterLooter()
    local leader
    for _, member in ipairs(group(true)) do
        if member.looter then return member.name end
        if member.leader then leader = member.name end
    end
    return leader
end

-- Sends a message to the group's other copies of the addon.
local function send(...)
    if demo then return end
    local to = (IsInRaid and IsInRaid()) and "RAID" or
                   ((IsInGroup and IsInGroup()) and "PARTY" or nil)
    local out = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if not to or type(out) ~= "function" then return end
    local parts = {...}
    for i, part in ipairs(parts) do parts[i] = tostring(part) end
    pcall(out, PREFIX, table.concat(parts, "\t"), to)
end

-- Lines joined into as few chat messages as hold them.
local function packed(lines)
    local messages, current = {}, ""
    for _, line in ipairs(lines) do
        if current ~= "" and #current + 2 + #line > MESSAGE then
            messages[#messages + 1] = current
            current = ""
        end
        current = current == "" and line or (current .. "; " .. line)
    end
    if current ~= "" then messages[#messages + 1] = current end
    return messages
end

---------------------------------------------------------------------------
-- Hard reserves
---------------------------------------------------------------------------

-- The reserve on an item, by its name: {item, to}, `to` "" when it is
-- reserved for the guild.
function Loot.reserve(name)
    return store().reserves[(name or ""):lower()]
end

-- "[link] Player", "Item = Player" or "Item": the item's name and the
-- player, "" for the guild.
local function reserveWords(text)
    local item, who = text:match("|h%[(.-)%]|h|?r?%s*(.*)$")
    if not item then item, who = text:match("^(.-)%s*=%s*(.*)$") end
    if not item then item, who = text, "" end
    who = who:gsub("^=%s*", ""):gsub("%s+$", "")
    item = item:gsub("^%s+", ""):gsub("%s+$", "")
    if who:lower() == "guild" then who = "" end
    return item, who
end

function Loot.setReserve(text)
    local item, who = reserveWords(text or "")
    if item == "" then
        say("/gh loot reserve <item> = <player>: shift-click the item or " ..
                "type its name. Without a player, or with \"guild\", it is " ..
                "reserved for the guild.")
        return
    end
    store().reserves[item:lower()] = {item = item, to = who}
    say(item .. " is reserved for " .. (who ~= "" and who or "the guild") .. ".")
end

function Loot.dropReserve(text)
    local item = reserveWords(text or "")
    local reserves = store().reserves
    if reserves[item:lower()] then
        reserves[item:lower()] = nil
        say(item .. " is no longer reserved.")
    else
        say("nothing called " .. item .. " is reserved.")
    end
end

-- Every reserve as a line, in the order of the items' names.
function Loot.reserveLines()
    local lines = {}
    for _, reserve in pairs(store().reserves) do
        lines[#lines + 1] = reserve.item .. ": " ..
                                (reserve.to ~= "" and reserve.to or "guild")
    end
    table.sort(lines)
    return lines
end

---------------------------------------------------------------------------
-- What dropped
---------------------------------------------------------------------------

-- The drops, in the order the looter's copy listed them. Each is
--   {place, link, name, id, quality, kind, to, profession, makes, state,
--    rolls, passed, count, tiers, only, deadline, winner, slot}
-- kind    "roll", "player" (reserved for `to`), "guild" or "recipe"
-- state   "waiting", "rolling", "decided", "given" or "gone"
-- rolls   by player: {name, roll, spec, order}; `passed` by player
-- only    during a roll between those tied: who may roll
-- winner  {name, how, roll} once decided or given
-- slot    on the looter's copy, where it is on the corpse
local items = {}
-- Which list this is, who is handing it out, and whether that is this copy.
local list, looter, mine = nil, nil, false
local open = false
-- The item picked in the window, the one being rolled for, and the player
-- the looter clicked on to receive the picked item.
local picked, rolling, chosen
-- Gives asked of the game and not yet seen to happen, by loot slot.
local asked = {}
-- What has been handed out while this copy watched, newest last, for the
-- results panel: {item, to, how, roll}.
local results = {}

function Loot.items() return items end
function Loot.picked() return picked end
function Loot.rolling() return rolling end
function Loot.chosen() return chosen end
function Loot.mine() return mine end
function Loot.results() return results end

local function threshold()
    local least = GetLootThreshold and GetLootThreshold()
    return type(least) == "number" and least or 2
end

-- What the game knows of an item: its quality, and for a recipe the
-- profession it is for.
local function about(slot, link)
    local quality, profession
    if GetItemInfo then
        local ok, _, _, rarity, _, _, class, subclass, _, _, _, _, classId =
            pcall(GetItemInfo, link)
        if ok then
            if type(rarity) == "number" then quality = rarity end
            if (classId == 9 or class == "Recipe") and type(subclass) == "string" then
                profession = subclass
            end
        end
    end
    if not quality and slot and GetLootSlotInfo then
        -- (texture, name, quantity, currency, quality) on newer clients,
        -- (texture, name, quantity, quality) on older ones.
        local _, _, _, fourth, fifth = GetLootSlotInfo(slot)
        if type(fifth) == "number" then
            quality = fifth
        elseif type(fourth) == "number" then
            quality = fourth
        end
    end
    return quality, profession
end

-- What a recipe is called says what it teaches: "Pattern: Robe of Tests".
local RECIPE_WORDS = {
    Pattern = true, Plans = true, Schematic = true, Formula = true,
    Recipe = true, Manual = true, Design = true
}

-- Sets what kind of item this is: reserved, a recipe, or one to roll for.
local function classify(item, profession)
    local reserve = Loot.reserve(item.name)
    local word, makes = item.name:match("^(%a+): (.+)$")
    if reserve then
        item.kind = reserve.to ~= "" and "player" or "guild"
        item.to = reserve.to
    elseif profession or (word and RECIPE_WORDS[word]) then
        item.kind = "recipe"
        item.profession = profession
        item.makes = makes or item.name
    else
        item.kind = "roll"
    end
end

local function fresh(place, link)
    return {
        place = place,
        link = link,
        name = link:match("%[(.-)%]") or link,
        id = tonumber(link:match("|Hitem:(%d+)")),
        kind = "roll",
        state = "waiting",
        rolls = {},
        passed = {},
        count = 0
    }
end

local function live(item)
    return item and item.state ~= "given" and item.state ~= "gone"
end

-- The first item still to be dealt with.
local function nextItem()
    for _, item in ipairs(items) do if live(item) then return item end end
end

local function tell1(item)
    send("I", list, item.place, #items, item.kind, item.to or "", item.link)
end

-- The looter's copy reads the open loot. A corpse closed and opened again
-- is the same list: its rolls and results stay.
function Loot.read()
    local found = {}
    for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        if type(link) == "string" and link:find("|Hitem:", 1, true) then
            local quality, profession = about(slot, link)
            if not quality or quality >= threshold() then
                found[#found + 1] = {
                    slot = slot,
                    link = link,
                    quality = quality,
                    profession = profession
                }
            end
        end
    end
    local waiting, matched, new = {}, false, {}
    if mine then
        for _, item in ipairs(items) do
            if live(item) then waiting[#waiting + 1] = item end
        end
    end
    for _, drop in ipairs(found) do
        local item
        for i, old in ipairs(waiting) do
            if old.link == drop.link then
                item = table.remove(waiting, i)
                break
            end
        end
        if item then
            item.slot, matched = drop.slot, true
        else
            new[#new + 1] = drop
        end
    end
    if not matched then
        items, waiting = {}, {}
        list = tostring(time()) .. "-" .. tostring(math.random(1000, 9999))
        picked, rolling, chosen = nil, nil, nil
    end
    looter, mine = me(), true
    -- Taken off the corpse some other way while it was closed.
    for _, item in ipairs(waiting) do
        item.state, item.slot = "gone", nil
        if rolling == item then rolling = nil end
    end
    for _, drop in ipairs(new) do
        local item = fresh(#items + 1, drop.link)
        item.slot, item.quality = drop.slot, drop.quality
        classify(item, drop.profession)
        items[#items + 1] = item
    end
    if not live(picked) then picked, chosen = nextItem(), nil end
    for _, item in ipairs(items) do if live(item) then tell1(item) end end
end

---------------------------------------------------------------------------
-- Rolls
---------------------------------------------------------------------------

-- What the game says when someone rolls, as a pattern: the name, the roll,
-- and the range it was made in.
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

-- An item's rolls, best first: main spec, off spec, vendor; then the
-- higher roll; then whoever rolled first.
function Loot.sorted(item)
    local sorted = {}
    for _, roll in pairs(item and item.rolls or {}) do
        sorted[#sorted + 1] = roll
    end
    table.sort(sorted, function(a, b)
        if a.spec ~= b.spec then return RANK[a.spec] < RANK[b.spec] end
        if a.roll ~= b.roll then return a.roll > b.roll end
        return a.order < b.order
    end)
    return sorted
end

-- The best roll, or nil and the rolls tied for first.
function Loot.winner(item)
    local sorted = Loot.sorted(item)
    if #sorted == 0 then return nil, {} end
    local tied = {}
    for _, roll in ipairs(sorted) do
        if roll.spec == sorted[1].spec and roll.roll == sorted[1].roll then
            tied[#tied + 1] = roll
        end
    end
    if #tied > 1 then return nil, tied end
    return sorted[1], {}
end

-- "main spec 87", "reserved", or nil for a plain pick.
local function howWords(how, roll)
    if not WORDS[how] then return nil end
    return WORDS[how] .. ((BOUND[how] and roll) and (" " .. roll) or "")
end

-- True when everyone who may roll has rolled or passed.
local function allAnswered(item)
    local members = group()
    if #members < 2 then return false end
    for _, member in ipairs(members) do
        local may = member.online and
                        (not item.only or entry(item.only, member.name))
        if may and not entry(item.rolls, member.name) and
            not entry(item.passed, member.name) then return false end
    end
    return true
end

-- Takes a roll down for the item being rolled for.
local function take(item, name, roll, spec)
    if not item.tiers[spec] then return end
    if item.only and not entry(item.only, name) then return end
    -- A second roll changes nothing: the first is the one that counts.
    if entry(item.rolls, name) then return end
    item.count = item.count + 1
    item.rolls[key(name)] = {
        name = shared.shortName(name),
        roll = roll,
        spec = spec,
        order = item.count
    }
    Loot.tick()
    Loot.refresh()
end

-- A system message: a roll for the item being rolled for is taken down,
-- on every copy, so all of them show the same list.
function Loot.heard(text)
    local item = rolling
    if not item or type(text) ~= "string" then return end
    local name, roll, low, high = text:match(rollWords())
    roll, low, high = tonumber(roll), tonumber(low), tonumber(high)
    local spec = TIER[high]
    if not name or not roll or low ~= 1 or not spec then return end
    take(item, name, roll, spec)
end

-- The demo's made-up raiders answer a roll over the next few seconds: some
-- pass, the rest roll. For the item made to show a tie, two of them roll
-- 100 for main spec the first time round.
local function pretend(item)
    if not (C_Timer and C_Timer.After) then return end
    local round = item.round
    local specs = {}
    for _, spec in ipairs({"ms", "os", "vendor"}) do
        if item.tiers[spec] then specs[#specs + 1] = spec end
    end
    for i, member in ipairs(demo.members) do
        if i > 1 and (not item.only or entry(item.only, member.name)) then
            C_Timer.After(1 + (i - 2) * 0.8, function()
                if not demo or rolling ~= item or item.round ~= round then
                    return
                end
                if item.ties and not item.only and i <= 3 then
                    take(item, member.name, 100, "ms")
                elseif not item.only and (item.ties or math.random(3) == 1) then
                    item.passed[key(member.name)] = true
                    Loot.tick()
                    Loot.refresh()
                else
                    local spec = specs[math.random(#specs)]
                    take(item, member.name, math.random(BOUND[spec]), spec)
                end
            end)
        end
    end
end

-- Starts the countdown for an item on this copy.
local function begin(item, tiers, only, time_)
    item.state = "rolling"
    item.rolls, item.passed, item.count = {}, {}, 0
    item.tiers, item.only = tiers, only
    item.deadline, item.length = time() + time_, time_
    -- For the bar, which moves more smoothly than whole seconds.
    item.ends = GetTime and (GetTime() + time_) or nil
    item.winner, item.answered = nil, nil
    item.round = (item.round or 0) + 1
    rolling = item
    if demo then pretend(item) end
    if C_Timer and C_Timer.After then
        C_Timer.After(time_ + 0.2, function() Loot.tick() end)
    end
end

local function tierNames(tiers)
    local names = {}
    for _, spec in ipairs({"ms", "os", "vendor"}) do
        if tiers[spec] then names[#names + 1] = spec end
    end
    return table.concat(names, ",")
end

local function names(only)
    local listed = {}
    for _, name in pairs(only or {}) do listed[#listed + 1] = name end
    table.sort(listed)
    return listed
end

-- Rolling for an item is over on this copy.
local function decide(item, winner)
    item.state, item.winner, item.only = "decided", winner, nil
    if rolling == item then rolling = nil end
end

-- The looter's copy ends the rolling: the rolls are listed in chat, a tie
-- for first is rolled again, and otherwise the winner is named.
function Loot.finish()
    local item = rolling
    if not mine or not item then return end
    local sorted = Loot.sorted(item)
    local winner, tied = Loot.winner(item)
    if #sorted == 0 then
        decide(item, nil)
        tell(item.link .. ": nobody rolled.")
        send("E", list, item.place, "", "", "")
        Loot.refresh()
        return
    end
    local lines = {}
    for i, roll in ipairs(sorted) do
        lines[i] = i .. ". " .. roll.name .. " " .. howWords(roll.spec, roll.roll)
    end
    tell(item.link .. " rolls:")
    for _, message in ipairs(packed(lines)) do tell(message) end
    if not winner then
        local only, spec = {}, tied[1].spec
        for _, roll in ipairs(tied) do only[key(roll.name)] = roll.name end
        begin(item, {[spec] = true}, only, seconds())
        tell(table.concat(names(only), " and ") .. " are tied at " ..
                 tied[1].roll .. " for " .. item.link .. ": roll again, /roll " ..
                 BOUND[spec] .. ".", true)
        send("S", list, item.place, seconds(), spec,
             table.concat(names(only), ","), item.link)
        Loot.refresh()
        return
    end
    decide(item, {name = winner.name, how = winner.spec, roll = winner.roll})
    tell(item.link .. " is won by " .. winner.name .. " (" ..
             howWords(winner.spec, winner.roll) .. ").", true)
    send("E", list, item.place, winner.name, winner.spec, winner.roll)
    Loot.refresh()
end

-- Called often: ends the rolling when its time is up or all have answered.
function Loot.tick()
    local item = rolling
    if not item or not mine then return end
    if time() >= (item.deadline or 0) or allAnswered(item) then Loot.finish() end
end

-- Roll: the looter puts an item up. One reserved or a recipe is only
-- announced, since it is not rolled for; `how` "vendor" puts any item to a
-- vendor roll, and "open" to a full roll whatever kind it is.
function Loot.start(item, how)
    item = item or picked
    if not mine then
        say("only the master looter starts the rolls.")
        return
    end
    if not live(item) then
        say("no item to roll for: open the loot first.")
        return
    end
    if rolling and rolling ~= item then
        say(rolling.name .. " is still being rolled for.")
        return
    end
    picked, chosen = item, nil
    if not how and item.kind ~= "roll" then
        if item.kind == "player" then
            decide(item, {name = item.to, how = "reserve"})
            tell(item.link .. " is reserved for " .. item.to .. ": no rolls.",
                 true)
            send("E", list, item.place, item.to, "reserve", "")
        elseif item.kind == "guild" then
            tell(item.link .. " is reserved for the guild: no rolls.", true)
        else
            tell(item.link .. " is a recipe" ..
                     (item.profession and (" for " .. item.profession) or "") ..
                     ": it goes to someone who can learn it.", true)
        end
        return
    end
    local tiers = how == "vendor" and {vendor = true} or
                      {ms = true, os = true, vendor = true}
    begin(item, tiers, nil, seconds())
    tell(item.link .. ": " ..
             (how == "vendor" and "nobody needs it. /roll 98 to take it to sell." or
                 "/roll 100 main spec, /roll 99 off spec, /roll 98 to sell it.") ..
             " " .. seconds() .. " seconds.", true)
    send("S", list, item.place, seconds(), tierNames(tiers), "", item.link)
end

-- A raider's answer for the item being rolled for: "ms", "os" or "vendor"
-- rolls for real; "pass" tells the looter's copy there is no roll coming.
function Loot.answer(spec)
    local item = rolling
    if not item then
        say("nothing is being rolled for.")
        return
    end
    if item.answered or entry(item.rolls, me()) then
        say("you have already answered for " .. item.name .. ".")
        return
    end
    if item.only and not entry(item.only, me()) then
        say("this roll is between those who tied.")
        return
    end
    if spec == "pass" then
        item.answered = "pass"
        item.passed[key(me())] = true
        if mine then
            Loot.tick()
        else
            send("P", list, item.place)
        end
    elseif item.tiers[spec] and type(RandomRoll) == "function" then
        item.answered = spec
        RandomRoll(1, BOUND[spec])
    else
        say("that is not being rolled for. /roll " ..
                (BOUND[spec] or 100) .. " does the same by hand.")
    end
end

---------------------------------------------------------------------------
-- Recipes
---------------------------------------------------------------------------

local function spellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if type(GetSpellInfo) == "function" then return (GetSpellInfo(id)) end
end

-- Who in the group has a recipe's profession, from what the addon has
-- saved about the guild: {name, skill, knows}. `knows` is true or false
-- when their recipes have been heard, nil when they have not. Those who do
-- not know it come first.
function Loot.crafters(item)
    local found = {}
    if item and item.crafters then return item.crafters end
    local guild = shared.guildRecord()
    local profession = item and item.profession
    if not guild or not profession then return found end
    local makes = (item.makes or ""):lower()
    local byName = {}
    local function note(name, skill, knows)
        local have = entry(byName, name)
        if not have then
            have = {name = shared.shortName(name), skill = 0}
            byName[key(name)] = have
        end
        if (skill or 0) > have.skill then have.skill = skill end
        if knows ~= nil then have.knows = have.knows or knows end
    end
    for _, member in ipairs(guild.professions and guild.professions.members or
                                {}) do
        if member.profession == profession then
            note(member.name, member.skill)
        end
    end
    for name, lists in pairs(guild.heard or {}) do
        local heard = lists[profession]
        if heard then
            local knows = false
            for _, id in ipairs(heard.recipes or {}) do
                local made = spellName(id)
                if type(made) == "string" and made:lower() == makes then
                    knows = true
                end
            end
            for _, id in ipairs(heard.items or {}) do
                local made = type(GetItemInfo) == "function" and
                                 (GetItemInfo(id)) or nil
                if type(made) == "string" and made:lower() == makes then
                    knows = true
                end
            end
            note(name, heard.skill, knows)
        end
    end
    local character = shared.characterRecord and shared.characterRecord()
    local own = character and character.professions[profession]
    if own then
        local knows = false
        for recipe in pairs(own.recipes or {}) do
            if recipe:lower() == makes then knows = true end
        end
        note(me(), own.skill, knows)
    end
    for _, member in ipairs(group()) do
        local have = entry(byName, member.name)
        if have then found[#found + 1] = have end
    end
    table.sort(found, function(a, b)
        if (a.knows == true) ~= (b.knows == true) then return b.knows == true end
        if a.skill ~= b.skill then return a.skill > b.skill end
        return a.name < b.name
    end)
    return found
end

-- The same without the name, for the right of a crafter's row: green for
-- one who could learn it.
function Loot.crafterNote(item, crafter)
    local skill = (item.profession or "") ..
                      (crafter.skill > 1 and (" " .. crafter.skill) or "")
    if crafter.knows == true then
        return "|cff9ca3af" .. skill .. "  knows it|r"
    elseif crafter.knows == false then
        return skill .. "  |cff4ade80does not know it|r"
    end
    return skill .. "  |cff9ca3afrecipes not heard|r"
end

-- "Jaina  Tailoring 300  does not know it".
function Loot.crafterText(item, crafter)
    return crafter.name .. "  " .. (item.profession or "") ..
               (crafter.skill > 1 and (" " .. crafter.skill) or "") .. "  " ..
               (crafter.knows == true and "knows it" or
                   (crafter.knows == false and "does not know it" or
                       "recipes not heard"))
end

---------------------------------------------------------------------------
-- Handing out
---------------------------------------------------------------------------

-- The place of a player in the game's list of who can be given a slot's
-- item, and their name there.
local function candidate(slot, name)
    if not slot or not GetMasterLootCandidate then return nil end
    local found, foundName, several
    for i = 1, 40 do
        local who = GetMasterLootCandidate(slot, i)
        if type(who) == "string" and who ~= "" then
            if key(who) == key(name) then return i, who end
            if first(who) == first(name) then
                several = found ~= nil
                found, foundName = i, who
            end
        end
    end
    if found and not several then return found, foundName end
end

-- True when the game will let this player hand out the slot's item.
local function canGive(slot)
    if not slot or not GetMasterLootCandidate or not GiveMasterLoot then
        return false
    end
    for i = 1, 40 do
        local who = GetMasterLootCandidate(slot, i)
        if type(who) == "string" and who ~= "" then return true end
    end
    return false
end

local result

-- Give: hands an item to `name`, or without one to the player clicked on,
-- or the winner. What happened is written down when the game takes the
-- item off the corpse.
function Loot.give(item, name)
    item = item or picked
    if not live(item) then
        say("no item picked.")
        return false
    end
    if not mine then
        say("only the master looter hands items out.")
        return false
    end
    if item.state == "rolling" then
        say(item.name .. " is still being rolled for.")
        return false
    end
    if not open or not item.slot then
        say("open the corpse's loot to hand " .. item.name .. " out.")
        return false
    end
    if not name and item == picked and chosen then name = chosen end
    if not name and item.kind == "player" then name = item.to end
    if not name and item.winner then name = item.winner.name end
    if not name then
        say(item.kind == "guild" and
                (item.name .. " is reserved for the guild: Keep, or /gh " ..
                    "loot give <player>.") or
                (item.kind == "recipe" and
                    (item.name .. ": click who is to learn it, or put it " ..
                        "to a vendor roll.") or
                    ("nobody has won " .. item.name .. ": Roll, Keep, or " ..
                        "/gh loot give <player>.")))
        return false
    end
    local how, roll = "pick", nil
    local rolled = entry(item.rolls, name)
    if item.kind == "player" and same(item.to, name) then
        how = "reserve"
    elseif rolled then
        how, roll = rolled.spec, rolled.roll
    elseif item.kind == "guild" then
        how = "guild"
    elseif item.kind == "recipe" then
        how = "recipe"
    end
    if demo then
        local to
        for _, member in ipairs(demo.members) do
            if same(member.name, name) then to = member.name end
        end
        if not to then
            say(name .. " is not in the demo raid.")
            return false
        end
        result(item, shared.shortName(to), how, roll)
        local words = howWords(how, roll)
        tell(item.link .. " goes to " .. shared.shortName(to) ..
                 (words and (" (" .. words .. ")") or "") .. ".")
        Loot.refresh()
        return true
    end
    if not canGive(item.slot) then
        say("the game will not let you hand out " .. item.name ..
                ": only the master looter can.")
        return false
    end
    local index, who = candidate(item.slot, name)
    if not index then
        say(name .. " cannot be given " .. item.name ..
                ": they are not here, or were not at the kill.")
        return false
    end
    asked[item.slot] = {
        item = item,
        to = shared.shortName(who),
        how = how,
        roll = roll
    }
    pcall(GiveMasterLoot, item.slot, index)
    return true
end

-- Keep: the master looter takes the item.
function Loot.keep(item) return Loot.give(item, me()) end

-- "Item: Player (main spec 87)".
function Loot.givenLine(given)
    local how = howWords(given.how, given.roll)
    return given.item .. ": " .. given.to .. (how and (" (" .. how .. ")") or "")
end

function result(item, to, how, roll)
    item.state = "given"
    item.winner = {name = to, how = how, roll = roll}
    results[#results + 1] = {item = item.name, to = to, how = how, roll = roll}
    if rolling == item then rolling = nil end
    if picked == item then picked, chosen = nextItem(), nil end
end

-- The game has taken a slot's item off the corpse. When that is a give
-- asked for here, it is written down and the group is told.
function Loot.cleared(slot)
    if not mine or demo then return end
    local give = asked[slot]
    asked[slot] = nil
    local item
    for _, have in ipairs(items) do
        if have.slot == slot and live(have) then item = have end
    end
    if not item then return end
    item.slot = nil
    if not give then
        -- Looted some other way.
        item.state = "gone"
        if rolling == item then rolling = nil end
        if picked == item then picked, chosen = nextItem(), nil end
        send("X", list, item.place)
        Loot.refresh()
        return
    end
    local announced = item.winner
    result(item, give.to, give.how, give.roll)
    local loot, guild = store()
    local given = {
        item = item.name,
        id = item.id,
        to = give.to,
        how = give.how,
        roll = give.roll,
        at = time(),
        by = me(),
        event = guild and guild.raid and guild.raid.id or nil
    }
    loot.given[#loot.given + 1] = given
    while #loot.given > KEEP_GIVEN do table.remove(loot.given, 1) end
    -- The winner has been named already; anyone else is news.
    if not (announced and same(announced.name, give.to) and BOUND[give.how]) then
        local how = howWords(give.how, give.roll)
        tell(item.link .. " goes to " .. give.to ..
                 (how and (" (" .. how .. ")") or "") .. ".")
    end
    send("G", list, item.place, give.to, give.how, give.roll or "")
    if shared.log then shared.log("Loot: " .. Loot.givenLine(given) .. ".") end
    Loot.refresh()
end

function Loot.opened()
    -- Only the copy that can hand the loot out reads it; the others are
    -- sent the list.
    local can = false
    for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
        if canGive(slot) then can = true end
    end
    if not can then return end
    -- Real loot ends the demo.
    if demo then results, demo = demo.results, nil end
    open = true
    asked = {}
    Loot.read()
    if nextItem() then
        Loot.show()
    else
        Loot.refresh()
    end
end

function Loot.closed()
    if demo then return end
    open = false
    asked = {}
    Loot.refresh()
end

---------------------------------------------------------------------------
-- Hearing the looter's copy
---------------------------------------------------------------------------

local function number(text) return tonumber(text) end

-- The item at a place in the looter's list, made if this copy has not
-- been told of it.
local function placed(place, link)
    place = number(place)
    if not place then return nil end
    local item = items[place]
    if not item and link and link ~= "" then
        item = fresh(place, link)
        item.quality = about(nil, link)
        -- Places not heard of yet are filled in as they come.
        for i = #items + 1, place - 1 do
            items[i] = {
                place = i, link = "", name = "?", kind = "roll",
                state = "gone", rolls = {}, passed = {}, count = 0
            }
        end
        items[place] = item
    end
    return item
end

-- A message from another copy of the addon in the group.
function Loot.message(message, sender)
    if type(message) ~= "string" or type(sender) ~= "string" then return end
    if same(sender, me()) and key(sender) == key(me()) then return end
    local parts = {}
    for part in (message .. "\t"):gmatch("(.-)\t") do parts[#parts + 1] = part end
    local kind, id = parts[1], parts[2]
    if kind == "P" then
        -- A raider passes: only the looter's copy counts them.
        if mine and id == list and rolling and rolling.place == number(parts[3]) then
            rolling.passed[key(sender)] = true
            Loot.tick()
            Loot.refresh()
        end
        return
    end
    -- Everything else is the looter's to say.
    local master = masterLooter()
    if not master or not same(master, sender) then return end
    if id ~= list then
        if kind ~= "I" and kind ~= "S" then return end
        if demo then results, demo = demo.results, nil end
        items, list, looter, mine = {}, id, shared.shortName(sender), false
        picked, rolling, chosen = nil, nil, nil
    end
    if mine then return end
    if kind == "I" then
        local item = placed(parts[3], parts[7])
        if not item then return end
        item.link, item.name = parts[7], parts[7]:match("%[(.-)%]") or parts[7]
        item.kind, item.to = parts[5], parts[6] ~= "" and parts[6] or nil
        if item.state == "gone" then item.state = "waiting" end
        if not live(picked) then picked = nextItem() end
        Loot.show()
    elseif kind == "S" then
        local item = placed(parts[3], parts[7])
        if not item then return end
        local tiers, only = {}, nil
        for spec in (parts[5] or ""):gmatch("[^,]+") do tiers[spec] = true end
        for name in (parts[6] or ""):gmatch("[^,]+") do
            only = only or {}
            only[key(name)] = name
        end
        begin(item, tiers, only, number(parts[4]) or SECONDS)
        picked = item
        Loot.show()
    elseif kind == "E" then
        local item = placed(parts[3])
        if not item then return end
        decide(item, parts[4] ~= "" and
                   {name = parts[4], how = parts[5], roll = number(parts[6])} or
                   nil)
    elseif kind == "G" then
        local item = placed(parts[3])
        if not item then return end
        result(item, parts[4], parts[5], number(parts[6]))
    elseif kind == "X" then
        local item = placed(parts[3])
        if not item then return end
        item.state = "gone"
        if rolling == item then rolling = nil end
        if picked == item then picked = nextItem() end
    end
    Loot.refresh()
end

-- Listens on this prefix as well as Share.lua's.
local listen, addonMessage = shared.listen, shared.addonMessage
function shared.listen()
    if listen then listen() end
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or
                         RegisterAddonMessagePrefix
    if type(register) == "function" then pcall(register, PREFIX) end
end

function shared.addonMessage(prefix, message, channel, sender)
    if prefix == PREFIX then
        if channel == "RAID" or channel == "PARTY" then
            Loot.message(message, sender)
        end
    elseif addonMessage then
        addonMessage(prefix, message, channel, sender)
    end
end

---------------------------------------------------------------------------
-- After the raid
---------------------------------------------------------------------------

-- What was handed out on the latest raid night, oldest first.
function Loot.night()
    local given = store().given
    local newest = given[#given]
    local list = {}
    if not newest then return list end
    for _, entry in ipairs(given) do
        if (entry.at or 0) >= (newest.at or 0) - NIGHT then
            list[#list + 1] = entry
        end
    end
    return list
end

-- The latest raid night as text, a line for each item.
function Loot.reportLines()
    local lines = {}
    for _, entry in ipairs(Loot.night()) do
        lines[#lines + 1] = Loot.givenLine(entry)
    end
    return lines
end

local report

local function showReport(lines)
    if not report then
        local ok, made = pcall(function()
            local f = CreateFrame("Frame", "MankriksFluffersLootReport",
                                  UIParent, BackdropTemplateMixin and
                                      "BackdropTemplate" or nil)
            f:SetSize(460, 320)
            f:SetPoint("CENTER")
            f:SetFrameStrata("DIALOG")
            if f.SetBackdrop then
                f:SetBackdrop({
                    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                    edgeSize = 16,
                    insets = {left = 4, right = 4, top = 4, bottom = 4}
                })
            end
            f:EnableMouse(true)
            local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            title:SetPoint("TOPLEFT", 12, -10)
            title:SetText("Loot handed out: Ctrl+C copies it")
            local scroll = CreateFrame("ScrollFrame", nil, f,
                                       "UIPanelScrollFrameTemplate")
            scroll:SetPoint("TOPLEFT", 12, -32)
            scroll:SetPoint("BOTTOMRIGHT", -30, 40)
            local box = CreateFrame("EditBox", nil, scroll)
            box:SetMultiLine(true)
            box:SetFontObject(ChatFontNormal)
            box:SetWidth(410)
            box:SetAutoFocus(false)
            box:SetScript("OnEscapePressed", function() f:Hide() end)
            scroll:SetScrollChild(box)
            f.box = box
            local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
            close:SetSize(100, 22)
            close:SetText("Close")
            close:SetPoint("BOTTOMRIGHT", -12, 12)
            close:SetScript("OnClick", function() f:Hide() end)
            return f
        end)
        if not ok or not made then return false end
        report = made
    end
    report.box:SetText(table.concat(lines, "\n"))
    report:Show()
    if report.box.HighlightText then report.box:HighlightText() end
    if report.box.SetFocus then report.box:SetFocus() end
    return true
end

-- /gh loot report: the latest raid's loot in a box to copy from, or with
-- "raid" or "guild" said in that chat.
function Loot.report(where)
    local lines = Loot.reportLines()
    if #lines == 0 then
        say("no loot has been handed out with /gh loot yet.")
        return
    end
    where = (where or ""):lower()
    if where == "raid" or where == "guild" or where == "party" then
        if not SendChatMessage then return end
        pcall(SendChatMessage, "Loot handed out (" .. #lines .. "):",
              where:upper())
        for _, message in ipairs(packed(lines)) do
            pcall(SendChatMessage, message, where:upper())
        end
        return
    end
    if not showReport(lines) then
        say(#lines .. " handed out:")
        for _, line in ipairs(lines) do say("  " .. line) end
    end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local window
local classColours, tinted
local WIDTH, LINE = 480, 20
-- How tall an item's row is, and how wide a name's column.
local ITEM, NAME = 26, 220
-- At most this many items, rolls and results show.
local ITEM_LINES, ROLL_LINES, RESULT_LINES = 12, 12, 10

-- The game's colour for an item's quality, as text colour codes.
local QUALITY = {
    [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd",
    [4] = "ffa335ee", [5] = "ffff8000"
}

local TIER_COLOUR = {ms = "ff4ade80", os = "ff60a5fa", vendor = "ff9ca3af"}

local function left(item)
    return math.max(0, (item.deadline or 0) - time())
end

-- The colour of each group member's class, by name and by first name.
function classColours()
    local colours = {}
    if type(RAID_CLASS_COLORS) ~= "table" then return colours end
    for _, member in ipairs(group()) do
        local c = member.class and RAID_CLASS_COLORS[member.class]
        if c then
            local code = string.format("ff%02x%02x%02x", c.r * 255, c.g * 255,
                                       c.b * 255)
            colours[key(member.name)] = code
            colours[first(member.name)] = colours[first(member.name)] or code
        end
    end
    return colours
end

-- A player's name in their class's colour, or in `plain` when the class
-- is not known.
function tinted(name, colours, plain)
    local code = colours and (colours[key(name)] or colours[first(name)]) or
                     plain
    return code and ("|c" .. code .. name .. "|r") or name
end

-- An item's icon: the game's, or a question mark until it is known.
function Loot.icon(item)
    if item.icon then return item.icon end
    local icon
    if (item.id or 0) > 0 then
        if C_Item and C_Item.GetItemIconByID then
            icon = C_Item.GetItemIconByID(item.id)
        elseif GetItemIcon then
            icon = GetItemIcon(item.id)
        end
    end
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- An item's name in its quality's colour.
function Loot.itemName(item)
    return "|c" .. (QUALITY[item.quality or 1] or QUALITY[1]) .. item.name .. "|r"
end

-- Where an item stands, for the right of its row. With `colours`, names
-- are in their class's colour and a roll under way is in gold.
function Loot.itemNote(item, colours)
    local rolls = #Loot.sorted(item)
    local function who(name) return tinted(name, colours) end
    if item.state == "given" then
        local how = howWords(item.winner.how, item.winner.roll)
        return "given to " .. who(item.winner.name) ..
                   (how and (" (" .. how .. ")") or "")
    elseif item.state == "gone" then
        return "looted"
    elseif item.state == "rolling" then
        local note = "rolling, " .. left(item) .. "s, " .. rolls ..
                         (rolls == 1 and " roll" or " rolls")
        return colours and ("|cffffd100" .. note .. "|r") or note
    elseif item.state == "decided" then
        return item.winner and
                   ("won by " .. who(item.winner.name) .. " (" ..
                       (howWords(item.winner.how, item.winner.roll) or "picked") ..
                       ")") or "nobody rolled"
    elseif item.kind == "player" then
        return "reserved for " .. who(item.to or "?")
    elseif item.kind == "guild" then
        return "reserved for the guild"
    elseif item.kind == "recipe" then
        return "recipe" .. (item.profession and (", " .. item.profession) or "")
    end
end

-- An item in one line: its name, then where it stands.
function Loot.itemText(item)
    local note = Loot.itemNote(item)
    return Loot.itemName(item) .. (note and ("  " .. note) or "")
end

-- What a roll's line says: "87  Jaina  main spec".
function Loot.rollText(roll)
    return roll.roll .. "  " .. roll.name .. "  " .. WORDS[roll.spec]
end

-- The line under the title.
function Loot.summary()
    local waiting = 0
    for _, item in ipairs(items) do if live(item) then waiting = waiting + 1 end end
    if #items == 0 then
        return "No loot yet. The master looter's drops show here."
    end
    if rolling then
        return "Rolling for " .. rolling.name .. ": " .. left(rolling) ..
                   " seconds left" ..
                   (rolling.only and
                       (", between " ..
                           table.concat(names(rolling.only), " and ")) or "") ..
                   "."
    end
    return (waiting == 0 and "Everything has been handed out." or
               (waiting .. (waiting == 1 and " item" or " items") ..
                   " to hand out.")) ..
               ((mine and waiting > 0 and not open) and
                   " The loot is closed: open it to give." or "") ..
               ((not mine and looter) and (" Looter: " .. looter .. ".") or "")
end

-- The results panel: who won what, and how, newest first.
function Loot.resultsText(colours)
    if #results == 0 then return "Nothing handed out yet." end
    local lines = {}
    for i = #results, math.max(1, #results - RESULT_LINES + 1), -1 do
        local won = results[i]
        local how = howWords(won.how, won.roll)
        lines[#lines + 1] = tinted(won.to, colours, "ffffd100") .. "  " ..
                                won.item ..
                                (how and ("  |cff9ca3af" .. how .. "|r") or "")
    end
    if #results > RESULT_LINES then
        lines[#lines + 1] = "and " .. (#results - RESULT_LINES) .. " more."
    end
    return table.concat(lines, "\n")
end

local function resultsShown()
    return not (MankriksFluffersDB and MankriksFluffersDB.lootResultsHidden)
end

-- Which roll buttons this player has for the item being rolled for.
function Loot.choices()
    local item = rolling
    if not item or item.answered or entry(item.rolls, me()) then return {} end
    if item.only and not entry(item.only, me()) then return {} end
    local choices = {}
    for _, spec in ipairs({"ms", "os", "vendor"}) do
        if item.tiers[spec] then choices[#choices + 1] = spec end
    end
    choices[#choices + 1] = "pass"
    return choices
end

local function fill(texture, r, g, b, a)
    if texture.SetColorTexture then
        texture:SetColorTexture(r, g, b, a)
    else
        texture:SetTexture("Interface\\Buttons\\WHITE8X8")
        texture:SetVertexColor(r, g, b, a)
    end
end

-- A row that can be clicked and marked: an item, a roll, a crafter. From
-- the left: an icon (items), a number (rolls), the name, and at the right
-- a note.
local function line(parent, height, onClick)
    local l = CreateFrame("Button", nil, parent)
    l:SetSize(WIDTH - 24, height)
    l.mark = l:CreateTexture(nil, "BACKGROUND")
    l.mark:SetAllPoints(l)
    fill(l.mark, 0.3, 0.6, 1, 0.35)
    -- The best roll so far.
    l.lead = l:CreateTexture(nil, "BACKGROUND")
    l.lead:SetAllPoints(l)
    fill(l.lead, 1, 0.82, 0, 0.14)
    l.lead:Hide()
    if l.SetHighlightTexture then
        l:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight",
                              "ADD")
    end
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(height - 4, height - 4)
    l.icon:SetPoint("LEFT", 2, 0)
    -- Without the icon's own border.
    if l.icon.SetTexCoord then l.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    l.icon:Hide()
    l.number = l:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    l.number:SetPoint("LEFT", 2, 0)
    l.number:SetWidth(30)
    l.number:SetJustifyH("RIGHT")
    l.text = l:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    l.text:SetPoint("LEFT", 40, 0)
    l.text:SetWidth(NAME)
    l.text:SetJustifyH("LEFT")
    l.note = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l.note:SetPoint("RIGHT", -6, 0)
    l.note:SetWidth(WIDTH - 24 - 40 - NAME - 10)
    l.note:SetJustifyH("RIGHT")
    for _, text in ipairs({l.text, l.note}) do
        if text.SetWordWrap then text:SetWordWrap(false) end
    end
    l:SetScript("OnClick", function(self)
        onClick(self)
        Loot.refresh()
    end)
    return l
end

-- Hovering over an item shows what the game says of it.
local function itemTip(self)
    local item = self.item
    if not item or type(GameTooltip) ~= "table" then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local link = (item.id or 0) > 0 and item.link:match("|H(.-)|h")
    if link then
        GameTooltip:SetHyperlink(link)
    else
        GameTooltip:SetText(item.name)
        if demo then
            GameTooltip:AddLine("A made-up item for the demo.", 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

local function hideTip()
    if type(GameTooltip) == "table" then GameTooltip:Hide() end
end

local CHOICE_WORDS = {
    ms = "Main spec", os = "Off spec", vendor = "Vendor", pass = "Pass"
}

-- The countdown: a bar that empties, green, then yellow, then red.
local function drawBar(f)
    local item = rolling
    if not item then
        f.bar:Hide()
        return
    end
    local length = math.max(1, item.length or seconds())
    local remaining = left(item)
    if item.ends and GetTime then
        remaining = math.max(0, math.min(length, item.ends - GetTime()))
    end
    local part = remaining / length
    f.bar:SetMinMaxValues(0, length)
    f.bar:SetValue(remaining)
    if part > 0.5 then
        f.bar:SetStatusBarColor(0.2, 0.75, 0.3)
    elseif part > 0.2 then
        f.bar:SetStatusBarColor(0.95, 0.75, 0.15)
    else
        f.bar:SetStatusBarColor(0.9, 0.25, 0.2)
    end
    f.bar.text:SetText(item.name .. "  " .. math.ceil(remaining) .. "s")
    f.bar:Show()
end

local function build()
    local f = CreateFrame("Frame", "MankriksFluffersLoot", UIParent,
                          BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(WIDTH, 200)
    f:SetPoint("LEFT", 60, 0)
    f:SetFrameStrata("DIALOG")
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 16,
            insets = {left = 4, right = 4, top = 4, bottom = 4}
        })
    end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    -- A darker strip behind the title.
    local strip = f:CreateTexture(nil, "BORDER")
    strip:SetPoint("TOPLEFT", 5, -5)
    strip:SetPoint("TOPRIGHT", -5, -5)
    strip:SetHeight(22)
    fill(strip, 0, 0, 0, 0.45)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Loot")
    -- Who is handing out, or that this is the demo.
    f.tag = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.tag:SetPoint("TOPRIGHT", -12, -11)
    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("TOPLEFT", 12, -32)
    f.status:SetWidth(WIDTH - 24)
    f.status:SetJustifyH("LEFT")

    f.bar = CreateFrame("StatusBar", nil, f)
    f.bar:SetSize(WIDTH - 24, 16)
    f.bar:SetPoint("TOPLEFT", 12, -48)
    f.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    local behind = f.bar:CreateTexture(nil, "BACKGROUND")
    behind:SetAllPoints(f.bar)
    fill(behind, 0, 0, 0, 0.5)
    f.bar.text = f.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.bar.text:SetPoint("CENTER", 0, 0)
    f.bar:Hide()

    -- Thin lines between the window's parts.
    f.rules = {}
    for i = 1, 3 do
        f.rules[i] = f:CreateTexture(nil, "ARTWORK")
        f.rules[i]:SetSize(WIDTH - 24, 1)
        fill(f.rules[i], 1, 1, 1, 0.15)
    end

    f.items, f.rolls = {}, {}
    f.heading = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.heading:SetWidth(WIDTH - 24)
    f.heading:SetJustifyH("LEFT")
    f.resultsHeading = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.resultsHeading:SetText("Winners")
    f.results = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.results:SetWidth(WIDTH - 24)
    f.results:SetJustifyH("LEFT")
    if f.results.SetSpacing then f.results:SetSpacing(3) end

    local function button(label, width, onClick)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(width, 22)
        b:SetText(label)
        b:SetScript("OnClick", function()
            onClick()
            Loot.refresh()
        end)
        return b
    end
    -- Every raider's: a button for each answer.
    f.choices = {}
    for _, spec in ipairs({"ms", "os", "vendor", "pass"}) do
        f.choices[spec] = button(CHOICE_WORDS[spec], 108,
                                 function() Loot.answer(spec) end)
    end
    -- The looter's.
    f.roll = button("Roll", 72, function() Loot.start() end)
    f.vendor = button("Vendor", 72, function() Loot.start(nil, "vendor") end)
    f.give = button("Give", 72, function() Loot.give() end)
    f.keep = button("Keep", 72, function() Loot.keep() end)
    f.less = button("-", 22, function() Loot.setSeconds(seconds() - 5) end)
    f.more = button("+", 22, function() Loot.setSeconds(seconds() + 5) end)
    f.time = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.masters = {f.roll, f.vendor, f.give, f.keep, f.less, f.more}
    -- Everyone's.
    f.toggle = button("Hide winners", 110, function()
        if MankriksFluffersDB then
            MankriksFluffersDB.lootResultsHidden =
                not MankriksFluffersDB.lootResultsHidden or nil
        end
    end)
    f.report = button("Report", 70, function() Loot.report() end)
    f.close = button("Close", 70, function() f:Hide() end)

    -- The bar moves all the time; the rest is drawn again twice a second
    -- while an item is being rolled for.
    local since = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        if not rolling then return end
        pcall(drawBar, f)
        since = since + (elapsed or 0)
        if since >= 0.5 then
            since = 0
            Loot.tick()
            Loot.refresh()
        end
    end)
    return f
end

local function draw(f)
    local classes = classColours()
    f.tag:SetText(demo and "|cffff8040Demo|r" or
                      (looter and ("Looter: " .. tinted(looter, classes)) or ""))
    drawBar(f)
    local y = rolling and 72 or 50
    local shown = math.min(#items, ITEM_LINES)
    for i = 1, shown do
        local item = items[i]
        local l = f.items[i]
        if not l then
            -- A click picks the item; a shift-click links it in chat, as
            -- on any item in the game.
            l = line(f, ITEM, function(self)
                if IsModifiedClick and IsModifiedClick() and
                    HandleModifiedItemClick and self.item.link ~= "" then
                    HandleModifiedItemClick(self.item.link)
                    return
                end
                if picked ~= self.item then chosen = nil end
                picked = self.item
            end)
            l.number:Hide()
            l.icon:Show()
            l.text:SetPoint("LEFT", ITEM + 4, 0)
            l:SetScript("OnEnter", itemTip)
            l:SetScript("OnLeave", hideTip)
            f.items[i] = l
        end
        l.item = item
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 12, -y)
        l.icon:SetTexture(Loot.icon(item))
        l.text:SetText(Loot.itemName(item))
        l.note:SetText(Loot.itemNote(item, classes) or "")
        if picked == item then l.mark:Show() else l.mark:Hide() end
        -- What is done with is faded.
        l:SetAlpha(live(item) and 1 or 0.5)
        l:Show()
        y = y + ITEM + 2
    end
    for i = shown + 1, #f.items do f.items[i]:Hide() end

    -- Under the items: the picked one's rolls, or for a recipe on the
    -- looter's copy, who could learn it.
    local lines, text = {}, nil
    f.heading:ClearAllPoints()
    if picked then
        local crafters = (mine and picked.kind == "recipe" and
                             #Loot.sorted(picked) == 0 and live(picked)) and
                             Loot.crafters(picked) or nil
        if crafters then
            for i, crafter in ipairs(crafters) do
                lines[i] = {
                    name = crafter.name,
                    number = "",
                    note = Loot.crafterNote(picked, crafter)
                }
            end
            text = #lines > 0 and ("Who can learn " .. picked.name) or
                       ("Nobody here is known to have " ..
                           (picked.profession or "the profession") .. " for " ..
                           picked.name)
        else
            for i, roll in ipairs(Loot.sorted(picked)) do
                lines[i] = {
                    name = roll.name,
                    number = tostring(roll.roll),
                    note = "|c" .. TIER_COLOUR[roll.spec] .. WORDS[roll.spec] ..
                        "|r",
                    lead = i == 1
                }
            end
            text = #lines > 0 and ("Rolls for " .. picked.name) or
                       ("No rolls for " .. picked.name .. " yet")
        end
        y = y + 6
        f.rules[1]:ClearAllPoints()
        f.rules[1]:SetPoint("TOPLEFT", 12, -y)
        f.rules[1]:Show()
        y = y + 8
        f.heading:SetPoint("TOPLEFT", 12, -y)
        f.heading:SetText(text)
        f.heading:Show()
        y = y + LINE + 2
    else
        f.heading:Hide()
        f.rules[1]:Hide()
    end
    shown = math.min(#lines, ROLL_LINES)
    for i = 1, shown do
        local l = f.rolls[i]
        if not l then
            -- The looter clicks a player to hand the item to them; again,
            -- unpicks.
            l = line(f, LINE, function(self)
                if not mine then return end
                chosen = chosen ~= self.name and self.name or nil
            end)
            f.rolls[i] = l
        end
        l.name = lines[i].name
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 12, -y)
        l.number:SetText(lines[i].number)
        l.text:SetText(tinted(lines[i].name, classes))
        l.note:SetText(lines[i].note)
        if mine and chosen == lines[i].name then
            l.mark:Show()
        else
            l.mark:Hide()
        end
        if lines[i].lead then l.lead:Show() else l.lead:Hide() end
        l:Show()
        y = y + LINE
    end
    for i = shown + 1, #f.rolls do f.rolls[i]:Hide() end

    -- The answers this player can still give.
    local choices, x = Loot.choices(), 12
    for _, b in pairs(f.choices) do b:Hide() end
    if #choices > 0 then
        y = y + 8
        for _, spec in ipairs(choices) do
            local b = f.choices[spec]
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -y)
            b:Show()
            x = x + 114
        end
        y = y + 26
    end

    -- The looter's controls.
    for _, b in ipairs(f.masters) do b:Hide() end
    f.time:Hide()
    f.rules[2]:Hide()
    if mine then
        y = y + 6
        f.rules[2]:ClearAllPoints()
        f.rules[2]:SetPoint("TOPLEFT", 12, -y)
        f.rules[2]:Show()
        y = y + 8
        x = 12
        for _, b in ipairs({f.roll, f.vendor, f.give, f.keep}) do
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -y)
            b:Show()
            x = x + 76
        end
        f.less:ClearAllPoints()
        f.less:SetPoint("TOPLEFT", x + 8, -y)
        f.less:Show()
        f.time:ClearAllPoints()
        f.time:SetPoint("TOPLEFT", x + 36, -(y + 5))
        f.time:SetText(seconds() .. "s")
        f.time:Show()
        f.more:ClearAllPoints()
        f.more:SetPoint("TOPLEFT", x + 70, -y)
        f.more:Show()
        f.roll:SetText((picked and picked.kind ~= "roll") and "Announce" or
                           "Roll")
        y = y + 26
    end

    -- The winners panel, which folds away.
    f.resultsHeading:ClearAllPoints()
    f.results:ClearAllPoints()
    f.rules[3]:Hide()
    if resultsShown() then
        y = y + 6
        f.rules[3]:ClearAllPoints()
        f.rules[3]:SetPoint("TOPLEFT", 12, -y)
        f.rules[3]:Show()
        y = y + 8
        f.resultsHeading:SetPoint("TOPLEFT", 12, -y)
        f.resultsHeading:Show()
        y = y + LINE
        local written = Loot.resultsText(classes)
        f.results:SetPoint("TOPLEFT", 12, -y)
        f.results:SetText(written)
        f.results:Show()
        local count = select(2, written:gsub("\n", "\n")) + 1
        local height = f.results.GetStringHeight and f.results:GetStringHeight() or
                           0
        y = y + math.max(height, count * 15)
    else
        f.resultsHeading:Hide()
        f.results:Hide()
    end
    f.toggle:SetText(resultsShown() and "Hide winners" or "Show winners")

    f.toggle:ClearAllPoints()
    f.toggle:SetPoint("BOTTOMLEFT", 12, 12)
    f.report:ClearAllPoints()
    f.report:SetPoint("BOTTOMLEFT", 128, 12)
    f.close:ClearAllPoints()
    f.close:SetPoint("BOTTOMRIGHT", -12, 12)
    f:SetHeight(y + 12 + 44)
end

function Loot.refresh()
    if not window then return end
    window.status:SetText(Loot.summary())
    local ok, problem = pcall(draw, window)
    if not ok and not window.failed then
        window.failed = true
        say("the loot window could not be drawn (" .. tostring(problem) ..
                "). /gh loot roll, give, keep and the /roll numbers still " ..
                "work from chat.")
    end
end

function Loot.show()
    if not window then
        local ok, built = pcall(build)
        if not ok or not built then
            if not Loot.windowFailed then
                Loot.windowFailed = true
                say("the loot window could not be made on this client. /gh " ..
                        "loot roll, give and keep work from chat.")
            end
            return
        end
        window = built
    end
    Loot.refresh()
    window:Show()
end

-- The countdown the looter's rolls run for.
function Loot.setSeconds(value)
    value = math.floor(tonumber(value) or SECONDS)
    value = math.max(LEAST, math.min(MOST, value))
    if MankriksFluffersDB then MankriksFluffersDB.lootSeconds = value end
    return value
end

---------------------------------------------------------------------------
-- /gh loot demo
---------------------------------------------------------------------------

-- Nobody's characters and nobody's items, on purpose.
local DEMO_NAMES = {
    "Aldric Vane", "Brena Holt", "Corwin Ashe", "Delia Marsh", "Edda Quill",
    "Farin Locke"
}

local DEMO_CLASSES = {"WARRIOR", "MAGE", "PRIEST", "ROGUE", "DRUID", "HUNTER"}

function Loot.demoing() return demo ~= nil end

-- Starts the demo, or ends one that is on: five made-up drops, one of each
-- kind, and six made-up raiders who roll when this player puts an item up.
function Loot.demo()
    if demo then
        results, demo = demo.results, nil
        items, list, looter, mine, open = {}, nil, nil, false, false
        picked, rolling, chosen = nil, nil, nil
        say("the loot demo is over.")
        Loot.refresh()
        return
    end
    if mine and open and nextItem() then
        say("there is real loot to hand out: finish that first.")
        return
    end
    local members = {
        {
            name = me(),
            online = true,
            looter = true,
            leader = true,
            class = UnitClass and select(2, UnitClass("player")) or nil
        }
    }
    for i, name in ipairs(DEMO_NAMES) do
        members[#members + 1] = {
            name = name, online = true, class = DEMO_CLASSES[i]
        }
    end
    demo = {members = members, results = results}
    results, asked = {}, {}
    items, list, looter, mine, open = {}, "demo", me(), true, true
    picked, rolling, chosen = nil, nil, nil
    local function drop(colour, name, quality, icon)
        local item = fresh(#items + 1, "|cff" .. colour .. "|Hitem:0|h[" .. name ..
                               "]|h|r")
        item.slot, item.quality = #items + 1, quality
        item.icon = "Interface\\Icons\\" .. icon
        items[#items + 1] = item
        return item
    end
    drop("a335ee", "Demo Sword", 4, "INV_Sword_04")
    drop("a335ee", "Demo Staff of Ties", 4, "INV_Staff_08").ties = true
    local reserved = drop("a335ee", "Demo Reserved Ring", 4,
                          "INV_Jewelry_Ring_03")
    reserved.kind, reserved.to = "player", DEMO_NAMES[1]
    drop("a335ee", "Demo Guild Idol", 4, "INV_Misc_Coin_01").kind = "guild"
    local recipe = drop("0070dd", "Pattern: Demo Robe", 3, "INV_Scroll_03")
    recipe.kind, recipe.profession, recipe.makes = "recipe", "Tailoring",
                                                   "Demo Robe"
    recipe.crafters = {
        {name = DEMO_NAMES[2], skill = 300, knows = false},
        {name = DEMO_NAMES[4], skill = 285},
        {name = DEMO_NAMES[5], skill = 300, knows = true}
    }
    picked = items[1]
    say("loot demo: five made-up drops and six made-up raiders. Nothing is " ..
            "sent to anyone and nothing is kept. Pick an item and press " ..
            "Roll; your own roll is a real /roll. /gh loot demo again ends it.")
    Loot.show()
end

---------------------------------------------------------------------------
-- /gh loot
---------------------------------------------------------------------------

function Loot.command(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local word, more = rest:match("^(%S*)%s*(.*)$")
    word = word:lower()
    if word == "" then
        if open and mine and not demo then Loot.read() end
        Loot.show()
    elseif word == "reserve" then
        Loot.setReserve(more)
    elseif word == "unreserve" then
        Loot.dropReserve(more)
    elseif word == "reserves" then
        local lines = Loot.reserveLines()
        if more:lower() == "clear" then
            store().reserves = {}
            say("no items are reserved now.")
        elseif #lines == 0 then
            say("nothing is reserved. /gh loot reserve <item> = <player>.")
        elseif more:lower() == "post" then
            tell("Hard reserves (" .. #lines .. "):")
            for _, message in ipairs(packed(lines)) do tell(message) end
        else
            say(#lines .. " reserved:")
            for _, text in ipairs(lines) do say("  " .. text) end
        end
    elseif word == "roll" then
        local how = more:lower()
        Loot.start(nil, (how == "vendor" or how == "open") and how or nil)
    elseif word == "end" then
        Loot.finish()
    elseif word == "ms" or word == "os" or word == "vendor" or word == "pass" then
        Loot.answer(word)
    elseif word == "give" then
        if more == "" then
            Loot.give()
        else
            Loot.give(nil, more)
        end
    elseif word == "keep" then
        Loot.keep()
    elseif word == "time" then
        say("rolls run for " .. Loot.setSeconds(more ~= "" and more or seconds()) ..
                " seconds.")
    elseif word == "report" then
        Loot.report(more)
    elseif word == "demo" then
        Loot.demo()
    else
        say("/gh loot opens the loot window. Raiders: /gh loot ms, os, " ..
                "vendor or pass answer the roll. Looter: /gh loot roll " ..
                "(vendor, open), end, give <player>, keep, time <seconds>; " ..
                "reserve <item> = <player or guild>, unreserve <item>, " ..
                "reserves (post, clear); report (raid, guild). /gh loot " ..
                "demo tries it all alone, with made-up drops.")
    end
    Loot.refresh()
end
