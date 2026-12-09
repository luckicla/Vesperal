-- Medición de peticiones al servidor de Vesperal Online: cuántas hace cada pantalla y una partida de cada modo por
-- minuto, desglosadas por RPC / Edge Function. Usa la RED REAL del juego (online/net.lua con un transporte falso) y
-- api.lua, presence.lua, social.lua, trades.lua, los clientes de partida (match_client, relay_client, ffa_client,
-- coop_client) y las escenas reales del menú, la sala, la cola, la tienda, el perfil y la clasificación.
-- El servidor simulado responde con ~150 ms de latencia y, si SIM.lp, mantiene abiertas las consultas de partida que
-- piden espera (long-polling de la función `match`: vuelve en cuanto OTRO jugador cambia la partida, al vencer el plazo
-- o a los `wait` s) y entiende la RPC `pulse` (migración 0046). Con SIM.lp = false se comporta como el servidor viejo.
--
-- Uso:  SRV=<repo del servidor> texlua t_peticiones.lua [viejo]
--       GAME=<carpeta game> para medir otra versión del cliente (p. ej. la de main: tabla ANTES).
--       «viejo»: el servidor simulado no sabe long-polling ni `pulse` (cliente nuevo contra servidor sin desplegar).
-- Falla si un duelo de ejemplo pasa de PRESUPUESTO_DUELO peticiones por minuto (solo con servidor nuevo y cliente
-- que lo aproveche: MEDIR_SOLO=1 para sacar la tabla sin comprobar el presupuesto).
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(11)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
_G.VESPERAL = app
app.mode = "online"
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"

local OLD_SERVER = arg[1] == "viejo"
local SIM = {lp = not OLD_SERVER, pulse = not OLD_SERVER, lat = .15, lpMax = 45}   -- lpMax: espera máxima del servidor (antes 25)
local PRESUPUESTO_DUELO = 14          -- peticiones / minuto de un jugador en un duelo (antes: ~60; luego ~19 con la presencia)

-- Sesión y configuración falsas; red y API reales ---------------------------------------------------------------------
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end,
    fresh = function(cb) cb("tok-de-prueba") end, forceRefresh = function(cb) cb("tok-de-prueba") end, update = function() end, init = function() end}
package.loaded["online.config"] = {ok = function() return true end, url = function() return "https://prueba.supabase.co" end,
    anonKey = function() return "sb_publishable_prueba" end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end, pending = function() return 0 end}
local Json = require("online.json")
local J = require("json")       -- el del motor del servidor (para decodificar los cuerpos que manda el cliente)
local Net = require("online.net")

-- Contador -------------------------------------------------------------------------------------------------------------
local COUNT, TOTAL = {}, 0
local function count(key) COUNT[key] = (COUNT[key] or 0) + 1; TOTAL = TOTAL + 1 end
local function resetCount() COUNT, TOTAL = {}, 0 end

