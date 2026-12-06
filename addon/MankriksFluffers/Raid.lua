-- Raid night: takes the roster an officer picked on the website and acts on
-- it in game.
--
-- The website cannot send anything to the game, so the officer copies a
-- roster string from the Events page and pastes it into the window that
-- /gh raid opens. It looks like
--   MF1~102~Barrow Deeps~Rahn Ken=T1~Judge Polemos=H1~Pug=D2
-- which is: format, the event's number, its name, then each player with a
-- role (T, H or D) and a group.
--
-- With a roster loaded there are three things to do, each only when asked:
--   invite    invites everyone on the roster who is not in the group
--   groups    moves raid members into the groups picked on the website
--   missing   lists who is on the roster and not here
-- While it is loaded, everyone seen in the group is noted in SavedVariables:
--   MankriksFluffersDB.guilds["Guild - Realm"].raids[<event>].seen
-- so the website can show who came after the next upload.

local _, shared = ...
local say = shared.say

local Raid = {}
shared.raid = Raid

local ROLES = {T = "tank", H = "healer", D = "damage"}
local GROUP_SIZE = 5
-- Attendance is kept for this many raids; older ones have been uploaded.
local KEEP_RAIDS = 20

-- Names are compared without a realm suffix and whatever their capitals.
local function key(name) return shared.shortName(name):lower() end

