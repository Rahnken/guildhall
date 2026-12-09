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
-- With a roster loaded the window draws its groups, each player with a role
-- icon and their name in their class's colour, on amber when they are here
-- in the wrong group and on grey when they are not here. There are
-- three things to do, each only when asked:
--   invite    invites everyone on the roster who is not in the group
--   groups    lists the moves that would put raid members into the groups
--             picked on the website; asked again, makes them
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

-- /gh raid demo: a made-up raid to look at the window with, alone. While it
-- is on, `demo.roster` stands in for the loaded roster and `demo.members`
-- for the group, and nothing real is invited, moved or noted.
local demo

-- The roster in use, kept across /reload, or nil.
local function current()
    if demo then return demo.roster end
    local guild = shared.guildRecord()
    return guild and guild.raid or nil
end

local function inRaid()
    if demo then return true end
    return IsInRaid and IsInRaid() and true or false
end

-- Everyone in the group now: {name, index, group}. `index` is the raid
-- index the game moves people by; a party of five has none.
local function groupMembers()
    local list = {}
    if demo then
        for i, member in ipairs(demo.members) do
            list[i] = {
                name = member.name,
                index = i,
                group = member.group,
                class = member.class
            }
        end
        return list
    end
    if inRaid() then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local name, _, subgroup, _, _, class = GetRaidRosterInfo(i)
            if type(name) == "string" and name ~= "" then
                list[#list + 1] = {
                    name = name,
                    index = i,
                    group = subgroup or 1,
                    class = class
                }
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
    if demo then return end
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
    demo = nil
    Raid.putDown()
    Raid.dropPreview()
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
    if demo then
        say("demo: " .. #Raid.compare() .. " would be invited.")
        return
    end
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

-- Where everyone on the roster is, for the window: the groups picked on the
-- website, each player with a state, and who is here without being on it.
--   here     in the group, and in the right one (a party has only one)
--   moved    in the raid, in another group: `now` is the one they are in
--   absent   not in the group
function Raid.panel()
    local roster = current()
    if not roster then return nil end
    local raid, members = inRaid(), groupMembers()
    -- A player's class, for the colour of their name: from the raid when
    -- they are in it, else from the saved guild roster. A guest who is not
    -- here has none.
    local at, class = {}, {}
    local guild = shared.guildRecord()
    for _, member in ipairs(guild and guild.roster or {}) do
        if member.class ~= "" then class[key(member.name)] = member.class end
    end
    for _, member in ipairs(members) do
        at[key(member.name)] = member.group
        if member.class then class[key(member.name)] = member.class end
    end
    local groups, byNumber, wanted, here = {}, {}, {}, 0
    for _, member in ipairs(roster.members) do
        local now = at[key(member.name)]
        wanted[key(member.name)] = true
        local state = "absent"
        if now then
            here = here + 1
            state = (raid and now ~= member.group) and "moved" or "here"
        end
        local group = byNumber[member.group]
        if not group then
            group = {number = member.group, players = {}}
            byNumber[member.group] = group
            groups[#groups + 1] = group
        end
        group.players[#group.players + 1] = {
            name = member.name,
            role = member.role,
            class = demo and member.class or class[key(member.name)],
            state = state,
            now = now
        }
    end
    table.sort(groups, function(a, b) return a.number < b.number end)
    local extra = {}
    for _, member in ipairs(members) do
        if not wanted[key(member.name)] then
            extra[#extra + 1] = shared.shortName(member.name)
        end
    end
    return {
        groups = groups,
        extra = extra,
        here = here,
        total = #roster.members
    }
end

-- The moves that would put raid members into the groups picked on the
-- website, in order, without making any of them. Each is
--   {name, index, from, to}                    into a group with room
--   {name, index, from, to, with, withIndex}   a swap with someone in a
--                                              full group who belongs elsewhere
-- `stuck` counts those left in the wrong group because nobody can make way.
function Raid.plan()
    local plan = {stuck = 0}
    local roster = current()
    if not roster or not inRaid() then return plan end
    local want = {}
    for _, member in ipairs(roster.members) do
        want[key(member.name)] = member.group
    end
    local members, count = groupMembers(), {}
    for _, member in ipairs(members) do
        member.want = want[key(member.name)]
        count[member.group] = (count[member.group] or 0) + 1
    end
    -- Someone in group `to` to change places with: first a player who
    -- belongs where `member` is now, else anyone who does not belong in `to`.
    local function makesWay(member, to)
        for _, other in ipairs(members) do
            if other.group == to and other.want == member.group then
                return other
            end
        end
        for _, other in ipairs(members) do
            if other.group == to and other.want ~= to then return other end
        end
    end
    -- A move can open the place another player was waiting for, so the
    -- list is gone over until a pass moves nobody.
    local progress = true
    while progress do
        progress = false
        for _, member in ipairs(members) do
            local to = member.want
            if to and to ~= member.group then
                local step = {
                    name = shared.shortName(member.name),
                    index = member.index,
                    from = member.group,
                    to = to
                }
                if (count[to] or 0) < GROUP_SIZE then
                    count[member.group] = count[member.group] - 1
                    count[to] = (count[to] or 0) + 1
                    member.group = to
                    plan[#plan + 1] = step
                    progress = true
                else
                    local other = makesWay(member, to)
                    if other then
                        step.with = shared.shortName(other.name)
                        step.withIndex = other.index
                        other.group, member.group = member.group, to
                        plan[#plan + 1] = step
                        progress = true
                    end
                end
            end
        end
    end
    for _, member in ipairs(members) do
        if member.want and member.want ~= member.group then
            plan.stuck = plan.stuck + 1
        end
    end
    return plan
end

-- A plan in words, a line for each move: "Jaina: group 1 to group 2".
function Raid.planLines(plan)
    local lines = {}
    for _, step in ipairs(plan) do
        lines[#lines + 1] = step.name .. ": group " .. step.from ..
                                " to group " .. step.to ..
                                (step.with and
                                    (", changing places with " .. step.with) or
                                    "")
    end
    return lines
end

-- The plan last listed, as text: asking again makes its moves only while
-- the raid still calls for exactly those.
local pending
function Raid.dropPreview() pending, Raid.preview = nil, nil end

local function leads()
    return (UnitIsGroupLeader and UnitIsGroupLeader("player")) or
               (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
end

---------------------------------------------------------------------------
-- Changing the plan in the window
---------------------------------------------------------------------------

-- The roster is the plan: which group each player is picked for. It comes
-- from the website, and the leader can change it in the window: pick a
-- player up with a press, then press another player to have the two change
-- places, or a group's name to move them into it. The change is to the
-- loaded roster only (the website still has the groups it was given), and
-- when those players are in the raid they are moved in game at once.

-- The player picked up in the window, as their name on the roster, or nil.
local held
function Raid.held() return held end
function Raid.putDown() held = nil end

local function onRoster(name)
    local roster = current()
    for _, member in ipairs(roster and roster.members or {}) do
        if key(member.name) == key(name) then return member end
    end
end

-- Moves the players named to the groups the plan now has them in, where
-- that can be done without touching anyone else: into a group with room,
-- or by two of them changing places.
local function follow(names)
    if not inRaid() then return end
    if not demo and not leads() then
        say("the plan is changed. Only the raid leader or an assistant " ..
                "can move people in the raid.")
        return
    end
    local here, count, list = {}, {}, {}
    for _, member in ipairs(groupMembers()) do
        here[key(member.name)] = member
        count[member.group] = (count[member.group] or 0) + 1
    end
    for _, name in ipairs(names) do
        local member, picked = here[key(name)], onRoster(name)
        if member and picked then
            member.want = picked.group
            list[#list + 1] = member
        end
    end
    local function set(member, to)
        if demo then
            demo.members[member.index].group = to
        else
            SetRaidSubgroup(member.index, to)
        end
        count[member.group] = count[member.group] - 1
        count[to] = (count[to] or 0) + 1
        member.group = to
    end
    for _, member in ipairs(list) do
        local to = member.want
        if to ~= member.group then
            if (count[to] or 0) < GROUP_SIZE then
                set(member, to)
            else
                for _, other in ipairs(list) do
                    if other.group == to and other.want == member.group then
                        if demo then
                            demo.members[other.index].group = member.group
                            demo.members[member.index].group = to
                        else
                            SwapRaidSubgroup(member.index, other.index)
                        end
                        other.group, member.group = member.group, to
                        break
                    end
                end
            end
        end
    end
end

-- How many players the plan has in a group.
local function picked(group)
    local n = 0
    for _, member in ipairs(current().members) do
        if member.group == group then n = n + 1 end
    end
    return n
end

-- Two players change places in the plan. Returns true when it was done.
function Raid.swap(a, b)
    local first, second = onRoster(a), onRoster(b)
    if not first or not second or first == second then return false end
    if first.group == second.group then return false end
    first.group, second.group = second.group, first.group
    Raid.dropPreview()
    follow({first.name, second.name})
    return true
end

-- A player moves to another group in the plan, if it has a place open.
-- Returns true when it was done.
function Raid.move(name, group)
    local member = onRoster(name)
    if not member or member.group == group then return false end
    if picked(group) >= GROUP_SIZE then
        say("group " .. group .. " is full: press a player in it to have " ..
                "the two change places.")
        return false
    end
    member.group = group
    Raid.dropPreview()
    follow({member.name})
    return true
end

-- A press on a player's line. A left press picks the player up, puts them
-- down again, or has them change places with the one held. A right press
-- invites someone who is not here; with shift it opens a whisper.
function Raid.press(name, pressed, shift)
    local member = onRoster(name)
    if not member then return end
    if pressed == "RightButton" then
        if shift then
            Raid.whisper(member.name)
        else
            local missing = Raid.compare()
            for _, absent in ipairs(missing) do
                if key(absent) == key(name) then
                    Raid.inviteOne(member.name)
                end
            end
        end
        return
    end
    if not held then
        held = member.name
    elseif key(held) == key(name) then
        held = nil
    else
        Raid.swap(held, member.name)
        held = nil
    end
end

-- A press on a group's name: the player held moves into it.
function Raid.pressGroup(group)
    if not held then return end
    if Raid.move(held, group) or onRoster(held).group == group then
        held = nil
    end
end

-- Moves raid members into the groups picked on the website, in two steps:
-- the first time it only lists the moves (in the window, and in chat unless
-- `quiet`), and asked again it makes them. Anyone can see the list; only
-- the raid leader or an assistant can make the moves.
function Raid.arrange(quiet)
    if not needRoster() then return end
    if not inRaid() then
        say("groups can only be arranged in a raid.")
        return
    end
    local plan = Raid.plan()
    local lines = Raid.planLines(plan)
    local stuck = plan.stuck > 0 and
                      (" " .. plan.stuck ..
                          " cannot be moved: their group is full.") or ""
    if #plan == 0 then
        pending, Raid.preview = nil, nil
        say(plan.stuck == 0 and "everyone is in their group already." or
                ("nobody can be moved." .. stuck))
        return
    end
    local listed = table.concat(lines, "\n")
    if pending ~= listed then
        pending, Raid.preview = listed, lines
        if not quiet then
            say(#plan .. " to move:")
            for _, line in ipairs(lines) do say("  " .. line) end
            say("/gh raid groups again makes these moves." .. stuck)
        end
        return
    end
    if demo then
        for _, step in ipairs(plan) do
            demo.members[step.index].group = step.to
            if step.withIndex then
                demo.members[step.withIndex].group = step.from
            end
        end
        pending, Raid.preview = nil, nil
        say("demo: " .. #plan .. " moved." .. stuck)
        return
    end
    if not leads() then
        say("only the raid leader or an assistant can move people.")
        return
    end
    for _, step in ipairs(plan) do
        if step.withIndex then
            SwapRaidSubgroup(step.index, step.withIndex)
        else
            SetRaidSubgroup(step.index, step.to)
        end
    end
    pending, Raid.preview = nil, nil
    say(#plan .. " moved." .. stuck)
end

-- Invites one player from the roster: a press on their name in the window.
function Raid.inviteOne(name)
    if demo then
        say("demo: " .. name .. " would be invited.")
        return
    end
    local invite = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if type(invite) ~= "function" then
        say("this client has no way to invite from an addon.")
        return
    end
    if key(name) == key(shared.unitName("player")) then return end
    pcall(invite, name)
    say("invited " .. name .. ".")
end

-- Opens a whisper to a player, for the leader to type: nothing is sent.
function Raid.whisper(name)
    if demo then
        say("demo: a whisper to " .. name .. " would open.")
        return
    end
    if type(ChatFrame_SendTell) == "function" then
        pcall(ChatFrame_SendTell, name)
    elseif type(ChatFrame_OpenChat) == "function" then
        pcall(ChatFrame_OpenChat, "/w " .. name .. " ")
    else
        say("/w " .. name)
    end
end

-- Names for the demo raid: nobody's character, on purpose.
local DEMO_NAMES = {
    "Aldwin", "Bramble", "Corvane", "Dunmere", "Elspeth", "Fennick", "Garrow",
    "Hollis", "Ivarr", "Juniper", "Kestrel", "Lorcan", "Marrow", "Nessa",
    "Orrin", "Pellam", "Quillon", "Rowan", "Sorrel", "Tamsin", "Ulric",
    "Vesper", "Wren", "Xander", "Yarrow", "Zephyr", "Ashby", "Briar", "Cobb",
    "Darrow", "Emmer", "Farrow", "Gale", "Harlow", "Isolde", "Jarrah",
    "Kelda", "Linden", "Morwen", "Nettle"
}

local DEMO_CLASSES = {
    tank = {"WARRIOR", "DRUID"},
    healer = {"PRIEST", "SHAMAN", "DRUID", "PALADIN"},
    damage = {"MAGE", "ROGUE", "HUNTER", "WARLOCK", "WARRIOR", "SHAMAN"}
}

-- Starts the demo: forty made-up players in eight groups, six of them not
-- here, six in the group after the one they were picked for, and two
-- strangers, so every state and a list of moves can be seen without a raid.
-- The loaded roster is left as it is and comes back when the demo ends.
function Raid.demo()
    local roster = {id = 0, title = "Demo raid (made up)", members = {}}
    local members, count = {}, {}
    for i, name in ipairs(DEMO_NAMES) do
        local group, place = math.floor((i - 1) / GROUP_SIZE) + 1,
                             (i - 1) % GROUP_SIZE
        local role = (place == 0 and group <= 2) and "tank" or
                         (place == 4 and "healer" or "damage")
        local class = DEMO_CLASSES[role][(i - 1) % #DEMO_CLASSES[role] + 1]
        roster.members[i] = {
            name = name,
            role = role,
            class = class,
            group = group
        }
        if i % 7 ~= 3 then
            local now = (i % 7 == 5) and (group % 8 + 1) or group
            members[#members + 1] = {name = name, group = now, class = class}
            count[now] = (count[now] or 0) + 1
        end
    end
    for _, name in ipairs({"Passerby", "Latecomer"}) do
        for group = 1, 8 do
            if (count[group] or 0) < GROUP_SIZE then
                members[#members + 1] = {name = name, group = group}
                count[group] = (count[group] or 0) + 1
                break
            end
        end
    end
    demo = {roster = roster, members = members}
    Raid.putDown()
    Raid.dropPreview()
    say("demo raid on: made-up players, and nothing real is invited or " ..
            "moved. Clear, or loading a roster, ends it.")
    Raid.show()
end

function Raid.clear()
    Raid.putDown()
    if demo then
        demo = nil
        Raid.dropPreview()
        say("demo ended.")
        return
    end
    local guild = shared.guildRecord()
    if guild then guild.raid = nil end
    Raid.dropPreview()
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

-- The window is this wide: four groups side by side.
local WIDTH, COLUMNS, COLUMN, LINE = 580, 4, 139, 18
-- A group's block: its heading and five names, and the gap under it.
local BLOCK = LINE * (GROUP_SIZE + 1) + 8
-- Where the groups start, under the paste box and its hint.
local PANEL_TOP = 96
-- At most this many moves are written out in the window; the rest are
-- counted. All of them are listed in chat by /gh raid groups.
local PREVIEW_LINES = 10

-- The round role icons the game's own role check shows: one picture with
-- all of them, and where each sits in it (left, right, top, bottom).
local ROLE_ICONS = "Interface\\LFGFrame\\UI-LFG-ICON-ROLES"
local ROLE_COORDS = {
    tank = {0, 67 / 256, 67 / 256, 134 / 256},
    healer = {67 / 256, 134 / 256, 0, 67 / 256},
    damage = {67 / 256, 134 / 256, 67 / 256, 134 / 256}
}
-- What the game calls each role, to ask it where the icon is.
local GAME_ROLE = {tank = "TANK", healer = "HEALER", damage = "DAMAGER"}
local ICON = 16

-- Where a role's icon sits in the picture: the game's own answer when it
-- gives one, else the places above.
function Raid.roleCoords(role)
    if type(GetTexCoordsForRole) == "function" and GAME_ROLE[role] then
        local ok, left, right, top, bottom =
            pcall(GetTexCoordsForRole, GAME_ROLE[role])
        if ok and left and bottom then return left, right, top, bottom end
    end
    local at = ROLE_COORDS[role] or ROLE_COORDS.damage
    return at[1], at[2], at[3], at[4]
end
-- What is behind a player's line: amber in the wrong group, grey when not
-- here, nothing when here and in place.
local BACKGROUNDS = {moved = {1, 0.65, 0.1, 0.4}, absent = {0.5, 0.5, 0.5, 0.4}}
-- The game's class colours, for clients that do not hand them out.
local CLASS_COLORS = {
    WARRIOR = {0.78, 0.61, 0.43},
    PALADIN = {0.96, 0.55, 0.73},
    HUNTER = {0.67, 0.83, 0.45},
    ROGUE = {1, 0.96, 0.41},
    PRIEST = {1, 1, 1},
    SHAMAN = {0, 0.44, 0.87},
    MAGE = {0.25, 0.78, 0.92},
    WARLOCK = {0.53, 0.53, 0.93},
    DRUID = {1, 0.49, 0.04}
}

-- The colour for a name: its class's, or white when the class is not known.
function Raid.classColor(class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if color and color.r then return color.r, color.g, color.b end
    local own = class and CLASS_COLORS[class]
    if own then return own[1], own[2], own[3] end
    return 1, 1, 1
end

-- One player's line in the window. A grey one invites on a press and opens
-- a whisper on a right press.
local function playerLine(parent)
    local line = CreateFrame("Button", nil, parent)
    line:SetSize(COLUMN - 4, LINE)
    line.background = line:CreateTexture(nil, "BACKGROUND")
    line.background:SetAllPoints(line)
    -- Shown over the background while this player is picked up.
    line.mark = line:CreateTexture(nil, "BORDER")
    line.mark:SetAllPoints(line)
    line.icon = line:CreateTexture(nil, "ARTWORK")
    line.icon:SetSize(ICON, ICON)
    line.icon:SetPoint("LEFT", 1, 0)
    line.icon:SetTexture(ROLE_ICONS)
    line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line.text:SetPoint("LEFT", ICON + 4, 0)
    line.text:SetWidth(COLUMN - ICON - 10)
    line.text:SetJustifyH("LEFT")
    if line.text.SetWordWrap then line.text:SetWordWrap(false) end
    if line.RegisterForClicks then
        line:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    line:SetScript("OnClick", function(self, pressed)
        if not self.player then return end
        Raid.press(self.player.name, pressed,
                   IsShiftKeyDown and IsShiftKeyDown() and true or false)
        Raid.refresh()
    end)
    line:SetScript("OnEnter", function(self)
        local player = self.player
        if not player or not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(player.name)
        if player.state == "absent" then
            GameTooltip:AddLine("Not in the group.", 1, 1, 1)
            GameTooltip:AddLine("Right-click to invite.", 0.6, 0.6, 0.6)
        elseif player.state == "moved" then
            GameTooltip:AddLine("In group " .. player.now ..
                                    "; picked for another.", 1, 1, 1)
        else
            GameTooltip:AddLine("Here.", 1, 1, 1)
        end
        GameTooltip:AddLine("Click to pick up, then click a player to " ..
                                "change places or a group's name to move.",
                            0.6, 0.6, 0.6)
        GameTooltip:AddLine("Shift-right-click to whisper.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    return line
end

-- What a player's line says beside the role icon: their name, and for
-- someone in the wrong group the one they are in now.
function Raid.lineText(player)
    return player.name ..
               (player.state == "moved" and (" (g" .. player.now .. ")") or "")
end

-- Fills a texture with one colour, whichever way this client does that.
local function fill(texture, r, g, b, a)
    if texture.SetColorTexture then
        texture:SetColorTexture(r, g, b, a)
    else
        texture:SetTexture("Interface\\Buttons\\WHITE8X8")
        texture:SetVertexColor(r, g, b, a)
    end
end

local function build()
    local f = CreateFrame("Frame", "MankriksFluffersRaid", UIParent,
                          BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(WIDTH, PANEL_TOP + 44)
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
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hint:SetPoint("TOPLEFT", 12, -76)
    f.hint:SetPoint("RIGHT", -12, 0)
    f.hint:SetJustifyH("LEFT")

    -- The roster panel: group headings and player lines, made as needed
    -- and reused, then who is here without being on the roster, then the
    -- moves "Groups" would make.
    f.headings, f.lines = {}, {}
    f.extra = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.extra:SetWidth(WIDTH - 24)
    f.extra:SetJustifyH("LEFT")
    f.moves = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.moves:SetWidth(WIDTH - 24)
    f.moves:SetJustifyH("LEFT")

    f.groups = button(f, "Groups", 100, function()
        Raid.arrange(true)
        Raid.refresh()
    end)
    local row = {
        button(f, "Load", 100, load),
        button(f, "Invite", 100, function() Raid.invite(); Raid.refresh() end),
        f.groups,
        button(f, "Clear", 100, function() Raid.clear(); Raid.refresh() end),
        button(f, "Close", 100, function() f:Hide() end)
    }
    for i, b in ipairs(row) do
        b:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 112, 12)
    end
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

-- The moves listed in the window, as its text; "" when none are listed.
function Raid.previewText()
    local lines = Raid.preview
    if not lines then return "" end
    local shown = {"Groups would move " .. #lines .. ":"}
    for i = 1, math.min(#lines, PREVIEW_LINES) do
        shown[#shown + 1] = "  " .. lines[i]
    end
    if #lines > PREVIEW_LINES then
        shown[#shown + 1] = "  and " .. (#lines - PREVIEW_LINES) ..
                                " more: /gh raid groups lists them all."
    end
    shown[#shown + 1] = "Press Move to make them."
    return table.concat(shown, "\n")
end

-- Draws the roster's groups into the window and sizes it to fit.
local function draw(f)
    local panel = Raid.panel()
    local used, bottom = 0, PANEL_TOP
    for g, group in ipairs(panel and panel.groups or {}) do
        local column, rowIndex = (g - 1) % COLUMNS, math.floor((g - 1) / COLUMNS)
        local x, y = 12 + column * COLUMN, -(PANEL_TOP + rowIndex * BLOCK)
        -- A group's name is pressed to move the held player into it.
        local heading = f.headings[g]
        if not heading then
            heading = CreateFrame("Button", nil, f)
            heading:SetSize(COLUMN - 4, LINE)
            heading.text = heading:CreateFontString(nil, "OVERLAY",
                                                    "GameFontNormal")
            heading.text:SetPoint("LEFT")
            heading:SetScript("OnClick", function(self)
                Raid.pressGroup(self.group)
                Raid.refresh()
            end)
            f.headings[g] = heading
        end
        heading.group = group.number
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", x, y)
        heading.text:SetText("Group " .. group.number ..
                                 (Raid.held() and #group.players < GROUP_SIZE and
                                     "  (move here)" or ""))
        heading:Show()
        for i, player in ipairs(group.players) do
            used = used + 1
            local line = f.lines[used]
            if not line then
                line = playerLine(f)
                f.lines[used] = line
            end
            line.player = player
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", x, y - i * LINE)
            line.text:SetText(Raid.lineText(player))
            line.text:SetTextColor(Raid.classColor(player.class))
            if line.icon.SetTexCoord then
                line.icon:SetTexCoord(Raid.roleCoords(player.role))
            end
            local behind = BACKGROUNDS[player.state]
            if behind then
                fill(line.background, behind[1], behind[2], behind[3], behind[4])
                line.background:Show()
            else
                line.background:Hide()
            end
            if Raid.held() and key(Raid.held()) == key(player.name) then
                fill(line.mark, 0.3, 0.6, 1, 0.5)
                line.mark:Show()
            else
                line.mark:Hide()
            end
            line:Show()
        end
        bottom = PANEL_TOP + (rowIndex + 1) * BLOCK
    end
    for g = (panel and #panel.groups or 0) + 1, #f.headings do
        f.headings[g]:Hide()
    end
    for i = used + 1, #f.lines do f.lines[i]:Hide() end

    -- Under the groups: extras, then the listed moves. Each takes the
    -- height its text needs.
    local function under(text, value)
        text:ClearAllPoints()
        text:SetText(value)
        if value == "" then
            text:Hide()
            return
        end
        text:SetPoint("TOPLEFT", 12, -bottom)
        text:Show()
        local lines = select(2, value:gsub("\n", "\n")) + 1
        local height = text.GetStringHeight and text:GetStringHeight() or 0
        bottom = bottom + math.max(height, lines * 14) + 8
    end
    under(f.extra, (panel and #panel.extra > 0) and
              ("Here but not on the roster: " ..
                  table.concat(panel.extra, ", ")) or "")
    under(f.moves, Raid.previewText())

    f.hint:SetText(not panel and
                       "Paste the roster string from the website, then Load." or
                       (Raid.held() and
                           ("Moving " .. Raid.held() ..
                               ": click a player to change places, or a " ..
                               "group's name to move there.") or
                           ("Amber: wrong group. Grey: not here (right-click " ..
                               "invites). Click a player to move them.")))
    f.groups:SetText(Raid.preview and "Move" or "Groups")
    f:SetHeight(bottom + 44)
end

function Raid.refresh()
    -- A listed plan the raid no longer calls for is dropped, so "Move"
    -- never makes moves other than the ones on show.
    if pending and
        table.concat(Raid.planLines(Raid.plan()), "\n") ~= pending then
        Raid.dropPreview()
    end
    if not window then return end
    window.status:SetText(Raid.summary())
    local ok, problem = pcall(draw, window)
    if not ok and not window.failed then
        -- Said once: the buttons and the chat commands still work.
        window.failed = true
        say("the roster panel could not be drawn (" .. tostring(problem) ..
                "). /gh raid missing and /gh raid groups say the same in chat.")
    end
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
    elseif word == "demo" then
        Raid.demo()
    elseif rest:sub(1, 4) == "MF1~" then
        Raid.load(rest)
    else
        say("/gh raid opens the roster window; /gh raid invite, groups, " ..
                "missing and clear act on the loaded roster; /gh raid demo " ..
                "shows the window with a made-up raid.")
    end
    Raid.refresh()
end
