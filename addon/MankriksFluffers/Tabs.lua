-- The addon's one window, with a tab for each part of the addon. A part
-- adds its tab when its file loads; its panel is built the first time the
-- tab is opened.
--
--   shared.tabs.add({key, label, place, build, refresh})
--       build(parent) makes the tab's panel, a frame, and returns it;
--       refresh() fills it in; `place` orders the tabs, lowest first.
--   shared.tabs.show(key)          opens the window on that tab
--   shared.tabs.size(key, height)  a panel says how tall it is now
--   shared.tabs.hide()             closes the window
--   shared.tabs.showing(key)       true while that tab is on show
--
-- A panel is as wide as shared.tabs.WIDTH and lays itself out from its own
-- top left; the window grows and shrinks to the height of the tab on show.

local _, shared = ...
local style = shared.style

local Tabs = {}
shared.tabs = Tabs

Tabs.WIDTH = 600
local NAME = "MankriksFluffersWindow"
-- Under the title band: the row of tabs, then the panel.
local BAR = 30
local TOP = style.HEADER + BAR
local TAB = 120

local host, current
local tabs, order = {}, {}

function Tabs.add(tab)
    tabs[tab.key] = tab
    order[#order + 1] = tab
    table.sort(order, function(a, b) return (a.place or 0) < (b.place or 0) end)
end

local function build()
    local f = CreateFrame("Frame", NAME, UIParent)
    f:SetSize(Tabs.WIDTH, 300)
    f:SetPoint("TOP", 0, -100)
    f:SetFrameStrata("DIALOG")
    style.panel(f, shared.title(), true)
    style.close(f)
    f.buttons = {}
    for i, tab in ipairs(order) do
        local b = style.tab(f, tab.label, TAB)
        b:SetPoint("TOPLEFT", 10 + (i - 1) * (TAB + 4), -(style.HEADER + 5))
        b:SetScript("OnClick", function() Tabs.show(tab.key) end)
        f.buttons[tab.key] = b
    end
    local under = style.rule(f)
    if under then
        under:SetPoint("TOPLEFT", 1, -(TOP - 1))
        under:SetPoint("TOPRIGHT", -1, -(TOP - 1))
        under:SetHeight(1)
    end
    -- Escape closes it, as it does the game's own windows.
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, NAME)
    end
    return f
end

-- Opens the window on a tab; false when this client cannot make the
-- window or the tab's panel, and the caller says so its own way.
function Tabs.show(key)
    local tab = tabs[key] or order[1]
    if not tab then return false end
    if not host then
        local ok, made = pcall(build)
        if not ok or not made then return false end
        host = made
    end
    if not tab.frame then
        local ok, frame = pcall(tab.build, host)
        if not ok or not frame then
            tab.problem = tostring(frame)
            return false
        end
        frame:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -TOP)
        frame:SetWidth(Tabs.WIDTH)
        tab.frame = frame
    end
    for _, other in ipairs(order) do
        if other.frame then
            if other == tab then other.frame:Show() else other.frame:Hide() end
        end
        local b = host.buttons[other.key]
        if b and b.SetActive then b:SetActive(other == tab) end
    end
    current = tab.key
    host:Show()
    if tab.refresh then tab.refresh() end
    host:SetHeight(TOP + (tab.height or 200))
    return true
end

-- Why a tab's panel could not be made, as the game said it.
function Tabs.problem(key) return tabs[key] and tabs[key].problem end

function Tabs.size(key, height)
    local tab = tabs[key]
    if not tab then return end
    tab.height = height
    if tab.frame then tab.frame:SetHeight(height) end
    if host and current == key then host:SetHeight(TOP + height) end
end

function Tabs.hide() if host then host:Hide() end end

function Tabs.showing(key)
    return host ~= nil and current == key and
               (not host.IsShown or host:IsShown() and true or false)
end
