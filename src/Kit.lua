-- Kit: Bausteine der Oberfläche im Hausstil (Text, runde Flächen, Knöpfe, Schalter, Textfeld).
local _, ns = ...
local TH = ns.Theme
local C = TH.color
local K = {}
ns.Kit = K

local function Tint(region, c, alpha)
    local set = region.SetTextColor or region.SetVertexColor
    set(region, c[1], c[2], c[3], alpha or c[4])
end
K.Tint = Tint

-------------------------------------------------------------------------------
-- Text
-------------------------------------------------------------------------------
-- Barlow kennt nur lateinische Zeichen: Kyrillisch, Koreanisch und Chinesisch zeigt die Spielschrift
local function NeedsGameFont(text)
    return text ~= nil and text:find("[\206-\223\225-\237]") ~= nil
end

local function SetFont(fs, size)
    local path = NeedsGameFont(fs.content) and STANDARD_TEXT_FONT or TH.font[fs.role]
    if not fs:SetFont(path, size, "") then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
end

-- Das Spiel lädt eine Schriftdatei erst beim ersten Gebrauch. Bis dahin misst es falsche Breiten, und schon gesetzter
-- Text bleibt leer. Darum merkt sich jeder Text Inhalt und Breite und wird nach dem Öffnen neu gesetzt (K.Settle).
local texts = {}  -- alle Beschriftungen
local fitters = {} -- Knöpfe und Felder, die sich nach der Schrift richten

