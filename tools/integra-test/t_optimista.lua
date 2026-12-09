-- Juego optimista del duelo online (online/scenes/match_duel.lua): la jugada propia se aplica y se anima AL MOMENTO con
-- las reglas del juego (logic/fight.lua) y la respuesta del servidor (motor real headless.lua, con latencia simulada) se
-- casa con lo predicho sin volver a animarlo. Comprueba:
--   1. criatura: está en la mesa antes de que responda el servidor; al responder no se repite su entrada, la mesa y la
--      mano quedan como dice el servidor y no hay peticiones de más (1 «act», ningún «poll» extra);
--   2. deshacer predicho: vuelve a la mano al momento y el servidor lo confirma;
--   3. rechazo del servidor: la carta vuelve a la mano (vista del servidor) con aviso;
--   4. el servidor cuenta otra cosa (evento inesperado): se deja de casar y se toma su vista sin errores;
--   5. jugada que no se puede predecir (roba): solo se adelanta la carta y el servidor rellena el resultado;
--   6. servidor viejo (vista sin `sim` ni `uid`): sigue funcionando (predice tras ver empezar el turno).
-- Uso: SRV=<repo del servidor> texlua t_optimista.lua
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
FS.WIRE = true
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end}
local Api = FS.api()
package.loaded["online.api"] = Api
local J = require("json")
local C = require("data.cards")
local F = require("logic.fight")

-- latencia: las respuestas de la función `match` llegan LAT s después (como con una conexión regular)
local LAT = .6
local inbox, COUNT = {}, {}
local OLD = false            -- servidor viejo: vistas sin `sim` ni `uid`
local tamper = nil           -- function(out, args) para cambiar la próxima respuesta de un act
local function strip(v)
    if type(v) ~= "table" then return end
    v.uid = nil
    for _, sv in pairs(v.sides or {}) do if type(sv) == "table" then sv.sim = nil end end