-- Reads a roster string. Returns the roster, or nil and what is wrong.
function Raid.parse(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local parts = {}
    for part in (text .. "~"):gmatch("(.-)~") do parts[#parts + 1] = part end
    if parts[1] ~= "MF1" then
        return nil, "that is not a roster string from the website."
    end
    local id = tonumber(parts[2])
    if not id then return nil, "the roster string is cut short." end
    local roster = {id = id, title = parts[3] or "", members = {}}
    for i = 4, #parts do
        local name, code, group = parts[i]:match("^(.-)=([THD])(%d+)$")
        if name and name ~= "" then
            roster.members[#roster.members + 1] = {
                name = name,
                role = ROLES[code],
                group = tonumber(group)
            }
        elseif parts[i] ~= "" then
            return nil, "the roster string is cut short: copy it again."
        end
    end
    if #roster.members == 0 then return nil, "that roster has nobody on it." end
    return roster
end

-- The roster in use, kept across /reload, or nil.
local function current()
    local guild = shared.guildRecord()
    return guild and guild.raid or nil
end

local function inRaid() return IsInRaid and IsInRaid() and true or false end

-- Everyone in the group now: {name, index, group}. `index` is the raid
-- index the game moves people by; a party of five has none.
local function groupMembers()
    local list = {}
    if inRaid() then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local name, _, subgroup = GetRaidRosterInfo(i)
            if type(name) == "string" and name ~= "" then
                list[#list + 1] = {name = name, index = i, group = subgroup or 1}
            end
        end
        return list
    end
    list[1] = {name = shared.unitName("player"), group = 1}
    for i = 1, 4 do
        local name = shared.unitName("party" .. i)
        if type(name) == "string" and name ~= "" then
            list[#list + 1] = {name = name, group = 1}
        end
    end
    return list
end

-- Notes who is here against the loaded roster, for the website.
function Raid.seen()
    local guild = shared.guildRecord()
    local roster = guild and guild.raid
    if not roster then return end
    local members = groupMembers()
    -- Alone is not a raid; nothing to note until someone has joined.
    if #members < 2 then return end
    guild.raids = guild.raids or {}
    local record = guild.raids[roster.id]
    if not record then
        record = {id = roster.id, title = roster.title, seen = {}}
        guild.raids[roster.id] = record
    end
    -- The name as the website wrote it, so the two match letter for letter.
    local written = {}
    for _, member in ipairs(roster.members) do
        written[key(member.name)] = member.name
    end
    for _, member in ipairs(members) do
        record.seen[written[key(member.name)] or shared.shortName(member.name)] =
            true
    end
    record.at = time()
end

local function forget(guild)
    local ids = {}
    for id in pairs(guild.raids or {}) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b)
        return (guild.raids[a].at or 0) > (guild.raids[b].at or 0)
    end)
    for i = KEEP_RAIDS + 1, #ids do guild.raids[ids[i]] = nil end
end

-- Loads a roster string. Returns true when it was taken.
function Raid.load(text)
    local guild = shared.guildRecord()
    if not guild then
        say("this character is not in a guild.")
        return false
    end
    local roster, problem = Raid.parse(text)
    if not roster then
        say(problem)
        return false
    end
    roster.loadedAt = time()
    guild.raid = roster
    forget(guild)
    say("roster loaded for " .. roster.title .. ": " .. #roster.members ..
            " players. /gh raid invite, /gh raid groups, /gh raid missing.")
    Raid.seen()
    return true
end

-- Who on the roster is not in the group, and who is here without being on
-- it. Both are lists of names.
function Raid.compare()
    local roster = current()
    if not roster then return {}, {} end
    local here, wanted = {}, {}
    for _, member in ipairs(groupMembers()) do here[key(member.name)] = true end
    local missing, extra = {}, {}
    for _, member in ipairs(roster.members) do
        wanted[key(member.name)] = true
        if not here[key(member.name)] then
            missing[#missing + 1] = member.name
        end
    end
    for _, member in ipairs(groupMembers()) do
        if not wanted[key(member.name)] then
            extra[#extra + 1] = shared.shortName(member.name)
        end
    end
    return missing, extra
end

local function needRoster()
    if current() then return true end
    say("no roster loaded. /gh raid opens the window to paste one into.")
    return false
end

function Raid.missing()
    if not needRoster() then return end
    local missing, extra = Raid.compare()
    say(#missing == 0 and "everyone on the roster is here." or
            (#missing .. " missing: " .. table.concat(missing, ", ") .. "."))
    if #extra > 0 then
        say("here but not on the roster: " .. table.concat(extra, ", ") .. ".")
    end
end

function Raid.invite()
    if not needRoster() then return end
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    local convert = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or
                        ConvertToRaid
    if type(invite) ~= "function" then
        say("this client has no way to invite from an addon.")
        return
    end
    local roster = current()
    local here = #groupMembers()
    local big = #roster.members > GROUP_SIZE
    -- A party holds five, and only becomes a raid once it has two in it.
    if big and not inRaid() and here > 1 and type(convert) == "function" then
        pcall(convert)
    end
    local room = (big and here < 2 and not inRaid()) and (GROUP_SIZE - here) or
                     #roster.members
    local missing = Raid.compare()
    local me = key(shared.unitName("player"))
    local sent = 0
    for _, name in ipairs(missing) do
        if key(name) ~= me and sent < room then
            pcall(invite, name)
            sent = sent + 1
        end
    end
    say(sent .. " invited.")
    if sent < #missing and room < #roster.members then
        say("a party holds five: once someone has joined, invite again to " ..
                "make it a raid and invite the rest.")
    end
end

-- Moves raid members into the groups picked on the website. A full group
-- is entered by swapping with someone in it who belongs elsewhere.
function Raid.arrange()
    if not needRoster() then return end
    if not inRaid() then
        say("groups can only be arranged in a raid.")
        return
    end
    local leads = (UnitIsGroupLeader and UnitIsGroupLeader("player")) or
                      (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
    if not leads then
        say("only the raid leader or an assistant can move people.")
        return
    end
    local want = {}
    for _, member in ipairs(current().members) do
        want[key(member.name)] = member.group
    end
    local members, count = groupMembers(), {}
    for _, member in ipairs(members) do
        member.want = want[key(member.name)]
        count[member.group] = (count[member.group] or 0) + 1
    end
    local moved, stuck = 0, 0
    for _, member in ipairs(members) do
        local to = member.want
        if to and to ~= member.group then
            if (count[to] or 0) < GROUP_SIZE then
                SetRaidSubgroup(member.index, to)
                count[member.group] = count[member.group] - 1
                count[to] = (count[to] or 0) + 1
                member.group = to
                moved = moved + 1
            else
                local other
                for _, candidate in ipairs(members) do
                    if candidate.group == to and candidate.want ~= to then
                        other = candidate
                        break
                    end
                end
                if other then
                    SwapRaidSubgroup(member.index, other.index)
                    other.group, member.group = member.group, to
                    moved = moved + 1
                else
                    stuck = stuck + 1
                end
            end
        end
    end
    say(moved == 0 and stuck == 0 and "everyone is in their group already." or
            (moved .. " moved." ..
                (stuck > 0 and (" " .. stuck .. " could not be: their group is full.") or
                    "")))
end

function Raid.clear()
    local guild = shared.guildRecord()
    if guild then guild.raid = nil end
    say("roster cleared. What was noted about who came is kept.")
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- A roster string is longer than the chat box takes, hence a window with a
-- box to paste into. Built the first time it is asked for.
local window

local function button(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(label)
    b:SetScript("OnClick", onClick)
    return b
end

local function build()
    local f = CreateFrame("Frame", "MankriksFluffersRaid", UIParent,
                          BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(420, 190)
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
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Raid roster")
    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("TOPLEFT", 12, -28)
    f.status:SetPoint("RIGHT", -12, 0)
    f.status:SetJustifyH("LEFT")

    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetPoint("TOPLEFT", 16, -50)
    box:SetPoint("RIGHT", -12, 0)
    box:SetHeight(22)
    box:SetAutoFocus(false)
    if box.SetMaxLetters then box:SetMaxLetters(0) end
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    f.box = box
    local function load()
        if Raid.load(box:GetText()) then
            box:SetText("")
            box:ClearFocus()
        end
        Raid.refresh()
    end
    box:SetScript("OnEnterPressed", load)
    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 12, -76)
    hint:SetText("Paste the roster string from the website, then Load.")

    local row = {
        button(f, "Load", 70, load),
        button(f, "Invite", 70, function() Raid.invite(); Raid.refresh() end),
        button(f, "Groups", 70, function() Raid.arrange() end),
        button(f, "Missing", 70, function() Raid.missing() end),
        button(f, "Close", 70, function() f:Hide() end)
    }
    for i, b in ipairs(row) do
        b:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 78, 12)
    end
    f.clear = button(f, "Clear roster", 100, function()
        Raid.clear()
        Raid.refresh()
    end)
    f.clear:SetPoint("BOTTOMLEFT", 12, 40)
    return f
end

-- What the window says about the loaded roster.
function Raid.summary()
    local roster = current()
    if not roster then return "No roster loaded." end
    local missing = Raid.compare()
    return roster.title .. ": " .. #roster.members .. " players, " ..
               (#roster.members - #missing) .. " here."
end

function Raid.refresh()
    if window and window.status then window.status:SetText(Raid.summary()) end
end

function Raid.show()
    if not window then
        local ok, built = pcall(build)
        if not ok or not built then
            say("the roster window could not be made on this client. Load a " ..
                    "short roster with /gh raid <string> instead.")
            return
        end
        window = built
    end
    Raid.refresh()
    window:Show()
    if window.box and window.box.SetFocus then window.box:SetFocus() end
end

-- /gh raid, with whatever followed it, capitals kept.
function Raid.command(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local word = rest:lower()
    if rest == "" then
        Raid.show()
    elseif word == "invite" then
        Raid.invite()
    elseif word == "groups" then
        Raid.arrange()
    elseif word == "missing" then
        Raid.missing()
    elseif word == "clear" then
        Raid.clear()
    elseif rest:sub(1, 4) == "MF1~" then
        Raid.load(rest)
    else
        say("/gh raid opens the roster window; /gh raid invite, groups, " ..
                "missing and clear act on the loaded roster.")
    end
    Raid.refresh()
end
