-- How the addon's windows look: near-black panels with a thin gold line
-- round them, gold headings, and flat dark buttons with a gold edge. The
-- look follows the OneForAll addon's, drawn here with plain colours only,
-- so there are no image files to load.
--
--   shared.style.panel(frame, title)       dresses a window
--   shared.style.button(parent, text, w)   a button
--   shared.style.close(frame)              the x at a window's top right
--   shared.style.rule(parent, width)       a thin gold line
--   shared.style.row(button)               hover and "picked" for a list row
--   shared.style.input(editBox)            a dark box to type in

local _, shared = ...

local unpack = unpack or table.unpack

local Style = {}
shared.style = Style

-- Colours, as {r, g, b}: headings, body text, and text that matters less.
Style.GOLD = {0.95, 0.82, 0.50}
Style.TEXT = {0.90, 0.86, 0.78}
Style.MUTED = {0.62, 0.58, 0.50}
-- The same as chat colour codes.
Style.GOLD_CODE, Style.MUTED_CODE = "fff2d180", "ff9e9480"

local PANEL = {0.045, 0.043, 0.050, 0.96}
local BAND = {0.100, 0.078, 0.045, 0.95}
local EDGE = {0.50, 0.38, 0.19, 1}
local LINE = {0.72, 0.50, 0.16}
local BUTTON, PRESSED = {0.075, 0.065, 0.050, 0.98}, {0.130, 0.100, 0.055, 1}
local HEADER = 26

function Style.fill(texture, r, g, b, a)
    if not texture then return end
    if texture.SetColorTexture then
        texture:SetColorTexture(r, g, b, a or 1)
    else
        texture:SetTexture("Interface\\Buttons\\WHITE8X8")
        texture:SetVertexColor(r, g, b, a or 1)
    end
end

function Style.texture(parent, layer, r, g, b, a)
    local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
    Style.fill(texture, r, g, b, a)
    return texture
end

function Style.colour(text, colour)
    if text and text.SetTextColor then
        text:SetTextColor(colour[1], colour[2], colour[3])
    end
    return text
end

-- A line one pixel thick round a frame; returns its four sides.
function Style.border(frame, r, g, b, a, layer)
    local sides = {}
    local function side(from, to, width, height)
        local t = Style.texture(frame, layer or "BORDER", r, g, b, a)
        if not t then return end
        t:SetPoint(from, frame, from, 0, 0)
        t:SetPoint(to, frame, to, 0, 0)
        if width then t:SetWidth(width) end
        if height then t:SetHeight(height) end
        sides[#sides + 1] = t
    end
    side("TOPLEFT", "TOPRIGHT", nil, 1)
    side("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    side("TOPLEFT", "BOTTOMLEFT", 1, nil)
    side("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    return sides
end

-- A thin gold line, to part one piece of a window from the next.
function Style.rule(parent, width)
    local rule = Style.texture(parent, "ARTWORK", 0.55, 0.42, 0.18, 0.45)
    if rule then rule:SetSize(width, 1) end
    return rule
end

-- Dresses a window: a dark panel, a gold line round it, a warm band across
-- the top with the title on it. The window can be dragged. Returns the
-- title's text.
function Style.panel(f, title)
    local back = Style.texture(f, "BACKGROUND", unpack(PANEL))
    if back then back:SetAllPoints(f) end
    Style.border(f, unpack(EDGE))
    local band = Style.texture(f, "BORDER", unpack(BAND))
    if band then
        band:SetPoint("TOPLEFT", 1, -1)
        band:SetPoint("TOPRIGHT", -1, -1)
        band:SetHeight(HEADER)
    end
    local under = Style.texture(f, "ARTWORK", LINE[1], LINE[2], LINE[3], 0.6)
    if under then
        under:SetPoint("TOPLEFT", 1, -(HEADER + 1))
        under:SetPoint("TOPRIGHT", -1, -(HEADER + 1))
        under:SetHeight(1)
    end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("TOPLEFT", 12, -8)
    text:SetText(title or "")
    Style.colour(text, Style.GOLD)
    return text
end

-- A flat dark button with a gold edge. SetText changes what it says;
-- button:SetLook(false) greys it.
function Style.button(parent, label, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height or 22)
    local back = Style.texture(b, "BACKGROUND", unpack(BUTTON))
    if back then back:SetAllPoints(b) end
    b.back = back
    b.edges = Style.border(b, LINE[1], LINE[2], LINE[3], 0.72, "ARTWORK")
    local hover = Style.texture(b, "HIGHLIGHT", 0.78, 0.55, 0.18, 0.18)
    if hover then
        hover:SetPoint("TOPLEFT", 1, -1)
        hover:SetPoint("BOTTOMRIGHT", -1, 1)
    end
    local text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    if text then
        text:SetPoint("CENTER", 0, 0)
        Style.colour(text, Style.GOLD)
        if b.SetFontString then b:SetFontString(text) end
    end
    b.label = text
    b:SetText(label)
    b:SetScript("OnMouseDown", function(self)
        Style.fill(self.back, unpack(PRESSED))
    end)
    b:SetScript("OnMouseUp", function(self)
        Style.fill(self.back, unpack(BUTTON))
    end)
    function b:SetLook(on)
        Style.colour(self.label, on and Style.GOLD or Style.MUTED)
        for _, edge in ipairs(self.edges or {}) do
            edge:SetAlpha(on and 1 or 0.45)
        end
    end
    return b
end

-- The x at a window's top right.
function Style.close(f, onClick)
    local b = Style.button(f, "x", 20, 18)
    b:SetPoint("TOPRIGHT", -5, -5)
    b:SetScript("OnClick", onClick or function() f:Hide() end)
    return b
end

-- A list's row: a gold wash under the pointer, and row.mark, a warmer
-- one, to show while the row is picked.
function Style.row(row)
    local mark = Style.texture(row, "BACKGROUND", 0.62, 0.44, 0.14, 0.42)
    if mark then
        mark:SetAllPoints(row)
        mark:Hide()
    end
    row.mark = mark
    local hover = Style.texture(row, "HIGHLIGHT", 0.90, 0.66, 0.22, 0.10)
    if hover then hover:SetAllPoints(row) end
    return row
end

-- A box to type in: dark, with the gold edge.
function Style.input(box)
    local back = Style.texture(box, "BACKGROUND", 0.02, 0.02, 0.025, 0.9)
    if back then
        back:SetPoint("TOPLEFT", -4, 0)
        back:SetPoint("BOTTOMRIGHT", 2, 0)
        local holder = CreateFrame("Frame", nil, box)
        holder:SetPoint("TOPLEFT", -4, 0)
        holder:SetPoint("BOTTOMRIGHT", 2, 0)
        Style.border(holder, LINE[1], LINE[2], LINE[3], 0.55)
    end
    if box.SetFontObject and ChatFontNormal then
        box:SetFontObject(ChatFontNormal)
    end
    if box.SetTextInsets then box:SetTextInsets(2, 2, 0, 0) end
    return box
end
