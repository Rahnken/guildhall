-- How the addon's windows look: near-black panels with rounded corners and
-- a thin gold line round them, gold headings, and dark buttons with a gold
-- edge. The look follows the OneForAll addon's. The rounded shapes are the
-- addon's own pictures (round.tga, ring.tga and their small versions, made
-- by scripts/addon-art.mjs), tinted here.
--
--   shared.style.panel(frame, title)       dresses a window
--   shared.style.button(parent, text, w)   a button
--   shared.style.tab(parent, text, w)      a tab at a window's top
--   shared.style.close(frame)              the x at a window's top right
--   shared.style.rule(parent, width)       a thin gold line
--   shared.style.row(button)               hover and "picked" for a list row
--   shared.style.input(editBox)            a dark box to type in
--   shared.style.font(text, size)          a text's size
--   shared.style.colour(text, colour)      a text's colour

local ADDON, shared = ...

local unpack = unpack or table.unpack

local Style = {}
shared.style = Style

-- Colours, as {r, g, b}: headings, body text, and text that matters less.
Style.GOLD = {0.95, 0.82, 0.50}
Style.TEXT = {0.92, 0.89, 0.82}
Style.MUTED = {0.66, 0.62, 0.54}
-- The same as chat colour codes.
Style.GOLD_CODE, Style.MUTED_CODE = "fff2d180", "ffa89e8a"

-- Text sizes: a window's title, a heading, what is read, and small print.
Style.TITLE, Style.HEADING, Style.BODY, Style.SMALL = 15, 14, 13, 12
-- How tall a window's title band is.
Style.HEADER = 28

local ART = "Interface\\AddOns\\" .. tostring(ADDON or "MankriksFluffers") ..
                "\\"
local PANEL = {0.045, 0.043, 0.050, 0.97}
local BAND = {0.100, 0.078, 0.045, 0.95}
local EDGE = {0.50, 0.38, 0.19, 1}
local LINE = {0.72, 0.50, 0.16}
local BUTTON, PRESSED = {0.085, 0.072, 0.052, 0.98}, {0.150, 0.110, 0.055, 1}
-- The corners of the pictures are this many pixels, a quarter of a side.
local CORNER, CUT = 8, 0.25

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

-- Sets a text's size, keeping its typeface.
function Style.font(text, size)
    if text and text.GetFont and text.SetFont then
        local face, _, flags = text:GetFont()
        if type(face) == "string" then text:SetFont(face, size, flags) end
    end
    return text
end

-- A text in the addon's body colour and size, or the ones given.
function Style.text(parent, size, colour)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Style.font(text, size or Style.BODY)
    return Style.colour(text, colour or Style.TEXT)
end

