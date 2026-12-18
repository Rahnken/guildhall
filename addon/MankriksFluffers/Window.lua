-- The Professions tab: what is saved for the website, under a heading for
-- each kind, and what the addon has been doing this session. Kept up to
-- date while it is open. /gh opens it.

local _, shared = ...
local style = shared.style

local WIDTH = shared.tabs.WIDTH
local ACTIVITY_LINES = 12
-- Where the text starts, and the room kept for the buttons under it.
local TOP, FOOT = 12, 46
local window

local function text(parent, size)
    local t = style.text(parent, size)
    t:SetWidth(WIDTH - 28)
    t:SetJustifyH("LEFT")
    t:SetJustifyV("TOP")
    if t.SetSpacing then t:SetSpacing(4) end
    return t
end

local function clock(stamp)
    return type(date) == "function" and date("%H:%M:%S", stamp) or ""
end

-- What is saved, set out to be read: each heading in gold with a gap
-- above it, and each thing said on a line of its own.
function shared.statusShown()
    local shown = {}
    for _, line in ipairs(shared.statusText()) do
        local heading = line:match("^## (.+)$")
        if heading then
            if #shown > 0 then shown[#shown + 1] = "" end
            shown[#shown + 1] = "|c" .. style.GOLD_CODE .. heading .. "|r"
        else
            shown[#shown + 1] = "  " .. line
        end
    end
    return table.concat(shown, "\n")
end

-- Fills the panel in from what is saved and the last lines of activity.
local function refresh()
    if not window or not window:IsShown() then return end
    window.status:SetText(shared.statusShown())
    local lines, all = {}, shared.activity or {}
    for i = math.max(1, #all - ACTIVITY_LINES + 1), #all do
        lines[#lines + 1] = "|c" .. style.MUTED_CODE .. clock(all[i].at) ..
                                "|r  " .. all[i].text
    end
    window.activity:SetText(#lines > 0 and table.concat(lines, "\n") or
                                "Nothing yet this session.")
    local statusHeight = window.status:GetStringHeight() or 120
    window.rule:SetPoint("TOPLEFT", 14, -(TOP + statusHeight + 10))
    window.heading:SetPoint("TOPLEFT", 14, -(TOP + statusHeight + 20))
    window.activity:SetPoint("TOPLEFT", 14, -(TOP + statusHeight + 42))
    shared.tabs.size("professions", TOP + statusHeight + 42 +
                         (window.activity:GetStringHeight() or 100) + FOOT)
end

local function build(parent)
    local f = CreateFrame("Frame", "MankriksFluffersProfessions", parent)
    f:SetSize(WIDTH, 300)
    f.status = text(f, style.BODY)
    f.status:SetPoint("TOPLEFT", 14, -TOP)
    f.heading = style.text(f, style.HEADING, style.GOLD)
    f.heading:SetText("Activity this session")
    f.rule = style.rule(f, WIDTH - 28)
    f.activity = text(f, style.SMALL)

    local run = SlashCmdList["MANKRIKSFLUFFERS"]
    local scan = style.button(f, "Scan now", 100)
    scan:SetScript("OnClick", function() run("scan") end)
    scan:SetPoint("BOTTOMLEFT", 12, 12)
    local save = style.button(f, "Save (reloads)", 120)
    save:SetScript("OnClick", function() run("sync") end)
    save:SetPoint("LEFT", scan, "RIGHT", 8, 0)

    -- The "3 min ago"s move on while it is open.
    local since = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        since = since + (elapsed or 0)
        if since >= 1 then
            since = 0
            refresh()
        end
    end)
    return f
end

shared.tabs.add({
    key = "professions",
    label = "Professions",
    place = 2,
    build = function(parent)
        window = build(parent)
        return window
    end,
    refresh = refresh
})

-- Opens the window on this tab; false when this client cannot make it, and
-- the caller prints to chat.
function shared.showWindow()
    if shared.tabs.show("professions") then return true end
    -- Said once, in chat, so a broken window is not a silent one.
    local problem = shared.tabs.problem("professions")
    if problem and not shared.windowFailed then
        shared.windowFailed = true
        shared.say("the window could not be made (" .. problem ..
                       "); printing to chat instead.")
    end
    return false
end

-- A new line of activity: show it at once.
function shared.activityChanged() refresh() end
