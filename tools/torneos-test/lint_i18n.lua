-- Busca textos del juego (T.text, botones...) que se dibujan sin traducción al inglés en la escena de torneos.
-- Recorre todos los escenarios con el idioma en inglés y lista las frases que Lang.tr deja igual (y que no son nombres de usuario).
-- Uso: texlua tools/torneos-test/lint_i18n.lua      (sale con error si falta alguna)
package.path = "game/?.lua;tools/torneos-test/?.lua;" .. package.path
os.execute("true")
arg = {}
local H = dofile("tools/torneos-test/harness.lua")
local Lang = require("idioma")
Lang.set("en")
local seen = {}
local dict = require("lang_en_torneos")
local outputs = {}
for _, v in pairs(dict) do outputs[v] = true end
local orig = Lang.tr
local SPANISH = {"ción", "ñ", "á", "é", "í", "ó", "ú", " el ", " la ", " los ", " de ", " del ", " para ", " con ", " que ", " no ", " tu "}
Lang.tr = function(s)
    local r = orig(s)
    if Lang.lang == "en" and type(s) == "string" and s:find("%a%a") and not s:find("^[%d%s%p]+$") then
        if r == s and dict[s] == nil and not outputs[s] and not (s == "ABCDEF" or s == "Free" or s:find("^Group %a$") or s:find("Best of") or s:find(" · ", 1, true)) and not s:find("^[%a%d%s%p]*%d[%a%d%s%p]*$") then seen[s] = true end
        -- traducción a medias: quedan palabras españolas
        local low = " " .. r:lower() .. " "
        for _, w in ipairs(SPANISH) do if low:find(w, 1, true) and dict[s] == nil then seen[s .. "   ->   " .. r] = true; break end end
    end
    return r
end
local S = H.scene()
local app = H.app
local ME = H.ME

local function run(f) H.reset(); local ok, err = pcall(f); if not ok then print("ERROR en escenario: " .. tostring(err)) end end
local function hub() return {{room_id = "o1", title = "Copa", format = "single_elim", seeding = "random", best_of = 1, bet = 50, max_players = 8, players = 3, pot = 150,
    payout = "winner", show_seconds = 180, joined = false, host = {user_id = H.uuid(2), username = "ana", display_name = "Ana"}}} end
local function visit(fn) fn(); H.frames(4); H.draw() end

run(function()
    script = H.script
    H.script.tournament_list_open = hub()
    H.script.tournament_mine = {{room_id = "m1", status = "lobby", title = "A", format = "swiss", players = 5, max_players = 8},
        {room_id = "m2", status = "playing", title = "B", format = "double_elim", tournament_id = "t2", players = 8, max_players = 8, out = true}}
    visit(function() S.enter(app, {}) end)
    S.tab = "mine"; H.draw()
    H.script.tournament_list_open = {}; H.script.tournament_mine = {}
    S.enter(app, {}); H.frames(3); H.draw(); S.tab = "mine"; H.draw()
    H.script.tournament_list_open = nil
    S.enter(app, {}); H.frames(2); H.draw()
end)
run(function()
    H.script.tournament_list_open = {}; H.script.tournament_mine = {}
    S.enter(app, {}); H.frames(3); S.view = "create"
    for _, fm in ipairs({"single_elim", "double_elim", "round_robin", "swiss", "groups_then_elim"}) do
        S.form.format = fm
        for _, pay in ipairs({"winner", "podium"}) do for _, bet in ipairs({0, 100}) do
            S.form.payout, S.form.bet, S.form.public = pay, bet, bet == 0
            S.msg = "No se pudo crear el torneo."
            H.draw()
        end end
    end
end)
run(function()
    local function room(host)
        local ms = {}
        for i = 1, 3 do ms[i] = {user_id = H.uuid(i), username = "u" .. i, display_name = H.NAMES[i], ready = i == 1, is_host = i == 1} end
        return {room = {id = "r1", code = "ABCDEF", host = host and ME or H.uuid(1), rules = {format = "swiss", seeding = "rating", best_of = 3}, bet = 50, max_players = 8, status = "lobby"},
            members = ms, config = {title = "", show_seconds = 120, payout = "podium"}}
    end
    H.script.room_state = room(false); S.enter(app, {room_id = "r1"}); H.frames(3); H.draw()
    H.script.room_state = room(true); S.enter(app, {room_id = "r1"}); H.frames(3); S.msg = "Faltan jugadores: hacen falta 4 como mínimo."; H.draw()
end)
for _, case in ipairs({{"single_elim", 8}, {"double_elim", 11}, {"round_robin", 8}, {"swiss", 11}, {"groups_then_elim", 11}}) do
    local fmt, n = case[1], case[2]
    local tl = H.fixture(fmt, n).timeline
    for _, idx in ipairs({1, 2, math.max(1, #tl - 1), #tl}) do
        run(function()
            H.script.tournament_get = H.tournamentData(fmt, n, idx)
            S.enter(app, {tournament_id = "t1", room_id = "r1"}); H.frames(10); H.draw()
            local tabs = {"bracket", "ko", "table", "groups", "rounds"}
            for _, t in ipairs(tabs) do S.sub = t; H.frames(2); H.draw() end
            if app.modal then app.modal.draw() end
            app.modal = nil
            S.dv.hover = next(S.dv.layout and S.dv.layout.nodes or {})
            app.mx, app.my = 400, 300
            H.draw()
        end)
    end
end

local list = {}
for k in pairs(seen) do list[#list + 1] = k end
table.sort(list)
for _, k in ipairs(list) do print(string.format("  [%q] = \"\",", k)) end
print(#list .. " frases sin traducir")
os.exit(#list == 0 and 0 or 1)
