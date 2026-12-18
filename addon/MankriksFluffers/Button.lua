-- A small button that appears when this character's professions have
-- changed since the game last saved them: a level went up, a recipe was
-- learned, a profession was picked up or dropped.
--
-- The game only writes an addon's data when the interface reloads or the
-- character logs out, and the website can only read what was written. So
-- the button does what /gh sync does: it reloads the interface. Sending the
-- file to the website still happens outside the game (the sync script, or
-- the upload on the Crafting page); the addon cannot send anything itself.
--
-- Left-click saves. Right-click hides the button until the next change.
-- Drag it to move it. /gh button turns it off or back on.

local _, shared = ...
local say = shared.say

-- What has changed since the last save, by profession:
--   {level = 142, recipes = 2, dropped = true}
local changes = {}
local frame
local warned = false

-- The changes as lines of text, in the order of the profession names.
local function describe()
    local names = {}
    for name in pairs(changes) do names[#names + 1] = name end
    table.sort(names)
    local list = {}
    for _, name in ipairs(names) do
        local change = changes[name]
        if change.dropped then
            list[#list + 1] = name .. " dropped"
        else
            local parts = {}
            if change.level then parts[#parts + 1] = "now " .. change.level end
            if change.recipes then
                parts[#parts + 1] = change.recipes .. " new recipe" ..
                                        (change.recipes == 1 and "" or "s")
            end
            list[#list + 1] = name .. ": " .. table.concat(parts, ", ")
        end
    end
    return list
end
shared.changes = describe

-- Reloads the interface so the game writes everything to disk, and leaves
-- a note to say so afterwards.
local function save()
    if not ReloadUI then
        say("type /reload to save.")
        return
    end
    if MankriksFluffersDB then MankriksFluffersDB.savedAt = time() end
    ReloadUI()
end
shared.saveNow = save

local function build()
    local b = CreateFrame("Button", "MankriksFluffersSave", UIParent,
                          "UIPanelButtonTemplate")
    b:SetSize(150, 24)
    b:SetText("Save professions")
    local at = MankriksFluffersDB and MankriksFluffersDB.button
    if type(at) == "table" and at.point then
        b:SetPoint(at.point, UIParent, at.point, at.x or 0, at.y or 0)
    else
        b:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    b:RegisterForDrag("LeftButton")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnDragStart", b.StartMoving)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, _, x, y = self:GetPoint()
        if MankriksFluffersDB then
            MankriksFluffersDB.button = {point = point, x = x, y = y}
        end
    end)
    b:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            self:Hide()
        else
            save()
        end
    end)
    b:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Guildhall Companion")
        for _, line in ipairs(describe()) do
            GameTooltip:AddLine(line, 1, 1, 1)
        end
        GameTooltip:AddLine("Click to reload the interface, which saves " ..
                                "this for the website.", 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("Right-click to hide. Drag to move.", 0.7, 0.7,
                            0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    return b
end

local function show()
    if MankriksFluffersDB and MankriksFluffersDB.noButton then return end
    if not frame then
        local ok, built = pcall(build)
        if ok and built then
            frame = built
        elseif not warned then
            -- No button on this client: say it once in chat instead.
            warned = true
            say("your professions changed. /gh sync saves them for the website.")
        end
    end
    if frame then frame:Show() end
end

-- Called by the main file whenever it saves something new about a
-- profession. `what` is {level = n}, {recipes = n} or {dropped = true}.
function shared.professionChanged(name, what)
    local change = changes[name] or {}
    changes[name] = change
    if what.dropped then
        changes[name] = {dropped = true}
    else
        change.dropped = nil
        if what.level then change.level = what.level end
        if what.recipes then
            change.recipes = (change.recipes or 0) + what.recipes
        end
    end
    show()
end

-- After the reload the button caused: say what happens next, once.
function shared.afterSave()
    local db = MankriksFluffersDB
    if not db or not db.savedAt then return end
    db.savedAt = nil
    say("professions saved. If the sync script is not running, upload " ..
            "MankriksFluffers.lua on the website's Crafting page.")
end

-- /gh button
function shared.toggleButton()
    local db = MankriksFluffersDB
    if not db then return end
    db.noButton = not db.noButton or nil
    if db.noButton then
        if frame then frame:Hide() end
        say("the save button is off. /gh button turns it back on; /gh sync " ..
                "still saves.")
    else
        say("the save button is on: it appears when your professions change.")
        if next(changes) then show() end
    end
end
