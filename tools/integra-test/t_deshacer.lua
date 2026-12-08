-- Deshacer una carta jugada en el mismo turno (fight.lua: F.undo), en el juego normal y en Vesperal Online.
--   1. reglas (offline): devolver criatura/equipo/artefacto/refuerzo con maná devuelto; no se puede tras la baza, tras
--      el ataque (fin de turno), tras un instantáneo del rival que la toca, con azar, ni hechizos;
--   2. servidor del duelo (headless.lua): acción `undo` validada; el rival recibe el evento y ve su mano crecer; un
--      intento inválido (tras la baza, con otra carta, de otro jugador en relevos) se rechaza sin tocar el estado;
--   3. todos contra todos (ffa_headless) y cooperativo (coop_headless);
--   4. escenas: combate offline (doble clic) y duelo online (doble clic -> servidor), con capturas.
-- Uso: SRV=<repo del servidor> texlua t_deshacer.lua [shots]
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(3)
local app = dofile("./appstub.lua")
REC.patch()
local shots = arg[1] == "shots"
local F = require("logic.fight")
local C = require("data.cards")
local fails = {}
local function check(c, msg) if not c then fails[#fails + 1] = msg; print("FALLO " .. msg) else print("ok  " .. msg) end end

-- 1. Reglas -------------------------------------------------------------------------------------------------------
local function newFight()
    local run = {deck = "starter", cards = {}, hp = 30, max = 30, relics = {}, poker = {}}
    for _ = 1, 12 do run.cards[#run.cards + 1] = {id = "s1_1"} end
    for r = 2, 14 do for s = 1, 4 do run.poker[#run.poker + 1] = {r = r, s = s} end end
    local f = F.new(run, {id = "x", hp = 30, deck = {"s1_1", "s1_1", "s1_1", "s1_1", "s1_1", "s1_1"}}, "Normal")
    F.begin(f)
    f.p.mana = 20
    return f
end
local function give(f, side, ids)
    side.hand = {}
    for i, id in ipairs(ids) do side.hand[i] = {uid = 5000 + i + (side.key == "e" and 100 or 0), id = id, up = false} end
end
local function idx(side, id) for i, c in ipairs(side.hand) do if c.id == id then return i end end end

local f = newFight()
give(f, f.p, {"s1_1", "s2_1", "s1_18", "s1_16", "s3_3", "s1_5"})
local mana0, hand0 = f.p.mana, F.fingerprint(f.p.hand)
F.play(f, f.p, idx(f.p, "s1_1"), {lane = 1})
check(F.undoUid(f, f.p) == 5001, "criatura recién jugada: se puede devolver")
check(F.undo(f, f.p, 5001) and f.p.mana == mana0 and F.fingerprint(f.p.hand) == hand0 and not f.p.lanes[1], "deshacer: vuelve a la mano y recuperas el maná")
F.play(f, f.p, idx(f.p, "s1_1"), {lane = 1})
F.play(f, f.p, idx(f.p, "s2_1"), {lane = 2})
check(f.p.shield == 2 and F.undoUid(f, f.p) == 5002, "efecto al entrar en tu lado (escudo): se puede devolver")
check(not F.undo(f, f.p, 5001), "solo la última jugada (no una anterior)")
check(F.undo(f, f.p) and f.p.shield == 0 and F.undoUid(f, f.p) == 5001, "devolver deshace su efecto y la anterior queda arriba")
F.play(f, f.p, idx(f.p, "s1_18"), {side = "p", lane = 1})
check(F.undoUid(f, f.p) == 5003 and f.p.lanes[1].atk == 4, "equipo: se puede devolver")
check(F.undo(f, f.p) and f.p.lanes[1].atk == 2 and #f.p.discard == 0, "equipo devuelto: la criatura pierde la mejora")
F.play(f, f.p, idx(f.p, "s1_16"), nil)
check(F.undoUid(f, f.p) == 5004, "artefacto: se puede devolver")
F.play(f, f.p, idx(f.p, "s3_3"), {lane = 3})
check(F.undoUid(f, f.p) == nil and (f.p.undo == nil), "efecto con azar (mejora a un aliado al azar): no se puede devolver y vacía la pila")
-- hechizo
local f2 = newFight()
give(f2, f2.p, {"s1_1", "s1_5"})
F.play(f2, f2.p, 1, {lane = 1})
local spellHi = idx(f2.p, "s1_5")
local tg = F.targets(f2, f2.p, spellHi)[1]
F.play(f2, f2.p, spellHi, (not tg.none) and tg or nil)
check(F.undoUid(f2, f2.p) == nil, "hechizo resuelto: no se puede devolver (ni lo anterior)")
-- tras la baza
local f3 = newFight()
give(f3, f3.p, {"s1_1"})
F.play(f3, f3.p, 1, {lane = 1})
F.pokerPlay(f3, f3.p)
check(not F.undo(f3, f3.p), "tras usar la baza de póker: no")
-- tras atacar (fin de turno)
local f4 = newFight()
give(f4, f4.p, {"s1_1"})
F.play(f4, f4.p, 1, {lane = 1})
f4.p.poker.used = true
F.endTurn(f4)
check(not F.undo(f4, f4.p), "tras el ataque / fin de turno: no")
-- tras un instantáneo del rival que la toca (simulado: el rival le hace daño)
local f5 = newFight()
give(f5, f5.p, {"s3_4"})
F.play(f5, f5.p, 1, {lane = 1})
F.damageUnit(f5, f5.p, 1, 1)
check(not F.undo(f5, f5.p), "tras ser objetivo de un instantáneo rival: no")
local f6 = newFight()
give(f6, f6.p, {"s1_1"})
F.play(f6, f6.p, 1, {lane = 1})
F.hitHero(f6, f6.e, 1)
check(not F.undo(f6, f6.p), "si cambia algo del rival después: no")
-- efecto que daña al rival al entrar
local f7 = newFight()
give(f7, f7.e, {"s1_1"}); f7.e.mana = 5
f7.active = "e"; F.play(f7, f7.e, 1, {lane = 1}); f7.active = "p"
give(f7, f7.p, {"s1_4"})
F.play(f7, f7.p, 1, {lane = 1})
check(F.undoUid(f7, f7.p) == nil, "efecto al entrar que daña al rival: no")

-- 2. Servidor del duelo -----------------------------------------------------------------------------------------------
local SRV = os.getenv("SRV") or "../../../srv-integra"
package.path = package.path .. ";" .. SRV .. "/supabase/functions/_shared/lua/?.lua"
local J = require("json")
local H = require("headless")
local function newDuel()
    local mazo = {}
    for _ = 1, 15 do mazo[#mazo + 1] = "s1_1" end
    for _ = 1, 5 do mazo[#mazo + 1] = "s2_2" end
    local r = J.decode(H.new_match(J.encode({specs = {{user_id = "A", seat = 1, deck = "starter", poker = "clasica", mazo = mazo},
        {user_id = "B", seat = 2, deck = "starter", poker = "clasica", mazo = mazo}}, rules = {}, seed = 5})))
    return r
end
local r = newDuel()
local state = r.state
local who = r.turn_user
local foeU = who == "A" and "B" or "A"
local function act(u, a)
    local o = J.decode(H.act(J.encode(state), u, J.encode(a)))
    if o.ok then state = o.state end
    return o
end
local v = J.decode(H.view(J.encode(state), who)).view
local hi
for _, o in ipairs(v.options.hand) do if o.playable and C.byId[v.sides[v.you].hand[o.index].id].type == "unit" then hi = o; break end end
local before = v.sides[v.you]
local o = act(who, {type = "play", index = hi.index, uid = hi.uid, target = hi.targets[1]})
check(o.ok and o.view.options.undo == hi.uid and o.view.sides[o.view.you].undo.uid == hi.uid, "servidor: tras jugar, la vista ofrece devolverla")
local vFoe0 = J.decode(H.view(J.encode(state), foeU)).view
check(act(foeU, {type = "undo"}).ok == false, "servidor: el rival no puede deshacer tu carta")
check(act(who, {type = "undo", uid = 999999}).error == "illegal:Solo puedes devolver la última carta que jugaste.", "servidor: otra carta, rechazada")
local o2 = act(who, {type = "undo", uid = hi.uid})
local mine = o2.view and o2.view.sides[o2.view.you]
check(o2.ok and mine.mana == before.mana and #mine.hand == #before.hand, "servidor: deshacer válido (mano y maná como antes)")
local sawFoe = false
for _, ev in ipairs(o2.events or {}) do if ev.kind == "undo" and not ev.for_side then sawFoe = true end end
local vFoe1 = J.decode(H.view(J.encode(state), foeU)).view
check(sawFoe and vFoe1.sides[vFoe1.you == "p" and "e" or "p"].handCount == vFoe0.sides[vFoe0.you == "p" and "e" or "p"].handCount + 1,
    "servidor: el rival recibe el evento y ve volver la carta a tu mano")
check(act(who, {type = "undo"}).ok == false, "servidor: no se puede deshacer dos veces")
-- tras la baza
v = J.decode(H.view(J.encode(state), who)).view
for _, op in ipairs(v.options.hand) do if op.playable and C.byId[v.sides[v.you].hand[op.index].id].type == "unit" then hi = op; break end end
act(who, {type = "play", index = hi.index, uid = hi.uid, target = hi.targets[1]})
act(who, {type = "poker_play"})
check(act(who, {type = "undo"}).ok == false, "servidor: tras la baza, rechazado")
-- relevos: si otro jugador ocupa ese lado, no puede devolver la carta que jugó el anterior
act(who, {type = "end_turn"})
local vv = J.decode(H.view(J.encode(state), foeU)).view
if vv.react then act(foeU, {type = "react_pass"}) end
check(act(who, {type = "undo"}).ok == false, "servidor: tras atacar / fin de turno, rechazado")
vv = J.decode(H.view(J.encode(state), foeU)).view
for _, op in ipairs(vv.options.hand) do if op.playable and C.byId[vv.sides[vv.you].hand[op.index].id].type == "unit" then hi = op; break end end
act(foeU, {type = "play", index = hi.index, uid = hi.uid, target = hi.targets[1]})
local key = state.players.p.user_id == foeU and "p" or "e"
state.players[key].user_id = "C"     -- relevo: C se sienta en el lado de foeU
check(act("C", {type = "undo"}).error == "undo_not_yours", "relevos: el que se sienta después no devuelve la carta del anterior")
state.players[key].user_id = foeU
check(act(foeU, {type = "undo"}).ok == true, "relevos: quien la jugó sí")
-- instantáneo del rival en su ventana (tras tu fin de turno): ya no se puede
act(foeU, {type = "play", index = hi.index, uid = hi.uid, target = hi.targets[1]})
act(foeU, {type = "end_turn"})
check(act(foeU, {type = "undo"}).ok == false, "servidor: con la ventana de instantáneos del rival abierta, rechazado")

-- 3. Todos contra todos y cooperativo ----------------------------------------------------------------------------------
local HF = require("ffa_headless")
local mazo = {}
for _ = 1, 20 do mazo[#mazo + 1] = "s1_1" end
local rf = J.decode(HF.new_match(J.encode({specs = {{user_id = "A", seat = 1, deck = "starter", mazo = mazo}, {user_id = "B", seat = 2, deck = "starter", mazo = mazo},
    {user_id = "C", seat = 3, deck = "starter", mazo = mazo}}, rules = {}, seed = 3})))
local sF, uF = rf.state, rf.turn_user
local vf = J.decode(HF.view(J.encode(sF), uF)).view
local op = vf.options.hand[1]
local of = J.decode(HF.act(J.encode(sF), uF, J.encode({type = "play", index = op.index, uid = op.uid, target = op.targets[1]})))
sF = of.state
local my = of.view.sides[of.view.you]
check(type(my.undo) == "table" and my.undo.uid == op.uid, "todos contra todos: la vista ofrece devolverla")
local of2 = J.decode(HF.act(J.encode(sF), uF, J.encode({type = "undo", uid = op.uid})))
check(of2.ok and #of2.view.sides[of2.view.you].hand == #vf.sides[vf.you].hand and of2.view.sides[of2.view.you].mana == vf.sides[vf.you].mana,
    "todos contra todos: deshacer válido")
local ffaEv = false
for _, ev in ipairs(of2.events or {}) do if ev.kind == "undo" and not ev.for_user then ffaEv = true end end
check(ffaEv, "todos contra todos: todos ven el evento")

local HC = require("coop_headless")
local rc = J.decode(HC.new_match(J.encode({specs = {{user_id = "A", seat = 1, deck = "starter", poker = "clasica", mazo = mazo},
    {user_id = "B", seat = 2, deck = "starter", poker = "clasica", mazo = mazo}}, rules = {acts = 1, difficulty = "Normal"}, seed = 9})))
local sC = rc.state
local function cact(u, a)
    local o = J.decode(HC.act(J.encode(sC), u, J.encode(a)))
    if o.ok then sC = o.state end
    return o
end
for _ = 1, 30 do
    local vc = J.decode(HC.view(J.encode(sC), "A")).view
    if vc.phase == "fight" then break end
    if vc.phase == "map" then cact("A", {type = "vote", row = vc.map.reachable[1]}); cact("B", {type = "vote", row = vc.map.reachable[1]})
    else break end
end
local vc = J.decode(HC.view(J.encode(sC), "A")).view
check(vc.phase == "fight", "cooperativo: combate")
local co = vc.fight and vc.fight.options and vc.fight.options.hand[1]
if co and co.playable then
    local oc = cact("A", {type = "play", index = co.index, uid = co.uid, target = co.targets[1]})
    local tb = oc.view and oc.view.fight.tables["A"]
    check(oc.ok and type(tb.p.undo) == "table" and tb.p.undo.uid == co.uid, "cooperativo: la vista ofrece devolverla")
    -- el compañero termina su turno: no bloquea
    local saved = sC
    cact("B", {type = "end_turn"})
    local oc2 = cact("A", {type = "undo", uid = co.uid})
    check(oc2.ok and #oc2.view.fight.tables["A"].p.hand == #vc.fight.tables["A"].p.hand, "cooperativo: deshacer válido (aunque el compañero haya terminado)")
    -- si el compañero juega una carta del mismo palo, hacéis pareja (le da algo): ya no se puede devolver
    sC = saved
    local vb = J.decode(HC.view(J.encode(sC), "B")).view
    local cb = vb.fight.options and vb.fight.options.hand[1]
    if cb and cb.playable then
        cact("B", {type = "play", index = cb.index, uid = cb.uid, target = cb.targets[1]})
        check(cact("A", {type = "undo", uid = co.uid}).ok == false, "cooperativo: tras hacer pareja con el compañero, rechazado")
    else
        check(false, "cooperativo: el compañero no tiene carta para la pareja")
    end
else
    check(false, "cooperativo: no hay carta jugable para la prueba")
end

-- 4. Escenas ------------------------------------------------------------------------------------------------------------
local K = require("data.content")
local R = require("logic.run")
local Combat = require("scenes.combat")
local errors = {}
local function shot(name, draw)
    if not shots then return end
    REC.reset(); app.hits = {}
    pcall(draw, app)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
local function frames(n, update, draw, mx, my)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        app.mx, app.my = mx or 640, my or 600
        local ok, err = pcall(update, app, 1/30)
        if not ok then errors[#errors + 1] = "update: " .. tostring(err) end
        REC.reset(); app.hits = {}
        ok, err = xpcall(draw, debug.traceback, app)
        if not ok then errors[#errors + 1] = "draw: " .. tostring(err) end
    end
end
local run = R.new(app.data, "starter", "Normal", "clasica", nil, "seed1", false)
local ids = {}
for id, e in pairs(K.enemyById) do if (e.act or 1) == 1 and e.kind == "duel" then ids[#ids + 1] = id end end
table.sort(ids)
R.startFight(run, {enemy = ids[1], type = "duel", col = 1, row = 1})
app.data.run = run
Combat.enter(app)
local fo = run.fight
frames(90, Combat.update, Combat.draw)
fo.p.mana = 9
give(fo, fo.p, {"s1_1", "s3_4", "s1_16", "s2_4"})
frames(10, Combat.update, Combat.draw)
local manaA = fo.p.mana
Combat._play(2, {lane = 2})
frames(40, Combat.update, Combat.draw)
Combat._play(2, nil)       -- artefacto
frames(40, Combat.update, Combat.draw)
Combat._play(1, {lane = 3})
frames(40, Combat.update, Combat.draw)
local LX, RY = 664, 399
frames(20, Combat.update, Combat.draw, LX, RY)
check(Combat._view().undo and Combat._view().undo.lane == 3, "combate: la última carta jugada tiembla (se puede devolver)")
shot("deshacer-offline-temblor", Combat.draw)
local nh = #fo.p.hand
Combat.mousepressed(app, LX, RY, 1); Combat.mousereleased(app, LX, RY, 1)
frames(3, Combat.update, Combat.draw, LX, RY)
Combat.mousepressed(app, LX, RY, 1); Combat.mousereleased(app, LX, RY, 1)
frames(40, Combat.update, Combat.draw, LX, RY)
check(#fo.p.hand == nh + 1 and not fo.p.lanes[3], "combate: doble clic devuelve la carta a la mano")
check(Combat._view().undo and Combat._view().undo.kind == "artifact", "combate: después, el artefacto queda arriba")
shot("deshacer-offline-devuelta", Combat.draw)
Combat._undo(); frames(30, Combat.update, Combat.draw)
Combat._undo(); frames(30, Combat.update, Combat.draw)
check(fo.p.mana == manaA and #fo.p.hand == 4, "combate: deshacer las tres jugadas devuelve todo el maná")

-- duelo online con el servidor falso
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end}
package.loaded["online.api"] = FS.api()
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
function app:go(name, args) self.went = {name, args} end
local MD = require("online.scenes.match_duel")
local m = FS.newMatch("m-undo", "duel", {ME, "u-b"}, {best_of = 1})
app.sceneName = "match_duel"
MD.enter(app, {match_id = "m-undo", room_id = "room-1", mode = "duel", back = "menu"})
local function mframes(n, mx, my)
    for _ = 1, n do
        FS.now = FS.now + 1/30
        for _, mm in pairs(FS.matches) do FS.bots(mm) end
        frames(1, MD.update, MD.draw, mx, my)
    end
end
mframes(260)
local ms = MD._state()
local fd = ms.f or Combat._view() and nil
local cvf = require("scenes.combat")
-- juega una criatura (por el combate, como el jugador)
local played
for _ = 1, 120 do
    local fv = J.decode(H.view(J.encode(m.state), ME)).view
    if fv.turn == fv.you and fv.options then
        for _, op2 in ipairs(fv.options.hand) do
            if op2.playable and C.byId[fv.sides[fv.you].hand[op2.index].id].type == "unit" and op2.targets[1] and op2.targets[1].lane then played = op2; break end
        end
        if played then break end
    end
    mframes(5)
end
check(played ~= nil, "online: hay una criatura que jugar")
if played then
    local lane = played.targets[1].lane
    Combat._play(played.index, {lane = lane})
    mframes(90, LANE_X and 0 or (lane == 1 and 336 or lane == 2 and 500 or lane == 3 and 664 or 828), 399)
    local lx = ({336, 500, 664, 828})[lane]
    mframes(20, lx, 399)
    check(Combat._view().undo and Combat._view().undo.uid == played.uid, "online: la carta jugada tiembla (la vista del servidor la ofrece)")
    shot("deshacer-online-temblor", MD.draw)
    local foeEvBefore = 0
    for _, ev in ipairs(m.events) do if ev.kind == "undo" then foeEvBefore = foeEvBefore + 1 end end
    Combat.mousepressed(app, lx, 399, 1); Combat.mousereleased(app, lx, 399, 1)
    mframes(2, lx, 399)
    Combat.mousepressed(app, lx, 399, 1); Combat.mousereleased(app, lx, 399, 1)
    mframes(60, lx, 399)
    local n = 0
    for _, ev in ipairs(m.events) do if ev.kind == "undo" then n = n + 1 end end
    local fv = J.decode(H.view(J.encode(m.state), ME)).view
    check(n > foeEvBefore and not fv.sides[fv.you].lanes[tostring(lane)], "online: el doble clic pide deshacer al servidor y la carta vuelve")
    shot("deshacer-online-devuelta", MD.draw)
end
for _, e in ipairs(errors) do print("ERROR " .. e) end
check(#errors == 0, "escenas sin errores")
if #fails > 0 then print(#fails .. " FALLOS"); os.exit(1) end
print("DESHACER OK")
