-- Guildhall Companion: records guild data for the guild's website.
--
-- The folder, the saved file and its table keep the name the addon had when
-- it was called after the guild (MankriksFluffers), so nobody who has it
-- installed loses what is saved. Players see "Guildhall Companion".
--
-- Writes to SavedVariables, one record per guild this account is in:
--   MankriksFluffersDB.guilds["Guild - Realm"].roster   every member, online or not
--   MankriksFluffersDB.guilds["Guild - Realm"].bank     each bank tab you have opened
--   MankriksFluffersDB.guilds["Guild - Realm"].raids    who came to each raid (Raid.lua)
--   MankriksFluffersDB.guilds["Guild - Realm"].professions   every character's professions
--   MankriksFluffersDB.guilds["Guild - Realm"].loot     reserves and who was given what (Loot.lua)
--   MankriksFluffersDB.guilds["Guild - Realm"].heard    professions heard from guildmates
--                                         (GuildProfessions.lua and Share.lua)
-- and one record per character you play:
--   MankriksFluffersDB.characters["Name - Realm"].professions   levels and recipes
-- The game only writes SavedVariables on logout or /reload. After that the
-- website's sync script (or its upload page) reads the file.
--
-- The one thing the addon sends is the played character's professions, to
-- guildmates who have the addon, over the guild's addon channel (Share.lua;
-- /gh share off stops it). Nothing goes anywhere else, and officer notes are
-- never recorded.

-- The table the game shares between this addon's files; Icons.lua puts
-- saveIcons in it.
local _, shared = ...

local PREFIX = "|cff7dd3fcGuildhall|r: "
-- The roster event fires constantly in a busy guild; one capture every few
-- minutes is plenty.
local SCAN_EVERY = 300
local BANK_SLOTS = MAX_GUILDBANK_SLOTS_PER_TAB or 98

local db
local lastScan = 0
-- Set while we have switched "show offline members" on to read everyone.
local forcedOffline, previousOffline = false, nil
-- Set by /gh scan so the next saved roster is reported in chat.
local announce = false

