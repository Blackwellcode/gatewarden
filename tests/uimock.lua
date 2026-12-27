-- Nachgebildete WoW-Oberfläche für tests/ui.lua und tests/preview.lua: baut das Addon auf und führt die Uhr.
local unpack = table.unpack or unpack
return function(opts)
local WIDTHS = opts.widths or {}
local ANCHOR = { TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 }, LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 },
    RIGHT = { 1, 0.5 }, BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 } }
local LAYER = { BACKGROUND = 0, BORDER = 10, ARTWORK = 20, OVERLAY = 30 }
local all, methods = {}, {}
local now, timers, fontReady, calls = 0, {}, {}, {}

-- Das Spiel lädt eine Schrift erst, wenn sie gebraucht wird, je Datei und Größe. Bis dahin misst es falsche Breiten,
-- und Text, der vorher gesetzt wurde, bleibt leer, bis ihn jemand mit anderem Inhalt neu setzt (Spielbild 2026-12-27).
local FONT_DELAY = opts.fontDelay or 0.2
local function Ready(o)
    local key = tostring(o.font) .. "#" .. tostring(o.size)
    fontReady[key] = fontReady[key] or now + FONT_DELAY
    return now >= fontReady[key]
end
local function Layout(o) o.blank = not Ready(o) end