-- Draws one of the pictures over a frame in nine pieces, so its corners
-- keep their shape at any size. `box` moves it in from the frame's edges:
-- {left, top, right, bottom}, or with `height` in place of bottom, that
-- tall from the top. `flat` leaves the bottom corners square. Returns the
-- pieces, with SetColour and SetAlpha for all of them.
function Style.nine(frame, file, layer, level, colour, box, flat)
    box = box or {}
    local left, top, right = box[1] or 0, box[2] or 0, box[3] or 0
    local bottom, tall = box[4] or 0, box.height
    -- Each edge of a piece: the frame's side it is measured from, and how
    -- far from it.
    local lefts = {
        {"LEFT", left}, {"LEFT", left + CORNER}, {"RIGHT", -(right + CORNER)}
    }
    local rights = {
        {"LEFT", left + CORNER}, {"RIGHT", -(right + CORNER)}, {"RIGHT", -right}
    }
    local middle = tall and {"TOP", -(top + tall - CORNER)} or
                       {"BOTTOM", bottom + CORNER}
    local tops = {{"TOP", -top}, {"TOP", -(top + CORNER)}, middle}
    local bottoms = {
        {"TOP", -(top + CORNER)}, middle,
        tall and {"TOP", -(top + tall)} or {"BOTTOM", bottom}
    }
    local cuts = {{0, CUT}, {CUT, 1 - CUT}, {1 - CUT, 1}}
    local nine = {}
    for row = 1, 3 do
        for column = 1, 3 do
            local piece = frame:CreateTexture(nil, layer)
            if not piece then return nil end
            if piece.SetDrawLayer and level then
                piece:SetDrawLayer(layer, level)
            end
            piece:SetTexture(ART .. file)
            local down = cuts[(flat and row == 3) and 2 or row]
            piece:SetTexCoord(cuts[column][1], cuts[column][2], down[1], down[2])
            piece:SetPoint("TOPLEFT", frame, tops[row][1] .. lefts[column][1],
                           lefts[column][2], tops[row][2])
            piece:SetPoint("BOTTOMRIGHT", frame,
                           bottoms[row][1] .. rights[column][1],
                           rights[column][2], bottoms[row][2])
            nine[#nine + 1] = piece
        end
    end
    function nine:SetColour(r, g, b, a)
        for _, piece in ipairs(self) do piece:SetVertexColor(r, g, b, a or 1) end
    end
    function nine:SetAlpha(a)
        for _, piece in ipairs(self) do piece:SetAlpha(a) end
    end
    nine:SetColour(unpack(colour))
    return nine
end

-- A thin gold line, to part one piece of a window from the next.
function Style.rule(parent, width)
    local rule = Style.texture(parent, "ARTWORK", 0.55, 0.42, 0.18, 0.45)
    if rule and width then rule:SetSize(width, 1) end
    return rule
end

-- Dresses a window: a dark rounded panel, a gold line round it, a warm
-- band across the top with the title on it, and with `icon` the addon's
-- icon before the title. The window can be dragged. Returns the title's
-- text.
function Style.panel(f, title, icon)
    Style.nine(f, "round", "BACKGROUND", 0, PANEL)
    Style.nine(f, "round", "BORDER", 0, BAND, {1, 1, 1, height = Style.HEADER},
               true)
    Style.nine(f, "ring", "ARTWORK", 0, EDGE)
    local under = Style.texture(f, "ARTWORK", LINE[1], LINE[2], LINE[3], 0.6)
    if under then
        under:SetPoint("TOPLEFT", 1, -(Style.HEADER + 1))
        under:SetPoint("TOPRIGHT", -1, -(Style.HEADER + 1))
        under:SetHeight(1)
    end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    local x = 12
    if icon then
        local picture = f:CreateTexture(nil, "OVERLAY")
        if picture then
            picture:SetSize(20, 20)
            picture:SetPoint("TOPLEFT", 10, -5)
            picture:SetTexture(ART .. "icon")
            x = 36
        end
    end
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("TOPLEFT", x, -8)
    text:SetText(title or "")
    Style.font(text, Style.TITLE)
    Style.colour(text, Style.GOLD)
    return text
end

-- A dark rounded button with a gold edge. SetText changes what it says;
-- button:SetLook(false) greys it.
function Style.button(parent, label, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height or 24)
    local back = Style.nine(b, "roundsmall", "BACKGROUND", 0, BUTTON)
    local edge = Style.nine(b, "ringsmall", "BORDER", 0,
                            {LINE[1], LINE[2], LINE[3], 0.8})
    Style.nine(b, "roundsmall", "HIGHLIGHT", 0, {0.78, 0.55, 0.18, 0.2})
    local text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if text then
        text:SetPoint("CENTER", 0, 0)
        Style.font(text, Style.SMALL)
        Style.colour(text, Style.GOLD)
        if b.SetFontString then b:SetFontString(text) end
    end
    b:SetText(label)
    if back then
        b:SetScript("OnMouseDown",
                    function() back:SetColour(unpack(PRESSED)) end)
        b:SetScript("OnMouseUp", function() back:SetColour(unpack(BUTTON)) end)
    end
    function b:SetLook(on)
        Style.colour(text, on and Style.GOLD or Style.MUTED)
        if edge then edge:SetAlpha(on and 1 or 0.45) end
    end
    return b
end

-- A tab at a window's top: plain words, and for the one that is open, a
-- warm plate with a gold line under it. tab:SetActive(true) opens it.
function Style.tab(parent, label, width)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 24)
    local plate = Style.nine(b, "roundsmall", "BACKGROUND", 0,
                             {0.22, 0.155, 0.055, 0.95}, nil, true)
    local under = Style.texture(b, "ARTWORK", 1, 0.80, 0.34, 1)
    if under then
        under:SetPoint("BOTTOMLEFT", 0, 0)
        under:SetPoint("BOTTOMRIGHT", 0, 0)
        under:SetHeight(2)
    end
    Style.nine(b, "roundsmall", "HIGHLIGHT", 0, {0.78, 0.55, 0.18, 0.14}, nil,
               true)
    local text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if text then
        text:SetPoint("CENTER", 0, 0)
        Style.font(text, Style.BODY)
        if b.SetFontString then b:SetFontString(text) end
    end
    b:SetText(label)
    function b:SetActive(on)
        Style.colour(text, on and {1, 0.90, 0.60} or Style.MUTED)
        if plate then plate:SetAlpha(on and 1 or 0) end
        if under then
            if on then under:Show() else under:Hide() end
        end
    end
    b:SetActive(false)
    return b
end

-- The x at a window's top right.
function Style.close(f, onClick)
    local b = Style.button(f, "x", 20, 18)
    b:SetPoint("TOPRIGHT", -6, -5)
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
    Style.nine(box, "roundsmall", "BACKGROUND", 0, {0.02, 0.02, 0.025, 0.9},
               {-5, -1, -3, -1})
    Style.nine(box, "ringsmall", "BORDER", 0, {LINE[1], LINE[2], LINE[3], 0.55},
               {-5, -1, -3, -1})
    if box.SetFontObject and ChatFontNormal then
        box:SetFontObject(ChatFontNormal)
    end
    if box.SetTextInsets then box:SetTextInsets(2, 2, 0, 0) end
    return box
end