-- Lines are printed to chat, except while /gh status gathers them for its
-- window.
local gathered
local function say(text)
    if gathered then
        gathered[#gathered + 1] = text
    else
        print(PREFIX .. text)
    end
end

local function ago(stamp)
    if not stamp then return "never" end
    local minutes = math.floor((time() - stamp) / 60)
    if minutes < 1 then return "just now" end
    if minutes < 120 then return minutes .. " min ago" end
    return math.floor(minutes / 60) .. " h ago"
end

-- Forever characters have a surname, which UnitName returns second.
local function unitName(unit)
    local first, surname = UnitName(unit)
    if type(surname) == "string" and surname ~= "" then
        return first .. " " .. surname
    end
    return first
end

local function playerName() return unitName("player") end

-- Roster names can carry a "-Realm" suffix; drop it for our own realm.
local function shortName(name)
    if Ambiguate then
        local ok, short = pcall(Ambiguate, name, "none")
        if ok and type(short) == "string" and short ~= "" then return short end
    end
    return name
end

-- The Forever client sometimes reports a blank realm name. The last real one
-- is remembered and used instead, so records do not split in two.
local function realmName()
    local realm = GetRealmName and GetRealmName()
    if type(realm) ~= "string" or realm == "" then
        realm = GetNormalizedRealmName and GetNormalizedRealmName()
    end
    if type(realm) == "string" and realm ~= "" then
        db.realm = realm
        return realm
    end
    return db.realm or ""
end

-- Guild records saved under a blank realm go back into the record for the
-- same guild that has one, keeping whichever roster and bank tabs are newer.
local function adoptBlankRealm()
    local blank = {}
    for key, guild in pairs(db.guilds) do
        if guild.realm == "" then blank[key] = guild end
    end
    for key, from in pairs(blank) do
        local into
        for _, other in pairs(db.guilds) do
            if other.name == from.name and other.realm ~= "" then
                into = other
            end
        end
        if into then
            db.realm = db.realm or into.realm
            if (from.rosterAt or 0) > (into.rosterAt or 0) then
                into.roster, into.rosterAt = from.roster, from.rosterAt
                into.rosterBy, into.total = from.rosterBy, from.total
            end
            into.bank = into.bank or {tabs = {}}
            for i, tab in pairs(from.bank and from.bank.tabs or {}) do
                local have = into.bank.tabs[i]
                if not have or (tab.scannedAt or 0) > (have.scannedAt or 0) then
                    into.bank.tabs[i] = tab
                    into.bank.tabCount = from.bank.tabCount
                    into.bank.money = from.bank.money
                end
            end
            db.guilds[key] = nil
        end
    end
end

-- The record for the guild this character is in, or nil when it has none
-- (or the game has not loaded the guild yet).
local function guildRecord()
    if not db or not IsInGuild or not IsInGuild() then return nil end
    local name = GetGuildInfo("player")
    if type(name) ~= "string" or name == "" then return nil end
    local realm = realmName()
    local key = name .. " - " .. realm
    local guild = db.guilds[key]
    if not guild then
        guild = {name = name, realm = realm, bank = {tabs = {}}}
        db.guilds[key] = guild
    end
    guild.faction = UnitFactionGroup("player")
    return guild
end

-- A guild can be made to change its name. The game then reports the new
-- one, and a new record starts under it while everything saved (bank tabs,
-- raid attendance, the loaded roster, what was heard from guildmates, loot)
-- sits under the old one. The two are the same guild when a record with its
-- first full roster holds at least half of the members an older record on
-- this realm had; a character who moved to another guild shares almost
-- nobody. The older record's contents move into the new one, which notes
-- the names the guild had before. Returns the old name, or nil.
local function adoptRenamed(guild, members)
    if guild.rosterAt then return nil end
    local here = {}
    for _, member in ipairs(members) do here[member.name:lower()] = true end
    local oldKey, old
    for key, other in pairs(db.guilds) do
        local was = other.roster
        if other ~= guild and type(was) == "table" and #was > 0 and
            (other.realm == guild.realm or other.realm == "" or guild.realm ==
                "") then
            local same = 0
            for _, member in ipairs(was) do
                if type(member.name) == "string" and here[member.name:lower()] then
                    same = same + 1
                end
            end
            if same * 2 >= #was and
                (not old or (other.rosterAt or 0) > (old.rosterAt or 0)) then
                oldKey, old = key, other
            end
        end
    end
    if not old then return nil end
    local emptyBank = true
    for _ in pairs(guild.bank and guild.bank.tabs or {}) do emptyBank = false end
    for field, value in pairs(old) do
        if field ~= "name" and field ~= "realm" and field ~= "formerly" and
            (guild[field] == nil or (field == "bank" and emptyBank)) then
            guild[field] = value
        end
    end
    guild.formerly = old.formerly or {}
    guild.formerly[#guild.formerly + 1] = old.name
    db.guilds[oldKey] = nil
    return old.name
end

-- Calls a client function that may not exist or may fail; nil either way.
local function try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

-- Tells Button.lua that something about a profession is new since the game
-- last saved, so it can offer to save.
local function changed(name, what)
    if shared.professionChanged then shared.professionChanged(name, what) end
    -- And Share.lua, so the guild hears about it.
    if shared.shareChanged then shared.shareChanged() end
end

-- What the addon has been doing this session, newest last, for the window
-- (Window.lua). Kept in memory only.
shared.activity = {}
function shared.log(text)
    local lines = shared.activity
    lines[#lines + 1] = {at = time(), text = text}
    if #lines > 200 then table.remove(lines, 1) end
    if shared.activityChanged then shared.activityChanged() end
end
local log = shared.log

-- The addon's name as players see it: the Title in the .toc, without its
-- colour codes, so that file is the one place to change it.
local title
function shared.title()
    if not title then
        local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or
                             GetAddOnMetadata
        local written = try(metadata, "MankriksFluffers", "Title")
        if type(written) == "string" then
            written = written:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        end
        title = (type(written) == "string" and written ~= "") and written or
                    "Guildhall Companion"
    end
    return title
end

-- What Raid.lua needs from here.
shared.say, shared.shortName, shared.unitName = say, shortName, unitName
shared.guildRecord = guildRecord

---------------------------------------------------------------------------
-- Roster
---------------------------------------------------------------------------

local function requestRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

-- Every member the client will currently tell us about, and how many the
-- guild has. The two differ while offline members are hidden.
local function readRoster()
    local total = GetNumGuildMembers() or 0
    local members = {}
    for i = 1, total do
        local name, rank, rankIndex, level, _, zone, note, _, online, _,
              classFile = GetGuildRosterInfo(i)
        if type(name) == "string" and name ~= "" then
            local hours
            if not online and GetGuildRosterLastOnline then
                local years, months, days, h = GetGuildRosterLastOnline(i)
                if years then
                    hours = ((years * 365 + (months or 0) * 30 + (days or 0)) *
                                24) + (h or 0)
                end
            end
            members[#members + 1] = {
                name = shortName(name),
                rank = rank or "",
                rankIndex = rankIndex or 0,
                level = level or 0,
                class = classFile or "",
                zone = zone or "",
                note = note or "",
                online = online and true or false,
                lastOnlineHours = hours
            }
        end
    end
    return members, total
end

shared.requestRoster = requestRoster

local function restoreOfflineSetting()
    if forcedOffline then
        forcedOffline = false
        if previousOffline == false and SetGuildRosterShowOffline then
            SetGuildRosterShowOffline(false)
        end
    end
end

-- Saves the roster, but only a complete one: the website removes members
-- who are missing from an upload, so a partial list would look like people
-- leaving.
local function scanRoster(force)
    if force then announce = true end
    if not force and not forcedOffline and time() - lastScan < SCAN_EVERY then
        return
    end
    local guild = guildRecord()
    if not guild then return end

    local members, total = readRoster()
    if total == 0 then return end
    if #members < total then
        -- Offline members are hidden. Show them for a moment and read again
        -- when the game sends the full list.
        if not forcedOffline and SetGuildRosterShowOffline then
            log("Roster: " .. #members .. " of " .. total ..
                    " members showing; showing offline members to read all.")
            forcedOffline = true
            previousOffline = GetGuildRosterShowOffline and
                                  GetGuildRosterShowOffline() or false
            SetGuildRosterShowOffline(true)
            requestRoster()
        end
        return
    end

    -- The first full roster under a new guild name: bring along what was
    -- saved under the old one before anything is written over it.
    local was = adoptRenamed(guild, members)
    if was then
        log("The guild was " .. was .. " and is now " .. guild.name ..
                ": what was saved is kept.")
        say("the guild is now called " .. guild.name .. " (it was " .. was ..
                "). Everything saved under the old name has been kept.")
        if shared.raid then shared.raid.refresh() end
    end

    guild.roster = members
    guild.total = total
    guild.rosterAt = time()
    guild.rosterBy = playerName()
    -- The guild's message of the day, for the website's front page.
    local motd = try(GetGuildRosterMOTD)
    guild.motd = type(motd) == "string" and motd or ""

    lastScan = time()
    log("Roster saved: " .. total .. " members.")
    if shared.pruneHeard then shared.pruneHeard() end
    -- Everyone's professions next. That read wants offline members showing
    -- too, so the setting is put back only once it has ended.
    local function finish(professions, problem)
        restoreOfflineSetting()
        if announce then
            announce = false
            say("roster saved: " .. total .. " members" ..
                    (professions and
                        (", " .. professions .. " profession entries.") or
                        (". Guild professions not saved" ..
                            (problem and (": " .. problem) or "") .. ".")))
        end
    end
    if shared.scanGuildProfessions then
        shared.scanGuildProfessions(finish)
    else
        finish()
    end
end

---------------------------------------------------------------------------
-- Guild bank
---------------------------------------------------------------------------

-- Records the bank tab that is open. The game only knows a tab's contents
-- once you have clicked on it, so each tab is saved as you view it.
local function scanBankTab()
    if not GetCurrentGuildBankTab or not GetGuildBankItemLink then return end
    local guild = guildRecord()
    if not guild then return end
    local tab = GetCurrentGuildBankTab()
    if type(tab) ~= "number" or tab < 1 then return end
    local tabCount = GetNumGuildBankTabs and GetNumGuildBankTabs() or nil
    if tabCount and tab > tabCount then return end

    local name, _, viewable
    if GetGuildBankTabInfo then name, _, viewable = GetGuildBankTabInfo(tab) end
    if viewable == false then return end

    local items = {}
    for slot = 1, BANK_SLOTS do
        local link = GetGuildBankItemLink(tab, slot)
        if type(link) == "string" then
            local id = tonumber(link:match("item:(%d+)"))
            if id then
                local _, count = GetGuildBankItemInfo(tab, slot)
                items[#items + 1] = {
                    slot = slot,
                    id = id,
                    name = link:match("%[(.-)%]") or "",
                    count = count or 1
                }
            end
        end
    end

    guild.bank = guild.bank or {tabs = {}}
    guild.bank.tabs[tab] = {
        index = tab,
        name = (type(name) == "string" and name ~= "") and name or
            ("Tab " .. tab),
        scannedAt = time(),
        items = items
    }
    guild.bank.tabCount = tabCount
    guild.bank.money = GetGuildBankMoney and GetGuildBankMoney() or nil
end

---------------------------------------------------------------------------
-- Professions
---------------------------------------------------------------------------

-- The skills worth recording; everything else on the skills page (weapons,
-- languages, riding) is ignored.
local PROFESSIONS = {
    ["Alchemy"] = true, ["Blacksmithing"] = true, ["Cooking"] = true,
    ["Enchanting"] = true, ["Engineering"] = true, ["First Aid"] = true,
    ["Fishing"] = true, ["Herbalism"] = true, ["Leatherworking"] = true,
    ["Mining"] = true, ["Skinning"] = true, ["Tailoring"] = true
}
shared.PROFESSIONS = PROFESSIONS

-- The record for the character being played.
local function characterRecord()
    if not db then return nil end
    local name, realm = playerName(), realmName()
    if type(name) ~= "string" or name == "" then return nil end
    local key = name .. " - " .. realm
    local character = db.characters[key]
    if not character then
        character = {name = name, realm = realm, professions = {}}
        db.characters[key] = character
    end
    return character
end

shared.characterRecord = characterRecord

local function professionRecord(character, name)
    local profession = character.professions[name]
    if not profession then
        profession = {recipes = {}}
        character.professions[name] = profession
    end
    return profession
end

-- Reads profession levels, which needs no window open. Clients differ in
-- where they keep them: the old skills page, the newer profession book, or
-- both. Returns true when the list read is surely complete; a profession
-- missing from a complete list has been dropped, so it is forgotten.
local function scanSkills()
    local character = characterRecord()
    if not character then return false end
    local found, any, complete = {}, false, false
    local function note(name, rank, maxRank)
        if type(name) ~= "string" or not PROFESSIONS[name] then return end
        found[name], any = true, true
        local profession = professionRecord(character, name)
        if profession.skill ~= (rank or 0) then
            changed(name, {level = rank or 0})
        end
        profession.skill = rank or 0
        profession.max = maxRank or 0
        profession.scannedAt = time()
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local lines = GetNumSkillLines() or 0
        complete = lines > 0
        for i = 1, lines do
            local name, isHeader, isExpanded, rank, _, _, maxRank =
                GetSkillLineInfo(i)
            if isHeader then
                -- A collapsed section hides its skills from this list.
                if not isExpanded then complete = false end
            else
                note(name, rank, maxRank)
            end
        end
    end
    if GetProfessions and GetProfessionInfo then
        -- Two main professions, then archaeology, fishing, cooking, first
        -- aid; any of them can be missing.
        local book = {GetProfessions()}
        for slot = 1, 6 do
            if book[slot] then
                local name, _, rank, maxRank = try(GetProfessionInfo, book[slot])
                note(name, rank, maxRank)
            end
        end
        -- Just after login the book can still be empty.
        complete = complete or any
    end
    if complete then
        for name in pairs(character.professions) do
            if not found[name] then
                character.professions[name] = nil
                changed(name, {dropped = true})
            end
        end
    end
    return complete
end

-- What the last look at a profession window found, for /gh status.
local lastWindow = "no profession window seen yet"

-- Adds recipes ({name, id} pairs) read from a profession window to what is
-- already saved. Recipes are added, never removed: a search or a filter hides
-- some of the list, and a learned recipe stays learned for as long as the
-- profession does.
local function saveRecipes(name, rank, maxRank, list)
    if type(name) ~= "string" or not PROFESSIONS[name] then
        lastWindow = "window for '" .. tostring(name) .. "' ignored"
        return
    end
    local character = characterRecord()
    if not character then return end
    -- The window can show a profession this character does not have (a chat
    -- link, a guild member's list).
    if scanSkills() and not character.professions[name] then
        lastWindow = name .. " is not this character's profession"
        return
    end
    local profession = professionRecord(character, name)
    local added = 0
    for _, entry in ipairs(list) do
        local recipe, id = entry[1], entry[2]
        if type(recipe) == "string" and recipe ~= "" then
            if not profession.recipes[recipe] then added = added + 1 end
            profession.recipes[recipe] = id or profession.recipes[recipe] or
                                             true
        end
    end
    if rank and rank > 0 then
        if profession.skill ~= rank then changed(name, {level = rank}) end
        profession.skill, profession.max = rank, maxRank or profession.max
    end
    profession.skill = profession.skill or 0
    profession.max = profession.max or 0
    profession.scannedAt = time()
    lastWindow = name .. ": " .. #list .. " recipe(s) read"
    if added > 0 then
        say(name .. ": " .. added .. " new recipe(s) saved.")
        changed(name, {recipes = added})
    end
end

-- "enchant:3755" or "item:4238": what the game calls the recipe, so the
-- website does not have to match it by name.
local function linkId(link)
    return type(link) == "string" and link:match("|H(%a+:%d+)") or nil
end

-- True when the window shows somebody else's recipes.
local function foreignWindow()
    local T = type(C_TradeSkillUI) == "table" and C_TradeSkillUI or {}
    return try(T.IsTradeSkillLinked) or try(T.IsTradeSkillGuild) or
               try(T.IsTradeSkillGuildMember) or try(T.IsNPCCrafting) or
               try(IsTradeSkillLinked) or try(IsTradeSkillGuild) or false
end

-- The newer profession window lists every recipe of the profession, learned
-- or not, whatever the window's filters say.
local function scanRecipeList()
    local T = type(C_TradeSkillUI) == "table" and C_TradeSkillUI or nil
    if not T or not T.GetAllRecipeIDs or not T.GetRecipeInfo then return end
    local ids = try(T.GetAllRecipeIDs)
    if type(ids) ~= "table" or #ids == 0 then return end
    local name, rank, maxRank
    local base = try(T.GetBaseProfessionInfo)
    if type(base) == "table" then
        name, rank, maxRank = base.professionName, base.skillLevel,
                              base.maxSkillLevel
    end
    if type(name) ~= "string" then
        -- Either (id, name, rank, max) or (name, rank, max).
        local a, b, c, d = try(T.GetTradeSkillLine)
        if type(a) == "number" then
            name, rank, maxRank = b, c, d
        else
            name, rank, maxRank = a, b, c
        end
    end
    local list = {}
    for _, id in ipairs(ids) do
        local info = try(T.GetRecipeInfo, id)
        if type(info) == "table" and info.learned == true then
            list[#list + 1] = {info.name, "spell:" .. id}
        end
    end
    saveRecipes(name, rank, maxRank, list)
end

-- The older trade skill window, which most professions use.
local function scanOldWindow()
    if not GetTradeSkillLine or not GetNumTradeSkills or not GetTradeSkillInfo then
        return
    end
    local name, rank, maxRank = GetTradeSkillLine()
    if type(name) ~= "string" or name == "UNKNOWN" then return end
    local link = GetTradeSkillRecipeLink or GetTradeSkillItemLink
    local list = {}
    for i = 1, GetNumTradeSkills() or 0 do
        local recipe, kind = GetTradeSkillInfo(i)
        if kind ~= "header" and kind ~= "subheader" then
            list[#list + 1] = {recipe, link and linkId(link(i))}
        end
    end
    saveRecipes(name, rank, maxRank, list)
end

local function scanTradeSkill()
    if foreignWindow() then
        lastWindow = "somebody else's recipes, ignored"
        return
    end
    scanRecipeList()
    scanOldWindow()
end

-- Enchanting has its own "craft" window in older clients.
local function scanCraft()
    if not GetCraftDisplaySkillLine or not GetNumCrafts or not GetCraftInfo then
        return
    end
    local name, rank, maxRank = GetCraftDisplaySkillLine()
    if type(name) ~= "string" then return end
    local link = GetCraftRecipeLink or GetCraftItemLink
    local list = {}
    for i = 1, GetNumCrafts() or 0 do
        local recipe, _, kind = GetCraftInfo(i)
        if kind ~= "header" then
            list[#list + 1] = {recipe, link and linkId(link(i))}
        end
    end
    saveRecipes(name, rank, maxRank, list)
end

-- The window's contents arrive a moment after it opens, in several events;
-- one look shortly after the last of them is enough.
local windowPending = false
local function scanWindowsSoon()
    if not (C_Timer and C_Timer.After) then
        scanTradeSkill()
        scanCraft()
        return
    end
    if windowPending then return end
    windowPending = true
    C_Timer.After(0.5, function()
        windowPending = false
        scanTradeSkill()
        scanCraft()
    end)
end

-- Which ways of reading professions this client has, for /gh status.
local function clientSupport()
    local T = type(C_TradeSkillUI) == "table" and C_TradeSkillUI or {}
    local function yes(v) return v and "yes" or "no" end
    return "skills page " .. yes(GetNumSkillLines and GetSkillLineInfo) ..
               ", profession book " .. yes(GetProfessions and GetProfessionInfo) ..
               ", recipe list " .. yes(T.GetAllRecipeIDs and T.GetRecipeInfo) ..
               ", old window " .. yes(GetTradeSkillLine and GetNumTradeSkills) ..
               ", craft window " .. yes(GetCraftDisplaySkillLine and GetNumCrafts)
end

---------------------------------------------------------------------------
-- Events and commands
---------------------------------------------------------------------------

-- The guild tabard's colours as "#rrggbb", for the website's colour scheme.
local function tabardColors()
    if type(GetGuildLogoInfo) ~= "function" then return nil end
    local logo = {pcall(GetGuildLogoInfo)}
    local ok, bR, bG, bB, eR, eG, eB, mR, mG, mB =
        (unpack or table.unpack)(logo, 1, 10)
    if not ok or type(bR) ~= "number" or type(mB) ~= "number" then return nil end
    -- Some clients give each channel as 0 to 1, this one as 0 to 255.
    local scale = 255
    for _, v in ipairs({bR, bG, bB, eR, eG, eB, mR, mG, mB}) do
        if v > 1 then scale = 1 end
    end
    local function channel(v)
        return math.max(0, math.min(255, math.floor(v * scale + 0.5)))
    end
    local function hex(r, g, b)
        return string.format("#%02x%02x%02x", channel(r), channel(g),
                             channel(b))
    end
    local tabard = {
        background = hex(bR, bG, bB),
        border = hex(eR, eG, eB),
        emblem = hex(mR, mG, mB)
    }
    -- Which picture the emblem is, however this client says it, so the
    -- website can show the same one: the values after the colours, the
    -- tabard's texture files, and the newer tabard description.
    local function plain(v)
        return (type(v) == "number" or type(v) == "string") and v or nil
    end
    tabard.emblemFile, tabard.emblemIndex = plain(logo[11]), plain(logo[12])
    if type(GetGuildTabardFiles) == "function" then
        local files = {pcall(GetGuildTabardFiles)}
        if files[1] then
            tabard.files = {}
            for i = 2, 7 do tabard.files[i - 1] = plain(files[i]) or false end
        end
    end
    local info = C_GuildInfo and C_GuildInfo.GetGuildTabardInfo
    if type(info) == "function" then
        local okInfo, details = pcall(info, "player")
        if okInfo and type(details) == "table" then
            tabard.info = {}
            for key, value in pairs(details) do
                tabard.info[key] = plain(value)
            end
        end
    end
    return tabard
end

local statusLines

-- A heading in what /gh status gathers: a line that starts "## ". The
-- window sets these apart; chat leaves them out.
local function section(title)
    if gathered then gathered[#gathered + 1] = "## " .. title end
end

-- What /gh status says, as lines. Window.lua shows them; without it, or
-- with "/gh status chat", they go to chat.
local function statusText()
    gathered = {}
    local ok, problem = pcall(statusLines)
    local lines = gathered
    gathered = nil
    if not ok then lines[#lines + 1] = "status failed: " .. tostring(problem) end
    return lines
end
shared.statusText = statusText

local function status(inChat)
    if not inChat and shared.showWindow and shared.showWindow() then return end
    for _, line in ipairs(statusText()) do
        if line:sub(1, 3) ~= "## " then say(line) end
    end
end

statusLines = function()
    local guild = guildRecord()
    if not guild then
        say("this character is not in a guild.")
        return
    end
    section("Guild")
    local tabard = tabardColors()
    if tabard then guild.tabard = tabard end
    say(guild.name .. ": roster saved " .. ago(guild.rosterAt) ..
            (guild.total and (" (" .. guild.total .. " members)") or "") .. ".")
    local tabs = 0
    for _ in pairs(guild.bank and guild.bank.tabs or {}) do tabs = tabs + 1 end
    say(tabs .. " bank tab(s) saved. Open a tab at the guild bank to save it.")
    if tabard then
        say("tabard colours: background " .. tabard.background .. ", border " ..
                tabard.border .. ", emblem " .. tabard.emblem .. ".")
    end
    if shared.guildProfessionStatus then
        section("Professions in the guild")
        shared.guildProfessionStatus(ago)
    end
    if shared.shareStatus then
        section("Sharing with guildmates")
        shared.shareStatus()
    end
    section("This character")
    local character = characterRecord()
    local listed = {}
    for name, profession in pairs(character and character.professions or {}) do
        local recipes = 0
        for _ in pairs(profession.recipes or {}) do recipes = recipes + 1 end
        listed[#listed + 1] = name .. " " .. (profession.skill or 0) .. " (" ..
                                  recipes .. " recipes)"
    end
    table.sort(listed)
    say(#listed > 0 and (table.concat(listed, ", ") ..
            ". Open a profession to save its recipes.") or
            "no professions saved for this character yet.")
    section("Saving")
    say("This client: " .. clientSupport() .. ". Last window: " .. lastWindow ..
            ".")
    say("/reload or log out, then sync, to send this to the website.")
end

local frame = CreateFrame("Frame")
-- A client without one of these events refuses to register it; carry on.
for _, event in ipairs({
    "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "GUILD_ROSTER_UPDATE",
    "GUILDBANKBAGSLOTS_CHANGED", "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW",
    "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE",
    "TRADE_SKILL_DATA_SOURCE_CHANGED", "NEW_RECIPE_LEARNED", "CRAFT_SHOW",
    "CRAFT_UPDATE", "GROUP_ROSTER_UPDATE", "RAID_ROSTER_UPDATE",
    "CHAT_MSG_ADDON", "GUILD_TRADESKILL_UPDATE", "LOOT_OPENED", "LOOT_CLOSED",
    "LOOT_SLOT_CLEARED", "CHAT_MSG_SYSTEM"
}) do pcall(frame.RegisterEvent, frame, event) end

frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
    if event == "ADDON_LOADED" then
        if arg1 ~= "MankriksFluffers" then return end
        MankriksFluffersDB = MankriksFluffersDB or {}
        db = MankriksFluffersDB
        db.version = 1
        -- Which version of the addon wrote this file, so the website can
        -- say when a newer one is out.
        local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or
                             GetAddOnMetadata
        local version = try(metadata, "MankriksFluffers", "Version")
        db.addonVersion = type(version) == "string" and version or nil
        db.guilds = db.guilds or {}
        db.characters = db.characters or {}
        adoptBlankRealm()
    elseif not db then
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        if shared.afterSave then shared.afterSave() end
        if shared.listen then shared.listen() end
        requestRoster()
        scanSkills()
    elseif event == "SKILL_LINES_CHANGED" then
        scanSkills()
    elseif event == "GUILD_ROSTER_UPDATE" then
        scanRoster(false)
    elseif event == "GUILD_TRADESKILL_UPDATE" then
        -- The guild's profession list has changed: a read may be waiting.
        if shared.retryGuildProfessions then shared.retryGuildProfessions() end
    elseif event == "CHAT_MSG_ADDON" then
        -- prefix, message, channel, sender
        if shared.addonMessage then
            shared.addonMessage(arg1, arg2, arg3, arg4)
        end
    elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
        scanBankTab()
    elseif event == "GROUP_ROSTER_UPDATE" or event == "RAID_ROSTER_UPDATE" then
        -- Someone joined or left the group: note who is here for the raid.
        if shared.raid then
            shared.raid.seen()
            shared.raid.refresh()
        end
    elseif event == "LOOT_OPENED" then
        if shared.loot then shared.loot.opened() end
    elseif event == "LOOT_CLOSED" then
        if shared.loot then shared.loot.closed() end
    elseif event == "LOOT_SLOT_CLEARED" then
        if shared.loot then shared.loot.cleared(arg1) end
    elseif event == "CHAT_MSG_SYSTEM" then
        -- Rolls arrive as system messages.
        if shared.loot then shared.loot.heard(arg1) end
        if shared.deathRoll then shared.deathRoll.heard(arg1) end
    else
        -- Every other event is a profession window opening or changing.
        scanWindowsSoon()
    end
end)

SLASH_MANKRIKSFLUFFERS1 = "/gh"
-- In case another addon takes /gh.
SLASH_MANKRIKSFLUFFERS2 = "/ghc"
SlashCmdList["MANKRIKSFLUFFERS"] = function(msg)
    local command = (msg or ""):lower():match("^%s*(%S*)")
    if command == "scan" then
        lastScan = 0
        requestRoster()
        scanRoster(true)
        scanBankTab()
        scanSkills()
        scanTradeSkill()
        scanCraft()
    elseif command == "icons" then
        if type(shared) == "table" and shared.saveIcons then
            local found, missing, waiting = shared.saveIcons()
            say(found .. " icon(s) saved, " .. missing ..
                    " unknown to this client.")
            say(waiting > 0 and
                    (waiting .. " item(s) still loading from the server: " ..
                        "run /gh icons again in a few seconds.") or
                    "every item's tooltip is saved. /reload to write it out.")
        else
            say("/gh icons is for the website's maintainer; this copy of " ..
                    "the addon does not include it.")
        end
    elseif command == "sync" then
        -- The game only writes the addon's data when the interface reloads;
        -- the website's watcher (npm run sync:watch) uploads it from there.
        scanSkills()
        scanTradeSkill()
        scanCraft()
        if shared.saveNow then
            shared.saveNow()
        elseif ReloadUI then
            ReloadUI()
        else
            say("type /reload to save.")
        end
    elseif command == "share" or command == "who" then
        if shared.shareCommand then
            shared.shareCommand(command, (msg or ""):match("^%s*%S+%s*(.*)$"))
        end
    elseif command == "button" then
        if shared.toggleButton then shared.toggleButton() end
    elseif command == "raid" then
        -- The rest keeps its capitals: it can be a roster string.
        if shared.raid then
            shared.raid.command((msg or ""):match("^%s*%S+%s*(.*)$"))
        end
    elseif command == "loot" then
        -- Capitals kept here too: item and player names.
        if shared.loot then
            shared.loot.command((msg or ""):match("^%s*%S+%s*(.*)$"))
        end
    elseif command == "dr" or command == "deathroll" then
        -- Capitals kept: a player's name.
        if shared.deathRoll then
            shared.deathRoll.command((msg or ""):match("^%s*%S+%s*(.*)$"))
        end
    elseif command == "" or command == "status" then
        status((msg or ""):lower():find("chat", 1, true) ~= nil)
    else
        say("/gh status shows what is saved (/gh status chat prints it); " ..
                "/gh scan saves the roster now; " ..
                "/gh sync reloads the interface so the game saves it; " ..
                "/gh who <recipe> finds a guildmate who can make it; " ..
                "/gh share off stops telling the guild your professions; " ..
                "/gh raid takes a raid roster from the website; " ..
                "/gh loot opens the loot window for the master looter; " ..
                "/gh dr <stake> <player> challenges them to a death roll; " ..
                "/gh button turns the save button off or on.")
    end
end
