-- The addon's window: what is saved, and what the addon has been doing this
-- session, kept up to date while it is open. /gh opens it.

local _, shared = ...

local WIDTH = 580
-- Where the text starts, under the title band.
local TOP = 40
local ACTIVITY_LINES = 14
local window

local function button(parent, label, width, onClick)
    local b = shared.style.button(parent, label, width)
    b:SetScript("OnClick", onClick)
    return b
end

local function text(parent, font)
    local t = parent:CreateFontString(nil, "OVERLAY", font)
    t:SetWidth(WIDTH - 28)
    t:SetJustifyH("LEFT")
    t:SetJustifyV("TOP")
    if t.SetSpacing then t:SetSpacing(3) end
    return t
end

local function clock(stamp)
    return type(date) == "function" and date("%H:%M:%S", stamp) or ""
end

-- Fills the window in from what is saved and the last lines of activity.
local function refresh()
    if not window or not window:IsShown() then return end
    window.status:SetText(table.concat(shared.statusText(), "\n"))
    local lines, all = {}, shared.activity or {}
    for i = math.max(1, #all - ACTIVITY_LINES + 1), #all do
        lines[#lines + 1] = "|c" .. shared.style.MUTED_CODE .. clock(all[i].at) .. "|r  " ..
                                all[i].text
    end
    window.activity:SetText(#lines > 0 and table.concat(lines, "\n") or
                                "Nothing yet this session.")
    local statusHeight = window.status:GetStringHeight() or 120
    window.rule:SetPoint("TOPLEFT", 14, -(TOP + statusHeight + 8))
    window.heading:SetPoint("TOPLEFT", 14, -(TOP + statusHeight + 16))
    window.activity:SetPoint("TOPLEFT", 14, -(TOP + statusHeight + 34))
    window:SetHeight(TOP + statusHeight + 34 +
                         (window.activity:GetStringHeight() or 100) + 46)
end

local function build()
    local style = shared.style
    local f = CreateFrame("Frame", "MankriksFluffersWindow", UIParent)
    f:SetSize(WIDTH, 300)
    f:SetPoint("TOP", 0, -120)
    f:SetFrameStrata("DIALOG")
    style.panel(f, shared.title())
    f.status = style.colour(text(f, "GameFontHighlightSmall"), style.TEXT)
    f.status:SetPoint("TOPLEFT", 14, -TOP)
    f.heading = style.colour(f:CreateFontString(nil, "OVERLAY",
                                                "GameFontNormalSmall"),
                             style.GOLD)
    f.heading:SetText("Activity this session")
    f.rule = style.rule(f, WIDTH - 28)
    f.activity = style.colour(text(f, "GameFontHighlightSmall"), style.TEXT)
    style.close(f)
    local run = SlashCmdList["MANKRIKSFLUFFERS"]
    local scan = button(f, "Scan now", 90, function() run("scan") end)
    scan:SetPoint("BOTTOMLEFT", 12, 12)
    local save = button(f, "Save (reloads)", 110, function() run("sync") end)
    save:SetPoint("LEFT", scan, "RIGHT", 8, 0)
    local raid = button(f, "Raid window", 100, function() run("raid") end)
    raid:SetPoint("LEFT", save, "RIGHT", 8, 0)
    local loot = button(f, "Loot window", 100, function() run("loot") end)
    loot:SetPoint("LEFT", raid, "RIGHT", 8, 0)

    -- The "3 min ago"s move on while it is open.
    local since = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since >= 1 then
            since = 0
            refresh()
        end
    end)
    -- Escape closes it, as it does the game's own windows.
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "MankriksFluffersWindow")
    end
    return f
end

-- Opens the window; false when this client cannot make one, and the caller
-- prints to chat.
function shared.showWindow()
    if not window then
        local ok, made = pcall(build)
        if not ok or not made or not made.activity then
            -- Said once, in chat, so a broken window is not a silent one.
            if not ok and not shared.windowFailed then
                shared.windowFailed = true
                shared.say("the window could not be made (" .. tostring(made) ..
                               "); printing to chat instead.")
            end
            return false
        end
        window = made
    end
    window:Show()
    refresh()
    return true
end

-- A new line of activity: show it at once.
function shared.activityChanged() refresh() end
