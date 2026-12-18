-- Loot: helps the master looter run rolls and hand items out, in a window
-- of the addon's own, without the game's master loot menu.
--
-- With a corpse's loot open, /gh loot (or the window opening by itself for
-- the master looter) lists the items at or above the loot threshold. For
-- the item picked in the list:
--   Roll    tells the raid to roll: /roll 100 for main spec, /roll 99 for
--           off spec. Rolls are read from chat until the item is given or
--           another roll starts. A player's first roll counts. Main spec
--           beats off spec; the higher roll wins within each.
--   Give    hands the item to the winner, or to the roller clicked on.
--   Keep    hands it to the master looter.
-- Rolls are taken for one item at a time, since a roll does not say what it
-- is for.
--
-- Hard reserves are set up before the raid, by item name:
--   /gh loot reserve [Item] Player     shift-click the item, or type its name
--   /gh loot reserve Item = Player
--   /gh loot reserve Item              reserved, for the looter to hand out
--   /gh loot unreserve Item
--   /gh loot reserves                  lists them; "post" tells the raid,
--                                      "clear" forgets them all
-- A reserved item is not rolled for: Roll says who it is reserved for and
-- Give hands it to them.
--
-- Who got what is kept in SavedVariables:
--   MankriksFluffersDB.guilds["Guild - Realm"].loot.given
--     = { {item, id, to, how = "ms"|"os"|"reserve"|"pick", roll, at, by,
--          event = <the loaded raid roster's number>}, ... }
-- /gh loot report shows the latest raid's list to copy out; with "raid" or
-- "guild" it is said in that chat.

local _, shared = ...
local say = shared.say

local Loot = {}
shared.loot = Loot

-- Rolls with these upper bounds count, and nothing else does.
local SPEC = {[100] = "ms", [99] = "os"}
local SPEC_WORDS = {ms = "main spec", os = "off spec"}
-- At most this many handed-out items are kept.
local KEEP_GIVEN = 500
-- Items given within this long of the newest one are the same raid night.
local NIGHT = 12 * 60 * 60
-- A chat message holds 255 characters.
local MESSAGE = 240

local function key(name) return shared.shortName(name):lower() end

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

---------------------------------------------------------------------------
-- What is on the corpse
---------------------------------------------------------------------------

-- The items being handed out: {slot, link, name, id, quality, rolls, count}.
-- `rolls` is by player; `count` numbers them in the order they came.
local items = {}
local open = false
-- The item picked in the window, the one rolls are being taken for, and
-- the roller clicked on to receive the picked item.
local picked, rolling, chosen
-- Gives asked of the game and not yet seen to happen, by loot slot.
local asked = {}

function Loot.items() return items end
function Loot.picked() return picked end
function Loot.rolling() return rolling end
function Loot.chosen() return chosen end

local function threshold()
    local least = GetLootThreshold and GetLootThreshold()
    return type(least) == "number" and least or 2
end

local function qualityOf(slot, link)
    if GetItemInfo then
        local ok, _, _, quality = pcall(GetItemInfo, link)
        if ok and type(quality) == "number" then return quality end
    end
    if GetLootSlotInfo then
        -- (texture, name, quantity, currency, quality) on newer clients,
        -- (texture, name, quantity, quality) on older ones.
        local _, _, _, fourth, fifth = GetLootSlotInfo(slot)
        if type(fifth) == "number" then return fifth end
        if type(fourth) == "number" then return fourth end
    end
    return nil
end

-- Reads the open loot. An item seen before (the corpse was closed and
-- opened again) keeps the rolls made for it.
function Loot.read()
    local before = items
    items = {}
    for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        if type(link) == "string" and link:find("|Hitem:", 1, true) then
            local quality = qualityOf(slot, link)
            if not quality or quality >= threshold() then
                local item
                for i, old in ipairs(before) do
                    if old.link == link then
                        item = table.remove(before, i)
                        break
                    end
                end
                item = item or {link = link, rolls = {}, count = 0}
                item.slot = slot
                item.name = link:match("%[(.-)%]") or link
                item.id = tonumber(link:match("|Hitem:(%d+)"))
                item.quality = quality
                items[#items + 1] = item
            end
        end
    end
    local function still(item)
        for _, have in ipairs(items) do if have == item then return have end end
    end
    picked, rolling = still(picked), still(rolling)
    if not picked then picked, chosen = items[1], nil end
end

---------------------------------------------------------------------------
-- Hard reserves
---------------------------------------------------------------------------

-- The reserve on an item, by its name: {item, to}, `to` "" when it is
-- reserved without a name.
function Loot.reserve(name)
    return store().reserves[(name or ""):lower()]
end

-- "[link] Player", "Item = Player" or "Item": the item's name and the
-- player, "" when none was named.
local function reserveWords(text)
    local item, who = text:match("|h%[(.-)%]|h|?r?%s*(.*)$")
    if not item then item, who = text:match("^(.-)%s*=%s*(.*)$") end
    if not item then item, who = text, "" end
    who = who:gsub("^=%s*", ""):gsub("%s+$", "")
    item = item:gsub("^%s+", ""):gsub("%s+$", "")
    return item, who
end

function Loot.setReserve(text)
    local item, who = reserveWords(text or "")
    if item == "" then
        say("/gh loot reserve <item> = <player>: shift-click the item or " ..
                "type its name. Without a player it is reserved for you to " ..
                "hand out.")
        return
    end
    store().reserves[item:lower()] = {item = item, to = who}
    say(item .. " is reserved" .. (who ~= "" and (" for " .. who) or "") .. ".")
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
        lines[#lines + 1] = reserve.item ..
                                (reserve.to ~= "" and (": " .. reserve.to) or
                                    ": reserved")
    end
    table.sort(lines)
    return lines
end

---------------------------------------------------------------------------
-- Telling the group
---------------------------------------------------------------------------

local function leads()
    return (UnitIsGroupLeader and UnitIsGroupLeader("player")) or
               (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
end

-- Says a line to the raid or party; alone, in this player's own chat.
-- `loud` makes it a raid warning when this player may send one.
local function tell(text, loud)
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

-- A system message: a roll for the item being rolled for is taken down.
function Loot.heard(text)
    if not rolling or type(text) ~= "string" then return end
    local name, roll, low, high = text:match(rollWords())
    roll, low, high = tonumber(roll), tonumber(low), tonumber(high)
    if not name or not roll or low ~= 1 or not SPEC[high] then return end
    -- A second roll changes nothing: the first is the one that counts.
    if rolling.rolls[key(name)] then return end
    rolling.count = rolling.count + 1
    rolling.rolls[key(name)] = {
        name = shared.shortName(name),
        roll = roll,
        spec = SPEC[high],
        order = rolling.count
    }
    Loot.refresh()
end

-- An item's rolls, best first: main spec before off spec, then the higher
-- roll, then whoever rolled first.
function Loot.sorted(item)
    local list = {}
    for _, roll in pairs(item and item.rolls or {}) do list[#list + 1] = roll end
    table.sort(list, function(a, b)
        if a.spec ~= b.spec then return a.spec == "ms" end
        if a.roll ~= b.roll then return a.roll > b.roll end
        return a.order < b.order
    end)
    return list
end

-- Who has won an item: the best roll, or nil and the names tied for it.
function Loot.winner(item)
    local list = Loot.sorted(item)
    if #list == 0 then return nil, {} end
    local tied = {}
    for _, roll in ipairs(list) do
        if roll.spec == list[1].spec and roll.roll == list[1].roll then
            tied[#tied + 1] = roll.name
        end
    end
    if #tied > 1 then return nil, tied end
    return list[1], {}
end

-- Roll: asks the group to roll for an item, or says who it is reserved for.
-- Pressed again for the same item, the rolls start over.
function Loot.start(item)
    item = item or picked
    if not item then
        say("no item to roll for: open the loot first.")
        return
    end
    picked, chosen = item, nil
    local reserve = Loot.reserve(item.name)
    if reserve then
        if rolling == item then rolling = nil end
        tell(item.link .. " is reserved" ..
                 (reserve.to ~= "" and (" for " .. reserve.to) or "") ..
                 ": no rolls.", true)
        return
    end
    rolling = item
    item.rolls, item.count = {}, 0
    tell(item.link .. ": /roll 100 for main spec, /roll 99 for off spec.", true)
end

---------------------------------------------------------------------------
-- Handing out
---------------------------------------------------------------------------

-- The place of a player in the game's list of who can be given a slot's
-- item, and their name there. A first name alone finds them when only one
-- player has it.
local function candidate(slot, name)
    if not GetMasterLootCandidate then return nil end
    local want = key(name)
    local first, found, foundName, several = want:match("^(%S+)"), nil, nil, false
    for i = 1, 40 do
        local who = GetMasterLootCandidate(slot, i)
        if type(who) == "string" and who ~= "" then
            if key(who) == want then return i, who end
            if key(who):match("^(%S+)") == first then
                several = found ~= nil
                found, foundName = i, who
            end
        end
    end
    if found and not several then return found, foundName end
end

-- True when the game will let this player hand out the slot's item.
local function canGive(slot)
    if not GetMasterLootCandidate or not GiveMasterLoot then return false end
    for i = 1, 40 do
        local who = GetMasterLootCandidate(slot, i)
        if type(who) == "string" and who ~= "" then return true end
    end
    return false
end

-- Give: hands an item to `name`, or without one to the roller clicked on,
-- the player it is reserved for, or the winner of the rolls. What happened
-- is written down when the game takes the item off the corpse.
function Loot.give(item, name)
    item = item or picked
    if not item then
        say("no item picked.")
        return false
    end
    if not open then
        say("open the corpse's loot to hand " .. item.name .. " out.")
        return false
    end
    local how, roll = "pick", nil
    local reserve = Loot.reserve(item.name)
    if not name and item == picked and chosen then name = chosen end
    if not name and reserve and reserve.to ~= "" then name = reserve.to end
    if not name then
        local winner, tied = Loot.winner(item)
        if winner then
            name = winner.name
        elseif #tied > 0 then
            say(table.concat(tied, " and ") .. " are tied: have them roll " ..
                    "again, or click one of them and press Give.")
            return false
        else
            say(reserve and
                    (item.name .. " is reserved with no name: /gh loot give " ..
                        "<player>, or Keep.") or
                    ("nobody has rolled for " .. item.name ..
                        ": /gh loot give <player>, or Keep."))
            return false
        end
    end
    if reserve and reserve.to ~= "" and key(reserve.to) == key(name) then
        how = "reserve"
    elseif item.rolls[key(name)] then
        how, roll = item.rolls[key(name)].spec, item.rolls[key(name)].roll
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
function Loot.keep(item) return Loot.give(item, shared.unitName("player")) end

local HOW_WORDS = {reserve = "reserved", pick = nil}

-- "Item: Player (main spec 87)".
function Loot.givenLine(entry)
    local how = SPEC_WORDS[entry.how] and
                    (SPEC_WORDS[entry.how] ..
                        (entry.roll and (" " .. entry.roll) or "")) or
                    HOW_WORDS[entry.how]
    return entry.item .. ": " .. entry.to .. (how and (" (" .. how .. ")") or "")
end

-- The game has taken a slot's item off the corpse. When that is a give
-- asked for here, it is written down and the group is told.
function Loot.cleared(slot)
    local give = asked[slot]
    asked[slot] = nil
    local gone
    for i, item in ipairs(items) do
        if item.slot == slot then gone = table.remove(items, i) end
    end
    if gone then
        if rolling == gone then rolling = nil end
        if picked == gone then picked, chosen = items[1], nil end
    end
    if give then
        local loot, guild = store()
        local entry = {
            item = give.item.name,
            id = give.item.id,
            to = give.to,
            how = give.how,
            roll = give.roll,
            at = time(),
            by = shared.unitName("player"),
            event = guild and guild.raid and guild.raid.id or nil
        }
        loot.given[#loot.given + 1] = entry
        while #loot.given > KEEP_GIVEN do table.remove(loot.given, 1) end
        tell(give.item.link .. " goes to " .. give.to ..
                 (entry.how == "reserve" and " (reserved)" or
                     (SPEC_WORDS[entry.how] and
                         (" (" .. SPEC_WORDS[entry.how] .. " " .. entry.roll ..
                             ")") or "")) .. ".")
        if shared.log then shared.log("Loot: " .. Loot.givenLine(entry) .. ".") end
    end
    Loot.refresh()
end

function Loot.opened()
    open = true
    asked = {}
    Loot.read()
    -- The window opens by itself only for whoever can hand the loot out.
    if #items > 0 and canGive(items[1].slot) then
        Loot.show()
    else
        Loot.refresh()
    end
end

function Loot.closed()
    open = false
    asked = {}
    Loot.refresh()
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
local WIDTH, LINE = 420, 18
-- At most this many items, and this many rolls for the picked one, show.
local ITEM_LINES, ROLL_LINES = 12, 12

-- The game's colour for an item's quality, as text colour codes.
local QUALITY = {
    [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd",
    [4] = "ffa335ee", [5] = "ffff8000"
}

-- What an item's line says: its name in its quality's colour, then where
-- it stands.
function Loot.itemText(item)
    local reserve = Loot.reserve(item.name)
    local rolls = #Loot.sorted(item)
    local note
    if reserve then
        note = reserve.to ~= "" and ("reserved for " .. reserve.to) or "reserved"
    elseif rolling == item then
        note = "rolling, " .. rolls .. " so far"
    elseif rolls > 0 then
        note = rolls .. (rolls == 1 and " roll" or " rolls")
    end
    return "|c" .. (QUALITY[item.quality or 1] or QUALITY[1]) .. item.name ..
               "|r" .. (note and ("  " .. note) or "")
end

-- What a roll's line says: "87  Jaina  main spec".
function Loot.rollText(roll)
    return roll.roll .. "  " .. roll.name .. "  " .. SPEC_WORDS[roll.spec]
end

-- The line under the title.
function Loot.summary()
    if #items == 0 then
        return open and "Nothing here to hand out." or
                   "No loot open. Open a corpse's loot to hand it out."
    end
    return #items .. (#items == 1 and " item" or " items") ..
               (rolling and (". Rolling for " .. rolling.name .. ".") or ".") ..
               (open and "" or " The loot is closed: open it to give.")
end

local function fill(texture, r, g, b, a)
    if texture.SetColorTexture then
        texture:SetColorTexture(r, g, b, a)
    else
        texture:SetTexture("Interface\\Buttons\\WHITE8X8")
        texture:SetVertexColor(r, g, b, a)
    end
end

-- A line that can be clicked and marked: an item, or a roll.
local function line(parent, onClick)
    local l = CreateFrame("Button", nil, parent)
    l:SetSize(WIDTH - 24, LINE)
    l.mark = l:CreateTexture(nil, "BACKGROUND")
    l.mark:SetAllPoints(l)
    fill(l.mark, 0.3, 0.6, 1, 0.4)
    l.text = l:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    l.text:SetPoint("LEFT", 4, 0)
    l.text:SetWidth(WIDTH - 32)
    l.text:SetJustifyH("LEFT")
    if l.text.SetWordWrap then l.text:SetWordWrap(false) end
    l:SetScript("OnClick", function(self)
        onClick(self)
        Loot.refresh()
    end)
    return l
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

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Loot")
    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("TOPLEFT", 12, -28)
    f.status:SetWidth(WIDTH - 24)
    f.status:SetJustifyH("LEFT")

    f.items, f.rolls = {}, {}
    f.heading = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.heading:SetWidth(WIDTH - 24)
    f.heading:SetJustifyH("LEFT")
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetWidth(WIDTH - 24)
    f.hint:SetJustifyH("LEFT")

    local function button(label, onClick)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(74, 22)
        b:SetText(label)
        b:SetScript("OnClick", function()
            onClick()
            Loot.refresh()
        end)
        return b
    end
    f.roll = button("Roll", function() Loot.start() end)
    local row = {
        f.roll, button("Give", function() Loot.give() end),
        button("Keep", function() Loot.keep() end),
        button("Report", function() Loot.report() end),
        button("Close", function() f:Hide() end)
    }
    for i, b in ipairs(row) do
        b:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 80, 12)
    end
    return f
end

local function draw(f)
    local y = 48
    for i = 1, math.min(#items, ITEM_LINES) do
        local item = items[i]
        local l = f.items[i]
        if not l then
            l = line(f, function(self)
                if picked ~= self.item then chosen = nil end
                picked = self.item
            end)
            f.items[i] = l
        end
        l.item = item
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 12, -y)
        l.text:SetText(Loot.itemText(item))
        if picked == item then l.mark:Show() else l.mark:Hide() end
        l:Show()
        y = y + LINE
    end
    for i = math.min(#items, ITEM_LINES) + 1, #f.items do f.items[i]:Hide() end

    local rolls = Loot.sorted(picked)
    f.heading:ClearAllPoints()
    if picked then
        y = y + 8
        f.heading:SetPoint("TOPLEFT", 12, -y)
        f.heading:SetText(#rolls > 0 and ("Rolls for " .. picked.name) or
                              ("No rolls for " .. picked.name .. " yet"))
        f.heading:Show()
        y = y + LINE
    else
        f.heading:Hide()
    end
    for i = 1, math.min(#rolls, ROLL_LINES) do
        local l = f.rolls[i]
        if not l then
            -- A click picks who Give hands the item to; again, unpicks.
            l = line(f, function(self)
                chosen = chosen ~= self.roll.name and self.roll.name or nil
            end)
            f.rolls[i] = l
        end
        l.roll = rolls[i]
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 12, -y)
        l.text:SetText(Loot.rollText(rolls[i]))
        if chosen == rolls[i].name then l.mark:Show() else l.mark:Hide() end
        l:Show()
        y = y + LINE
    end
    for i = math.min(#rolls, ROLL_LINES) + 1, #f.rolls do f.rolls[i]:Hide() end

    y = y + 8
    f.hint:ClearAllPoints()
    f.hint:SetPoint("TOPLEFT", 12, -y)
    f.hint:SetText("Roll asks for /roll 100 (main spec) or /roll 99 (off " ..
                       "spec). Give hands the item to the winner, or to " ..
                       "the roller you clicked. Keep takes it yourself.")
    f.roll:SetText(rolling and rolling == picked and "Reroll" or "Roll")
    f:SetHeight(y + 36 + 44)
end

function Loot.refresh()
    if not window then return end
    window.status:SetText(Loot.summary())
    local ok, problem = pcall(draw, window)
    if not ok and not window.failed then
        window.failed = true
        say("the loot window could not be drawn (" .. tostring(problem) ..
                "). /gh loot roll, give and keep do the same from chat.")
    end
end

function Loot.show()
    if not window then
        local ok, built = pcall(build)
        if not ok or not built then
            say("the loot window could not be made on this client. /gh " ..
                    "loot roll, give and keep work from chat.")
            return
        end
        window = built
    end
    Loot.refresh()
    window:Show()
end

---------------------------------------------------------------------------
-- /gh loot
---------------------------------------------------------------------------

-- An item on the corpse by its place in the list or part of its name.
local function find(words)
    if words == "" then return picked end
    local number = tonumber(words)
    if number then return items[number] end
    for _, item in ipairs(items) do
        if item.name:lower():find(words:lower(), 1, true) then return item end
    end
end

function Loot.command(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local word, more = rest:match("^(%S*)%s*(.*)$")
    word = word:lower()
    if word == "" then
        if open then Loot.read() end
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
        local item = find(more)
        if item then
            Loot.start(item)
        else
            say("nothing called " .. more .. " is on the corpse.")
        end
    elseif word == "give" then
        if more == "" then
            Loot.give()
        else
            Loot.give(nil, more)
        end
    elseif word == "keep" then
        Loot.keep()
    elseif word == "report" then
        Loot.report(more)
    else
        say("/gh loot opens the loot window. /gh loot reserve <item> = " ..
                "<player> sets a hard reserve; unreserve <item> drops one; " ..
                "reserves lists them (post tells the raid, clear forgets " ..
                "them). /gh loot roll, give <player> and keep act on the " ..
                "picked item. /gh loot report shows what was handed out.")
    end
    Loot.refresh()
end
