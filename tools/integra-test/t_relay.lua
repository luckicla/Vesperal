-- Relevos con el MOTOR REAL del servidor (headless.lua) y la escena relay.lua: tu mesa se juega con match_duel +
-- combat (el combate del juego). Comprueba que no hay errores, que el tablero del cliente coincide con el del
-- servidor tras cada respuesta, el giro de silla (reseat) y las capturas.
-- Relevo por reloj (view.timed): cuenta atrás con sonido, giro a mitad de turno con deslizamiento del tablero (y con
-- fundido si motion está desactivado), giro sin cambiar de silla y el sello `relevo` de relay_client.lua.
-- Uso: SRV=<repo del servidor> texlua t_relay.lua [shots]
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(3)
local app = dofile("./appstub.lua")
REC.patch()
local SRV = os.getenv("SRV") or "../../../srv-integra"
package.path = package.path .. ";" .. SRV .. "/supabase/functions/_shared/lua/?.lua"
local J = require("json")
local H = require("headless")
local K = require("data.content")
local ME, FOE, MATE, FOE2 = "u-me", "u-foe", "u-mate", "u-foe2"
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end,
    username = function() return "Aria" end, on = function() end, setProfile = function() end}
package.loaded["online.presence"] = {set = function() end, clear = function() end}
package.loaded["online.api"] = setmetatable({available = function() return true end, avatar_download = function(p, cb) cb(false) end},
    {__index = function() return function(...) local cb = select(select("#", ...), ...); if type(cb) == "function" then cb(false) end end end})
local function spec(uid, deck, seat) return {user_id = uid, seat = seat, deck = deck, poker = "clasica", mazo = K.deckById[deck].cards} end
-- dos mesas: 0 = yo (p) contra FOE (e); 1 = MATE (p) contra FOE2 (e)
local duels = {}
for i, pair in ipairs({{spec(ME, "starter", 1), spec(FOE, "ember", 2)}, {spec(MATE, "tide", 3), spec(FOE2, "thorn", 4)}}) do
    local r = J.decode(H.new_match(J.encode({specs = pair, rules = {best_of = 1}, seed = 11 + i})))
    assert(r.ok, r.error)
    duels[i] = {state = r.state, pending = r.events}
end
local seat = {table = 0, side = "p"}      -- se cambia para probar el giro
local round = 1
local relevo, rotIn = 1, 20              -- relevo por reloj: número de giro y segundos que faltan
local client = {match_id = "m-relay", version = 1, viewSeq = 0, events = {}, fails = 0}
local function userAt(t, side) return J.decode(J.encode(duels[t + 1].state)).players[side].user_id end
local function laneArr(m) local o = {false, false, false, false}; for k, u in pairs(m or {}) do local n = tonumber(k); if n then o[n] = u end end; return o end
local function rebuild()
    local tables = {}
    for i, d in ipairs(duels) do
        local v = J.decode(H.view(J.encode(d.state), d.state.players.p.user_id)).view
        tables[i] = {idx = i - 1, open = true, done = false, active = v.active, turn = v.turn, turns = {p = 0, e = 0}, deadline_in = 60,
            p = {user_id = d.state.players.p.user_id, hp = v.sides.p.hp, max = v.sides.p.max, deck = d.state.specs.p.deck, lanes = laneArr(v.sides.p.lanes)},
            e = {user_id = d.state.players.e.user_id, hp = v.sides.e.hp, max = v.sides.e.max, deck = d.state.specs.e.deck, lanes = laneArr(v.sides.e.lanes)}}
    end
    local d = duels[seat.table + 1]
    local rawv = J.decode(H.view(J.encode(d.state), ME)); local mv = rawv.view; if not mv then error("vista: " .. tostring(rawv.error) .. " " .. tostring(d.state.players.p.user_id) .. " " .. tostring(ME)) end
    for _, sd in ipairs({"p", "e"}) do mv.sides[sd].lanes = laneArr(mv.sides[sd].lanes) end
    local teamHp = function(s) local n = 0; for _, t in ipairs(tables) do n = n + t[s].hp end return n end
    client.view = {v = 1, mode = "relay", you = ME, team = seat.side == "p" and 1 or 2, side = seat.side, over = false, win = "team_hp",
        n = 2, round = round, max_rounds = 5, round_turns = 2, rules = {turn_seconds = 60, rotate_seconds = 25}, tables = tables,
        timed = true, relevo = relevo, rot_every = 25, rot_in = rotIn, relevos_per_round = 3,
        teams = {{team = 1, name = nil, hp = teamHp("p"), hp_open = teamHp("p"), rounds_won = 0, members = {{user_id = ME, table = 0}, {user_id = MATE, table = 1}}, tables_alive = 2},
                 {team = 2, name = nil, hp = teamHp("e"), hp_open = teamHp("e"), rounds_won = 0, members = {{user_id = FOE, table = 0}, {user_id = FOE2, table = 1}}, tables_alive = 2}},
        my = {table = seat.table, side = seat.side, can_act = (mv.turn == seat.side), frozen = false, inherited = nil, view = mv}}
    client.viewSeq = client.viewSeq + 1
