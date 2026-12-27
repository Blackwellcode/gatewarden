-- Führt die Oberfläche mit einer nachgebildeten WoW-API aus und schreibt die Zeichenliste für preview.py.
-- Aufruf über tests/preview.py: lua tests/preview.lua <Sprache> <Seite> <Zeilenbreiten.lua>
local locale, pageKey, widthsPath = arg[1], arg[2], arg[3]
local ui = dofile("tests/uimock.lua")({ locale = locale, widths = dofile(widthsPath) })
local ns, all, Rect, TextWidth = ui.ns, ui.all, ui.Rect, ui.TextWidth
if pageKey ~= "empty" then -- Beispieldaten nur für die Vorschau
    ns.AddLog("whisper", "Testspieler-Realm", "Kurzer Beispieltext", 12)
    ns.AddLog("group", "Anderer-Realm")
    ns.AddLog("guild", "Dritter-Realm", "Beispielgilde")
    ns.AddLog("whisper", "Langernamexyz-DasSyndikat", ("Langer Beispieltext für die Kürzung. "):rep(5), 10)
    ns.AddLog("whisper", "Langernamexyz-DasSyndikat", ("Langer Beispieltext für die Kürzung. "):rep(5), 10)
    ns.AddLog("duel", "Fünfter")
end
PANEL.scripts.OnShow(PANEL)
SlashCmdList.GATEWARDEN("")
for key in pairs(ns.pages) do if ns.db.window.page ~= key then ns.ToggleWindow(key) end end -- alle Seiten einmal bauen und zeichnen
if ns.db.window.page ~= (pageKey == "empty" and "log" or pageKey) then ns.ToggleWindow(pageKey == "empty" and "log" or pageKey) end
assert(GatewardenWindow:IsShown())
ui.Advance(3)
for _, text in ipairs(ui.BlankTexts()) do io.stderr:write("LEER: ", text, "\n") end

local wl, wb, wr, wt = Rect(GatewardenWindow)
local function Visible(o)
    local alpha, inside = 1, false
    while o do
        if not o.shown then return nil end
        if o == GatewardenWindow then inside = true end
        alpha, o = alpha * o.alpha, o.parent
    end
    return inside and alpha or nil
end
for _, o in ipairs(all) do
    local alpha = (o.kind == "Texture" or o.kind == "FontString" or o.kind == "EditBox") and Visible(o)
    if alpha then
        local l, b, r, t = Rect(o)
        local c = o.color or { 1, 1, 1, 1 }
        local isText = o.kind ~= "Texture"
        if isText and (l < wl or r > wr + 0.5 or b < wb or t > wt) then io.stderr:write("AUSSERHALB: ", o.text or "", "\n") end
        if isText and o.w > 0 and not o.wrap and TextWidth(o) > o.w then io.stderr:write("GEKÜRZT: ", o.text or "", "\n") end
        io.write(table.concat({ o.level * 100 + (o.layer or 30), o.order, isText and "T" or "X", l - wl + (o.inset or 0), wt - t, r - wl, wt - b,
            c[1], c[2], c[3], (c[4] or 1) * alpha, ((isText and o.font or o.texture) or ""):match("[^\\]*$"), o.size or 0,
            isText and (o.justify or "LEFT") or table.concat(o.coord or { 0, 1, 0, 1 }, ","), o.wrap and 1 or 0, isText and (o.text or "") or "" }, "\t"), "\n")
    end
end