local function New(kind, parent)
    local o = setmetatable({ kind = kind, parent = parent, points = {}, scripts = {}, kids = {}, shown = true, alpha = 1, w = 0, h = 0, order = #all + 1 }, { __index = methods })
    local region = kind == "Texture" or kind == "FontString"
    o.level = parent and parent.level + (region and 0 or 1) or 0
    all[#all + 1] = o
    if parent and kind ~= "Texture" and kind ~= "FontString" then parent.kids[#parent.kids + 1] = o end
    return o
end

local function TextWidth(o)
    local font, sum = WIDTHS[(o.font or ""):match("[^\\]+$")] or WIDTHS["Barlow-Medium.ttf"] or {}, 0
    for ch in (o.text or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do sum = sum + (font[ch] or 0.6) end
    return sum * (o.size or 12)
end

local function Rect(o)
    if o == UIParent then return 0, 0, 1920, 1080 end
    local w, h = o.w, o.h
    if o.kind == "FontString" then
        if w == 0 then w = TextWidth(o) end
        h = (o.size or 12) * 1.2 * (o.wrap and math.ceil(TextWidth(o) / w) or 1)
    end
    local xs, ys = {}, {}
    for point, p in pairs(o.points) do
        local l, b, r, t = Rect(p.rel or o.parent)
        local own, other = ANCHOR[point], ANCHOR[p.relPoint]
        xs[own[1]] = l + (r - l) * other[1] + p.x
        ys[own[2]] = b + (t - b) * other[2] + p.y
    end
    local function Solve(set, size)
        if set[0] and set[1] then return set[0], set[1] end
        if set[0] then return set[0], set[0] + size end
        if set[1] then return set[1] - size, set[1] end
        assert(set[0.5], "ohne Anker: " .. tostring(o.text or o.texture or o.kind))
        return set[0.5] - size / 2, set[0.5] + size / 2
    end
    local l, r = Solve(xs, w)
    local b, t = Solve(ys, h)
    return l, b, r, t
end

function methods:SetPoint(point, a, b, c, d)
    local p
    if type(a) == "number" or a == nil then
        p = { rel = self.parent, relPoint = point, x = a or 0, y = b or 0 }
    elseif type(b) == "string" then
        p = { rel = a, relPoint = b, x = c or 0, y = d or 0 }
    else
        p = { rel = a, relPoint = point, x = b or 0, y = c or 0 }
    end
    self.points[point] = p
end
function methods:ClearAllPoints() self.points = {} end
function methods:SetSize(w, h) self.w, self.h = w, h end
function methods:SetWidth(w) self.w = w end
function methods:SetHeight(h) self.h = h end
function methods:GetCenter() local l, b, r, t = Rect(self); return (l + r) / 2, (b + t) / 2 end
function methods:CreateTexture(_, layer, _, sub) local t = New("Texture", self); t.layer = LAYER[layer or "ARTWORK"] + (sub or 0); return t end
function methods:CreateFontString(_, layer) local t = New("FontString", self); t.layer = LAYER[layer]; return t end
function methods:SetTexture(path) self.texture = path end
function methods:SetTexCoord(...) self.coord = { ... } end
function methods:SetVertexColor(...) self.color = { ... } end
function methods:SetTextColor(...) self.color = { ... } end
function methods:SetFont(path, size)
    assert(type(path) == "string" and type(size) == "number", "SetFont ohne Schrift oder Größe")
    if opts.brokenFont and path:find(opts.brokenFont, 1, true) then return false end
    if self.font ~= path or self.size ~= size then
        self.font, self.size = path, size
        Layout(self)
    end
    return true
end
function methods:GetFont() return self.font, self.size, "" end
function methods:SetText(text)
    text = tostring(text or "")
    if text ~= self.text then
        self.text = text
        Layout(self)
        if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
    end
end
function methods:GetStringWidth() return self.blank and 0 or math.min(TextWidth(self), self.w > 0 and self.w or math.huge) end
function methods:IsVisible() local o = self; while o do if not o.shown then return false end o = o.parent end return true end
function methods:GetText() return self.text or "" end
function methods:SetWordWrap(on) self.wrap = on end
function methods:SetJustifyH(j) self.justify = j end
function methods:GetUnboundedStringWidth() return Ready(self) and TextWidth(self) or #(self.text or "") * 100 end
function methods:IsTruncated() return self.w > 0 and not self.wrap and TextWidth(self) > self.w end
function methods:SetScript(name, fn) self.scripts[name] = fn end
function methods:SetAlpha(a) self.alpha = a end
function methods:IsShown() return self.shown end
function methods:HasFocus() return self.focus == true end
function methods:SetFocus() self.focus = true; if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end end
function methods:ClearFocus()
    if not self.focus then return end
    self.focus = false
    if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
end
function methods:EnableMouse(on) self.mouse = on end
function methods:SetTextInsets(left) self.inset = left end
function methods:GetWidth() return self.w end
function methods:GetChildren() return unpack(self.kids) end
function methods:Show() local was = self.shown; self.shown = true; if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function methods:Hide() self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
function methods:SetShown(on) if on then self:Show() else self:Hide() end end
function methods:Click(button)
    assert(self.mouse ~= false, "Klick auf gesperrtes Element")
    assert(self:IsVisible(), "Klick auf unsichtbares Element")
    self.scripts.OnClick(self, button or "LeftButton")
end
for _, name in ipairs({ "SetFrameStrata", "SetToplevel", "SetClampedToScreen", "SetMovable", "EnableMouseWheel", "RegisterForDrag",
    "RegisterEvent", "UnregisterEvent", "SetShadowOffset", "SetAutoFocus", "SetMaxLetters", "SetCursorPosition",
    "StartMoving", "StopMovingOrSizing", "Play", "SetFromAlpha", "SetToAlpha", "SetDuration", "SetSmoothing" }) do
    methods[name] = function() end
end
function methods:CreateAnimationGroup() return New("Group") end
function methods:CreateAnimation() return New("Animation") end

local function noop() end
UIParent = New("Frame")
function CreateFrame(kind, name, parent) local f = New(kind, parent or UIParent); if name then _G[name] = f end; return f end
PixelUtil = { SetWidth = function(r, w) r:SetWidth(w) end, SetHeight = function(r, h) r:SetHeight(h) end, SetSize = function(r, w, h) r:SetSize(w, h) end }
STANDARD_TEXT_FONT, UISpecialFrames, SlashCmdList = "game", {}, {}
function GetLocale() return opts.locale or "enUS" end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function date() return "14:3" .. #calls % 10 end
function GetTime() return now end
function GetNormalizedRealmName() return "Realm" end
function GetMaxPlayerLevel() return 90 end
function IsShiftKeyDown() return opts.shift == true end
function IsInGuild() return false end
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = now + delay, fn = fn } end }
MuteSoundFile, UnmuteSoundFile, hooksecurefunc, ChatFrame_AddMessageEventFilter = noop, noop, noop, noop
ChatFrame_SendTell = function(name) calls[#calls + 1] = { "tell", name } end
Menu = { ModifyMenu = function(tag, fn) calls[#calls + 1] = { "menu", tag, fn } end }
C_AddOns = { IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() return "2.0.0" end }
GameTooltip = setmetatable({}, { __index = function() return noop end })
Settings = { RegisterCanvasLayoutCategory = function(panel) PANEL = panel; return {} end, RegisterAddOnCategory = noop }
function LibStub() return { NewDataObject = function(_, _, o) return o end, Register = noop, Hide = function() calls[#calls + 1] = { "minimap", false } end, Show = function() calls[#calls + 1] = { "minimap", true } end } end


local ns = {}
for _, file in ipairs({ "Locales", "Theme", "Core", "Block", "Kit", "Window", "Launcher" }) do
    assert(loadfile("src/" .. file .. ".lua"))("Gatewarden", ns)
end
local function Fire(event, ...) ns.eventFrame.scripts.OnEvent(ns.eventFrame, event, ...) end

local ui = { ns = ns, all = all, calls = calls, Rect = Rect, TextWidth = TextWidth, Fire = Fire }
function ui.Advance(seconds)
    local stop = now + seconds
    while true do
        local best
        for i, t in ipairs(timers) do if t.at <= stop and (not best or t.at < timers[best].at) then best = i end end
        if not best then break end
        local t = table.remove(timers, best)
        now = math.max(now, t.at)
        t.fn()
    end
    now = stop
end
-- Text, der sichtbar sein müsste, im Spiel aber leer bliebe
function ui.BlankTexts()
    local found = {}
    for _, o in ipairs(all) do
        if (o.kind == "FontString" or o.kind == "EditBox") and (o.text or "") ~= "" and o.blank and o:IsVisible() then found[#found + 1] = o.text end
    end
    return found
end
function ui.FindText(text)
    for _, o in ipairs(all) do if o.kind == "FontString" and o.text == text and o:IsVisible() then return o end end
end
GatewardenDB, SilentBlockDB = opts.db, nil
Fire("ADDON_LOADED", "Gatewarden")
Fire("PLAYER_LOGIN")
return ui
end
