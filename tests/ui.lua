-- Offline-Prüfung der Oberfläche: Texte sichtbar, Seiten, Schalter, Listen, Protokoll, Befehle.
local boot = dofile("tests/uimock.lua")
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1 else failed = failed + 1 end
    print((ok and "PASS " or "FAIL ") .. name .. (ok and "" or " - " .. tostring(err)))
end
local PAGES = { "whispers", "invites", "exceptions", "general", "log" }

-- Spielbild vom 2026-12-27: „Whispers“, alle Hinweise und die Version blieben leer
for _, wait in ipairs({ 0, 10 }) do
    test("alle_texte_sichtbar_nach_oeffnen_" .. wait .. "s_nach_login", function()
        local ui = boot({})
        ui.Advance(wait)
        for _, key in ipairs(PAGES) do
            ui.ns.ToggleWindow(key)
            ui.Advance(3)
            local blank = ui.BlankTexts()
            assert(#blank == 0, key .. " leer: " .. table.concat(blank, " | "))
        end
    end)
end

local function Rows(ui, page)
    local rows = {}
    for _, row in ipairs(ui.ns.pages[page].rows) do rows[row.def.key] = row end
    return rows
end
local function open(page, opts)
    local ui = boot(opts or {})
    ui.ns.ToggleWindow(page)
    ui.Advance(3)
    return ui, page ~= "log" and Rows(ui, page) or nil
end
local function capture(fn)
    local lines, original = {}, print
    print = function(text) lines[#lines + 1] = text end
    local ok, err = pcall(fn)
    print = original
    assert(ok, err)
    return lines
end

test("schrift_zurueck_auf_volle_groesse", function()
    local ui = open("whispers")
    local tab = ui.ns.tabs.whispers.text
    assert(tab.text == "Whispers" and tab.size == 16, "Reiter: " .. tostring(tab.text) .. " " .. tostring(tab.size))
end)

test("fehlende_schrift_nimmt_spielschrift", function()
    local ui = open("whispers", { brokenFont = "Archivo" })
    local title = ui.FindText("Gatewarden")
    assert(title and title.font == STANDARD_TEXT_FONT)
end)

test("aktiver_reiter_ist_blau_mit_dunkler_schrift", function()
    local ui = open("whispers")
    local c, tabs = ui.ns.Theme.color, ui.ns.tabs
    for _, key in ipairs(PAGES) do
        tabs[key]:Click()
        for _, other in ipairs(PAGES) do
            local want = other == key and c.accentInk or c.ink2
            assert(tabs[other].text.color[1] == want[1], key .. "/" .. other)
            assert(ui.ns.pages[other]:IsShown() == (other == key), "Seite " .. other)
        end
    end
end)

test("jeder_schalter_schreibt_und_zuruecksetzen_stellt_her", function()
    for _, page in ipairs({ "whispers", "invites", "exceptions", "general" }) do
        local ui, rows = open(page)
        local db, defaults = ui.ns.db, ui.ns.DEFAULTS
        local function Value(key) if key == "minimapShown" then return not db.minimap.hide end return db[key] end
        local before = {}
        for key, row in pairs(rows) do if row.control then before[key] = Value(key) end end
        for key, row in pairs(rows) do
            if row.control and key ~= "blockWhispers" then
                row.control:Click()
                assert(Value(key) == not before[key], key)
            end
        end
        GatewardenWindow.action:Click()
        for key in pairs(before) do
            local want = defaults[key]
            if key == "minimapShown" then want = true end
            assert(Value(key) == want, "zurückgesetzt: " .. key)
        end
    end
end)

test("abhaengige_zeilen_sind_gesperrt", function()
    local ui, rows = open("whispers")
    rows.blockWhispers.control:Click()
    assert(ui.ns.db.blockWhispers == false)
    for _, key in ipairs({ "useMaxWhisperLevel", "minWhisperLevel", "blockUnknownLevel", "whitelistKeywords" }) do
        assert(rows[key].alpha < 1, key)
        assert(not pcall((rows[key].control or rows[key].plus or rows[key].field).Click, rows[key].control or rows[key].plus or rows[key].field), key .. " klickbar")
    end
end)

test("stufe_bleibt_in_grenzen", function()
    local opts = {}
    local ui, rows = open("whispers", opts)
    ui.ns.db.useMaxWhisperLevel, ui.ns.db.minWhisperLevel = false, 2
    ui.ns.pages.whispers:Refresh()
    local row = rows.minWhisperLevel
    row.minus:Click(); row.minus:Click()
    assert(ui.ns.db.minWhisperLevel == 1, "unten")
    opts.shift = true
    row.plus:Click()
    assert(ui.ns.db.minWhisperLevel == 11, "Umschalt = 10")
    for _ = 1, 12 do row.plus:Click() end
    assert(ui.ns.db.minWhisperLevel == 90 and row.value.text == "90", "oben")
end)

test("textfeld_uebernimmt_verwirft_und_behaelt", function()
    local ui, rows = open("exceptions")
    local field = rows.blockedPlayers.field
    field:SetFocus(); field:SetText("Alice"); field:ClearFocus()
    assert(ui.ns.db.blockedPlayers == "Alice-Realm" and ui.ns.IsBlocked("Alice"))
    field:SetFocus(); field:SetText("Unsinn"); field.scripts.OnEscapePressed(field)
    assert(ui.ns.db.blockedPlayers == "Alice-Realm" and field.text == "Alice-Realm", "Escape verwirft")
    field:SetFocus(); ui.ns.BlockPlayer("Bob"); field:ClearFocus()
    assert(ui.ns.IsBlocked("Bob") and field.text == "Alice-Realm, Bob-Realm", "Rechtsklick geht beim Verlassen nicht verloren")
    field:SetFocus(); field:SetText("Halb"); ui.Advance(5)
    assert(field.text == "Halb", "Eingabe bleibt")
    field.scripts.OnEscapePressed(field)
    GatewardenWindow.action:Click()
    assert(ui.ns.db.blockedPlayers == "Alice-Realm, Bob-Realm", "Zurücksetzen lässt Namen stehen")
end)

test("textfeld_zeigt_kyrillische_namen_in_spielschrift", function()
    local ui, rows = open("exceptions")
    local field = rows.blockedPlayers.field
    ui.ns.BlockPlayer("Вася-Гордунни")
    assert(field.text == "Вася-Гордунни" and field.font == STANDARD_TEXT_FONT, tostring(field.font))
    field:SetFocus(); field:SetText("Bob"); field:ClearFocus()
    assert(field.text == "Bob-Realm" and field.font ~= STANDARD_TEXT_FONT, "wieder Hausschrift")
end)

test("protokoll_knoepfe_zaehler_blaettern_leeren", function()
    local ui = open("log")
    local ns = ui.ns
    assert(ui.FindText("Nobody turned away yet"), "Leerzustand")
    for i = 1, 12 do ns.AddLog("whisper", "Spieler" .. i .. "-Realm", "Text " .. i, 10) end
    ns.AddLog("whisper", nil, "ohne Namen")
    assert(ui.FindText("13") and not ui.FindText("Nobody turned away yet"), "Zähler")
    local rows = ns.pages.log.rows
    assert(not rows[1].allow:IsShown() and not rows[1].ban:IsShown() and not rows[1].answer:IsShown(), "Unbekannt ohne Knöpfe")
    rows[2].ban:Click()
    assert(ns.IsBlocked("Spieler12-Realm") and not rows[2].ban:IsShown() and rows[2].allow:IsShown(), "abweisen")
    rows[2].allow:Click()
    assert(ns.IsAllowed("Spieler12-Realm") and not ns.IsBlocked("Spieler12-Realm"), "durchlassen")
    rows[3].answer:Click()
    assert(ui.calls[#ui.calls][1] == "tell" and ui.calls[#ui.calls][2] == "Spieler11-Realm", "antworten")
    for _ = 1, 30 do ns.pages.log.scripts.OnMouseWheel(ns.pages.log, -1) end
    assert(rows[#rows].entry.name == "Spieler1-Realm", "ganz unten")
    ui.Advance(3)
    assert(#ui.BlankTexts() == 0, "Texte sichtbar")
    GatewardenWindow.action:Click()
    assert(#ns.log == 0 and ui.FindText("Nobody turned away yet") and ui.FindText("0"), "geleert")
end)

test("rechtsklick_menue", function()
    local ui = boot({})
    local entry
    for _, call in ipairs(ui.calls) do if call[1] == "menu" then entry = call end end
    assert(entry and entry[2] == "MENU_UNIT_FRIEND")
    local function Show(data)
        local buttons = {}
        entry[3](nil, { CreateDivider = function() end, CreateTitle = function() end, CreateButton = function(_, text, fn) buttons[text] = fn end }, data)
        return buttons
    end
    assert(next(Show({})) == nil and next(Show(nil)) == nil, "ohne Namen nichts")
    Show({ name = "Troll", server = "Ferne" })["Always turn away"]()
    assert(ui.ns.IsBlocked("Troll-Ferne"))
    local after = Show({ name = "Troll", server = "Ferne" })
    assert(after["Always let through"] and not after["Always turn away"])
end)

test("befehle_und_escape", function()
    local ui = boot({})
    SlashCmdList.GATEWARDEN("log")
    assert(GatewardenWindow:IsShown() and ui.ns.db.window.page == "log")
    assert(UISpecialFrames[1] == "GatewardenWindow", "Escape schließt")
    ui.Advance(3)
    local lines = capture(function() SlashCmdList.GATEWARDEN("debug") end)
    assert(#lines == 1 and lines[1]:find("0 empty"), lines[1])
    ui.ns.db.window.x, ui.ns.db.window.y = 900, 900
    SlashCmdList.GATEWARDEN("reset")
    assert(ui.ns.db.window.x == nil, "Position zurück")
end)

test("uebersetzungen_vollstaendig", function()
    local used, code = {}, ""
    for _, file in ipairs({ "Core", "Block", "Window", "Launcher" }) do
        local handle = assert(io.open("src/" .. file .. ".lua", "rb"))
        local source = handle:read("*a")
        handle:close()
        code = code .. source
        for text in source:gmatch('L%["(.-)"%]') do used[text] = true end
        if file == "Window" then
            for _, field in ipairs({ "label", "intro", "hint" }) do
                for text in source:gmatch("[ {]" .. field .. ' = "(.-)"') do used[text] = true end
            end
        end
    end
    local german = boot({ locale = "deDE" }).ns.L
    local count = 0
    for text in pairs(used) do
        count = count + 1
        assert(rawget(german, text), "fehlt deutsch: " .. text)
    end
    assert(count > 40, "zu wenige Texte gefunden: " .. count)
    local handle = assert(io.open("src/Locales.lua", "rb"))
    local source = handle:read("*a")
    handle:close()
    for text in source:gmatch('L%["(.-)"%] =') do assert(code:find('"' .. text .. '"', 1, true), "unbenutzt: " .. text) end
end)

print(("%d bestanden, %d fehlgeschlagen"):format(passed, failed))
os.exit(failed > 0 and 1 or 0)
