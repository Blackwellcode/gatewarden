-- Masterwork 1.0.0 · house: blackwellcode 1.2.0 · signature: the gate rail, one blue tick per visitor turned away
-- critique: pending the in-game screenshot review
-- waive R3 · blue accent #40D0FF · chosen by the owner for this addon and its PvP sibling, so both read as one family
-- waive R9 · settings window opens centered · opened on purpose out of combat, movable, position remembered
-- Alle Farben, Schriften, Größen und Medienpfade des Addons stehen hier. Frame-Code nennt nur Tokens.
-- Blau heißt überall dasselbe: an, ausgewählt, dein Wert.
local addonName, ns = ...
local T = {}
ns.Theme = T

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\Media\\"

local function hex(h, a)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a or 1 }
end

T.color = {
    surface = hex("16171A", 0.97),
    surface2 = hex("1F2126"),
    ink = hex("ECEBE6"),
    ink2 = hex("C9C8C2"),
    muted = hex("9B9EA6"),
    rule = hex("2C2F36"),
    accent = hex("40D0FF"),
    accentHover = hex("7ADFFF"),
    accentPress = hex("2BA6D0"),
    accentInk = hex("16171A"),
    control = hex("31343C"),
    controlHover = hex("3D414B"),
    controlPress = hex("121316"),
    shadow = hex("000000", 0.6),
}
T.font = {
    display = MEDIA .. "Archivo-Black.ttf",
    body = MEDIA .. "Barlow-Medium.ttf",
}
T.size = { title = 26, figure = 30, page = 20, value = 18, body = 16, small = 14 }
T.radius = { panel = 4, control = 3 }
T.motion = { base = 0.25 }
T.settle = { 0, 0.3, 1.2 } -- Sekunden nach dem Öffnen, zu denen alle Texte neu gesetzt werden
T.media = MEDIA
T.white = "Interface\\Buttons\\WHITE8x8"
T.window = { width = 760, height = 560, rail = 26, sidebar = 164, header = 72, footer = 56, pad = 20, icon = 38 }
T.rail = { edge = 3, inset = 14, tick = 9, mark = 17, markHeight = 3 }
T.row = { plain = 44, hint = 60, field = 42, log = 50, head = 70, gap = 12, inset = 14 }
