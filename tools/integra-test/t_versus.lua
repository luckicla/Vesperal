-- Arnés de la presentación «VS» (online/versus.lua) al empezar cada partida online: duelo rápido contra un bot,
-- clasificatoria, todos contra todos con 3, 4 y 6 jugadores, cooperativo (grupo contra el jefe) y relevos por equipos.
-- Comprueba: que sale una vez por partida (no al reconectar), que bloquea jugadas y eventos mientras dura, que se salta
-- con clic / Espacio solo tras el primer segundo, que respeta «sin movimiento» y que la partida sigue después.
-- Uso: SRV=<repo del servidor> texlua t_versus.lua [shots]   (capturas en /tmp/vs-*.png y tira /tmp/vs-tira.png)
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(7)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end}
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
Api.get_shop = function(cb) cb(true, dofile("./shopdata.lua")) end
-- cosméticos de ejemplo (los que ya tienen arte en el juego)
Api.get_cosmetics = function(ids, cb)
    local out = {}
    for _, id in ipairs(ids or {}) do out[id] = {} end
    out[ME] = {frame = "frame:brasas"}
    cb(true, out)
end
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
assert(#On.errors == 0, "escenas online sin cargar")
local VS = require("online.versus")
local shots = arg[1] == "shots"
local errors = {}
local cur, curName
function app:go(name, args) self.went = {name, args} end
local function enter(modname, args, sceneName)
    cur, curName = require(modname), sceneName or modname
    app.sceneName = sceneName or modname:match("[^.]+$")
    app.scene = cur
    app.went = nil
    local ok, err = pcall(cur.enter, app, args)
    if not ok then errors[#errors + 1] = curName .. ".enter: " .. tostring(err) end
end
local function step()
    app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
    app.mx, app.my = 640, 360
    FS.now = FS.now + 1/30
    for _, m in pairs(FS.matches) do FS.bots(m) end
    if cur.update then local ok, err = pcall(cur.update, app, 1/30); if not ok then errors[#errors + 1] = curName .. ".update: " .. tostring(err) end end
    REC.reset(); app.hits = {}
    local ok, err = xpcall(cur.draw, debug.traceback, app)
    if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
end
local function frames(n) for _ = 1, n do step() end end
local function drew(text)
    for _, op in ipairs(REC.log or {}) do
        for _, v in pairs(op) do if type(v) == "string" and v:find(text, 1, true) then return true end end
    end
    return false
end
local strip = {}
local function shot(name, inStrip)
    if not shots then return end
    REC.reset(); app.hits = {}
    pcall(cur.draw, app)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
    if inStrip then strip[#strip + 1] = "/tmp/" .. name .. ".png" end
    REC.reset(); app.hits = {}
    pcall(cur.draw, app)          -- (para que drew() siga viendo el último fotograma)
end
-- avanza hasta el instante t de la presentación (en fotogramas reales, para que suenen y vuelen las cosas)
local function until_(t)
    local c = VS.current()
    local guard = 0
    while c and (app.t - c.t0) < t and guard < 400 do step(); guard = guard + 1; c = VS.current() end
end
local function waitIntro(n)
    for _ = 1, n or 90 do
        if VS.active() then return true end
        step()
    end
    return VS.active()
end

-- ==== 1. Duelo rápido contra el bot (desde la cola) ==================================================
local BOT = {user_id = "u-bot", name = "Aldara_93", username = "aldara_93", avatar = "art/retratos/hada.png", rating = 1234,
    level = 2, wins = 40, losses = 31}
local mB = FS.newMatch("m-vs1", "duel", {ME, "u-bot"}, {turn_seconds = 60, best_of = 1}, BOT)
enter("online.scenes.match_duel", {match_id = "m-vs1", room_id = "room-vs1", mode = "duel", fresh = true, back = "menu"}, "match_duel")
assert(waitIntro(), "duelo: empieza la presentación")
local MD = require("online.scenes.match_duel")
local stt = MD._state()
local c = VS.current()
assert(#c.list == 2 and c.list[1].me and not c.list[2].me, "duelo: tú y el rival")
assert(c.label == "Duelo rápido", "duelo: rótulo «Duelo rápido» (" .. tostring(c.label) .. ")")
assert(c.list[1].rect.x < 640 and c.list[2].rect.x > 640, "duelo: tú a la izquierda y el rival a la derecha")
local sounds0 = app.sounds or 0
until_(.3); shot("vs-duelo-1-entrada", true)
-- bloquea jugadas y eventos
assert(#stt.queue > 0, "duelo: los eventos esperan a que acabe la presentación")
assert(MD.mousepressed(app, 640, 600, 1) == true and VS.active(), "duelo: un clic antes del primer segundo no la salta")
until_(.62); shot("vs-duelo-2-golpe", true)
assert((app.sounds or 0) - sounds0 >= 2, "duelo: suena el golpe")
assert(drew("Aldara_93"), "duelo: el nombre del bot en su ficha")
until_(1.2); shot("vs-duelo-3-vs", true)
until_(1.95); shot("vs-duelo-4-viaje", true)
until_(2.4); shot("vs-duelo-5-tres", true)
assert(drew("3"), "duelo: cuenta atrás 3")
until_(3.0); shot("vs-duelo-6-uno", true)
assert(drew("1"), "duelo: cuenta atrás 1")
until_(3.66); shot("vs-duelo-7-ya", true)
assert(drew("¡Ya!"), "duelo: «¡Ya!»")
frames(20)
assert(not VS.active(), "duelo: la presentación termina sola")
frames(90)
assert(#stt.queue == 0, "duelo: tras la presentación se reproducen los eventos")
shot("vs-duelo-8-mesa", true)
assert(stt.ready and stt.foe.name == "Aldara_93", "duelo: la partida sigue con normalidad")
-- reconexión a la misma partida: no se repite
enter("online.scenes.match_duel", {match_id = "m-vs1", room_id = "room-vs1", mode = "duel", back = "menu"}, "match_duel")
frames(60)
assert(not VS.active(), "duelo: al volver a la misma partida no se repite")

-- ==== 2. Clasificatoria: saltar con Espacio tras el primer segundo ====================================
local mR = FS.newMatch("m-vs2", "ranked", {ME, "u-b"}, {turn_seconds = 90, best_of = 1})
enter("online.scenes.match_duel", {match_id = "m-vs2", room_id = "room-vs2", mode = "ranked", fresh = true, back = "menu"}, "match_duel")
assert(waitIntro(), "clasificatoria: empieza la presentación")
assert(VS.current().label == "Clasificatoria", "clasificatoria: rótulo")
until_(.5)
MD.keypressed(app, "space")
assert(VS.active() and not VS.current().skipAt, "clasificatoria: Espacio antes del primer segundo no salta")
until_(1.1); shot("vs-clasificatoria", false)
MD.keypressed(app, "space")
frames(10)
assert(not VS.active(), "clasificatoria: Espacio la salta tras el primer segundo")

-- ==== 2b. Torneo (la escena de duelo con tournament = true) ===========================================
FS.newMatch("m-vst", "duel", {ME, "u-d"}, {turn_seconds = 90, best_of = 1})
enter("online.scenes.match_duel", {mode = "duel", match_id = "m-vst", my_match_id = "m-vst", tournament = true, tournament_id = "t1",
    back = "tournament", back_args = {tournament_id = "t1"}}, "match_duel")
assert(waitIntro(), "torneo: empieza la presentación")
assert(VS.current().label == "Torneo", "torneo: rótulo (" .. tostring(VS.current().label) .. ")")
until_(4); frames(10)

-- ==== 3. Sin movimiento: fundidos, sin temblor ==========================================================
app.data.options.motion = false
local mM = FS.newMatch("m-vs3", "duel", {ME, "u-c"}, {turn_seconds = 90, best_of = 3})
enter("online.scenes.match_duel", {match_id = "m-vs3", room_id = "room-vs3", mode = "duel", back = "menu"}, "match_duel")
assert(waitIntro(), "sin movimiento: hay presentación")
assert(VS.current().label:find("Mejor de 3"), "duelo de sala al mejor de 3: rótulo (" .. tostring(VS.current().label) .. ")")
until_(.7)
assert(VS.current().fx.shake == 0, "sin movimiento: no tiembla")
local r = VS.current().list[2].rect
shot("vs-sinmovimiento", false)
until_(4)
frames(10)
-- foils del rival (0049): sus acabados llegan en la vista del servidor y la escena los guarda para dibujar sus cartas
do
    local sf = MD._state()
    local vv = sf.mc and sf.mc.view
    local fkey = vv and vv.you == "e" and "p" or "e"
    local sc = vv and vv.players and vv.players[fkey] and vv.players[fkey].cos
    assert(type(sc) == "table" and next(sc), "duelo: la vista del servidor trae los acabados del rival")
    assert(type(sf.foe.cos) == "table" and next(sf.foe.cos), "duelo: la escena guarda los acabados del rival (foe.cos)")
    local anyId = next(sf.foe.cos)
    assert(sf.foe.cos[anyId].foil, "duelo: el foil del rival (" .. tostring(anyId) .. ")")
end
app.data.options.motion = true

-- ==== 4. Todos contra todos: 3, 4 y 6 jugadores ==========================================================
local NAMES = {"u-b", "u-c", "u-d", "u-e", "u-f"}
local function ffa(n, shotName)
    local uids = {ME}
    for i = 1, n - 1 do uids[#uids + 1] = NAMES[i] end
    local members = {}
    for i, u in ipairs(uids) do members[i] = FS.member(u, i) end
    local id = "m-ffa" .. n
    FS.newMatch(id, "ffa", uids, {guard_pct = 40, bounty = true, target = "free"})
    enter("online.scenes.ffa", {match_id = id, room_id = "room-" .. id, members = members, back = "menu"}, "ffa")
    assert(waitIntro(), "ffa " .. n .. ": empieza la presentación")
    local cc = VS.current()
    assert(#cc.list == n and cc.ring, "ffa " .. n .. ": todos en corro (" .. #cc.list .. ")")
    -- las fichas no se pisan
    for i = 1, n do for j = i + 1, n do
        local a, b = cc.list[i].rect, cc.list[j].rect
        local over = a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
        assert(not over, "ffa " .. n .. ": fichas " .. i .. " y " .. j .. " se pisan")
    end end
    until_(1.2); shot(shotName, n == 4)
    until_(2.0); shot(shotName .. "-viaje", false)
    until_(4); frames(10)
    assert(not VS.active(), "ffa " .. n .. ": termina")
    frames(30)
end
ffa(3, "vs-ffa3")
ffa(4, "vs-ffa4")
ffa(6, "vs-ffa6")

-- ==== 5. Cooperativo: el grupo contra el jefe de la expedición ===============================================
FS.newMatch("m-vscoop", "coop", {ME, "u-b", "u-c"}, {acts = 1, difficulty = "Normal", turn_seconds = 90})
enter("online.scenes.coop_game", {match_id = "m-vscoop", room_id = "room-coop", members = {FS.member(ME, 1), FS.member("u-b", 2), FS.member("u-c", 3)}, back = "menu"}, "coop_game")
assert(waitIntro(), "coop: empieza la presentación")
local cp = VS.current()
local boss
for _, e in ipairs(cp.list) do if e.boss then boss = e end end
assert(boss and boss.side == 2, "coop: el jefe enfrente")
assert(#cp.list == 4, "coop: tres jugadores y el jefe")
until_(1.2); shot("vs-coop", true)
until_(2.0); shot("vs-coop-viaje", false)
until_(4); frames(10)
assert(not VS.active(), "coop: termina")

-- ==== 6. Relevos por equipos (6 jugadores: 3 contra 3, tres mesas, motor real) ===========================
do
    local J = require("json")
    local K = require("data.content")
    local H = require("headless")
    local TEAM1, TEAM2 = {ME, "u-b", "u-c"}, {"u-d", "u-e", "u-f"}
    local NAMES6 = {[ME] = "Aria", ["u-b"] = "Selene", ["u-c"] = "Brisa", ["u-d"] = "Corvo", ["u-e"] = "Iria", ["u-f"] = "Tadeo"}
    local DECKS = {"starter", "ember", "tide", "thorn"}
    local duels = {}
    for i = 1, 3 do
        local a, b = TEAM1[i], TEAM2[i]
        local sa = {user_id = a, seat = i * 2 - 1, deck = DECKS[i], poker = "clasica", mazo = K.deckById[DECKS[i]].cards}
        local sb = {user_id = b, seat = i * 2, deck = DECKS[i % 4 + 1], poker = "clasica", mazo = K.deckById[DECKS[i % 4 + 1]].cards}
        local r = J.decode(H.new_match(J.encode({specs = {sa, sb}, rules = {best_of = 1}, seed = 30 + i})))
        assert(r.ok, r.error)
        duels[i] = {state = r.state, pending = r.events}
    end
    local function laneArr(m) local o = {false, false, false, false}; for k, u in pairs(m or {}) do local n = tonumber(k); if n then o[n] = u end end; return o end
    local client = {match_id = "m-vsrelay", version = 1, viewSeq = 0, events = {}, fails = 0}
    local tables = {}
    for i, d in ipairs(duels) do
        local v = J.decode(H.view(J.encode(d.state), d.state.players.p.user_id)).view
        tables[i] = {idx = i - 1, open = true, done = false, active = v.active, turn = v.turn, turns = {p = 0, e = 0}, deadline_in = 60,
            p = {user_id = TEAM1[i], hp = v.sides.p.hp, max = v.sides.p.max, deck = DECKS[i], lanes = laneArr(v.sides.p.lanes)},
            e = {user_id = TEAM2[i], hp = v.sides.e.hp, max = v.sides.e.max, deck = DECKS[i % 4 + 1], lanes = laneArr(v.sides.e.lanes)}}
    end
    local mv = J.decode(H.view(J.encode(duels[1].state), ME)).view
    for _, sd in ipairs({"p", "e"}) do mv.sides[sd].lanes = laneArr(mv.sides[sd].lanes) end
    local function members(team, list) local out = {}; for i, u in ipairs(list) do out[i] = {user_id = u, table = i - 1} end; return out end
    client.view = {v = 1, mode = "relay", you = ME, team = 1, side = "p", over = false, win = "team_hp", n = 3, round = 1, max_rounds = 5,
        round_turns = 2, rules = {turn_seconds = 60, rotate_seconds = 25}, tables = tables, timed = true, relevo = 1, rot_every = 25,
        rot_in = 24, relevos_per_round = 3,
        teams = {{team = 1, name = "Lunas", hp = 120, hp_open = 120, rounds_won = 0, members = members(1, TEAM1), tables_alive = 3},
                 {team = 2, name = nil, hp = 120, hp_open = 120, rounds_won = 0, members = members(2, TEAM2), tables_alive = 3}},
        my = {table = 0, side = "p", can_act = true, frozen = false, inherited = nil, view = mv}}
    client.viewSeq = 1
    local seq = 0
    for _, ev in ipairs(duels[1].pending or {}) do
        if not ev.for_side or ev.for_side == "p" then
            seq = seq + 1
            local data = ev.data or {}; data.table = 0
            client.events[#client.events + 1] = {seq = seq, kind = ev.kind, data = data, s = ev.s}
        end
    end
    function client:update() end
    function client:drain() local l = self.events; self.events = {}; return l end
    function client:remaining() return 42 end
    function client:rotIn() return 24 end
    function client:pending() return false end
    function client:act(action, cb) if cb then cb(false, "busy") end end
    local mem = {}
    for _, u in ipairs(TEAM1) do mem[#mem + 1] = {user_id = u, display_name = NAMES6[u], team = 1} end
    for _, u in ipairs(TEAM2) do mem[#mem + 1] = {user_id = u, display_name = NAMES6[u], team = 2} end
    enter("online.scenes.relay", {client = client, members = mem, room = {id = "r6", bet = 0}, match_id = "m-vsrelay", room_id = "r6"}, "relay")
    assert(waitIntro(), "relevos: empieza la presentación")
    local cr = VS.current()
    local MDq = require("online.scenes.match_duel")
    local q0 = #MDq._state().queue
    assert(q0 > 0, "relevos: los eventos de tu mesa esperan a la presentación")
    local left, right = 0, 0
    for _, e in ipairs(cr.list) do if e.side == 1 then left = left + 1 else right = right + 1 end end
    assert(left == 3 and right == 3, "relevos: tu equipo a un lado y el otro enfrente (" .. left .. "/" .. right .. ")")
    assert(cr.list[1].me, "relevos: tú arriba en tu columna")
    until_(1.2); shot("vs-relevos", true)
    assert(drew("Lunas"), "relevos: el nombre del equipo")
    until_(2.0); shot("vs-relevos-viaje", false)
    until_(4); frames(10)
    assert(not VS.active(), "relevos: termina")
    frames(150)
    local MD = require("online.scenes.match_duel")
    assert(#MD._state().queue == 0, "relevos: tras la presentación se reproduce tu mesa")
end

-- ==== 7. Sin el PNG: «VS» provisional con la letra de títulos ===========================================
do
    local fsys = love.filesystem
    local old = fsys.getInfo
    fsys.getInfo = function(p, ...) if p == VS.IMAGE then return nil end return old(p, ...) end
    VS._forget()
    enter("online.scenes.match_duel", {match_id = "m-vs2", room_id = "room-vs2", mode = "ranked", fresh = true, back = "menu"}, "match_duel")
    local ok = waitIntro(30)
    fsys.getInfo = old
    assert(ok, "sin imagen: hay presentación")
    assert(VS.current().img == nil, "sin imagen: se usa el «VS» provisional")
    until_(1.2)
    assert(drew("VS"), "sin imagen: «VS» con la letra del juego")
    shot("vs-provisional", false)
    until_(4); frames(10)
end

-- ==== tira de fotogramas ==============================================================================================
if shots and #strip > 0 then
    local list = table.concat(strip, " ")
    os.execute("python3 - " .. list .. [==[ <<'EOF'
import sys
from PIL import Image
ims = [Image.open(p).convert("RGB").resize((426, 240)) for p in sys.argv[1:]]
cols = 4
rows = (len(ims) + cols - 1) // cols
out = Image.new("RGB", (cols * 430, rows * 244), (8, 6, 12))
for i, im in enumerate(ims):
    out.paste(im, ((i % cols) * 430 + 2, (i // cols) * 244 + 2))
out.save("/tmp/vs-tira.png")
print("tira /tmp/vs-tira.png")
EOF]==])
end

print(string.format("versus: errores=%d", #errors))
local seen = {}
for _, e in ipairs(errors) do if not seen[e] then seen[e] = true; print("  " .. e) end end
assert(#errors == 0, "hay errores en las escenas")
print("VERSUS OK")
