-- Fake game client: 5 members, 2 online, "show offline" starts off.
local showOffline = false
local members = {
  {"Thrall-Testrealm","Guild Master",0,42,"Warrior","Orgrimmar","note","officer secret",true,0,"WARRIOR"},
  {"Hamuul","Member",3,29,"Druid","Mulgore","","",true,0,"DRUID"},
  {"Jaina","Member",3,8,"Mage","Durotar","alt","",false,0,"MAGE"},
  {"Rexxar","Member",3,15,"Hunter","Durotar","","",false,0,"HUNTER"},
  {"Cairne","Officer",1,33,"Warrior","Mulgore","","",false,0,"WARRIOR"},
}
local handler, requests, toggles = nil, 0, 0
local now = 1000000
function time() return now end
function print(...) io.write("  [chat] ", ..., "\n") end
-- A button takes any call and remembers its scripts; other frames are the bare event frame.
local saveButton
function CreateFrame(kind)
  if kind == "Button" then
    saveButton = setmetatable({ scripts = {}, shown = false }, { __index = function(_, method)
      if method == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
      if method == "Show" then return function(self) self.shown = true end end
      if method == "Hide" then return function(self) self.shown = false end end
      if method == "GetPoint" then return function() return "TOP", nil, "TOP", 10, -20 end end
      return function() end
    end })
    return saveButton
  end
  return { RegisterEvent = function() end, SetScript = function(_, _, fn) handler = fn end }
end
UIParent = {}
function UnitName() return "Rahn", "Ken" end
function UnitFactionGroup() return "Horde" end
function GetRealmName() return "Testrealm" end
function IsInGuild() return true end
function GetGuildInfo() return "Test Guild", "Officer", 1 end
function Ambiguate(n) return (n:gsub("%-.*$", "")) end
function GetNumGuildMembers() return #members, 2 end
-- The Forever client hands over the whole roster even while offline members are hidden.
local rosterShowsAll = false
function GetGuildRosterInfo(i)
  local m = members[i]; if not m then return nil end
  if not showOffline and not m[9] and not rosterShowsAll then return nil end
  return (table.unpack or unpack)(m)