-- Servidor simulado ----------------------------------------------------------------------------------------------------
local pending, held = {}, {}
local function reply(done, status, tbl, delay)
    local body = tbl == nil and "null" or Json.encode(tbl)
    pending[#pending + 1] = {at = CLOCK + (delay or SIM.lp and SIM.lat or SIM.lat), done = done, status = status, body = body}
end
local function iso(t) return os.date("!%Y-%m-%dT%H:%M:%S", math.floor(t)) .. string.format(".%03dZ", math.floor((t % 1) * 1000)) end
local T0 = 1765000000
local function srvNow() return T0 + CLOCK end

local FRIENDS = {
    {user_id = "u-b", username = "selene", display_name = "Selene", status = "accepted", direction = "friend", presence = {where = "lobby", room_id = "room-x"}, joinable = true, cosmetics = {}},
    {user_id = "u-c", username = "brisa", display_name = "Brisa", status = "accepted", direction = "friend", presence = {where = "match"}, cosmetics = {}},
    {user_id = "u-e", username = "nerea", display_name = "Nerea", status = "pending", direction = "incoming", presence = {where = "offline"}, cosmetics = {}},
}
local ROOM = {room = {id = "room-1", code = "QWERTY", mode = "duel", host = ME, rules = {best_of = 3, turn_seconds = 90}, bet = 50, status = "lobby", max_players = 2},
    members = {FS.member(ME, 1), FS.member("u-b", 2)}, escrow_total = 0}

local function sigOf(v) return tostring(#Json.encode(v)) .. ":" .. Json.encode(v):sub(1, 40) end

local RPC = {}
RPC.heartbeat = function() return {server_time = iso(srvNow()), invites = 0, trades = 0} end
RPC.pulse = function(a)
    if not SIM.pulse then return nil, 404, {code = "PGRST202", message = "Could not find the function public.pulse"} end
    local out = {server_time = iso(srvNow()), invites = 0, trades = 0, interval = 30}
    local lists = {friends = FRIENDS, invites = Json.array({}), trades = Json.array({})}
    for _, k in ipairs({"friends", "invites", "trades"}) do
        local s = sigOf(lists[k])
        out[k .. "_sig"] = s
        if a[k .. "_sig"] ~= nil and a[k .. "_sig"] ~= s then out[k == "friends" and "friends" or (k == "invites" and "invite_list" or "trade_list")] = lists[k] end
    end
    return out
end
RPC.friends_list = function() return FRIENDS end
RPC.my_invites = function() return Json.array({}) end
RPC.my_trades = function() return Json.array({}) end
RPC.room_state = function() return ROOM end
RPC.room_set_ready = function() return ROOM end
RPC.queue_join = function() return {status = "waiting", rating = 1200, window = 50, waited_s = 0} end
RPC.queue_poll = function() return {status = "waiting", rating = 1200, window = 80, waited_s = 10} end
RPC.queue_leave = function() return {ok = true} end
RPC.get_shop = function() return dofile("./shopdata.lua") end
RPC.get_cosmetics = function() return {[ME] = {frame = "frame:brasas"}} end
RPC.get_profile = function(a) return {id = a.user_id or ME, username = "aria", display_name = "Aria", stats = {rating = 1290, wins = 12, losses = 7, league = "Plata"},
    presence = {where = "online"}, friendship = "self", cosmetics = {}} end
RPC.get_public_profile = function(a) return {id = a.user_id or ME, username = "aria", display_name = "Aria", stats = {rating = 1290, wins = 12, losses = 7}, cosmetics = {}} end
RPC.leaderboard = function() return {{rank = 1, id = "u-b", username = "selene", display_name = "Selene", rating = 1640, wins = 40, losses = 12, league = "Oro"},
    {rank = 2, id = ME, username = "aria", display_name = "Aria", rating = 1290, wins = 12, losses = 7, league = "Plata"}} end
RPC.my_active_match = function() return nil end
RPC.get_my_state = function() return {} end

-- Partidas sintéticas: el ritmo (no las reglas) de cada modo. Cada cambio sube la versión, añade un evento y apunta
-- quién lo hizo (m.c[actor]) para el long-polling, igual que `_c` en el estado del servidor real.
local MATCHES = {}
local function newMatch(id, mode, uids, opts)
    local m = {id = id, mode = mode, uids = uids, version = 1, seq = 0, events = {}, c = {}, finished = false, turn = uids[1],
        turnAt = CLOCK, opts = opts or {}, room = "room-" .. id}
    MATCHES[id] = m
    return m
end
local function commit(m, actor, kind)
    m.version = m.version + 1
    m.seq = m.seq + 1
    m.events[#m.events + 1] = {seq = m.seq, kind = kind or "play", data = {by = actor}}
    m.c[actor] = (m.c[actor] or 0) + 1
end
local function viewOf(m)
    if m.mode == "relay" then return {you = ME, relevo = 1, tables = {{deadline_in = 60}, {deadline_in = 60}}} end
    if m.mode == "ffa" then return {you = ME, sides = Json.array({})} end
    if m.mode == "coop" then return {you = ME, phase = "fight", fight = {tables = {}}} end
    return {you = "p", options = {}}
end
local function matchBody(m, since)
    local evs = {}
    if since ~= -1 then
        for _, e in ipairs(m.events) do if e.seq > (since or 0) then evs[#evs + 1] = e end end
    end
    return {ok = true, match = {id = m.id, room_id = m.room, mode = m.mode, version = m.version, finished = m.finished,
        turn_user = m.turn, deadline = iso(srvNow() + 60), server_time = iso(srvNow()), result = m.finished and {winners = {ME}, losers = {}} or nil},
        events = #evs > 0 and evs or Json.array({}), last_seq = m.seq, view = viewOf(m),
        context = (since or 0) <= 0 and {room = {id = m.room, mode = m.mode, rules = {}, bet = 0}, players = {}} or nil}
end
local function othersMoved(m, startC)
    for actor, n in pairs(m.c) do if actor ~= ME and n ~= (startC[actor] or 0) then return true end end
    return false
end
local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = v end; return o end

local function edgeMatch(a, done)
    local m = MATCHES[a.match_id]
    if not m then return reply(done, 404, {ok = false, error = "match_not_found"}) end
    if a.op == "poll" then
        local wait = tonumber(a.wait) or 0
        if SIM.lp and wait > 0 and a.version == m.version and not m.finished then
            held[#held + 1] = {m = m, done = done, since = a.since, startC = copy(m.c), till = CLOCK + math.min(wait, SIM.lpMax)}
            return
        end
        local out = matchBody(m, a.since)
        if SIM.lp then out.lp = true; out.presence_touched = true end
        return reply(done, 200, out)
    elseif a.op == "act" then
        if m.finished then return reply(done, 409, {ok = false, error = "match_finished", match = matchBody(m, -1).match, events = Json.array({}), view = viewOf(m)}) end
        if a.version ~= m.version then
            local b = matchBody(m, a.since or 0); b.ok = false; b.error = "version_mismatch"
            return reply(done, 409, b)
        end
        commit(m, ME, a.action and a.action.type)
        if m.onAct then m.onAct(m, a.action or {}) end
        return reply(done, 200, matchBody(m, a.since or 0))
    end
    reply(done, 400, {ok = false, error = "invalid_op"})
end

local function serveHeld()
    local keep = {}
    for _, h in ipairs(held) do
        if h.m.finished or othersMoved(h.m, h.startC) or CLOCK >= h.till then
            local out = matchBody(h.m, h.since)
            out.lp = true; out.presence_touched = true
            reply(h.done, 200, out)
        else
            keep[#keep + 1] = h
        end
    end
    held = keep
end

Net.transport = function(wire, done)
    local path = wire.url:gsub("^https?://[^/]+", "")
    local body = (wire.body and wire.body ~= "") and J.decode(wire.body) or {}
    local name = path:match("^/rest/v1/rpc/([%w_]+)")
    if name then
        count(name)
        local f = RPC[name]
        if not f then return reply(done, 200, {}) end
        local data, status, err = f(body)
        if status then return reply(done, status, err) end
        return reply(done, 200, data)
    end
    local fn = path:match("^/functions/v1/([%w_]+)")
    if fn then
        count(fn .. "·" .. tostring(body.op))
        if fn == "match" then return edgeMatch(body, done) end
        return reply(done, 200, {ok = true})
    end
    count(wire.method .. " " .. path:gsub("%?.*", ""):gsub("/[%w%-]+%.png$", "/*.png"))
    reply(done, 404, {})
end
Net.backend = nil
Net.init()

-- Bucle ----------------------------------------------------------------------------------------------------------------
local Presence = require("online.presence")
local Social = require("online.social")
local Trades = require("online.trades")
local Ov = require("online.overlay")
Ov.install(app)
local cur, curName, errors = nil, nil, {}
function app:go(name, args) self.went = {name, args} end
local SCN = {}
local function enter(modname, args, sceneName)
    if cur and cur.exit then pcall(cur.exit, app) end
    if not SCN[modname] then SCN[modname] = require(modname) end
    cur, curName = SCN[modname], sceneName or modname
    app.sceneName = sceneName or modname:match("[^.]+$")
    app.scene = cur
    local ok, err = pcall(cur.enter, app, args)
    if not ok then errors[#errors + 1] = curName .. ".enter: " .. tostring(err) end
end
local function leaveScene()
    if cur and cur.exit then pcall(cur.exit, app) end
    cur, curName = nil, nil
    app.sceneName = "x"
end

local DT = 1 / 20
local tickers = {}
local function step(draw)
    app.t = app.t + DT; CLOCK = app.t; app.dt = DT
    -- respuestas que ya «llegaron»
    serveHeld()
    local keep = {}
    for _, p in ipairs(pending) do
        if p.at <= CLOCK then p.done({status = p.status, body = p.body}) else keep[#keep + 1] = p end
    end
    pending = keep
    for _, f in ipairs(tickers) do f(DT) end
    -- lo que hace Online.update cada fotograma
    pcall(Net.update, DT)
    pcall(Presence.update, app, DT)
    pcall(Social.update, app, DT)
    pcall(Trades.update, app, DT)
    pcall(Ov.update, app, DT)
    if cur then
        if cur.update then local ok, err = pcall(cur.update, app, DT); if not ok then errors[#errors + 1] = curName .. ".update: " .. tostring(err) end end
        if draw ~= false and cur.draw then
            REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
            local ok, err = pcall(cur.draw, app)
            if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
            pcall(app.onlineDraw, app)
        end
    end
end
local function run(seconds, draw)
    local n = math.floor(seconds / DT + .5)
    for _ = 1, n do step(draw) end
end

-- Escenarios -----------------------------------------------------------------------------------------------------------
local RESULTS = {}
local function measure(label, minutes, fn)
    resetCount()
    local t0 = CLOCK
    fn()
    local mins = (CLOCK - t0) / 60
    local per = {}
    for k, v in pairs(COUNT) do per[#per + 1] = {k, v} end
    table.sort(per, function(a, b) return a[2] > b[2] end)
    RESULTS[#RESULTS + 1] = {label = label, total = TOTAL, mins = mins, per = per}
end

-- calentamiento: arranque de la sesión en el menú (no cuenta)
enter("scenes.menu", {}, "menu")
run(8)

measure("Menú online (sin tocar nada)", 3, function() run(180) end)

measure("Menú con el panel de amigos abierto", 2, function()
    pcall(app.onlineKey, app, "rshift")
    run(120)
    pcall(app.onlineKey, app, "escape")
end)

measure("Sala previa (2 jugadores, esperando)", 2, function()
    Social.room = nil
    enter("online.scenes.lobby", {state = ROOM, back = "menu"})
    run(120)
end)

measure("Cola de clasificatoria (esperando)", 1, function()
    enter("online.scenes.ranked_queue", {mode = "ranked", back = "menu"})
    run(60)
end)
measure("Cola de clasificatoria (espera larga, 3 min)", 3, function()
    enter("online.scenes.ranked_queue", {mode = "ranked", back = "menu"})
    run(180)
end)

-- con la ventana del juego en segundo plano (otra ventana delante): sala y cola sondean más despacio
measure("Sala previa con la ventana en segundo plano", 2, function()
    Net.forceUnfocused = true
    Social.room = nil
    enter("online.scenes.lobby", {state = ROOM, back = "menu"})
    run(120)
    Net.forceUnfocused = nil
end)
measure("Cola con la ventana en segundo plano", 1, function()
    Net.forceUnfocused = true
    enter("online.scenes.ranked_queue", {mode = "ranked", back = "menu"})
    run(60)
    Net.forceUnfocused = nil
end)

-- partida rápida de los modos de grupo (servidor 0048): misma cola y mismo presupuesto que el duelo
RPC.queue_join = function() return {status = "waiting", group = true, players = 1, min = 3, fill = 4, rating = 1000, window = 50, waited_s = 0} end
RPC.queue_poll = function() return {status = "waiting", group = true, players = 2, min = 3, fill = 4, rating = 1000, window = 80, waited_s = 10} end
for _, gm in ipairs({"coop", "relay", "ffa"}) do
    measure("Cola de partida rápida: " .. gm .. " (esperando)", 1, function()
        enter("online.scenes.ranked_queue", {mode = gm, back = "menu"})
        run(60)
    end)
end

measure("Tienda (2 visitas en 1 min)", 1, function()
    enter("online.scenes.shop", {back = "menu"}, "online_shop"); run(20)
    enter("scenes.menu", {}, "menu"); run(10)
    enter("online.scenes.shop", {back = "menu"}, "online_shop"); run(20)
    enter("scenes.menu", {}, "menu"); run(10)
end)

measure("Perfil + clasificación + amigos (20 s c/u)", 1, function()
    enter("online.scenes.profile", {back = "menu"}); run(20)
    enter("online.scenes.leaderboard", {back = "menu"}); run(20)
    enter("online.scenes.friends", {back = "menu"}); run(20)
end)

-- Partidas: ritmo de un jugador humano (turnos de ~30 s con 4 jugadas y fin de turno) ----------------------------------
local function turnScript(m, players, turnLen, plays, myAct)
    -- players: orden de turnos; plays: segundos dentro del turno en que se juega; al final, fin de turno
    local idx, nextPlay = 1, 1
    m.turn, m.turnAt = players[1], CLOCK
    return function()
        if m.finished then return end
        local who = players[idx]
        local el = CLOCK - m.turnAt
        if plays[nextPlay] and el >= plays[nextPlay] then
            if who == ME then
                if myAct({type = "play"}) then nextPlay = nextPlay + 1 end
            else
                commit(m, who, "play"); nextPlay = nextPlay + 1
            end
        elseif not plays[nextPlay] and el >= turnLen then
            local nxt = players[idx % #players + 1]
            if who == ME then
                if myAct({type = "end_turn"}) then idx = idx % #players + 1; nextPlay = 1; m.turnAt = CLOCK; m.turn = nxt end
            else
                idx = idx % #players + 1; nextPlay = 1; m.turnAt = CLOCK; m.turn = nxt
                commit(m, who, "end_turn")
            end
        end
    end
end

local function matchScenario(label, minutes, mode, setup)
    measure(label, minutes, function()
        leaveScene()
        local m, drive, client = setup()
        Presence.set("match", "En una partida", m.room)
        tickers = {function(dt) client.update(dt); drive() end}
        run(minutes * 60, false)
        m.finished = true
        commit(m, "sys", "end")
        run(3, false)
        tickers = {}
        client.stop()
        Presence.clear()
        enter("scenes.menu", {}, "menu")
    end)
end

local MC = require("online.match_client")
local function duelSetup(rival, turnLen, plays, watch)
    return function()
        local id = "m-" .. rival .. tostring(math.random(100000))
        local m = newMatch(id, "duel", {ME, rival})
        -- watch: como la escena del duelo (match_duel), que vigila la presencia del rival
        local mc = MC.new{match_id = id, mode = "duel", fresh = true, watch = watch and {rival} or {}}
        mc:start()
        local drive = turnScript(m, {rival, ME}, turnLen, plays, function(a)
            if mc.version == nil or mc.actBusy then return false end
            return mc:act(a) ~= false
        end)
        return m, drive, {update = function(dt) mc:update(dt) end, stop = function() mc:stop() end}
    end
end
matchScenario("Duelo / clasificatoria (rival humano)", 6, "duel", duelSetup("u-b", 30, {6, 12, 18, 24}))
matchScenario("Duelo contra bot", 4, "duel", duelSetup("bot-1", 14, {3.5, 6, 8.5, 11}))
-- la escena del duelo vigila además la presencia del rival (get_profile): antes cada 8 s toda la partida; ahora solo si
-- su turno lleva 20 s sin novedades. Aquí el rival tarda 30 s en su turno pero juega cada 6 s: no hace falta mirar.
matchScenario("Duelo con presencia del rival (escena)", 6, "duel", duelSetup("u-b", 30, {6, 12, 18, 24}, true))
-- rival que se queda quieto en su turno (desconectado): ahí sí se mira, cada 20 s
matchScenario("Duelo con el rival parado en su turno", 3, "duel", duelSetup("u-b", 170, {}, true))

local RC = require("online.relay_client")
matchScenario("Relevos 2c2 (dos mesas)", 5, "relay", function()
    local m = newMatch("m-relay", "relay", {ME, "u-b", "u-c", "u-d"})
    local c = RC.new(app, {match_id = "m-relay"})
    local driveA = turnScript(m, {"u-b", ME}, 30, {6, 12, 18, 24}, function(a) if c:pending() then return false end; c:act(a); return true end)
    -- la otra mesa juega a la vez (sus cambios también le llegan a todos: la vista enseña las dos mesas)
    local other = {version = 0, c = {}, turn = "u-c", turnAt = CLOCK, events = {}, seq = 0}
    local driveB = turnScript(other, {"u-c", "u-d"}, 30, {4, 10, 16, 22}, function() return true end)
    local function driveBoth()
        local before = other.seq
        driveB()
        if other.seq > before then commit(m, other.events[#other.events].data.by, "play") end
        driveA()
        m.turn = nil
    end
    return m, driveBoth, {update = function(dt) c:update(dt) end, stop = function() c.paused = true end}
end)

local FC = require("online.ffa_client")
matchScenario("Todos contra todos (4 jugadores)", 5, "ffa", function()
    local m = newMatch("m-ffa", "ffa", {ME, "u-b", "u-c", "u-d"})
    local c = FC.new("m-ffa")
    local drive = turnScript(m, {"u-b", "u-c", ME, "u-d"}, 30, {6, 12, 18, 24}, function(a)
        if c.acting or not c.version then return false end
        return c:send(a) ~= false
    end)
    return m, drive, {update = function(dt) c:update(dt) end, stop = function() c.finished = true; c.finishedSeen = true end}
end)

local CC = require("online.coop_client")
matchScenario("Cooperativo (3 jugadores, combate simultáneo)", 5, "coop", function()
    local m = newMatch("m-coop", "coop", {ME, "u-b", "u-c"})
    m.turn = nil
    local c = CC.new("m-coop")
    local nextAt = {[ME] = 5, ["u-b"] = 7, ["u-c"] = 9}
    local function drive()
        if m.finished then return end
        local el = CLOCK - m.turnAt
        for _, u in ipairs({ME, "u-b", "u-c"}) do
            if el >= nextAt[u] then
                if u == ME then
                    if not c:busy() and c.version > 0 then c:act({type = "play"}); nextAt[u] = nextAt[u] + 6 end
                else
                    commit(m, u, "play"); nextAt[u] = nextAt[u] + 6
                end
            end
        end
        m.turn = nil
    end
    return m, drive, {update = function(dt) c:update(dt) end, stop = function() c:stop() end}
end)

-- Tabla -----------------------------------------------------------------------------------------------------------------
print(string.format("\nPeticiones al servidor por minuto (%s; cliente: %s)", OLD_SERVER and "servidor viejo" or "servidor nuevo",
    os.getenv("GAME") or "../../game"))
print(string.rep("-", 100))
local duelRate
for _, r in ipairs(RESULTS) do
    local rate = r.total / r.mins
    if r.label:find("rival humano", 1, true) or r.label:find("presencia del rival", 1, true) then duelRate = math.max(duelRate or 0, rate) end
    local parts = {}
    for i, p in ipairs(r.per) do if i <= 7 then parts[#parts + 1] = string.format("%s %.1f", p[1], p[2] / r.mins) end end
    print(string.format("%-46s %6.1f/min  (%d en %.1f min)  %s", r.label, rate, r.total, r.mins, table.concat(parts, ", ")))
end
print(string.rep("-", 100))
local seen = {}
for _, e in ipairs(errors) do if not seen[e] then seen[e] = true; print("  error: " .. e) end end
assert(#errors == 0, "hay errores en las escenas")
if os.getenv("MEDIR_SOLO") ~= "1" and not OLD_SERVER then
    assert(duelRate and duelRate <= PRESUPUESTO_DUELO, string.format("el duelo de ejemplo hace %.1f peticiones/min (presupuesto %d)", duelRate or -1, PRESUPUESTO_DUELO))
    print(string.format("presupuesto del duelo: %.1f <= %d peticiones/min", duelRate, PRESUPUESTO_DUELO))
end
if OLD_SERVER then
    -- cliente nuevo contra servidor viejo: no debe pasar del ritmo de antes (sin long-polling ni pulse)
    assert(duelRate and duelRate <= 75, string.format("con el servidor viejo el duelo hace %.1f peticiones/min", duelRate or -1))
end
print("PETICIONES OK")