end
local seq = 0
local function emit(t, evs, viewer)
    for _, ev in ipairs(evs or {}) do
        if not ev.for_side or ev.for_side == viewer then
            seq = seq + 1
            local data = ev.data or {}; data.table = t
            client.events[#client.events + 1] = {seq = seq, kind = ev.kind, data = data, s = ev.s}
        end
    end
end
function client:update() end
function client:drain() local l = self.events; self.events = {}; return l end
function client:remaining() return 42 end
function client:rotIn() return rotIn end
function client:pending() return false end
local acts, rejected = 0, 0
local function serverAct(t, uid, action)
    local d = duels[t + 1]
    local r = J.decode(H.act(J.encode(d.state), uid, J.encode(action)))
    if r.ok then
        d.state = r.state
        if t == seat.table then emit(t, r.events, seat.side) end
        rebuild()
    end
    return r
end
function client:act(action, cb)
    acts = acts + 1
    local r = serverAct(seat.table, ME, action)
    if not r.ok then rejected = rejected + 1 end
    self.version = self.version + 1
    if cb then cb(r.ok, r.error) end
end
emit(0, duels[1].pending, "p")
rebuild()
local Relay = require("online.scenes.relay")
local MD = require("online.scenes.match_duel")
local members = {{user_id = ME, display_name = "Aria", team = 1}, {user_id = FOE, display_name = "Selene", team = 2},
    {user_id = MATE, display_name = "Brisa", team = 1}, {user_id = FOE2, display_name = "Corvo", team = 2}}
Relay.enter(app, {client = client, members = members, room = {id = "r", bet = 0}, match_id = "m-relay", room_id = "r"})
local shots = arg[1] == "shots"
local function frame(n)
    for _ = 1, n or 1 do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        Relay.update(app, 1/30)
        REC.reset(); app.hits = {}
        Relay.draw(app)
    end
end
local function shot(name)
    REC.reset(); app.hits = {}; Relay.draw(app)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
local function check()
    local f = MD._fight
    local mv = client.view.my.view
    local flip = seat.side == "e"
    local function srv(k) return mv.sides[flip and (k == "p" and "e" or "p") or k] end
    for _, k in ipairs({"p", "e"}) do
        assert(f[k].hp == srv(k).hp, "vida " .. k .. ": cliente " .. tostring(f[k].hp) .. " servidor " .. tostring(srv(k).hp))
        for l = 1, 4 do
            local a, b = f[k].lanes[l], srv(k).lanes[l]
            assert((a and a.id) == (b and b.id or nil), "carril " .. k .. l)
        end
    end
end
frame(90)
assert(Relay._st == nil or true)
local mismatches, checks = 0, 0
local stLocal = MD._state()
for step = 1, 60 do
    local v = client.view
    local d = duels[seat.table + 1]
    local turnSide = v.my.view.turn
    if turnSide ~= seat.side then
        -- el rival juega rápido (fin de turno o no responder)
        local foeUid = d.state.players[turnSide].user_id
        local r = serverAct(seat.table, foeUid, {type = v.my.view.react and "react_pass" or "end_turn"})
        assert(r.ok, "rival: " .. tostring(r.error))
    else
        local drv = MD._driver
        local o = v.my.view.options or {}
        local playedOne = false
        if o.react then drv.pass()
        else
            for _, h in ipairs(o.hand or {}) do
                if h.playable and h.targets[1] and step % 3 ~= 0 then
                    local t = h.targets[1]
                    local tt = (not t.none) and t or nil
                    if tt and seat.side == "e" then  -- el driver recibe objetivos en lado local (siempre «p» abajo)
                        tt = {}; for k2, v2 in pairs(t) do tt[k2] = (v2 == "p" and "e") or (v2 == "e" and "p") or v2 end
                    end
                    drv.play(h.index, tt); playedOne = true; break
                end
            end
            if not playedOne then drv.endTurn() end
        end
    end
    -- deja reproducir todo y reconciliar
    for _ = 1, 400 do frame(1); if MD.idle() and not MD._state().pendingView then break end end
    checks = checks + 1
    local ok, err = pcall(check)
    if not ok then mismatches = mismatches + 1; print("desajuste: " .. err) end
    if step == 8 and shots then shot("integra-relevos") end
    if step == 20 then
        -- cuenta atrás: los últimos 5 s suenan (un toque por segundo) y se dibuja el aviso
        local s0 = app.sounds or 0
        for k = 50, 0, -1 do rotIn = k / 10; frame(3) end
        assert((app.sounds or 0) - s0 >= 5, "cuenta atrás sin sonido: " .. tostring((app.sounds or 0) - s0))
        if shots then rotIn = 2.4; frame(1); shot("integra-relevos-cuenta") end
        -- ¡relevo por reloj! pasas a la silla «e» de la mesa 1 (heredas la partida de FOE2), aunque fuera tu turno
        local wasMine = client.view.my.can_act
        seat = {table = 1, side = "e"}; relevo = 2; rotIn = 25
        -- (el servidor de relevos cambia quién se sienta en cada silla: la silla conserva su partida)
        duels[2].state.players.e.user_id, duels[1].state.players.p.user_id = ME, FOE2
        rebuild(); frame(1)
        local rs = Relay._state()
        assert(rs.slide and rs.slide.moved and rs.mode == "table", "el giro se anima en tu mesa (deslizamiento)")
        assert(MD._state().you ~= nil)
        if shots then frame(8); shot("integra-relevos-desliza") end
        frame(60)
        assert(rs.slide == nil, "la animación termina")
        assert(client.view.my.table == 1)
        print("giro a mitad de turno (era tu turno: " .. tostring(wasMine) .. ") -> mesa 2")
        if shots then shot("integra-relevos-giro") end
    end
    if step == 34 then
        -- otro relevo, sin animaciones de movimiento: fundido corto y de vuelta a la mesa 1 (silla «p»)
        app.data.options.motion = false
        seat = {table = 0, side = "p"}; relevo = 5; rotIn = 25
        duels[2].state.players.e.user_id, duels[1].state.players.p.user_id = FOE2, ME
        rebuild(); frame(1)
        local rs = Relay._state()
        assert(rs.slide and rs.slide.motion == false, "fundido sin movimiento " .. tostring(rs.mode) .. " " .. tostring(rs.manual) .. " " .. tostring(rs.relevo) .. " " .. tostring(rs.ov.rot))
        frame(30)
        assert(rs.slide == nil)
        app.data.options.motion = true
    end
    if step == 27 then
        -- relevo en el que tú no te mueves (con 4 jugadores gira un equipo): solo cambia el rival
        relevo = 4; rotIn = 25
        rebuild(); frame(1)
        local rs = Relay._state()
        assert(rs.slide and rs.slide.moved == false, "relevo sin moverte " .. tostring(rs.mode) .. " " .. tostring(rs.manual) .. " " .. tostring(rs.relevo) .. " " .. tostring(rs.slide))
        frame(45)
        assert(rs.slide == nil, "la animación del relevo sin moverte termina")
    end
    if duels[seat.table + 1].state.over then break end
end
-- sello del relevo en relay_client.lua: una acción preparada antes de un giro no llega a la mesa nueva
do
    local Api = require("online.api")
    local C = require("online.relay_client")
    local sent = {}
    rawset(Api, "match_act", function(mid, ver, action, cb) sent[#sent + 1] = action; cb(true, {match = {version = ver + 1}}) end)
    local c = C.new(app, {match_id = "m"})
    c.view = {relevo = 5, timed = true, rot_in = 10}
    c.recvT = app.t
    assert(c:rotIn() == 10)
    local got
    c.acting = true                        -- hay otra acción en vuelo: esta queda en cola
    c:act({type = "end_turn"}, function(ok, code) got = code end)
    c:apply({view = {relevo = 6, timed = true, rot_in = 25}})     -- llega el giro
    assert(got == "rotated", "la acción en cola se descarta al girar: " .. tostring(got))
    c.acting = false
    c:act({type = "end_turn"}, function(ok) got = ok end)
    assert(#sent == 1 and sent[1].relevo == 6 and got == true, "la acción sale con el relevo actual")
    print("sello de relevo: OK")
end
local errs = MD._state().errors
print(string.format("relevos: acciones=%d rechazadas=%d comprobaciones=%d desajustes=%d errores=%d", acts, rejected, checks, mismatches, #errs))
for _, e in ipairs(errs) do print("  error: " .. e) end
assert(mismatches == 0 and #errs == 0, "fallos en relevos")
print("RELEVOS OK")