end
function GetGuildRosterLastOnline(i) if members[i][9] then return nil end return 0, 0, 2, 3 end
function GetGuildRosterShowOffline() return showOffline end
-- After a fresh login the real client says offline members are showing (it remembers the
-- setting) while its profession list holds only online members, until the setting is set again.
local tradeStale = false
function SetGuildRosterShowOffline(v) showOffline = v; toggles = toggles + 1; if v then tradeStale = false end end
function GuildRoster() requests = requests + 1 end
function GetGuildRosterMOTD() return "Raid Thursday. Bring flasks." end
function GetCurrentGuildBankTab() return 2 end
function GetNumGuildBankTabs() return 3 end
function GetGuildBankTabInfo(t) return "Materials", "icon", true end
function GetGuildBankItemLink(t, s) if s == 1 or s == 5 then return "|cffffffff|Hitem:2589:0:0|h[Linen Cloth]|h|r" end end
function GetGuildBankItemInfo(t, s) return "tex", s == 1 and 20 or 3 end
function GetGuildBankMoney() return 1234567 end
-- The game's guild profession list: three headers, collapsed at first, and
-- offline members hidden unless they are showing. Jewelcrafting is not a
-- profession the addon records.
local tradeHeaders = { {171, "Alchemy", true}, {164, "Blacksmithing", true}, {999, "Jewelcrafting", true} }
local tradeMembers = {
  [171] = { {"Hamuul", true, 60}, {"Jaina", false, 1} },
  [164] = { {"Cairne-Testrealm", false, 210} },
  [999] = { {"Rexxar", false, 5} },
}
-- While it lags, the list still shows only who is online, as the real game
-- does for a moment after offline members are shown.
local tradeLag = false
local function tradeRows()
  local rows = {}
  for _, h in ipairs(tradeHeaders) do
    local all = tradeMembers[h[1]]
    rows[#rows + 1] = {h[1], h[3], 1, h[2], 0, 0, #all}
    if not h[3] then
      for _, m in ipairs(all) do
        if (showOffline and not tradeLag and not tradeStale) or m[2] then
          rows[#rows + 1] = {h[1], nil, nil, nil, nil, nil, nil, m[1], m[1], "Class", m[2], "Zone", m[3]}
        end
      end
    end
  end
  return rows
end
local function setCollapsed(id, v) for _, h in ipairs(tradeHeaders) do if h[1] == id then h[3] = v end end end
function GetNumGuildTradeSkill() return #tradeRows() end
function GetGuildTradeSkillInfo(i) local r = tradeRows()[i]; if r then return (table.unpack or unpack)(r, 1, 13) end end
function ExpandGuildTradeSkillHeader(id) setCollapsed(id, false) end
function CollapseGuildTradeSkillHeader(id) setCollapsed(id, true) end
local prefixes = {}
C_ChatInfo = { RegisterAddonMessagePrefix = function(prefix) prefixes[prefix] = true end }
-- Skills page: a collapsed "Secondary Skills" section hides Cooking at first.
local secondaryOpen = false
local skills = {
  {"Professions", true, true}, {"Tailoring", false, false, 140, 0, 0, 150},
  {"Weapon Skills", true, true}, {"Staves", false, false, 80, 0, 0, 100},
  {"Secondary Skills", true, false},
}
function GetNumSkillLines() return #skills end
function GetSkillLineInfo(i) return (table.unpack or unpack)(skills[i]) end
-- Tailoring window: a header and three recipes, one hidden by a search at first.
local searching = true
local tailoring = {
  {"Bags", "header"}, {"Linen Bag", "optimal", "enchant:3755"},
  {"Cloaks", "header"}, {"Linen Cloak", "easy", "enchant:2387"}, {"Faction Banner", "easy", "enchant:1229504"},
}
function GetTradeSkillLine() return "Tailoring", 142, 150 end
function GetNumTradeSkills() return searching and 2 or #tailoring end
function GetTradeSkillInfo(i) return tailoring[i][1], tailoring[i][2] end
function GetTradeSkillRecipeLink(i) local id = tailoring[i][3]; return id and ("|cffffd000|H" .. id .. "|h[x]|h|r") end
-- Enchanting uses the craft window; a hunter's Beast Training has no skill line.
local craftLine = "Enchanting"
function GetCraftDisplaySkillLine() if craftLine then return craftLine, 30, 75 end end
function GetNumCrafts() return 1 end
function GetCraftInfo(i) return "Runed Copper Rod", "", "optimal" end
SlashCmdList = {}
C_AddOns = { GetAddOnMetadata = function(name, field) if name == "MankriksFluffers" and field == "Version" then return "9.9.9" end end }
-- Tabard: black background, white border, a red emblem.
function GetGuildLogoInfo() return 0, 0, 0, 1, 1, 1, 0.8, 0.1, 0.1, "emblem" end
-- What RecipeIds.lua would have loaded; the client knows two of the three.
ADDON_TABLE = { ITEMS = {4238, 11}, SPELLS = {7421}, MADE = {4238, 12} }
C_Item = { GetItemIconByID = function(id) if id == 4238 then return 133639 end end }
function GetSpellTexture(id) return 136244 end
function GetSpellDescription(id) return "Teaches you to enchant." end
function GetItemInfo(id) return "Linen Bag", "link", 1 end
-- Item 12 is not loaded from the server until it has been asked for.
local asked = false
C_Item.RequestLoadItemDataByID = function() asked = true end
C_TooltipInfo = { GetItemByID = function(id)
  if id == 12 and not asked then return { lines = {} } end
  return { lines = { {leftText = "|cffffffffLinen Bag|r"}, {leftText = "6 Slot Bag"}, {leftText = "Bag", rightText = "Cloth"}, {leftText = " "} } }
end }

-- Saved by an earlier version while the client reported no realm.
MankriksFluffersDB = { guilds = {
  ["Test Guild - "] = {name = "Test Guild", realm = "", bank = {tabs = {[7] = {scannedAt = 9, items = {}}}}},
  ["Test Guild - Testrealm"] = {name = "Test Guild", realm = "Testrealm", bank = {tabs = {}}},
} }

ADDON_SOURCE()

local function fire(e, a) handler(nil, e, a) end
fire("ADDON_LOADED", "SomethingElse")
fire("ADDON_LOADED", "MankriksFluffers")
fire("PLAYER_ENTERING_WORLD")
fire("GUILD_ROSTER_UPDATE")           -- sees 2 of 5: switches offline on, asks again
local g = MankriksFluffersDB.guilds["Test Guild - Testrealm"]
assert(g.roster == nil, "must not save a partial roster")
assert(MankriksFluffersDB.addonVersion == "9.9.9", "the addon writes down its own version")
assert(showOffline == true, "should have shown offline members")
fire("GUILD_ROSTER_UPDATE")           -- full list now
assert(#g.roster == 5, "full roster saved")
assert(g.motd == "Raid Thursday. Bring flasks.", "the message of the day is saved with the roster")
assert(showOffline == false, "setting restored")
fire("GUILD_ROSTER_UPDATE")           -- the update caused by restoring: throttled
assert(toggles == 3, "no toggle loop (on for the roster, set again for the professions, off), got " .. toggles)
assert(g.roster[1].name == "Thrall" and g.roster[1].class == "WARRIOR")
assert(g.roster[3].lastOnlineHours == 51 and g.roster[1].lastOnlineHours == nil)
for _, m in ipairs(g.roster) do for _, v in pairs(m) do assert(v ~= "officer secret") end end
assert(g.rosterBy == "Rahn Ken" and g.total == 5)
now = now + 100; members[6] = {"Newbie","Member",3,1,"Mage","Durotar","","",true,0,"MAGE"}
fire("GUILD_ROSTER_UPDATE"); assert(#g.roster == 5, "throttled within 5 minutes")
now = now + 300
fire("GUILD_ROSTER_UPDATE"); fire("GUILD_ROSTER_UPDATE"); fire("GUILD_ROSTER_UPDATE")
assert(#g.roster == 6 and showOffline == false, "picked up the new member later")
-- Everyone's professions come with the roster, from the game's own list.
local gp = g.professions
assert(gp and gp.by == "Rahn Ken" and #gp.listed == 2 and gp.listed[1] == "Alchemy" and gp.listed[2] == "Blacksmithing", "professions the addon records are listed")
assert(#gp.members == 3, "offline members included, Jewelcrafting left out, got " .. #gp.members)
assert(gp.members[2].name == "Jaina" and gp.members[2].profession == "Alchemy" and gp.members[2].skill == 1)
assert(gp.members[3].name == "Cairne" and gp.members[3].skill == 210, "realm suffix dropped")
assert(GetNumGuildTradeSkill() == 3, "headers are collapsed again afterwards")
-- A list that is short of what its headers say is not saved.
gp.at = 1
local saved, why = "unset", nil
tradeLag = true
ADDON_TABLE.scanGuildProfessions(function(n, problem) saved, why = n, problem end)
tradeLag = false
assert(saved == nil and g.professions.at == 1, "a partial profession list is not saved")
assert(why == "Alchemy lists 2, 1 shown", "and says what was short, got " .. tostring(why))
assert(GetNumGuildTradeSkill() == 3 and showOffline == false, "headers collapsed and offline hidden again after a failed read too")
-- The Forever client gives the whole roster with offline members hidden, so the roster scan never
-- shows them: the profession read has to, and has to put it back.
rosterShowsAll = true
local before = toggles
now = now + 400; fire("GUILD_ROSTER_UPDATE")
assert(g.professions.at == now and #g.professions.members == 3, "offline members' professions read without the roster scan's help")
assert(showOffline == false and toggles == before + 2 and GetNumGuildTradeSkill() == 3, "shown for the read, then hidden again")
-- A setting left on from the last session: the client reports it on, the list is still online-only.
showOffline = true; tradeStale = true
now = now + 400; fire("GUILD_ROSTER_UPDATE")
assert(g.professions.at == now and #g.professions.members == 3, "set again even though the client said it was on")
assert(showOffline == true, "and left on, as the player had it")
showOffline = false
rosterShowsAll = false
-- The real game fills the list in a moment after offline members are shown: the read waits for it.
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function runTimers() local due = timers; timers = {}; for _, fn in ipairs(due) do fn() end end
tradeLag = true; g.professions.at = 1
now = now + 400; fire("GUILD_ROSTER_UPDATE"); fire("GUILD_ROSTER_UPDATE")
assert(g.professions.at == 1 and showOffline == true, "still waiting: nothing saved, offline members still shown")
fire("GUILD_TRADESKILL_UPDATE"); assert(g.professions.at == 1, "an update that is still short changes nothing")
tradeLag = false
fire("GUILD_TRADESKILL_UPDATE")
assert(g.professions.at == now and #g.professions.members == 3, "saved once the list is whole")
assert(showOffline == false and GetNumGuildTradeSkill() == 3, "setting restored and headers collapsed once done")
runTimers(); assert(#timers == 0, "the timer stops once the read has ended")
-- A list that never fills in is given up on, and everything is put back.
tradeLag = true; g.professions.at = 1
now = now + 400; fire("GUILD_ROSTER_UPDATE"); fire("GUILD_ROSTER_UPDATE")
runTimers(); assert(showOffline == true and #timers == 1, "looks again once a second")
now = now + 31; runTimers()
assert(g.professions.at == 1 and showOffline == false and #timers == 1 and GetNumGuildTradeSkill() == 3, "gives up after thirty seconds, with one timer left: a later try")
-- That later try saves it once the game has the whole list.
tradeLag = false; now = now + 30; runTimers()
assert(g.professions.at == now and showOffline == false and #timers == 0, "tried again later, and saved")
C_Timer = nil
-- Recipes heard from OneForAll users in the guild.
assert(prefixes.OFAPR, "asks the game for OneForAll's guild messages")
local function enc(n) local d, s = "0123456789abcdefghijklmnopqrstuvwxyz", "" repeat s = d:sub(n % 36 + 1, n % 36 + 1) .. s; n = math.floor(n / 36) until n == 0 return s end
local function ofa(message, sender, channel) handler(nil, "CHAT_MSG_ADDON", "OFAPR", message, channel or "GUILD", sender or "Hamuul-Testrealm") end
ofa("H\tabc123")
ofa("B\tAlchemy\t#2.ab")
ofa("D\tAlchemy\t#1.ab," .. enc(2331) .. "," .. enc(2330))
assert(g.heard == nil, "nothing is saved until every packet has arrived")
ofa("D\tAlchemy\t#1.ab," .. enc(7))    -- the same packet again
ofa("D\tAlchemy\t#2.zz," .. enc(8))    -- another transfer's packet
ofa("D\tAlchemy\t#2.ab," .. enc(1245250))
local heard = g.heard.Hamuul.Alchemy
assert(heard.from == "oneforall" and #heard.recipes == 3 and heard.recipes[1] == 2330 and heard.recipes[3] == 1245250, "a complete list is saved, sorted")
-- A list that does not all arrive in time leaves the saved one alone.
ofa("B\tAlchemy\t#2.cd"); ofa("D\tAlchemy\t#1.cd," .. enc(9)); now = now + 20; ofa("D\tAlchemy\t#2.cd," .. enc(10))
assert(#g.heard.Hamuul.Alchemy.recipes == 3, "an incomplete list is given up on")
-- Not the guild channel, not a guild member, a profession the addon does not record, or the player's own echo: ignored.
ofa("B\tAlchemy\t#0.ef", "Hamuul", "WHISPER")
ofa("B\tAlchemy\t#0.ef", "Stranger")
ofa("D\tJewelcrafting\t" .. enc(5), "Hamuul")
ofa("D\tAlchemy\t" .. enc(5), "Rahn Ken")
assert(#g.heard.Hamuul.Alchemy.recipes == 3 and g.heard.Stranger == nil and g.heard["Rahn Ken"] == nil and g.heard.Hamuul.Jewelcrafting == nil)
-- OneForAll before 6.1 sends no count: its packets are added to the list.
ofa("D\tCooking\t" .. enc(2538) .. "," .. enc(2539), "Jaina"); ofa("D\tCooking\t" .. enc(2540), "Jaina")
assert(#g.heard.Jaina.Cooking.recipes == 3, "old packets add up")
-- The sender's list of professions drops the ones no longer on it; an empty list is a list.
ofa("B\tCooking\t#0.gh"); assert(#g.heard.Hamuul.Cooking.recipes == 0)
ofa("P\tAlchemy"); assert(g.heard.Hamuul.Cooking == nil and g.heard.Hamuul.Alchemy ~= nil, "a dropped profession is forgotten")
-- Someone who has left the guild is forgotten at the next full roster.
g.heard.Gone = { Alchemy = { from = "oneforall", at = 1, recipes = {} } }
now = now + 400; fire("GUILD_ROSTER_UPDATE"); fire("GUILD_ROSTER_UPDATE"); fire("GUILD_ROSTER_UPDATE")
assert(g.heard.Gone == nil and g.heard.Hamuul ~= nil and g.professions.at > 1, "heard lists follow the roster")
fire("GUILDBANKBAGSLOTS_CHANGED")
local tab = g.bank.tabs[2]
assert(tab.name == "Materials" and #tab.items == 2 and tab.items[1].id == 2589 and tab.items[1].name == "Linen Cloth" and tab.items[2].count == 3)
assert(g.bank.money == 1234567 and g.bank.tabCount == 3)
local c = MankriksFluffersDB.characters["Rahn Ken - Testrealm"]
assert(c.professions.Tailoring.skill == 140 and c.professions.Tailoring.max == 150, "level read at login")
-- Nothing was saved for this character before: the button appears and says what is new.
local S = ADDON_TABLE
assert(saveButton and saveButton.shown and S.changes()[1] == "Tailoring: now 140", "button shown for a first reading")
saveButton.scripts.OnClick(saveButton, "RightButton"); assert(not saveButton.shown, "right-click hides it")
fire("SKILL_LINES_CHANGED"); assert(not saveButton.shown, "nothing new: it stays hidden")
assert(c.professions.Staves == nil and c.professions.Cooking == nil, "only professions are kept")
skills[2][4] = 142                    -- two skill-ups since login
fire("TRADE_SKILL_SHOW")              -- a search is hiding part of the list
assert(c.professions.Tailoring.recipes["Linen Bag"] == "enchant:3755" and c.professions.Tailoring.recipes["Bags"] == nil)
assert(c.professions.Tailoring.skill == 142, "window level is newer")
assert(saveButton.shown and table.concat(S.changes(), "; ") == "Enchanting: now 30, 1 new recipe; Tailoring: now 142, 1 new recipe", "a skill-up and a recipe bring it back: " .. table.concat(S.changes(), "; "))
searching = false; fire("TRADE_SKILL_UPDATE")
searching = true; fire("TRADE_SKILL_UPDATE")   -- searching again must not forget recipes
local known = 0; for _ in pairs(c.professions.Tailoring.recipes) do known = known + 1 end
assert(known == 3, "recipes add up across scans, got " .. known)
fire("CRAFT_SHOW")
assert(c.professions.Enchanting.recipes["Runed Copper Rod"] == true and c.professions.Enchanting.skill == 30)
craftLine = nil; fire("CRAFT_SHOW")   -- Beast Training: nothing to save, no error
-- Enchanting is not on the skills page, but a section is collapsed: keep it.
fire("SKILL_LINES_CHANGED"); assert(c.professions.Enchanting ~= nil, "nothing dropped while a section is collapsed")
skills[5][3] = true; skills[6] = {"Cooking", false, false, 12, 0, 0, 75}
fire("SKILL_LINES_CHANGED")
assert(c.professions.Enchanting == nil and c.professions.Cooking.skill == 12, "dropped profession forgotten, new one found")
assert(table.concat(S.changes(), "; ") == "Cooking: now 12; Enchanting dropped; Tailoring: now 142, 3 new recipes", table.concat(S.changes(), "; "))
assert(known == 3 and c.professions.Tailoring.recipes["Linen Cloak"] == "enchant:2387")
-- A record an earlier version saved under a blank realm was folded into the real one.
assert(MankriksFluffersDB.guilds["Test Guild - "] == nil and g.bank.tabs[7].scannedAt == 9, "blank-realm record adopted")
-- The client stops reporting its realm: records stay where they were.
function GetRealmName() return "" end
-- A newer client: no skills page or old windows, a profession book and a full recipe list.
GetNumSkillLines, GetTradeSkillLine, GetCraftDisplaySkillLine = nil, nil, nil
function GetProfessions() return 4, nil, nil, nil, 9 end
function GetProfessionInfo(i) if i == 4 then return "Alchemy", "icon", 60, 75 end return "Cooking", "icon", 13, 75 end
local linked = true
local potions = {
  [2330] = {name = "Minor Healing Potion", learned = true}, [2331] = {name = "Minor Mana Potion", learned = false},
  [2332] = {name = "Minor Rejuvenation Potion", learned = true},
}
C_TradeSkillUI = {
  IsTradeSkillLinked = function() return linked end,
  GetAllRecipeIDs = function() return {2330, 2331, 2332} end,
  GetRecipeInfo = function(id) return potions[id] end,
  GetBaseProfessionInfo = function() return {professionName = "Alchemy", skillLevel = 0, maxSkillLevel = 0} end,
}
fire("SKILL_LINES_CHANGED")
assert(c.professions.Alchemy.skill == 60 and c.professions.Cooking.skill == 13 and c.professions.Tailoring == nil, "profession book read")
fire("TRADE_SKILL_LIST_UPDATE")       -- somebody else's linked profession
assert(next(c.professions.Alchemy.recipes) == nil, "a linked profession is not ours")
linked = false; fire("TRADE_SKILL_LIST_UPDATE")
local alchemy = c.professions.Alchemy
assert(alchemy.recipes["Minor Healing Potion"] == "spell:2330" and alchemy.recipes["Minor Mana Potion"] == nil, "only learned recipes")
assert(alchemy.skill == 60, "a level of 0 from the window is not believed")
potions[2330].name = "Elixir"; C_TradeSkillUI.GetBaseProfessionInfo = function() return {professionName = "Jewelcrafting"} end
fire("TRADE_SKILL_LIST_UPDATE"); assert(alchemy.recipes["Elixir"] == nil, "a profession the character lacks is ignored")
SlashCmdList["MANKRIKSFLUFFERS"]("status"); SlashCmdList["MANKRIKSFLUFFERS"]("scan"); SlashCmdList["MANKRIKSFLUFFERS"]("wat")
SlashCmdList["MANKRIKSFLUFFERS"]("icons")
local icons = MankriksFluffersDB.icons
assert(icons.items[4238] == 133639 and icons.items[11] == nil and icons.spells[7421] == 136244, "icons saved")
assert(icons.tips[4238][1] == "Linen Bag" and icons.tips[4238][3] == "Bag	Cloth" and #icons.tips[4238] == 3, "tooltip saved without colour codes")
assert(icons.quality[4238] == 1 and icons.spellText[7421] == "Teaches you to enchant." and icons.tips[12] == nil)
SlashCmdList["MANKRIKSFLUFFERS"]("icons"); assert(icons.tips[12] ~= nil, "a second run fills in what was loading")
assert(g.tabard.background == "#000000" and g.tabard.border == "#ffffff" and g.tabard.emblem == "#cc1a1a", "tabard colours saved by /gh status")
-- The Forever client gives the channels as 0 to 255.
function GetGuildLogoInfo() return 252, 104, 145, 99, 179, 0, 55, 103, 0, "Emblem_101_15_TU_U", 101 end
function GetGuildTabardFiles() return 1, 2, 180499, 180498, 5, 6 end
C_GuildInfo = { GetGuildTabardInfo = function() return { emblemStyle = 101, emblemFileID = 180499, backgroundColor = {} } end }
SlashCmdList["MANKRIKSFLUFFERS"]("status")
assert(g.tabard.background == "#fc6891" and g.tabard.border == "#63b300" and g.tabard.emblem == "#376700", "tabard colours given as 0 to 255")
assert(g.tabard.emblemFile == "Emblem_101_15_TU_U" and g.tabard.emblemIndex == 101 and g.tabard.files[3] == 180499, "which emblem it is")
assert(g.tabard.info.emblemStyle == 101 and g.tabard.info.backgroundColor == nil, "newer tabard description, plain values only")
local reloads = 0; function ReloadUI() reloads = reloads + 1 end
SlashCmdList["MANKRIKSFLUFFERS"]("sync"); assert(reloads == 1, "/gh sync reloads the interface")
-- The button does the same, remembers where it was dragged, and says what to do next after the reload.
saveButton.scripts.OnClick(saveButton, "LeftButton"); assert(reloads == 2 and MankriksFluffersDB.savedAt == now, "left-click saves")
saveButton.scripts.OnDragStop(saveButton); assert(MankriksFluffersDB.button.x == 10 and MankriksFluffersDB.button.point == "TOP")
fire("PLAYER_ENTERING_WORLD"); assert(MankriksFluffersDB.savedAt == nil, "the note after saving is said once")
SlashCmdList["MANKRIKSFLUFFERS"]("button"); assert(MankriksFluffersDB.noButton and not saveButton.shown, "/gh button turns it off")
S.professionChanged("Alchemy", {level = 61}); assert(not saveButton.shown, "off means off")
SlashCmdList["MANKRIKSFLUFFERS"]("button"); assert(not MankriksFluffersDB.noButton and saveButton.shown, "and back on, with changes waiting")
assert(MankriksFluffersDB.characters["Rahn Ken - "] == nil and MankriksFluffersDB.guilds["Test Guild - "] == nil, "blank realm made no new records")
-- Raid night. The realm is back; a party of three, then a raid.
function GetRealmName() return "Testrealm" end
local R = ADDON_TABLE.raid
local bad, why = R.parse("hello"); assert(bad == nil and why:find("not a roster string"))
assert(R.parse("MF1~7~Cut~Thrall=T") == nil, "a cut-off string is refused")
local parsed = R.parse(" MF1~7~Barrow Deeps~Rahn Ken=T1~Hamuul=H1~Jaina=D2~Pug-Otherrealm=D2 ")
assert(parsed.id == 7 and parsed.title == "Barrow Deeps" and #parsed.members == 4)
assert(parsed.members[2].role == "healer" and parsed.members[3].group == 2)
local party, raid, invited, converted, moves = {"Hamuul"}, nil, {}, 0, {}
local names = {player = {"Rahn", "Ken"}}
function UnitName(unit)
  if names[unit] then return names[unit][1], names[unit][2] end
  local i = tonumber(unit:match("^party(%d)$")); return i and party[i] or nil
end
function IsInRaid() return raid ~= nil end
function GetNumGroupMembers() return raid and #raid or (#party + 1) end
function GetRaidRosterInfo(i) local m = raid[i]; if m then return m[1], 0, m[2], 60, "Class", m[3] end end
function InviteUnit(name) invited[#invited + 1] = name end
function ConvertToRaid() converted = converted + 1 end
function UnitIsGroupLeader() return true end
function SetRaidSubgroup(i, to) moves[#moves + 1] = "set " .. raid[i][1] .. " " .. to; raid[i][2] = to end
function SwapRaidSubgroup(i, j) moves[#moves + 1] = "swap " .. raid[i][1] .. " " .. raid[j][1]; raid[i][2], raid[j][2] = raid[j][2], raid[i][2] end
local slash = SlashCmdList["MANKRIKSFLUFFERS"]
slash("raid invite")                  -- nothing loaded: says so, invites nobody
assert(#invited == 0)
slash("raid MF1~7~Barrow Deeps~Rahn Ken=T1~Hamuul=H1~Jaina=D2~Pug-Otherrealm=D2")
assert(g.raid.id == 7 and g.raid.title == "Barrow Deeps", "roster kept in the guild record, capitals intact")
assert(g.raids[7].seen["Rahn Ken"] and g.raids[7].seen["Hamuul"] and not g.raids[7].seen["Jaina"], "who is here is noted on load")
local missing, extra = R.compare()
assert(#missing == 2 and missing[1] == "Jaina" and #extra == 0)
slash("raid invite")
assert(#invited == 2 and invited[1] == "Jaina" and invited[2] == "Pug-Otherrealm" and converted == 0, "invites the missing, not those here or me")
slash("raid groups"); assert(#moves == 0, "no moving outside a raid")
-- Six on the roster and alone: a party's worth of invites, then the rest once it is a raid.
party, invited = {}, {}
slash("raid MF1~8~Big~Rahn Ken=T1~A=D1~B=D1~C=D1~D=D1~E=D2")
slash("raid invite"); assert(#invited == 4 and converted == 0, "alone: four invites, no raid yet")
party, invited = {"A"}, {}
slash("raid invite"); assert(converted == 1 and #invited == 4, "with one joined: made a raid, invited the rest")
-- In a raid: Jaina is in the wrong group, and group 1 is full of people who belong there or nowhere.
slash("raid MF1~7~Barrow Deeps~Rahn Ken=T1~Hamuul=H1~Jaina=D2~Pug-Otherrealm=D2")
raid = { {"Rahn Ken", 2}, {"Hamuul-Testrealm", 1}, {"Jaina", 1}, {"Stranger", 1}, {"S2", 1}, {"S3", 1}, {"S4", 1} }
fire("GROUP_ROSTER_UPDATE")
assert(g.raids[7].seen["Jaina"] and g.raids[7].seen["Stranger"] and g.raids[7].at == now, "raid members noted as they join")
-- The panel: who is here, who is in the wrong group, who is not here, and who is extra.
local panel = R.panel()
assert(#panel.groups == 2 and panel.groups[1].number == 1 and panel.here == 3 and panel.total == 4)
assert(panel.groups[1].players[1].name == "Rahn Ken" and panel.groups[1].players[1].state == "moved" and panel.groups[1].players[1].now == 2)
assert(panel.groups[1].players[2].state == "here", "a realm suffix does not hide someone who is here")
assert(panel.groups[2].players[1].state == "moved" and panel.groups[2].players[2].state == "absent")
assert(table.concat(panel.extra, ",") == "Stranger,S2,S3,S4", "extras: " .. table.concat(panel.extra, ","))
assert(R.lineText(panel.groups[1].players[1]) == "Rahn Ken (g2)" and R.lineText(panel.groups[2].players[2]) == "Pug-Otherrealm")
-- Classes, for the colour of a name: the guild roster knows Hamuul and Jaina; a guest who is not here has none.
assert(panel.groups[1].players[2].class == "DRUID" and panel.groups[2].players[1].class == "MAGE" and panel.groups[2].players[2].class == nil)
assert(R.classColor("MAGE") == 0.25 and R.classColor(nil) == 1 and R.classColor("NONSENSE") == 1)
RAID_CLASS_COLORS = { MAGE = { r = 0.1, g = 0.2, b = 0.3 } }
assert(R.classColor("MAGE") == 0.1 and R.classColor("DRUID") == 1, "the game's own colours come first")
RAID_CLASS_COLORS = nil
-- Groups: the first press only lists the moves; the second makes them.
local plan = R.plan()
assert(#plan == 1 and plan.stuck == 0 and R.planLines(plan)[1] == "Rahn Ken: group 2 to group 1, changing places with Jaina", R.planLines(plan)[1])
slash("raid groups"); assert(#moves == 0 and R.preview and #R.preview == 1, "the first press moves nobody")
assert(R.previewText():find("Rahn Ken: group 2 to group 1", 1, true))
-- Someone moves before the second press: the list is stale, so it is listed again, not acted on.
raid[4][2] = 3; fire("GROUP_ROSTER_UPDATE")
assert(R.preview and #moves == 0, "a change that leaves the plan as it was keeps it")
raid[3][2] = 3; fire("GROUP_ROSTER_UPDATE")
assert(R.preview == nil, "a plan the raid no longer calls for is dropped")
raid[3][2] = 1
slash("raid groups"); assert(#moves == 0, "listed again after the change")
function UnitIsGroupLeader() return false end
slash("raid groups"); assert(#moves == 0, "only the leader or an assistant makes the moves")
function UnitIsGroupLeader() return true end
slash("raid groups")
assert(moves[1] == "swap Rahn Ken Jaina" and #moves == 1, "full group entered by swapping: " .. table.concat(moves, "; "))
assert(raid[1][2] == 1 and raid[3][2] == 2 and R.preview == nil)
slash("raid groups"); slash("raid groups"); assert(#moves == 1, "with everyone in place, pressing again moves nobody")
assert(R.panel().groups[1].players[1].state == "here")
missing, extra = R.compare()
assert(#missing == 1 and missing[1] == "Pug-Otherrealm" and #extra == 4, "missing and extras")
assert(R.summary() == "Barrow Deeps: 4 players, 3 here.")
-- A press on a grey name invites that player; a right press opens a whisper to them.
invited = {}
local told
function ChatFrame_SendTell(name) told = name end
R.inviteOne("Pug-Otherrealm"); R.inviteOne("Rahn Ken"); R.whisper("Pug-Otherrealm")
assert(#invited == 1 and invited[1] == "Pug-Otherrealm" and told == "Pug-Otherrealm", "one invite, never myself")
slash("raid")                         -- no window on this fake client: says so, no error

-- A 40-player raid in which everyone stands one group along from where they were picked:
-- every group is full, so the only way in is to change places, and nobody is moved twice
-- more than they need to be. The plan is checked by carrying it out.
do
  local parts, keep = {"MF1", "9", "Forty"}, raid
  raid = {}
  for i = 1, 40 do
    local picked = math.floor((i - 1) / 5) + 1
    parts[#parts + 1] = "P" .. i .. "=D" .. picked
    raid[i] = {"P" .. i, picked % 8 + 1}
  end
  slash("raid " .. table.concat(parts, "~"))
  local p = R.panel()
  assert(#p.groups == 8 and p.here == 40 and #p.extra == 0 and p.groups[8].players[5].state == "moved")
  local forty = R.plan()
  assert(forty.stuck == 0 and #forty > 0 and #forty <= 40, "plans " .. #forty .. " moves, " .. forty.stuck .. " stuck")
  assert(R.previewText() == "", "nothing is listed until Groups is pressed")
  moves = {}
  slash("raid groups"); assert(#moves == 0 and #R.preview == #forty)
  assert(R.previewText():find("and " .. (#forty - 10) .. " more", 1, true), "a long list is cut short in the window")
  slash("raid groups"); assert(#moves == #forty)
  for i = 1, 40 do assert(raid[i][2] == math.floor((i - 1) / 5) + 1, "P" .. i .. " ended in group " .. raid[i][2]) end
  local count = {}
  for i = 1, 40 do count[raid[i][2]] = (count[raid[i][2]] or 0) + 1 end
  for group = 1, 8 do assert(count[group] == 5) end
  assert(#R.plan() == 0 and R.plan().stuck == 0)
  -- A full group of strangers cannot be entered: said, not looped on.
  raid = { {"P1", 2}, {"X1", 1}, {"X2", 1}, {"X3", 1}, {"X4", 1}, {"P2", 1} }
  for i = 3, 5 do raid[#raid + 1] = {"P" .. i, 1} end
  -- Group 1 holds X1-X4 and P2-P5, more than five on this fake; P1 changes places with a stranger.
  local squeezed = R.plan()
  assert(#squeezed == 1 and squeezed[1].with == "X1" and squeezed.stuck == 0)
  raid = { {"P1", 2}, {"P2", 1}, {"P3", 1}, {"P4", 1}, {"P5", 1}, {"P6", 1} }
  local full = R.plan()
  assert(#full == 1 and full[1].name == "P1" and full[1].with == "P6", "P6 belongs in group 2, so the two change places")
  raid = keep
  slash("raid MF1~7~Barrow Deeps~Rahn Ken=T1~Hamuul=H1~Jaina=D2~Pug-Otherrealm=D2")
end

-- The demo: a made-up raid to look at alone. Every state shows, Groups lists and "makes"
-- its moves on the made-up raid only, and nothing real is invited, moved or noted.
do
  local keep = raid
  raid = nil
  moves, invited = {}, {}
  local before = g.raids[7].at
  slash("raid demo")
  local p = R.panel()
  local states = {here = 0, moved = 0, absent = 0}
  for _, group in ipairs(p.groups) do for _, player in ipairs(group.players) do states[player.state] = states[player.state] + 1 end end
  assert(#p.groups == 8 and states.here == 28 and states.moved == 6 and states.absent == 6 and #p.extra == 2, states.here .. " here, " .. states.moved .. " moved, " .. states.absent .. " absent")
  assert(R.summary() == "Demo raid (made up): 40 players, 34 here.")
  slash("raid invite"); R.inviteOne("Corvane"); R.whisper("Corvane")
  slash("raid groups"); assert(R.preview and #R.preview > 0)
  slash("raid groups")
  local after = R.panel()
  for _, group in ipairs(after.groups) do for _, player in ipairs(group.players) do assert(player.state ~= "moved", player.name .. " is still in the wrong group") end end
  assert(#moves == 0 and #invited == 0, "the demo touches nothing real")
  fire("GROUP_ROSTER_UPDATE"); assert(g.raids[7].at == before and g.raids[0] == nil, "the demo notes nobody as having come")
  slash("raid clear")
  assert(g.raid.id == 7 and R.panel().total == 4, "ending the demo brings the loaded roster back")
  raid = keep
end

-- The window itself, on a stand-in client where every frame takes any call: drawing a
-- roster must not fail, and the lines must carry what the panel says.
do
  local keep, made = CreateFrame, {}
  local function widget(kind)
    local w = { kind = kind, scripts = {}, shown = true }
    return setmetatable(w, { __index = function(_, method)
      if method == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
      if method == "SetText" then return function(self, text) self.value = text end end
      if method == "GetText" then return function(self) return self.value or "" end end
      if method == "SetTextColor" then return function(self, r, gr, b) self.color = {r, gr, b} end end
      if method == "SetHeight" then return function(self, h) self.height = h end end
      if method == "Show" then return function(self) self.shown = true end end
      if method == "Hide" then return function(self) self.shown = false end end
      if method == "IsShown" then return function(self) return self.shown end end
      if method == "CreateFontString" then return function() return widget("FontString") end end
      if method == "CreateTexture" then return function() return widget("Texture") end end
      if method == "SetTexCoord" then return function(self, l, r, t, b) self.coords = {l, r, t, b} end end
      if method == "SetTexture" then return function(self, path) self.texture = path end end
      if method == "SetColorTexture" then return function(self, r, gr, b, a) self.fill = {r, gr, b, a} end end
      if method:sub(1, 3) == "Get" then return function() return 0 end end
      return function() end
    end })
  end
  function CreateFrame(kind, name) local w = widget(kind); w.name = name; made[#made + 1] = w; return w end
  GameTooltip = widget("Tooltip")
  raid[3][2] = 1; raid[1][2] = 2; raid[1][3] = "WARRIOR"
  UISpecialFrames = {}
  slash("raid")
  local f
  for _, w in ipairs(made) do if w.name == "MankriksFluffersRaid" then f = w end end
  assert(f, "the window was made")
  -- It is a tab of the addon's one window, which Escape closes.
  assert(made[1].name == "MankriksFluffersWindow" and UISpecialFrames[1] == "MankriksFluffersWindow" and S.tabs.showing("raid"), "the Raid tab of the one window")
  assert(f.status.value == "Barrow Deeps: 4 players, 3 here.")
  assert(#f.headings == 2 and f.headings[2].text.value == "Group 2" and #f.lines == 4)
  assert(f.lines[1].text.value == "Rahn Ken (g2)" and f.lines[1].background.shown and f.lines[1].background.fill[2] == 0.65, "amber behind the wrong group")
  assert(f.lines[1].text.color[1] == 0.78 and f.lines[1].icon.texture:find("UI-LFG-ICON-ROLES", 1, true) and f.lines[1].icon.coords[1] == 0 and f.lines[1].icon.coords[3] == 67 / 256, "a warrior's colour from the raid, the tank's part of the role picture")
  assert(f.lines[2].text.value == "Hamuul" and f.lines[2].background.shown == false and f.lines[2].text.color[2] == 0.49, "nothing behind someone in place; a druid's colour from the guild roster")
  assert(f.lines[2].icon.coords[3] == 0 and f.lines[3].icon.coords[3] == 67 / 256 and f.lines[3].icon.coords[1] == 67 / 256, "healer top right of the four, damage under it")
  function GetTexCoordsForRole(role) return role == "TANK" and 0.5 or 0.6, 0.7, 0.8, 0.9 end
  assert(R.roleCoords("tank") == 0.5 and R.roleCoords("damage") == 0.6, "the game's own places come first when it gives them")
  GetTexCoordsForRole = nil
  assert(f.lines[4].text.value == "Pug-Otherrealm" and f.lines[4].background.fill[1] == 0.5 and f.lines[4].text.color[1] == 1, "grey behind someone not here; white for an unknown class")
  assert(f.extra.value == "Here but not on the roster: Stranger, S2, S3, S4" and f.moves.shown == false)
  assert(f.groups.value == "Groups")
  local small = f.height
  -- A right press on someone not here invites them; on someone who is here, nothing. With shift it whispers.
  invited = {}
  f.lines[4].scripts.OnClick(f.lines[4], "RightButton"); f.lines[2].scripts.OnClick(f.lines[2], "RightButton")
  assert(#invited == 1 and invited[1] == "Pug-Otherrealm")
  local shift = true
  function IsShiftKeyDown() return shift end
  told = nil; f.lines[4].scripts.OnClick(f.lines[4], "RightButton"); assert(told == "Pug-Otherrealm" and #invited == 1)
  shift = false
  f.lines[1].scripts.OnEnter(f.lines[1]); f.lines[1].scripts.OnLeave(f.lines[1])
  -- Groups in the window: lists the moves there, the button turns to Move, and Move makes them.
  moves = {}
  f.groups.scripts.OnClick(f.groups)
  assert(#moves == 0 and f.groups.value == "Move" and f.moves.shown and f.moves.value:find("Rahn Ken: group 2 to group 1", 1, true))
  assert(f.height > small, "the window grows to show the moves")
  f.groups.scripts.OnClick(f.groups)
  assert(#moves == 1 and f.groups.value == "Groups" and f.moves.shown == false and f.lines[1].text.value == "Rahn Ken" and f.lines[1].background.shown == false)
  -- Changing the plan in the window. Everyone is in place: Rahn Ken and Hamuul in 1, Jaina in 2.
  -- A press picks a player up (marked, and the hint says so); a second press on them puts them down.
  moves = {}
  f.lines[1].scripts.OnClick(f.lines[1], "LeftButton")
  assert(R.held() == "Rahn Ken" and f.lines[1].mark.shown and f.hint.value:find("Moving Rahn Ken", 1, true))
  assert(f.headings[2].text.value == "Group 2  (move here)" and f.headings[1].text.value == "Group 1  (move here)")
  f.lines[1].scripts.OnClick(f.lines[1], "LeftButton")
  assert(R.held() == nil and f.lines[1].mark.shown == false and #moves == 0 and f.headings[2].text.value == "Group 2")
  -- Picked up, then a press on a player in another group: the two change places, in the plan and in the raid.
  f.lines[1].scripts.OnClick(f.lines[1], "LeftButton"); f.lines[3].scripts.OnClick(f.lines[3], "LeftButton")
  assert(R.held() == nil and g.raid.members[1].group == 2 and g.raid.members[3].group == 1, "the plan has them changed over")
  assert(#moves == 2 and raid[1][2] == 2 and raid[3][2] == 1, "and so does the raid: " .. table.concat(moves, "; "))
  assert(R.panel().groups[1].players[2].name == "Jaina" and R.panel().groups[1].players[2].state == "here" and #R.plan() == 0, "nobody is left in the wrong group")
  -- Picked up, then a press on a group's name: moved into it.
  for i, line in ipairs(f.lines) do if line.player.name == "Jaina" then line.scripts.OnClick(line, "LeftButton") end end
  f.headings[2].scripts.OnClick(f.headings[2])
  assert(R.held() == nil and g.raid.members[3].group == 2 and raid[3][2] == 2 and #moves == 3)
  -- Someone not here can be moved in the plan too; nothing is done in the raid.
  R.press("Pug-Otherrealm", "LeftButton"); R.pressGroup(1)
  assert(g.raid.members[4].group == 1 and #moves == 3 and R.held() == nil)
  -- A full group is not moved into; the player stays held, to press someone in it instead.
  slash("raid MF1~8~Big~Rahn Ken=T1~A=D1~B=D1~C=D1~D=D1~E=D2")
  R.press("E", "LeftButton"); R.pressGroup(1)
  assert(g.raid.members[6].group == 2 and R.held() == "E", "group 1 is full")
  R.press("A", "LeftButton")
  assert(g.raid.members[6].group == 1 and g.raid.members[2].group == 2 and R.held() == nil)
  -- Someone who is not the leader changes the plan only.
  function UnitIsGroupLeader() return false end
  slash("raid MF1~7~Barrow Deeps~Rahn Ken=T1~Hamuul=H1~Jaina=D2~Pug-Otherrealm=D2")
  raid[1][2] = 1; raid[3][2] = 2; moves = {}
  R.swap("Rahn Ken", "Jaina")
  assert(#moves == 0 and g.raid.members[1].group == 2 and R.panel().groups[2].players[1].name == "Rahn Ken" and R.panel().groups[2].players[1].state == "moved")
  function UnitIsGroupLeader() return true end
  R.swap("Rahn Ken", "Jaina")
  -- In the demo, moving touches only the made-up raid.
  slash("raid demo"); moves = {}
  R.press("Aldwin", "LeftButton"); R.press("Fennick", "LeftButton")
  local d = R.panel()
  assert(d.groups[2].players[1].name == "Fennick" or d.groups[1].players[1].name == "Bramble")
  assert(#moves == 0 and #R.plan() == 6, "the two tanks changed places; the six still out of place are as they were")
  slash("raid clear")
  -- Clearing empties the panel.
  slash("raid clear")
  assert(f.lines[1].shown == false and f.headings[1].shown == false and f.status.value == "No roster loaded.")
  slash("raid MF1~7~Barrow Deeps~Rahn Ken=T1~Hamuul=H1~Jaina=D2~Pug-Otherrealm=D2")
  CreateFrame = keep
end
slash("raid clear"); assert(g.raid == nil and g.raids[7] ~= nil, "clearing keeps who came")

-- Guild sharing between copies of the addon (Share.lua).
local sent, due = {}, {}
C_Timer = { After = function(_, fn) due[#due + 1] = fn end }
local function run() local n = 0 while #due > 0 and n < 500 do local d = due; due = {}; for _, fn in ipairs(d) do fn() end n = n + 1 end end
local throttle = 0
C_ChatInfo.SendAddonMessage = function(prefix, text, channel)
  if throttle > 0 then throttle = throttle - 1; return 3 end
  sent[#sent + 1] = text; assert(prefix == "MFGH1" and channel == "GUILD" and #text <= 255, "guild channel, own prefix, short enough"); return 0
end
local function sentLike(pattern) for _, text in ipairs(sent) do if text:match(pattern) then return text end end end
local function gh(message, sender) handler(nil, "CHAT_MSG_ADDON", "MFGH1", message, "GUILD", sender or "Hamuul-Testrealm") end
local function sumOf(ids) local s = 0 for _, id in ipairs(ids) do s = (s * 31 + id) % 2147483647 end return s end
c.professions.Cooking.recipes = { ["Linen Bag"] = "spell:3755", ["Bolt of Linen Cloth"] = "spell:2963", ["Odd One"] = "item:4238", ["No Id"] = true }
c.professions.Cooking.scannedAt = now
-- After login it says hello, what this character has, and which professions that is.
fire("PLAYER_ENTERING_WORLD"); assert(prefixes.MFGH1 and #sent == 0, "listens at once, speaks later"); run()
assert(sent[1] == "H\t9.9.9", "hello first, with its version")
local mineSum = sumOf({2963, 3755, 100004238})
assert(sentLike("^S\tCooking\t13\t75\t3\t" .. mineSum .. "\t" .. now .. "$"), "a summary: level, count of recipes with an id, checksum, when read")
assert(sent[#sent]:match("^P\t") and sent[#sent]:find("Cooking", 1, true), "then the professions it has")
-- Asked for the list, it sends it once however many ask.
sent = {}; gh("W\tRahn Ken\tCooking"); gh("W\tRahn Ken\tCooking", "Cairne"); gh("W\tHamuul\tCooking", "Cairne"); run()
assert(#sent == 2 and sent[1]:match("^B\tCooking\t1\t%w+\t13\t75\t" .. now .. "$"), "one list for two requests, none for somebody else's")
assert(sent[2]:match("^D\tCooking\t1\t%w+\t" .. enc(2963) .. "," .. enc(3755) .. ",i" .. enc(4238) .. "$"), "ids in base 36, an item marked")
-- A long list goes out in packets that fit a message.
local long = {}; for i = 1, 300 do long["R" .. i] = "spell:" .. (1245000 + i) end
c.professions.Cooking.recipes = long; now = now + 61; sent = {}; gh("W\tRahn Ken\tCooking"); run()
local packets = tonumber(sent[1]:match("^B\tCooking\t(%d+)")); assert(packets > 1 and #sent == packets + 1, "several packets")
-- A throttled message is tried again; in combat nothing is sent.
now = now + 61; sent = {}; throttle = 2; gh("W\tRahn Ken\tCooking"); run(); assert(#sent == packets + 1, "throttled messages are retried")
now = now + 61; sent = {}; local fighting = true; function InCombatLockdown() return fighting end
gh("W\tRahn Ken\tCooking"); for _ = 1, 3 do local d = due; due = {}; for _, fn in ipairs(d) do fn() end end
assert(#sent == 0, "silent in combat"); fighting = false; run(); assert(#sent == packets + 1, "and sent after it")
-- Hearing a guildmate's summary: asks for the list when it differs from what is held.
local theirs = sumOf({2330, 2331, 100000118})
sent = {}; g.heard.Hamuul.Alchemy = nil
gh("S\tAlchemy\t300\t300\t3\t" .. theirs .. "\t" .. (now - 50)); run()
assert(#sent == 1 and sent[1] == "W\tHamuul\tAlchemy", "asks for a list it does not hold")
gh("B\tAlchemy\t2\tq1\t300\t300\t" .. (now - 50)); gh("D\tAlchemy\t2\tq1\ti" .. enc(118)); assert(g.heard.Hamuul.Alchemy == nil, "not until it is whole")
gh("D\tAlchemy\t1\tq1\t" .. enc(2331) .. "," .. enc(2330))
local got = g.heard.Hamuul.Alchemy
assert(got.from == "guildhall" and got.skill == 300 and got.max == 300 and got.at == now - 50 and got.heard == now, "saved with its level and when it was read")
assert(#got.recipes == 2 and got.recipes[1] == 2330 and #got.items == 1 and got.items[1] == 118 and got.sum == theirs, "spells and items apart, same checksum as the sender's")
-- The same list again is not asked for; only its level is taken.
sent = {}; gh("S\tAlchemy\t305\t315\t3\t" .. theirs .. "\t" .. now); run()
assert(#sent == 0 and g.heard.Hamuul.Alchemy.skill == 305 and g.heard.Hamuul.Alchemy.at == now, "a known list costs one short message")
-- Somebody else already asked: no second request. A profession with no recipes needs no list.
gh("W\tJaina\tCooking", "Cairne"); gh("S\tCooking\t50\t75\t4\t99\t" .. now, "Jaina"); gh("S\tMining\t120\t150\t0\t0\t" .. now, "Jaina"); run()
assert(#sent == 0 and g.heard.Jaina.Mining.skill == 120 and #g.heard.Jaina.Mining.recipes == 0, "one request serves everyone; a level alone is saved")
-- OneForAll's list does not replace this addon's; the professions message drops only this addon's.
ofa("B\tAlchemy\t#0.zz"); assert(#g.heard.Hamuul.Alchemy.recipes == 2, "kept over OneForAll's")
gh("P\tMining", "Jaina"); assert(g.heard.Jaina.Mining and g.heard.Jaina.Cooking and g.heard.Jaina.Cooking.from == "oneforall", "OneForAll's list is not this addon's to drop")
gh("P\t", "Jaina"); assert(g.heard.Jaina.Mining == nil, "a dropped profession is forgotten")
-- A list that stalls is given up on. Strangers, whispers and its own echo are ignored.
gh("B\tAlchemy\t2\tq2\t1\t1\t1"); gh("D\tAlchemy\t1\tq2\t" .. enc(5)); now = now + 11; gh("D\tAlchemy\t2\tq2\t" .. enc(6))
assert(#g.heard.Hamuul.Alchemy.recipes == 2, "a stalled list changes nothing")
gh("S\tMining\t1\t1\t0\t0\t1", "Stranger"); gh("S\tMining\t1\t1\t0\t0\t1", "Rahn Ken"); handler(nil, "CHAT_MSG_ADDON", "MFGH1", "S\tMining\t1\t1\t0\t0\t1", "WHISPER", "Hamuul")
assert(g.heard.Stranger == nil and g.heard["Rahn Ken"] == nil and g.heard.Hamuul.Mining == nil)
-- A newcomer's hello is answered with summaries, but not twice in a minute.
now = now + 61; sent = {}; gh("H\t10.0.1", "Cairne"); gh("H\t0.1.0", "Jaina"); run(); assert(sentLike("^S\tCooking") and sentLike("^P\t"), "answers a hello")
sent = {}; gh("H\t0.8.0", "Cairne"); run(); assert(#sent == 0, "not again so soon")
-- A new recipe or level is told to the guild.
now = now + 5; sent = {}; S.shareChanged(); S.shareChanged(); run(); assert(sentLike("^S\tCooking") and not sentLike("^H"), "a change sends new summaries")
-- /gh who finds a maker by part of a recipe's name, from what was heard and what this character knows.
function GetSpellInfo(id) return ({ [2330] = "Minor Healing Potion", [2331] = "Minor Mana Potion" })[id] end
function GetItemInfo(id) return id == 118 and "Minor Healing Draught" or nil end
local chat = {}; local realPrint = print; function print(...) chat[#chat + 1] = table.concat({...}, " ") end
slash("who healing")
assert(#chat == 2 and chat[1]:find("Minor Healing Draught: Hamuul (Alchemy 305, online).", 1, true) and chat[2]:find("Minor Healing Potion: Hamuul", 1, true), "who can make it: " .. table.concat(chat, " | "))
chat = {}; slash("who r12"); assert(chat[1]:find("Rahn Ken (Cooking 13", 1, true), "this character's own recipes count")
chat = {}; slash("who zz"); assert(#chat == 1 and chat[1]:find("/gh who", 1, true), "too short a search is refused")
-- Switched off, nothing at all is sent, but it still hears; on again, it says what it has.
chat = {}; slash("share off"); assert(MankriksFluffersDB.share == false and chat[1]:find("off", 1, true))
now = now + 120; sent = {}; gh("H\t0.8.0", "Cairne"); gh("W\tRahn Ken\tCooking"); gh("S\tCooking\t60\t75\t4\t98\t" .. now, "Hamuul"); S.shareChanged(); run()
gh("S\tMining\t130\t150\t0\t0\t" .. now, "Jaina")
assert(#sent == 0 and g.heard.Jaina.Mining.skill == 130, "off: silent, still listening")
slash("share on"); run(); assert(MankriksFluffersDB.share == nil and sentLike("^S\tCooking"), "on again")
chat = {}; slash("status"); print = realPrint
local said = table.concat(chat, " | "); assert(said:find("a guildmate has version 10.0.1 of this addon; yours is 9.9.9", 1, true) and said:find("with this addon", 1, true) and said:find("seen arriving there", 1, true), "status mentions a newer version: " .. said)
C_Timer = nil
-- What happened this session is kept for the window, newest last.
local did = {}; for _, line in ipairs(S.activity) do did[#did + 1] = line.text end; did = table.concat(did, " | ")
for _, expected in ipairs({ "Roster saved: ", "Guild professions saved: 3 entries in 2 professions", "Waiting up to 30 seconds", "Trying again in 30 seconds", "OneForAll: heard Hamuul's Alchemy, 3 recipes.", "Sharing: telling the guild about Alchemy, Cooking.", "Sharing: asking Hamuul for the Alchemy list (3 recipes).", "Sharing: saved Hamuul's Alchemy 300, 3 recipes.", "the game is throttling", "in combat, holding", "Cairne is online with the addon (version 10.0.1)" }) do
  assert(did:find(expected, 1, true), "activity mentions: " .. expected)
end
assert(#S.activity <= 200 and type(S.statusText()[1]) == "string", "a bounded log, and the status as lines")
-- The window, on a stand-in client that takes any call: it builds, fills in and stays current.
local function widget()
  local w = { shown = false, texts = {}, scripts = {} }
  return setmetatable(w, { __index = function(_, method)
    if method == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
    if method == "SetText" then return function(self, t) self.said = t end end
    if method == "Show" then return function(self) self.shown = true end end
    if method == "IsShown" then return function(self) return self.shown end end
    if method == "GetStringHeight" then return function() return 100 end end
    if method == "CreateFontString" then return function() return widget() end end
    if method == "CreateTexture" then return function() return widget() end end
    return function() end
  end })
end
local made = {}; local realCreate = CreateFrame
CreateFrame = function(kind, name) local w = widget(); made[#made + 1] = { kind, name, w }; return w end
UISpecialFrames = {}
assert(S.showWindow() == true, "the window opens")
local win = made[1][3]
assert(made[1][2] == "MankriksFluffersProfessions" and S.tabs.showing("professions"), "the Professions tab of the window the Raid tab made")
assert(S.statusShown():find("|r\n  [^\n]*roster saved") and S.statusShown():find("\n\n|c%x+This character|r\n"), "set out under headings")
local printed = {}; local realPrint = print; function print(...) printed[#printed + 1] = table.concat({...}, " ") end
slash("status chat"); print = realPrint
assert(#printed > 3 and not table.concat(printed, "\n"):find("## ", 1, true), "chat gets the lines without the headings")
assert(win.status.said:find("roster saved", 1, true) and win.activity.said:find("Sharing:", 1, true), "shows what is saved and what has happened")
S.log("Something new."); assert(win.activity.said:find("Something new.", 1, true), "a new line of activity shows at once")
win.scripts.OnUpdate(win, 1.5); assert(win.status.said:find("roster saved", 1, true), "kept current while open")
local before = #made; slash("status"); assert(#made == before, "/gh status reuses the window")
CreateFrame = realCreate

-- Loot (Loot.lua): master loot run like Need and Greed. The looter's copy runs timed rolls,
-- one item at a time, and hands out; the raid's other copies show the drops and roll.
do
  local L = S.loot
  local function link(id, name, colour) return "|c" .. (colour or "ffa335ee") .. "|Hitem:" .. id .. ":0:0|h[" .. name .. "]|h|r" end
  local corpse = {
    [1] = link(100, "Blade of Tests"), [2] = link(101, "Broken Fang", "ff9d9d9d"), [3] = link(102, "Ring of Checks", "ff0070dd"),
    [4] = link(103, "Reserved Robe"), [5] = link(104, "Recipe: Minor Healing Potion", "ff1eff00"), [6] = link(105, "Guild Mount"),
  }
  local qualities = { [100] = 4, [101] = 0, [102] = 3, [103] = 4, [104] = 2, [105] = 4 }
  function GetNumLootItems() return 6 end
  function GetLootSlotLink(slot) return corpse[slot] end
  function GetLootThreshold() return 2 end
  function GetItemInfo(item)
    local id = tonumber(tostring(item):match("item:(%d+)")) or item
    if id == 104 then return "x", item, 2, 1, 1, "Recipe", "Alchemy", 1, "", 1, 1, 9 end
    if id == 118 then return "Minor Healing Draught" end
    return "x", item, qualities[id], 1, 1, "Armor", "Cloth", 1, "", 1, 1, 4
  end
  -- The raid: this player is the master looter; Thrall is offline.
  local looterIs = "Rahn Ken"
  local raiders = { {"Rahn Ken", true}, {"Hamuul", true}, {"Jaina", true}, {"Cairne Bloodhoof", true}, {"Thrall", false} }
  function IsInRaid() return true end
  function GetNumGroupMembers() return #raiders end
  function GetRaidRosterInfo(i) local r = raiders[i]; if r then return r[1], 0, 1, 60, "Class", "CLASS", "Zone", r[2], false, "NONE", r[1] == looterIs end end
  function UnitIsGroupLeader() return true end
  local master = true
  function GetMasterLootCandidate(slot, i) if master and corpse[slot] and raiders[i] then return raiders[i][1] end end
  local gave = {}
  function GiveMasterLoot(slot, i) gave[#gave + 1] = slot .. ">" .. raiders[i][1] end
  local told, sent = {}, {}
  function SendChatMessage(text, channel) told[#told + 1] = channel .. ": " .. text; assert(#text <= 255, "a chat message that fits") end
  local realSend = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(prefix, text, channel) assert(prefix == "GHLT1" and channel == "RAID" and #text <= 255); sent[#sent + 1] = text end
  local function sentLike(pattern) for _, text in ipairs(sent) do if text:match(pattern) then return text end end end
  local chat = {}; local realPrint = print; function print(...) chat[#chat + 1] = table.concat({...}, " ") end
  local function rolls(who, n, top) handler(nil, "CHAT_MSG_SYSTEM", who .. " rolls " .. n .. " (1-" .. top .. ")") end
  local function hears(from, ...) handler(nil, "CHAT_MSG_ADDON", "GHLT1", table.concat({...}, "\t"), "RAID", from) end
  local myRoll, rolled = 50, {}
  function RandomRoll(low, high) rolled[#rolled + 1] = high; rolls("Rahn Ken", myRoll, high) end
  local function named(name) for _, item in ipairs(L.items()) do if item.name == name then return item end end end
  local function pick(name) L.command(""); for _, item in ipairs(L.items()) do if item.name == name then return item end end end

  -- Hard reserves, set before the raid: for a player, by a shift-clicked link or a typed name, or for the guild.
  slash("loot reserve " .. link(103, "Reserved Robe") .. " Jaina")
  slash("loot reserve Orb of Nobody = Cairne Bloodhoof"); slash("loot reserve Guild Mount = guild"); slash("loot reserve Spare Thing")
  assert(L.reserve("reserved robe").to == "Jaina" and L.reserve("Guild Mount").to == "" and L.reserve("Spare Thing").to == "", "for a player, and for the guild two ways")
  slash("loot unreserve Spare Thing")
  assert(table.concat(L.reserveLines(), " | ") == "Guild Mount: guild | Orb of Nobody: Cairne Bloodhoof | Reserved Robe: Jaina")
  told = {}; slash("loot reserves post"); assert(#told == 2 and told[1] == "RAID: Hard reserves (3):" and told[2]:find("Reserved Robe: Jaina", 1, true), "the raid is told the reserves")
  assert(g.loot.reserves["reserved robe"], "reserves are kept in the guild's record")

  -- The looter opens the corpse: the drops are listed, each of its kind, and sent to the raid's other copies.
  rolls("Hamuul", 99, 100)              -- a roll with nothing up is nobody's
  fire("LOOT_OPENED")
  local items = L.items()
  assert(L.mine() and #items == 5 and items[1].name == "Blade of Tests" and items[1].id == 100, "grey items are left out; " .. #items .. " listed")
  assert(items[1].kind == "roll" and items[3].kind == "player" and items[3].to == "Jaina" and items[4].kind == "recipe" and items[4].profession == "Alchemy" and items[4].makes == "Minor Healing Potion" and items[5].kind == "guild")
  assert(#sent == 5 and sent[3]:match("^I\t[%d%-]+\t3\t5\tplayer\tJaina\t|c"), "one message an item: " .. tostring(sent[3]))
  assert(L.picked() == items[1] and L.rolling() == nil and L.summary() == "5 items to hand out.")

  -- Roll: the raid is told, the countdown starts, and rolls are read from chat.
  told, sent = {}, {}; L.start()
  assert(told[1] == "RAID_WARNING: " .. corpse[1] .. ": /roll 100 main spec, /roll 99 off spec, /roll 98 to sell it. 30 seconds.", told[1])
  assert(sent[1]:match("^S\t[%d%-]+\t1\t30\tms,os,vendor\t\t|c") and L.rolling() == items[1])
  chat = {}; L.start(items[2]); assert(L.rolling() == items[1] and chat[1]:find("still being rolled for", 1, true), "one item at a time")
  rolls("Hamuul", 40, 100); rolls("Jaina", 95, 99); rolls("Cairne Bloodhoof", 71, 100); rolls("Thrall", 100, 98)
  rolls("Hamuul", 100, 100)             -- a second roll does not count
  rolls("Rexxar", 100, 1000)            -- nor one out of something else
  handler(nil, "CHAT_MSG_SYSTEM", "Hamuul has joined the raid group.")
  local order = L.sorted(items[1])
  assert(#order == 4 and order[1].name == "Cairne Bloodhoof" and order[2].name == "Hamuul" and order[3].spec == "os" and order[4].spec == "vendor", "main spec, off spec, vendor; then the higher roll")
  assert(L.rollText(order[1]) == "71  Cairne Bloodhoof  main spec" and L.itemText(items[1]):find("rolling, 30s, 4 rolls", 1, true))
  chat = {}; assert(L.give() == false and chat[1]:find("still being rolled for", 1, true), "nothing is given while it is rolling")
  -- The countdown ends: the list goes to chat best first, and the winner is named.
  now = now + 29; L.tick(); assert(L.rolling() == items[1], "not before its time")
  told, sent = {}, {}; now = now + 1; L.tick()
  assert(L.rolling() == nil and items[1].state == "decided" and items[1].winner.name == "Cairne Bloodhoof")
  assert(told[1] == "RAID: " .. corpse[1] .. " rolls:" and told[2] == "RAID: 1. Cairne Bloodhoof main spec 71; 2. Hamuul main spec 40; 3. Jaina off spec 95; 4. Thrall vendor 100", told[2])
  assert(told[3] == "RAID_WARNING: " .. corpse[1] .. " is won by Cairne Bloodhoof (main spec 71)." and sent[1]:match("^E\t[%d%-]+\t1\tCairne Bloodhoof\tms\t71$"))
  rolls("Jaina", 100, 100); assert(#L.sorted(items[1]) == 4, "a late roll is nobody's")
  -- Give: asks the game, and it is written down only when the game takes the item.
  told, sent = {}, {}; assert(L.give() == true and gave[1] == "1>Cairne Bloodhoof" and #g.loot.given == 0)
  now = now + 5; handler(nil, "LOOT_SLOT_CLEARED", 1)
  local won = g.loot.given[1]
  assert(won.item == "Blade of Tests" and won.id == 100 and won.to == "Cairne Bloodhoof" and won.how == "ms" and won.roll == 71 and won.at == now and won.by == "Rahn Ken", "who got what, and how")
  assert(#told == 0 and sent[1]:match("^G\t[%d%-]+\t1\tCairne Bloodhoof\tms\t71$"), "the winner was named already; the other copies are told it is done")
  assert(items[1].state == "given" and L.picked() == items[2] and L.results()[1].to == "Cairne Bloodhoof" and L.itemText(items[1]):find("given to Cairne Bloodhoof (main spec 71)", 1, true))

  -- Everyone has answered before the time is up: it ends at once. A tie for first is rolled again by those tied.
  L.start()
  rolls("Hamuul", 50, 99); rolls("Jaina", 50, 99); hears("Cairne Bloodhoof", "P", sent[#sent]:match("^S\t([%d%-]+)"), 2)
  assert(L.rolling() == items[2] and items[2].only == nil, "the looter has not answered yet")
  told, sent = {}, {}; slash("loot pass")
  assert(L.rolling() == items[2] and items[2].only and items[2].only.hamuul == "Hamuul" and items[2].tiers.os and not items[2].tiers.ms, "tied: a roll between the two")
  assert(told[#told] == "RAID_WARNING: Hamuul and Jaina are tied at 50 for " .. corpse[3] .. ": roll again, /roll 99.", told[#told])
  assert(sentLike("^S\t[%d%-]+\t2\t30\tos\tHamuul,Jaina\t|c"))
  rolls("Cairne Bloodhoof", 99, 99); rolls("Hamuul", 77, 100); assert(#L.sorted(items[2]) == 0, "only those tied, and only what they tied in")
  assert(#L.choices() == 0, "no buttons for someone who is not in the tie")
  rolls("Hamuul", 10, 99); told = {}; rolls("Jaina", 20, 99)
  assert(L.rolling() == nil and items[2].winner.name == "Jaina" and items[2].winner.how == "os" and items[2].winner.roll == 20, "both rolled: decided")
  -- The corpse is closed and opened again: the same list, with its results.
  fire("LOOT_CLOSED"); chat = {}; assert(L.give() == false and chat[1]:find("open the corpse", 1, true))
  corpse[1] = nil; sent = {}; fire("LOOT_OPENED")
  assert(#L.items() == 5 and L.items()[2].winner.name == "Jaina" and L.items()[1].state == "given" and #sent == 4, "the list outlasts closing the loot")
  -- The looter clicks someone else: they get it, and the raid is told why it is not the winner.
  told = {}; slash("loot give hamuul"); handler(nil, "LOOT_SLOT_CLEARED", 3)
  assert(gave[2] == "3>Hamuul" and g.loot.given[2].how == "os" and g.loot.given[2].roll == 10 and told[1] == "RAID: " .. corpse[3] .. " goes to Hamuul (off spec 10).", told[1])

  -- A reserved item is not rolled for, and goes to whoever it is reserved for.
  told, sent = {}, {}; L.start()
  assert(L.rolling() == nil and told[1]:find("is reserved for Jaina: no rolls.", 1, true) and sent[1]:match("\t3\tJaina\treserve\t$"), told[1])
  assert(L.itemText(items[3]):find("won by Jaina (reserved)", 1, true))
  master = false; chat = {}; assert(L.give() == false and #gave == 2 and chat[1]:find("only the master looter", 1, true)); master = true
  told = {}; L.give(); handler(nil, "LOOT_SLOT_CLEARED", 4)
  assert(gave[3] == "4>Jaina" and g.loot.given[3].how == "reserve" and told[1]:find("goes to Jaina (reserved).", 1, true))

  -- A recipe is not rolled for: the looter sees who in the raid has the profession and whether they know it, and picks.
  assert(L.picked() == items[4])
  local crafters = L.crafters(items[4])
  assert(#crafters == 3 and crafters[1].name == "Jaina" and crafters[1].knows == nil and crafters[2].name == "Hamuul" and crafters[2].knows == true and crafters[3].name == "Rahn Ken", "those who may not know it first; Cairne has another profession")
  assert(L.crafterText(items[4], crafters[2]) == "Hamuul  Alchemy 305  knows it" and L.crafterText(items[4], crafters[1]):find("recipes not heard", 1, true), L.crafterText(items[4], crafters[2]))
  told = {}; L.start(); assert(L.rolling() == nil and told[1]:find("is a recipe for Alchemy", 1, true))
  chat = {}; assert(L.give() == false and chat[1]:find("click who is to learn it", 1, true))
  slash("loot give Jaina"); handler(nil, "LOOT_SLOT_CLEARED", 5)
  assert(gave[4] == "5>Jaina" and g.loot.given[4].how == "recipe")

  -- Reserved for the guild: the looter keeps it, or puts it to a vendor roll, which only /roll 98 counts for.
  told = {}; L.start(); assert(told[1]:find("is reserved for the guild", 1, true))
  chat = {}; assert(L.give() == false and chat[1]:find("reserved for the guild", 1, true))
  told = {}; slash("loot roll vendor")
  assert(told[1]:find("nobody needs it. /roll 98 to take it to sell.", 1, true) and L.rolling() == items[5])
  rolls("Hamuul", 90, 100); assert(#L.sorted(items[5]) == 0)
  assert(table.concat(L.choices(), ",") == "vendor,pass")
  slash("loot vendor"); assert(rolled[1] == 98 and #L.sorted(items[5]) == 1 and #L.choices() == 0, "a press rolls for real, once")
  chat = {}; slash("loot ms"); assert(chat[1]:find("already answered", 1, true) and #rolled == 1)
  told = {}; slash("loot end")
  assert(items[5].winner.name == "Rahn Ken" and items[5].winner.how == "vendor" and told[#told]:find("is won by Rahn Ken (vendor 50).", 1, true))
  L.give(); handler(nil, "LOOT_SLOT_CLEARED", 6)
  assert(gave[5] == "6>Rahn Ken" and g.loot.given[5].how == "vendor" and L.summary() == "Everything has been handed out.")

  -- Nobody rolls; Keep takes it. Someone not at the kill is refused. Looted another way is not written down.
  corpse = { [1] = link(102, "Ring of Checks", "ff0070dd"), [2] = link(100, "Blade of Tests") }
  function GetNumLootItems() return 2 end
  fire("LOOT_OPENED"); items = L.items()
  assert(#items == 2 and items[1].state == "waiting", "another corpse is another list")
  L.start(); told = {}; now = now + 31; L.tick()
  assert(items[1].state == "decided" and items[1].winner == nil and told[1]:find("nobody rolled", 1, true))
  chat = {}; assert(L.give() == false and chat[1]:find("nobody has won", 1, true))
  chat = {}; slash("loot give Nobody"); assert(#gave == 5 and chat[1]:find("cannot be given", 1, true))
  slash("loot give cairne"); assert(gave[6] == "1>Cairne Bloodhoof", "a first name is enough when only one has it")
  slash("loot keep"); assert(gave[7] == "1>Rahn Ken")
  handler(nil, "LOOT_SLOT_CLEARED", 1); assert(g.loot.given[6].to == "Rahn Ken" and g.loot.given[6].how == "pick")
  sent = {}; handler(nil, "LOOT_SLOT_CLEARED", 2); assert(#g.loot.given == 6 and items[2].state == "gone" and sent[1]:match("^X\t"))
  slash("loot time 500"); assert(MankriksFluffersDB.lootSeconds == 120); slash("loot time 20"); assert(MankriksFluffersDB.lootSeconds == 20)

  -- After the raid: the night's loot as lines, in chat or to copy.
  assert(L.reportLines()[1] == "Blade of Tests: Cairne Bloodhoof (main spec 71)" and L.reportLines()[3] == "Reserved Robe: Jaina (reserved)" and L.reportLines()[4] == "Recipe: Minor Healing Potion: Jaina (recipe)" and L.reportLines()[6] == "Ring of Checks: Rahn Ken", table.concat(L.reportLines(), " | "))
  told = {}; slash("loot report guild"); assert(told[1] == "GUILD: Loot handed out (6):" and #told >= 2)
  g.loot.given[1].at = now - 13 * 60 * 60; assert(#L.reportLines() == 5, "loot from an earlier night is not part of the latest one")
  slash("loot report"); slash("loot"); slash("loot wat"); slash("loot reserves clear"); assert(#L.reserveLines() == 0)

  -- Another player is the master looter: this copy shows their list, and rolls with a press.
  looterIs = "Hamuul"; master = false
  fire("LOOT_OPENED"); assert(L.mine(), "a corpse this player cannot hand out changes nothing")
  hears("Jaina", "I", "9-1", 1, 2, "roll", "", link(200, "Helm of Others")); assert(L.mine(), "only the master looter is listened to")
  hears("Hamuul", "I", "9-1", 1, 2, "roll", "", link(200, "Helm of Others")); hears("Hamuul", "I", "9-1", 2, 2, "player", "Jaina", link(201, "Cloak of Others"))
  items = L.items()
  assert(not L.mine() and #items == 2 and items[1].name == "Helm of Others" and items[2].kind == "player" and L.itemText(items[2]):find("reserved for Jaina", 1, true))
  assert(L.summary() == "2 items to hand out. Looter: Hamuul.")
  chat = {}; L.start(); assert(chat[1]:find("only the master looter starts", 1, true) and L.rolling() == nil)
  hears("Hamuul", "S", "9-1", 1, 20, "ms,os,vendor", "", link(200, "Helm of Others"))
  assert(L.rolling() == items[1] and table.concat(L.choices(), ",") == "ms,os,vendor,pass" and L.summary() == "Rolling for Helm of Others: 20 seconds left.")
  rolled, myRoll = {}, 64; slash("loot ms"); rolls("Jaina", 30, 100)
  assert(rolled[1] == 100 and #L.choices() == 0 and L.sorted(items[1])[1].name == "Rahn Ken" and #L.sorted(items[1]) == 2, "this copy lists the rolls as they come")
  now = now + 60; L.tick(); assert(L.rolling() == items[1], "the looter's copy ends it, not this one")
  hears("Hamuul", "E", "9-1", 1, "Rahn Ken", "ms", 64); assert(L.rolling() == nil and L.itemText(items[1]):find("won by Rahn Ken (main spec 64)", 1, true))
  hears("Hamuul", "G", "9-1", 1, "Rahn Ken", "ms", 64)
  assert(items[1].state == "given" and L.results()[#L.results()].item == "Helm of Others" and L.picked() == items[2])
  -- A roll between those tied, which this player is not in; and passing tells the looter's copy.
  hears("Hamuul", "S", "9-1", 2, 20, "os", "Jaina,Cairne Bloodhoof", link(201, "Cloak of Others"))
  chat = {}; slash("loot os"); assert(#L.choices() == 0 and chat[1]:find("between those who tied", 1, true) and L.summary():find("between Cairne Bloodhoof and Jaina", 1, true))
  hears("Hamuul", "S", "9-1", 2, 20, "ms,os", "", link(201, "Cloak of Others")); sent = {}; slash("loot pass")
  assert(sent[1] == "P\t9-1\t2" and #L.choices() == 0)
  hears("Hamuul", "X", "9-1", 2); assert(items[2].state == "gone" and L.rolling() == nil)
  assert(L.resultsText():find("Rahn Ken|r  Helm of Others  |cff9ca3afmain spec 64", 1, true), L.resultsText())

  -- The window, on a stand-in client that takes any call.
  local keep, made = CreateFrame, {}
  local function widget(kind)
    local w = { kind = kind, scripts = {}, shown = true }
    return setmetatable(w, { __index = function(_, method)
      if method == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
      if method == "SetText" then return function(self, text) self.value = text end end
      if method == "Show" then return function(self) self.shown = true end end
      if method == "Hide" then return function(self) self.shown = false end end
      if method == "IsShown" then return function(self) return self.shown end end
      if method == "CreateFontString" then return function() return widget("FontString") end end
      if method == "CreateTexture" then return function() return widget("Texture") end end
      if method:sub(1, 3) == "Get" then return function() return 0 end end
      return function() end
    end })
  end
  function CreateFrame(kind, name) local w = widget(kind); w.name = name; made[#made + 1] = w; return w end
  -- A raider's: the looter's drops arrive and the window opens with the roll buttons, and no looter's controls.
  hears("Hamuul", "I", "9-2", 1, 1, "roll", "", link(202, "Boots of Others"))
  local f
  for _, w in ipairs(made) do if w.name == "MankriksFluffersLoot" then f = w end end
  assert(f and #f.items == 1 and f.items[1].mark.shown and f.status.value == "1 item to hand out. Looter: Hamuul.")
  assert(not f.roll.shown and not f.give.shown and not f.choices.ms.shown and f.results.shown and f.results.value:find("Helm of Others", 1, true), "winners show; nothing to press until a roll starts")
  hears("Hamuul", "S", "9-2", 1, 20, "ms,os,vendor", "", link(202, "Boots of Others"))
  assert(f.choices.ms.shown and f.choices.os.shown and f.choices.vendor.shown and f.choices.pass.shown and f.heading.value == "No rolls for Boots of Others yet")
  rolled = {}; f.choices.os.scripts.OnClick(f.choices.os)
  assert(rolled[1] == 99 and not f.choices.os.shown and #f.rolls == 1 and f.rolls[1].number.value == "64" and f.rolls[1].text.value == "Rahn Ken" and f.rolls[1].note.value:find("off spec", 1, true) and f.rolls[1].lead.shown)
  f.rolls[1].scripts.OnClick(f.rolls[1]); assert(L.chosen() == nil, "a raider's click picks nobody")
  f.toggle.scripts.OnClick(f.toggle); assert(not f.results.shown and f.toggle.value == "Show winners" and MankriksFluffersDB.lootResultsHidden == true, "the winners panel folds away")
  f.toggle.scripts.OnClick(f.toggle); assert(f.results.shown and MankriksFluffersDB.lootResultsHidden == nil)
  hears("Hamuul", "G", "9-2", 1, "Rahn Ken", "os", 64)
  -- The looter's: the controls show, a click on a roller picks them over the winner.
  looterIs = "Rahn Ken"; master = true
  corpse = { [1] = link(100, "Blade of Tests"), [2] = link(104, "Recipe: Minor Healing Potion", "ff1eff00") }
  fire("LOOT_OPENED")
  assert(L.mine() and #f.items == 2 and f.roll.shown and f.give.shown and f.time.value == "20s" and f.roll.value == "Roll")
  f.more.scripts.OnClick(f.more); assert(f.time.value == "25s")
  f.roll.scripts.OnClick(f.roll); rolls("Hamuul", 12, 100); rolls("Jaina", 80, 100)
  assert(f.rolls[1].number.value == "80" and f.rolls[1].text.value == "Jaina" and f.rolls[1].note.value:find("main spec", 1, true) and f.rolls[1].lead.shown and not f.rolls[2].lead.shown and f.bar.shown and f.bar.text.value == "Blade of Tests  25s" and f.choices.ms.shown and f.status.value == "Rolling for Blade of Tests: 25 seconds left.")
  now = now + 26; f.scripts.OnUpdate(f, 1)
  assert(L.rolling() == nil and f.items[1].note.value:find("won by Jaina (main spec 80)", 1, true) and not f.choices.ms.shown, "the open window ends the countdown")
  f.rolls[2].scripts.OnClick(f.rolls[2]); assert(L.chosen() == "Hamuul" and f.rolls[2].mark.shown)
  gave = {}; f.give.scripts.OnClick(f.give); handler(nil, "LOOT_SLOT_CLEARED", 1)
  assert(gave[1] == "1>Hamuul" and g.loot.given[#g.loot.given].to == "Hamuul" and g.loot.given[#g.loot.given].roll == 12 and L.chosen() == nil)
  -- The recipe is picked next: who can learn it is listed to click on.
  assert(L.picked().kind == "recipe" and f.roll.value == "Announce" and f.heading.value == "Who can learn Recipe: Minor Healing Potion" and f.rolls[1].text.value == "Jaina" and f.rolls[1].note.value:find("^Alchemy"))
  f.rolls[1].scripts.OnClick(f.rolls[1]); f.give.scripts.OnClick(f.give); handler(nil, "LOOT_SLOT_CLEARED", 2)
  assert(gave[2] == "2>Jaina" and f.status.value == "Everything has been handed out.")
  slash("loot report"); local box
  for _, w in ipairs(made) do if w.name == "MankriksFluffersLootReport" then box = w.box end end
  assert(box and box.value:find("Blade of Tests: Hamuul (main spec 12)", 1, true), "the report opens in a box to copy from")
  fire("LOOT_CLOSED")

  -- The demo: made-up drops and raiders to try it all alone. The raiders roll by themselves,
  -- nothing is said or sent to anyone real, and nothing handed out is kept.
  local due = {}; C_Timer = { After = function(_, fn) due[#due + 1] = fn end }
  local function run() local d = due; due = {}; for _, fn in ipairs(d) do fn() end end
  told, sent, chat, gave = {}, {}, {}, {}; local kept = #g.loot.given
  slash("loot demo"); assert(L.demoing() and L.mine() and #L.items() == 5 and L.picked().name == "Demo Sword" and f.roll.shown)
  slash("loot roll"); assert(L.rolling().name == "Demo Sword"); run()
  local others = 0; for _ in pairs(L.rolling().rolls) do others = others + 1 end; for _ in pairs(L.rolling().passed) do others = others + 1 end
  assert(others == 6, "the six made-up raiders each roll or pass")
  slash("loot ms"); assert(L.rolling() == nil and L.items()[1].winner, "all answered: the rolling ends early")
  slash("loot give"); assert(L.items()[1].state == "given" and L.picked().name == "Demo Staff of Ties")
  slash("loot roll"); run(); slash("loot pass")
  assert(L.rolling() and L.rolling().only["aldric vane"] and L.rolling().only["brena holt"], "the staff shows a tie and its reroll")
  for _ = 1, 50 do if not L.rolling() then break end run() end
  assert(L.rolling() == nil and L.items()[2].winner.how == "ms"); slash("loot give")
  slash("loot roll"); slash("loot give"); assert(L.results()[3].to == "Aldric Vane" and L.results()[3].how == "reserve")
  slash("loot keep"); assert(L.results()[4].to == "Rahn Ken" and L.results()[4].how == "guild")
  assert(f.heading.value == "Who can learn Pattern: Demo Robe" and f.rolls[1].text.value == "Brena Holt" and f.rolls[1].note.value:find("^Tailoring 300  .*does not know it") and f.tag.value:find("Demo", 1, true))
  slash("loot give Stranger"); assert(#L.results() == 4, "only the demo's raiders can be given to")
  f.rolls[1].scripts.OnClick(f.rolls[1]); f.give.scripts.OnClick(f.give)
  assert(L.results()[5].to == "Brena Holt" and L.results()[5].how == "recipe" and f.status.value == "Everything has been handed out.")
  assert(#told == 0 and #sent == 0 and #gave == 0 and #g.loot.given == kept, "nothing said, sent, given or kept for real")
  slash("loot demo"); assert(not L.demoing() and #L.items() == 0 and not L.mine() and #L.results() > 0, "over: the night's real results are back")
  -- Real loot ends a demo left on.
  slash("loot demo"); fire("LOOT_OPENED"); assert(not L.demoing() and L.items()[1].name == "Blade of Tests"); fire("LOOT_CLOSED")
  C_Timer = nil
  CreateFrame = keep; print = realPrint; C_ChatInfo.SendAddonMessage = realSend
end

-- Death rolling (DeathRoll.lua): two players roll down from the stake; whoever rolls 1 owes it.
do
  local D = S.deathRoll
  local inParty = {}
  function IsInRaid() return false end
  function IsInGroup() return #inParty > 0 end
  local realUnitName = UnitName
  function UnitName(unit) local i = tonumber(unit:match("^party(%d)$")); if i then return inParty[i] end return realUnitName(unit) end
  local whispers, lines, sent = {}, {}, {}
  function SendChatMessage(text, channel, _, to) lines[#lines + 1] = channel .. (to and (">" .. to) or "") .. ": " .. text end
  local realSend = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(prefix, text, channel, to) assert(prefix == "GHDR1"); sent[#sent + 1] = channel .. (to and (">" .. to) or "") .. " " .. text:gsub("\t", " ") end
  local chat = {}; local realPrint = print; function print(...) chat[#chat + 1] = table.concat({...}, " ") end
  local function hears(from, channel, ...) handler(nil, "CHAT_MSG_ADDON", "GHDR1", table.concat({...}, "\t"), channel, from) end
  local function rolls(who, n, top) handler(nil, "CHAT_MSG_SYSTEM", who .. " rolls " .. n .. " (1-" .. top .. ")") end
  local function sentLike(pattern) for _, text in ipairs(sent) do if text:match(pattern) then return text end end end
  local realRandom = math.random
  local nextRoll
  math.random = function(a, b) if b and nextRoll then local r = nextRoll; nextRoll = nil; return r end return realRandom(a, b) end
  local games = function() return g.deathRolls and g.deathRolls.games or {} end
  assert(D.gold(1250000) == "1,250,000g" and D.gold(500) == "500g")

  -- A guildmate anywhere, not grouped: both copies have the addon, which makes the rolls.
  -- Debugging prints what is sent and heard, and keeps the lines in the saved file.
  slash("dr debug"); slash("dr 5 Zed"); rolls("Zed", 3, 5); hears("Zed-Testrealm", "WHISPER", "X", "nope"); slash("dr cancel")
  local kept = table.concat(MankriksFluffersDB.deathRollDebug, "\n")
  assert(kept:find('sent "C | ', 1, true) and kept:find('to "Zed"', 1, true) and kept:find('system line "Zed rolls 3 (1-5)" read as name "Zed"', 1, true) and kept:find('heard "X | nope" on "WHISPER" from "Zed-Testrealm"', 1, true), kept)
  slash("dr debug off"); slash("dr debug clear"); assert(MankriksFluffersDB.deathRollDebug == nil and not MankriksFluffersDB.deathRollDebugOn)
  sent, lines, chat = {}, {}, {}
  slash("dr 1 Jaina"); assert(D.game() == nil, "a stake of 1 is no game")
  slash("dr 500 Rahn"); assert(D.game() == nil, "nor is one against yourself")
  slash("dr 500 Jaina")
  local game = D.game(); local id = game.id
  assert(game.state == "offered" and game.guest == "Jaina" and sentLike("^GUILD W Jaina C " .. id:gsub("%-", "%%-") .. " 500 named 500$"), "the challenge is whispered to her copy")
  assert(lines[1]:find("^WHISPER>Jaina: Death roll for 500g%? Jaina: /roll 500 to accept"), "and said, in case she has no addon")
  hears("Thrall-Testrealm", "WHISPER", "A", id); assert(D.game().state == "offered" and sentLike("^GUILD W Thrall T "), "someone else cannot take a named challenge")
  hears("Jaina-Testrealm", "WHISPER", "A", id)
  assert(D.game().state == "playing" and D.game().mode == "addon" and D.game().turn == "Jaina" and sentLike("^GUILD W Jaina S .- 500 addon 500$"), "she took it: the addon rolls, and she goes first")
  slash("dr roll"); assert(#D.game().rolls == 0, "not out of turn")
  hears("Jaina-Testrealm", "WHISPER", "R", id, 900, 500); assert(#D.game().rolls == 0, "a roll above the range is not taken")
  hears("Thrall-Testrealm", "WHISPER", "R", id, 12, 500); assert(#D.game().rolls == 0, "nor one from someone else")
  hears("Jaina-Testrealm", "WHISPER", "R", id, 212, 500)
  assert(D.game().current == 212 and D.game().turn == "Rahn Ken" and D.summary() == "Your roll: 1 to 212. 500g at stake.")
  nextRoll = 40; slash("dr roll")
  assert(D.game().current == 40 and D.game().turn == "Jaina" and sentLike("^GUILD W Jaina R .- 40 212$"), "this copy's roll is sent to hers")
  slash("dr 100 Thrall"); assert(D.game().id == id, "one game at a time")
  local before = #games()
  hears("Jaina-Testrealm", "WHISPER", "R", id, 1, 40)
  assert(D.game().state == "over" and D.game().loser == "Jaina" and D.game().winner == "Rahn Ken" and D.summary() == "Jaina rolled 1 and owes Rahn Ken 500g.")
  local kept = games()[#games()]
  assert(#games() == before + 1 and kept.winner == "Rahn Ken" and kept.loser == "Jaina" and kept.stake == 500 and kept.id == id, "the game is kept")
  assert(sentLike("^GUILD F .- Rahn Ken Jaina 500 %d+$"), "and told to the guild")
  -- Her copy tells the guild the same game: it is counted once. A stranger's word about others is not taken.
  hears("Jaina-Testrealm", "GUILD", "F", id, "Rahn Ken", "Jaina", 500, now)
  hears("Thrall-Testrealm", "GUILD", "F", "x-1", "Hamuul", "Jaina", 900, now)
  hears("Hamuul-Testrealm", "GUILD", "F", "x-2", "Hamuul", "Thrall", 200, now)
  assert(#games() == before + 2, "once each, and only from one of the two players")
  local standings = D.table()
  assert(standings[1].name == "Rahn Ken" and standings[1].net == 500 and standings[1].won == 1 and standings[#standings].name == "Jaina" and standings[#standings].net == -500, "the guild's table, by gold")
  assert(D.recent(2)[1].winner == "Hamuul" and D.recent(2)[2].loser == "Jaina", "newest first")
  slash("dr cancel"); assert(D.game() == nil, "a finished game is cleared")

  -- In a party the rolls are real, so a player without the addon can play: they accept by rolling.
  inParty = {"Cairne Bloodhoof"}; sent, lines = {}, {}
  function RandomRoll(low, high) rolls("Rahn Ken", nextRoll or 1, high); nextRoll = nil end
  slash("dr open 300")
  id = D.game().id
  assert(D.game().scope == "group" and sentLike("^PARTY C .- 300 open 300$") and lines[1]:find("^PARTY: Death roll for 300g, first taker: /roll 300"), "offered to the party, in chat too")
  rolls("Cairne Bloodhoof", 77, 100); assert(D.game().state == "offered", "some other roll is not a taker")
  rolls("Cairne Bloodhoof", 150, 300)
  assert(D.game().state == "playing" and D.game().mode == "roll" and D.game().guest == "Cairne Bloodhoof" and D.game().current == 150 and D.game().turn == "Rahn Ken", "his /roll 300 takes it and is the first roll")
  assert(sentLike("^PARTY T ") and #lines == 1, "the offer is withdrawn; it is this player's roll, so nothing to tell him")
  nextRoll = 60; slash("dr roll")
  assert(D.game().current == 60 and lines[2] == "PARTY: Rahn Ken rolled 60. Cairne Bloodhoof: /roll 60", "he is told what to roll")
  rolls("Cairne Bloodhoof", 9, 100); assert(D.game().current == 60, "a roll from the wrong number does not count")
  rolls("Cairne Bloodhoof", 9, 60); nextRoll = 1; slash("dr roll")
  assert(D.game().state == "over" and D.game().loser == "Rahn Ken" and lines[#lines] == "PARTY: Rahn Ken rolled 1 and owes Cairne Bloodhoof 300g.")
  assert(games()[#games()].winner == "Cairne Bloodhoof" and games()[#games()].stake == 300)
  slash("dr cancel")

  -- The other side: a guildmate's open offer arrives, this player takes it, and is told it is on.
  inParty = {}; sent, lines, chat = {}, {}, {}
  hears("Hamuul-Testrealm", "WHISPER", "C", "h-1", 50, "open"); assert(#D.offers() == 0, "an open offer does not come by whisper")
  hears("Hamuul-Testrealm", "GUILD", "C", "h-1", 50, "open"); hears("Jaina-Testrealm", "WHISPER", "C", "j-1", 80, "named")
  assert(#D.offers() == 2 and chat[1]:find("Hamuul offers a death roll for 50g", 1, true) and chat[2]:find("Jaina challenges you", 1, true))
  slash("dr decline Jaina"); assert(#D.offers() == 1 and sentLike("^GUILD W Jaina D j%-1$"), "a named challenge is declined out loud")
  slash("dr accept"); assert(D.game().state == "asked" and sentLike("^GUILD W Hamuul A h%-1$") and #D.offers() == 0)
  hears("Hamuul-Testrealm", "WHISPER", "S", "h-1", 50, "addon")
  assert(D.game().state == "playing" and D.game().turn == "Rahn Ken" and D.game().host == "Hamuul", "the taker rolls first")
  hears("Hamuul-Testrealm", "WHISPER", "X", "h-1"); assert(D.game() == nil and chat[#chat]:find("called the death roll off", 1, true), "called off: nothing owed, nothing kept")
  -- Taken by someone else first; and an offer nobody takes is forgotten.
  hears("Hamuul-Testrealm", "GUILD", "C", "h-2", 50, "open"); slash("dr accept"); hears("Hamuul-Testrealm", "GUILD", "T", "h-2")
  assert(D.game() == nil and chat[#chat]:find("no longer on offer", 1, true))
  hears("Hamuul-Testrealm", "GUILD", "C", "h-3", 50, "open"); now = now + 700; assert(#D.offers() == 0, "forgotten after ten minutes")
  -- Withdrawing an offer to the guild tells the guild.
  sent = {}; slash("dr open 40 guild"); assert(D.game().scope == "guild" and sentLike("^GUILD C .- 40 open 40$")); slash("dr cancel")
  assert(D.game() == nil and sentLike("^GUILD T "))

  -- A stake and a number to roll from: 2g at stake, rolling from 1000.
  sent, lines = {}, {}; slash("dr 2 1000 Jaina")
  assert(D.game().stake == 2 and D.game().top == 1000 and sentLike("^GUILD W Jaina C .- 2 named 1000$") and lines[1]:find("Death roll for 2g, rolling from 1,000%? Jaina: /roll 1000 to accept. Whoever rolls 1 owes the other 2g"), lines[1])
  hears("Jaina-Testrealm", "WHISPER", "A", D.game().id); assert(D.game().current == 1000 and sentLike(" S .- 2 addon 1000$"), "the rolls start from 1000, not the stake")
  hears("Jaina-Testrealm", "WHISPER", "R", D.game().id, 1, 1000); assert(D.game().state == "over" and games()[#games()].stake == 2 and games()[#games()].loser == "Jaina", "2g is what is owed")
  slash("dr cancel"); sent = {}; slash("dr open 1 100 guild"); assert(D.game().stake == 1 and D.game().top == 100 and sentLike("^GUILD C .- 1 open 100$")); slash("dr cancel")
  slash("dr 1 Jaina"); assert(D.game() == nil, "a 1g stake needs a number to roll from")
  hears("Hamuul-Testrealm", "GUILD", "C", "h-9", 5, "open", 1000); assert(D.offers()[1].top == 1000 and D.offers()[1].stake == 5); slash("dr accept")
  hears("Hamuul-Testrealm", "WHISPER", "S", "h-9", 5, "addon", 1000); assert(D.game().current == 1000 and D.game().stake == 5); slash("dr cancel")

  -- A guildmate is reached on the guild channel: only the copy named takes it.
  hears("Hamuul-Testrealm", "GUILD", "W", "Someone Else", "C", "w-1", 20, "named", 20); assert(#D.offers() == 0, "meant for another guildmate")
  hears("Hamuul-Testrealm", "GUILD", "W", "Rahn Ken", "C", "w-1", 20, "named", 20); assert(#D.offers() == 1 and D.offers()[1].scope == "named", "meant for this player")
  slash("dr decline"); assert(#D.offers() == 0)
  hears("Hamuul-Testrealm", "GUILD", "W", "Rahn Other", "C", "w-2", 20, "named", 20); assert(#D.offers() == 0, "another Rahn")
  hears("Hamuul-Testrealm", "GUILD", "W", "Rahn", "C", "w-3", 20, "named", 20); assert(#D.offers() == 1, "the roster gave only a first name"); slash("dr decline")
  -- Typed in another case: still found in the guild, and sent under the guild's name for them.
  sent = {}; slash("dr 20 jaina"); assert(sentLike("^GUILD W Jaina C "), sent[1]); slash("dr cancel")

  -- Someone outside the guild, with a surname: when the game knows nobody by the name whispered, the next way of writing it is tried.
  sent, lines, chat = {}, {}, {}; slash("dr 50 Pug Surname")
  assert(sentLike("^WHISPER>Pug C ") and lines[1]:find("^WHISPER>Pug: "))
  handler(nil, "CHAT_MSG_SYSTEM", "No player named 'Pug' is currently playing."); handler(nil, "CHAT_MSG_SYSTEM", "No player named 'Pug' is currently playing.")
  assert(sentLike("^WHISPER>Pug Surname C ") and lines[2]:find("^WHISPER>Pug Surname: ") and #lines == 2, "sent again under the full name, once")
  handler(nil, "CHAT_MSG_SYSTEM", "No player named 'Pug Surname' is currently playing."); assert(sentLike("^WHISPER>Pug%-Surname C "))
  handler(nil, "CHAT_MSG_SYSTEM", "No player named 'Pug-Surname' is currently playing."); assert(sentLike("^WHISPER>PugSurname C "))
  handler(nil, "CHAT_MSG_SYSTEM", "No player named 'PugSurname' is currently playing.")
  local told = false; for _, line in ipairs(chat) do if line:find("could not whisper Pug Surname", 1, true) then told = true end end; assert(told, "every way failed: the player is told")
  slash("dr cancel")

  -- The demo plays a made-up player: nothing sent, said or kept. And the tab draws.
  local widgets = {}
  local function widget(kind)
    local w = { kind = kind, scripts = {}, shown = true }
    return setmetatable(w, { __index = function(_, method)
      if method == "SetScript" then return function(self, name, fn) self.scripts[name] = fn end end
      if method == "SetText" then return function(self, text) self.value = text end end
      if method == "Show" then return function(self) self.shown = true end end
      if method == "Hide" then return function(self) self.shown = false end end
      if method == "IsShown" then return function(self) return self.shown end end
      if method == "CreateFontString" then return function() return widget("FontString") end end
      if method == "CreateTexture" then return function() return widget("Texture") end end
      if method:sub(1, 3) == "Get" then return function() return 0 end end
      return function() end
    end })
  end
  local keep = CreateFrame
  function CreateFrame(kind, name) local w = widget(kind); w.name = name; widgets[#widgets + 1] = w; return w end
  sent, lines = {}, {}; local count = #games()
  slash("dr demo 100")
  local f; for _, w in ipairs(widgets) do if w.name == "MankriksFluffersDeathRoll" then f = w end end
  assert(f and S.tabs.showing("deathroll") and D.demoing() and D.game().turn == "Rahn Ken" and f.roll.shown and f.number.value == "100" and f.status.value == "Your roll: 1 to 100. 100g at stake (demo).")
  assert(f.table[1].value:find("^1%.  ") and f.recent[1].value:find(" beat ", 1, true), "the guild's table and the recent games show")
  nextRoll = 30; f.roll.scripts.OnClick(f.roll)
  assert(D.game().state == "playing" and D.game().current <= 30 and f.rolls[1].value:find("rolled", 1, true), "the made-up player answers (at once, without timers)")
  for _ = 1, 200 do if D.game().state == "over" then break end; if D.game().turn == "Rahn Ken" then slash("dr roll") end end
  assert(D.game().state == "over" and f.cancel.value == "Clear" and f.number.value == "1")
  assert(#sent == 0 and #lines == 0 and #games() == count, "nothing sent, said or kept")
  f.cancel.scripts.OnClick(f.cancel); assert(D.game() == nil and f.status.value:find("^Set a stake"))
  -- A challenge by name opens the tab with Accept and Decline.
  hears("Jaina-Testrealm", "WHISPER", "C", "j-2", 80, "named")
  assert(f.offers[1].accept.shown and f.offers[1].text.value:find("Jaina", 1, true) and f.offers[1].text.value:find("80g", 1, true))
  f.offers[1].decline.scripts.OnClick(f.offers[1].decline); assert(#D.offers() == 0 and not f.offers[1].accept.shown)
  CreateFrame = keep; print = realPrint; C_ChatInfo.SendAddonMessage = realSend; math.random = realRandom; UnitName = realUnitName
end

-- The guild is made to change its name. The first full roster under the new name brings
-- along what was saved under the old one; a different guild's record is left alone.
do
  MankriksFluffersDB.guilds["Other Guild - Testrealm"] = { name = "Other Guild", realm = "Testrealm", bank = {tabs = {}}, rosterAt = 5, roster = { {name = "Nobody"}, {name = "Thrall"}, {name = "Else"} } }
  g.raid = { id = 7, title = "Barrow Deeps", members = {} }
  local lootBefore, attended = #g.loot.given, g.raids[7]
  function GetGuildInfo() return "Renamed Guild", "Officer", 1 end
  rosterShowsAll = true
  now = now + 1000; slash("scan")
  local renamed = MankriksFluffersDB.guilds["Renamed Guild - Testrealm"]
  assert(renamed and MankriksFluffersDB.guilds["Test Guild - Testrealm"] == nil, "one record, under the new name")
  assert(renamed.name == "Renamed Guild" and renamed.formerly[1] == "Test Guild" and #renamed.roster == renamed.total and renamed.rosterAt == now)
  assert(renamed.raid.id == 7 and renamed.raids[7] == attended and #renamed.loot.given == lootBefore and renamed.bank.tabs[7].scannedAt == 9 and renamed.heard ~= nil, "the loaded roster, attendance, loot, bank and heard professions came along")
  assert(MankriksFluffersDB.guilds["Other Guild - Testrealm"] ~= nil, "a guild that shares one member is another guild")
  now = now + 1000; slash("scan"); assert(#renamed.formerly == 1, "adopted once")
end
io.write("addon logic OK\n")