end
Api.edge = function(name, args, cb)
    local key = name .. "·" .. tostring(args.op)
    COUNT[key] = (COUNT[key] or 0) + 1
    local ok, d, e = FS.edge(name, args)
    if OLD and type(d) == "table" then strip(d.view) end
    if args.op == "act" and tamper then local t = tamper; tamper = nil; ok, d, e = t(ok, d, e, args) end
    inbox[#inbox + 1] = {at = app.t + LAT, fn = function() if cb then cb(ok, d, e) end end}
end
Api.match_poll = function(id, since, c) Api.edge("match", {op = "poll", match_id = id, since = since}, c) end

local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
function app:go(name, args) self.went = {name, args} end
local MD = require("online.scenes.match_duel")
local Combat = require("scenes.combat")

local fails, errors = {}, {}
local function check(c, msg) if not c then fails[#fails + 1] = msg; print("FALLO " .. msg) else print("ok  " .. msg) end end

local function step()
    app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
    app.mx, app.my = 640, 300
    FS.now = FS.now + 1/30
    local keep = {}
    local due = {}
    for _, r in ipairs(inbox) do if r.at <= app.t then due[#due + 1] = r else keep[#keep + 1] = r end end
    inbox = keep
    for _, r in ipairs(due) do r.fn() end
    for _, mm in pairs(FS.matches) do FS.bots(mm) end
    local ok, err = pcall(MD.update, app, 1/30)
    if not ok then errors[#errors + 1] = "update: " .. tostring(err) end
    REC.reset(); app.hits = {}
    ok, err = xpcall(MD.draw, debug.traceback, app)
    if not ok then errors[#errors + 1] = "draw: " .. tostring(err) end
end
local function frames(n) for _ = 1, n do step() end end

local m
local function srvView() return J.decode(FS.matches[m.id].H.view(J.encode(m.state), ME)).view end
local function idle()
    local st = MD._state()
    return #inbox == 0 and #st.queue == 0 and Combat._view().co == nil and not st.acting and #st.preds == 0
end
local function settle(max)
    for _ = 1, max or 300 do
        frames(1)
        if idle() and not MD._state().pendingView then return true end
    end
    return false
end
-- espera a que te toque con la escena tranquila
local function myTurn(max)
    for _ = 1, max or 900 do
        frames(1)
        local v = srvView()
        local st = MD._state()
        if v.turn == v.you and not v.react and idle() and not st.pendingView and st.ready and MD._fight.active == "p" then return v end
    end
    return nil
end
local function handIdx(uid) for i, c in ipairs(MD._fight.p.hand) do if c.uid == uid then return i end end end
-- carta jugable según el servidor que cumpla filtro(carta, opción)
local function pick(v, filter)
    local side = v.sides[v.you]
    for _, o in ipairs(v.options.hand) do
        local inst = side.hand[o.index]
        if o.playable and filter(C.byId[inst.id], o, inst) then return o, inst end
    end
end
local function safeUnit(c) return c.type == "unit" and not c.enter and not c.combo end
local function laneTarget(o) for _, t in ipairs(o.targets) do if t.lane and not t.side then return t end end end
local function sameBoard(label)
    local v = srvView()
    local f = MD._fight
    local sv = v.sides[v.you]
    local okL = true
    for l = 1, 4 do
        local a, b = f.p.lanes[l], sv.lanes[tostring(l)]
        if (a and a.uid) ~= (type(b) == "table" and b.uid or nil) then okL = false end
    end
    local okH = #f.p.hand == #sv.hand
    for i, c in ipairs(sv.hand) do if not f.p.hand[i] or f.p.hand[i].uid ~= c.uid then okH = false end end
    check(okL and okH and f.p.mana == sv.mana and f.p.hp == sv.hp, label .. ": la mesa, la mano y el maná son los del servidor")
end

local function newDuel(id)
    -- mazo propio con muchas criaturas sencillas (y alguna que roba, para el caso 5)
    m = FS.newMatch(id, "duel", {ME, "u-b"}, {best_of = 1})
    app.sceneName = "match_duel"
    MD.enter(app, {match_id = id, room_id = "room-1", mode = "duel", back = "menu", noIntro = true})
end

-- ---------------------------------------------------------------------------------------------------------------------
newDuel("m-opt")
local v = myTurn()
check(v ~= nil, "llega tu turno")
local st = MD._state()

-- 1. criatura predicha ------------------------------------------------------------------------------------------------
local o, inst = pick(v, function(c, op) return safeUnit(c) and laneTarget(op) end)
if not o then
    -- (si la mano no trae ninguna, se le da una al jugador en el servidor y se resincroniza la escena)
    print("sin criatura sencilla en la mano: turno siguiente")
end
check(o ~= nil, "hay una criatura sencilla que jugar")
if o then
    local lane = laneTarget(o).lane
    local acts0, polls0 = COUNT["match·act"] or 0, COUNT["match·poll"] or 0
    local pred0 = st.predicted or 0
    Combat._play(handIdx(inst.uid), {lane = lane})
    frames(12)      -- 0,4 s: el servidor aún no ha respondido (LAT = 0,6 s)
    check((st.predicted or 0) == pred0 + 1, "la jugada se predice")
    check(#inbox > 0, "(el servidor aún no ha respondido)")
    check(MD._fight.p.lanes[lane] and MD._fight.p.lanes[lane].uid == inst.uid, "la criatura ya está en la mesa antes de la respuesta")
    check(not handIdx(inst.uid), "y ya no está en la mano")
    local vis = Combat._view().vis[inst.uid]
    local enter0 = vis and vis.landing
    check(enter0 ~= nil, "su entrada se anima al momento")
    check(settle(), "la respuesta se casa y la escena queda tranquila")
    vis = Combat._view().vis[inst.uid]
    check(vis and vis.landing == enter0, "al responder el servidor no se repite la entrada")
    check(#st.preds == 0 and not st.forceView, "lo predicho coincide con el servidor")
    sameBoard("criatura")
    check((COUNT["match·act"] or 0) == acts0 + 1, "una sola petición para la jugada")
    check((COUNT["match·poll"] or 0) - polls0 <= 1, "ningún sondeo extra por la jugada")

    -- 2. deshacer predicho --------------------------------------------------------------------------------------------
    local u = MD._fight.p.undoInfo
    check(type(u) == "table" and u.uid == inst.uid, "la carta jugada se puede devolver")
    if type(u) == "table" then
        pred0 = st.predicted or 0
        Combat._undo(inst.uid)
        frames(14)
        check((st.predicted or 0) == pred0 + 1 and #inbox > 0, "deshacer se predice (sin esperar al servidor)")
        check(not MD._fight.p.lanes[lane] and handIdx(inst.uid) ~= nil, "la carta vuelve a la mano al momento")
        check(settle(), "el servidor confirma el deshacer")
        check(not st.forceView and #st.preds == 0, "deshacer: coincide")
        sameBoard("deshacer")
    end

    -- 3. rechazo ------------------------------------------------------------------------------------------------------
    v = srvView()
    o, inst = pick(v, function(c, op) return safeUnit(c) and laneTarget(op) end)
    if o then
        lane = laneTarget(o).lane
        local saved = {version = m.version}
        -- el servidor dice que no (un 400 «illegal» con la vista para resincronizar) sin tocar la partida
        local realEdge = FS.edge
        FS.edge = function(name, args)
            if args.op == "act" then
                FS.edge = realEdge
                local view = J.decode(m.H.view(J.encode(m.state), ME)).view
                return false, require("online.json").decode(J.encode({ok = false, error = "illegal:test", view = view, events = {},
                    match = {id = m.id, version = m.version, finished = false, turn_user = m.turn, server_time = "2025-12-06T05:46:40.000Z"}})),
                    {status = 400, code = "illegal:test"}
            end
            return realEdge(name, args)
        end
        Combat._play(handIdx(inst.uid), {lane = lane})
        frames(12)
        check(MD._fight.p.lanes[lane] and MD._fight.p.lanes[lane].uid == inst.uid, "rechazo: al principio se ve jugada")
        check(settle(), "rechazo: la escena se recupera")
        check(not MD._fight.p.lanes[lane] and handIdx(inst.uid) ~= nil, "rechazo: la carta vuelve a la mano")
        check(Combat._view().msg ~= nil, "rechazo: con aviso")
        sameBoard("rechazo")
        check(m.version == saved.version, "(el servidor no cambió)")
    else
        check(false, "no hay otra criatura para probar el rechazo")
    end

    -- 4. el servidor cuenta otra cosa -----------------------------------------------------------------------------------
    v = srvView()
    o, inst = pick(v, function(c, op) return safeUnit(c) and laneTarget(op) end)
    if o then
        lane = laneTarget(o).lane
        tamper = function(ok, d, e)
            -- un aviso que el cliente no podía saber, en medio de lo que sí predijo
            if ok and type(d) == "table" and type(d.events) == "table" and #d.events > 1 then
                table.insert(d.events, 2, {seq = d.events[1].seq, kind = "tag", data = {side = "p", hero = true, text = "Sorpresa"}})
                for i = 2, #d.events do d.events[i].seq = d.events[i].seq + 1 end
                m.seq = m.seq + 1
            end
            return ok, d, e
        end
        Combat._play(handIdx(inst.uid), {lane = lane})
        check(settle(), "diferencia: la escena se recupera")
        check(#st.preds == 0, "diferencia: se deja de casar")
        sameBoard("diferencia")
    end
end

-- 5. jugada que no se puede predecir (roba, baraja o tira dados) ------------------------------------------------------------
-- Si la mano trae una carta así se usa; si no, una criatura con la predicción apagada (st.countsKnown = false: lo mismo
-- que hace la escena cuando no sabe lo necesario para predecir).
local done5 = false
for _ = 1, 6 do
v = myTurn()
if not v or done5 then break end
do
    local acts0 = COUNT["match·act"] or 0
    local pred0 = st.predicted or 0
    local o2, inst2, forced
    for _, op in ipairs(v.options.hand) do
        local ins = v.sides[v.you].hand[op.index]
        local t = op.targets[1]
        if op.playable and t then
            local g = require("online.match_client").normalize(J.decode(J.encode(MD._fight)))
            local risky, rnd0 = false, F.rngCount
            F.setEnv({emit = function(k) if k == "draw" or k == "reshuffle" or k == "hand_swap" then risky = true end end, wait = function() end})
            local okp = pcall(F.play, g, g.p, op.index, (not t.none) and t or nil)
            F.setEnv(Combat._env)
            if okp and (risky or F.rngCount ~= rnd0) then o2, inst2 = op, ins; break end
        end
    end
    if not o2 then
        o2, inst2 = pick(v, function(c, op) return safeUnit(c) and laneTarget(op) end)
        forced = true
        if o2 then st.countsKnown = false end
    end
    if o2 then
        local t = forced and laneTarget(o2) or o2.targets[1]
        print("  (caso 5 con " .. (forced and "predicción apagada" or ("la carta " .. tostring(inst2.id))) .. ")")
        Combat._play(handIdx(inst2.uid), (t and not t.none) and t or nil)
        frames(6)
        check((st.predicted or 0) == pred0, "no predecible: no se predice")
        check(#inbox > 0 and Combat._view().pending and Combat._view().pending[inst2.uid] ~= nil, "no predecible: la carta se adelanta hacia su destino")
        check(settle(), "no predecible: el servidor rellena el resultado")
        check(not (Combat._view().pending or {})[inst2.uid], "no predecible: la marca se quita")
        sameBoard("no predecible")
        check((COUNT["match·act"] or 0) == acts0 + 1, "no predecible: una sola petición")
        done5 = true
    else
        st.countsKnown = true
        MD._driver.endTurn()
        settle(600)
    end
end
end
check(done5, "caso no predecible probado")

-- fin de turno y turno del rival: todo sigue cuadrando
v = myTurn()
if v then
    MD._driver.endTurn()
    check(settle(600), "fin de turno")
    v = myTurn()
    check(v ~= nil, "vuelve tu turno tras el del rival")
    if v then sameBoard("tras el turno del rival") end
end

-- 6. servidor viejo ---------------------------------------------------------------------------------------------------
OLD = true
newDuel("m-opt-viejo")
st = MD._state()
v = myTurn()
check(v ~= nil, "servidor viejo: llega tu turno")
if v then
    check(not st.uidKnown, "servidor viejo: no sabe el último uid")
    local o3, inst3 = pick(v, function(c, op) return safeUnit(c) and laneTarget(op) end)
    if o3 then
        local pred0 = st.predicted or 0
        Combat._play(handIdx(inst3.uid), {lane = laneTarget(o3).lane})
        frames(10)
        check((st.predicted or 0) == pred0 + 1, "servidor viejo: también predice (contadores vistos en el turno)")
        check(settle(), "servidor viejo: casa")
        sameBoard("servidor viejo")
    end
end

for _, e in ipairs(errors) do print("ERROR " .. e) end
for _, e in ipairs(st.errors or {}) do print("ERROR escena " .. e) end
check(#errors == 0 and #(st.errors or {}) == 0, "sin errores")
if #fails > 0 then print(#fails .. " FALLOS"); os.exit(1) end
print("OPTIMISTA OK")