-- role: "display" (Titel, Zahlen) oder "body"
function K.Label(parent, size, color, role)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs.role, fs.baseSize = role or "body", size
    SetFont(fs, size)
    fs:SetShadowOffset(0, 0)
    fs:SetJustifyH("LEFT")
    Tint(fs, color)
    texts[#texts + 1] = fs
    return fs
end

local function Lay(fs)
    local width, size = fs.fit, fs.baseSize
    SetFont(fs, size)
    if width then
        fs:SetWordWrap(fs.wraps)
        fs:SetWidth(width)
    end
    fs:SetText(fs.content)
    if not width or fs.wraps then return end
    while size > TH.size.small and fs:GetUnboundedStringWidth() > width do
        size = size - 1
        SetFont(fs, size)
    end
end

-- Text in eine feste Breite setzen: erst bis zur kleinsten Hausgröße verkleinern, dann kürzt das Spiel mit „…“
function K.SetText(fs, text, width)
    fs.content, fs.fit, fs.wraps = text, width, false
    Lay(fs)
end

function K.Paragraph(fs, text, width)
    fs.content, fs.fit, fs.wraps = text, width, true
    Lay(fs)
end

local function Redraw()
    for _, fs in ipairs(texts) do
        if fs.content then
            fs:SetText("") -- gleicher Inhalt allein löst kein neues Zeichnen aus
            Lay(fs)
        end
    end
    for _, fit in ipairs(fitters) do fit() end
end

-- Alle Texte neu setzen: sofort und noch einige Male, bis langsame Datenträger die Schrift sicher geliefert haben
function K.Settle()
    Redraw()
    for _, delay in ipairs(TH.settle) do C_Timer.After(delay, Redraw) end
end

-- Schriften schon beim Einloggen in allen Größen anfordern
function K.Preload()
    local holder = CreateFrame("Frame", nil, UIParent)
    holder:SetSize(1, 1)
    holder:SetPoint("TOPLEFT")
    holder:SetAlpha(0)
    local largest = 0
    for _, size in pairs(TH.size) do largest = math.max(largest, size) end
    for role in pairs(TH.font) do
        for size = TH.size.small, largest do -- auch die Zwischengrößen, auf die Lay verkleinert
            local fs = K.Label(holder, size, C.ink, role)
            fs:SetPoint("TOPLEFT")
            K.SetText(fs, "Ag 0")
        end
    end
end

-- Für /gatewarden debug: sichtbare Texte ohne gezeichnete Breite
function K.EmptyTexts()
    local shown, empty = 0, {}
    for _, fs in ipairs(texts) do
        if fs.content and fs.content ~= "" and fs:IsVisible() then
            shown = shown + 1
            if fs:GetStringWidth() < 1 then empty[#empty + 1] = fs.content end
        end
    end
    return shown, empty
end

-------------------------------------------------------------------------------
-- Flächen
-------------------------------------------------------------------------------
-- Haarlinie: genau ein Bildschirmpunkt
function K.Rule(parent, vertical)
    local t = parent:CreateTexture(nil, "BORDER")
    t:SetTexture(TH.white)
    Tint(t, C.rule)
    if vertical then PixelUtil.SetWidth(t, 1, 1) else PixelUtil.SetHeight(t, 1, 1) end
    return t
end

local PART = { round = 0.25, ring = 0.25, circle = 0.49, shadow = 0.375 } -- Anteil der Ecke an der Textur

-- Runde Fläche aus neun Teilen. out: Auslauf nach außen (Schatten)
function K.Round(frame, name, corner, color, layer, sub, out)
    local f, parts = PART[name], {}
    out = out or 0
    local function Part(l, r, t, b)
        local tex = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
        tex:SetTexture(TH.media .. name)
        tex:SetTexCoord(l, r, t, b)
        parts[#parts + 1] = tex
        return tex
    end
    local function Corner(point, x, y, ...)
        local tex = Part(...)
        tex:SetSize(corner, corner)
        tex:SetPoint(point, frame, point, x, y)
        return tex
    end
    local g = 1 - f
    local tl, tr = Corner("TOPLEFT", -out, out, 0, f, 0, f), Corner("TOPRIGHT", out, out, g, 1, 0, f)
    local bl, br = Corner("BOTTOMLEFT", -out, -out, 0, f, g, 1), Corner("BOTTOMRIGHT", out, -out, g, 1, g, 1)
    local function Between(a, aPoint, b, bPoint, ...)
        local tex = Part(...)
        tex:SetPoint("TOPLEFT", a, aPoint)
        tex:SetPoint("BOTTOMRIGHT", b, bPoint)
    end
    Between(tl, "TOPRIGHT", tr, "BOTTOMLEFT", f, g, 0, f)
    Between(bl, "TOPRIGHT", br, "BOTTOMLEFT", f, g, g, 1)
    Between(tl, "BOTTOMLEFT", bl, "TOPRIGHT", 0, f, f, g)
    Between(tr, "BOTTOMLEFT", br, "TOPRIGHT", g, 1, f, g)
    Between(tl, "BOTTOMRIGHT", br, "TOPLEFT", f, g, f, g)
    local shape = {}
    function shape:SetColor(c) for _, tex in ipairs(parts) do Tint(tex, c) end end
    function shape:SetShown(on) for _, tex in ipairs(parts) do tex:SetShown(on) end end
    shape:SetColor(color)
    return shape
end

-------------------------------------------------------------------------------
-- Knöpfe: sichtbare Kachel, blauer Rand beim Darüberfahren, gedrückt rückt der Inhalt 1 Punkt nach unten
-------------------------------------------------------------------------------
local QUIET = { idle = C.control, over = C.controlHover, down = C.controlPress, ring = C.rule, face = C.ink2, lit = C.ink }
local PRIMARY = { idle = C.accent, over = C.accentHover, down = C.accentPress, ring = C.accent, face = C.accentInk, lit = C.accentInk }

local function Tile(parent, width, height, look)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    b.bg = K.Round(b, "round", TH.radius.control, look.idle)
    b.ring = K.Round(b, "ring", TH.radius.control, look.ring, "BORDER")
    local over, down = false, false
    local function Refresh()
        b.bg:SetColor(down and look.down or over and look.over or look.idle)
        b.ring:SetColor(over and C.accent or look.ring)
        b.face:SetPoint("CENTER", 0, down and -1 or 0)
        Tint(b.face, over and look.lit or look.face)
    end
    b.Refresh = Refresh
    b:SetScript("OnMouseDown", function() down = true; Refresh() end)
    b:SetScript("OnMouseUp", function() down = false; Refresh() end)
    b:SetScript("OnHide", function() over, down = false, false; Refresh() end)
    b:SetScript("OnEnter", function(self)
        over = true
        Refresh()
        if not self.tipName then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.tipName, 1, 1, 1, 1, true)
        if self.tipText then GameTooltip:AddLine(self.tipText, C.ink2[1], C.ink2[2], C.ink2[3], true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        over, down = false, false
        Refresh()
        GameTooltip:Hide()
    end)
    return b
end

function K.IconButton(parent, glyph, size, tipName, tipText)
    local b = Tile(parent, size, size, QUIET)
    b.tipName, b.tipText = tipName, tipText
    b.face = b:CreateTexture(nil, "ARTWORK")
    b.face:SetTexture(TH.media .. "glyph-" .. glyph)
    b.face:SetSize(size * 0.55, size * 0.55)
    b.Refresh()
    return b
end

function K.TextButton(parent, text, onClick, primary)
    local b = Tile(parent, 96, 32, primary and PRIMARY or QUIET)
    b.face = K.Label(b, TH.size.body, C.ink)
    local function Fit() b:SetWidth(math.max(96, math.ceil(b.face:GetUnboundedStringWidth()) + 32)) end
    function b:SetLabel(label)
        K.SetText(self.face, label)
        Fit()
    end
    fitters[#fitters + 1] = Fit
    b:SetLabel(text)
    b:SetScript("OnClick", onClick)
    b.Refresh()
    return b
end

-- Schalter: an = blaue Spur mit dunklem Knopf rechts, aus = graue Spur mit gedämpftem Knopf links
function K.Switch(parent, onClick)
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(44, 24)
    s.track = K.Round(s, "circle", 12, C.control)
    s.knob = s:CreateTexture(nil, "ARTWORK")
    s.knob:SetTexture(TH.media .. "circle")
    s.knob:SetSize(18, 18)
    local on, over = false, false
    local function Refresh()
        s.track:SetColor(on and (over and C.accentHover or C.accent) or over and C.controlHover or C.control)
        Tint(s.knob, on and C.accentInk or over and C.ink or C.muted)
    end
    s:SetScript("OnEnter", function() over = true; Refresh() end)
    s:SetScript("OnLeave", function() over = false; Refresh() end)
    s:SetScript("OnHide", function() over = false; Refresh() end)
    s:SetScript("OnClick", onClick)
    function s:SetOn(value)
        on = value
        self.knob:ClearAllPoints()
        self.knob:SetPoint(on and "RIGHT" or "LEFT", on and -3 or 3, 0)
        Refresh()
    end
    return s
end

-- Textfeld: übernimmt beim Verlassen und mit Eingabe, Escape verwirft
function K.Field(parent, width, read, write)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(width, 30)
    e:SetAutoFocus(false)
    e:SetMaxLetters(0) -- unbegrenzt: eine gekürzte Liste würde beim Verlassen gespeichert
    e:SetTextInsets(10, 10, 0, 0)
    local function Font()
        local path = NeedsGameFont(e:GetText()) and STANDARD_TEXT_FONT or TH.font.body
        if not e:SetFont(path, TH.size.body, "") then e:SetFont(STANDARD_TEXT_FONT, TH.size.body, "") end
    end
    Font()
    e:SetScript("OnTextChanged", Font)
    Tint(e, C.ink)
    K.Round(e, "round", TH.radius.control, C.controlPress)
    local ring = K.Round(e, "ring", TH.radius.control, C.control, "BORDER")
    local cancelled, before = false, ""
    e:SetScript("OnEditFocusGained", function(self) cancelled, before = false, self:GetText(); ring:SetColor(C.accent) end)
    e:SetScript("OnEnterPressed", e.ClearFocus)
    e:SetScript("OnEscapePressed", function(self) cancelled = true; self:ClearFocus() end)
    e:SetScript("OnEditFocusLost", function(self)
        ring:SetColor(C.control)
        if not cancelled and self:GetText() ~= before then write(self:GetText()) end
        self:SetText(read())
        self:SetCursorPosition(0)
    end)
    function e:Reload()
        if self:HasFocus() then return end
        self:SetText(read())
        self:SetCursorPosition(0)
    end
    fitters[#fitters + 1] = function()
        if e:HasFocus() then return end -- nie mitten in der Eingabe neu setzen
        e:SetText("")
        e:Reload()
        Font()
    end
    return e
end
