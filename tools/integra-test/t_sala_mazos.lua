-- Mazo y baraja de póker de cada jugador en la sala (online/loadout.lua + scenes/lobby.lua; servidor 0037 room_set_loadout).
-- Con un servidor falso que valida como el de verdad (cartas tuyas, 10-17, copias, rareza máxima, póker comprada, normas que
-- bloquean): chips de cada fila, panel de elección encima de la sala, editor del mazo temporal, guardar también como mazo
-- online, bloqueo por normas del anfitrión, mazo que no cumple, filas compactas de relevos y el «Cancelar» compacto.
-- Uso (desde tools/integra-test): SRV=<repo del servidor> texlua t_sala_mazos.lua [shots]   -> /tmp/sala-*.png
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
app.mode = "online"
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end}
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
Api.get_cosmetics = function(ids, cb) cb(true, {}) end
local C = require("data.cards")
local Mz = require("logic.mazo")

-- Colección y barajas: el regalo inicial, una mítica (x2) y dos barajas de póker compradas.
local d = app.data
Mz.ensure(d)
local MITICA
for _, c in ipairs(C.list) do if c.rarity == 3 and not c.mod and not (d.collection or {})[c.id] then MITICA = c.id; break end end
d.collection[MITICA] = 2
d.pokerDecks = {clasica = true, cristal = true, sangre = true}
local on = Mz.data(app)
assert(on ~= d and #on.mazo == 17, "mazo online inicial (copia)")
on.mazo[#on.mazo] = MITICA       -- el mazo online lleva una mítica (para la prueba de rareza)

local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
assert(#On.errors == 0, table.concat(On.errors, "\n"))
local Ld = require("online.loadout")
local W = require("online.waitscreen")
local S = require("online.scenes.lobby")
local shots = arg[1] == "shots"
local errors = {}
local function check(cond, msg) if not cond then errors[#errors + 1] = msg; print("FALLO: " .. msg) end end

-- Servidor falso de room_set_loadout (mismas reglas que 0037) ----------------------------------------------------------
local sent = {}
local function publicOf(lo, rules)
    local kind = (rules.deck_rule or "own") ~= "own" and "random" or (lo and lo.mazo and "temp" or "saved")
    local cards = lo and lo.mazo or on.mazo
    local poker = (rules.poker_deck or "own") ~= "own" and rules.poker_deck or (lo and lo.poker) or on.poker or "clasica"
    local okd = kind == "random" or Ld.check(app, cards, rules) == nil
    return {kind = kind, size = kind == "random" and 17 or #cards, poker = poker, ok = okd,
        deck_locked = kind == "random", poker_locked = (rules.poker_deck or "own") ~= "own"}
end
local function refreshMine()
    for _, m in ipairs(FS.room.members) do
        if m.user_id == ME then m.loadout = publicOf(FS.room.my_loadout, FS.room.room.rules) end
    end
end
Api.room_set_loadout = function(id, lo, cb)
    sent[#sent + 1] = lo or false
    local rules = FS.room.room.rules
    if lo then
        if lo.mazo then
            if (rules.deck_rule or "own") ~= "own" then return cb(false, nil, {status = 400, code = "deck_locked"}) end
            local why = Ld.check(app, lo.mazo, rules)
            if why then return cb(false, nil, {status = 400, code = why:find("rareza") and "deck_rarity" or "deck_invalid"}) end
        end
        if lo.poker then
            if (rules.poker_deck or "own") ~= "own" then return cb(false, nil, {status = 400, code = "poker_locked"}) end
            if lo.poker ~= "clasica" and not d.pokerDecks[lo.poker] then return cb(false, nil, {status = 400, code = "not_owned"}) end
        end
    end
    FS.room.my_loadout = lo and {mazo = lo.mazo, temp = lo.mazo and true or nil, poker = lo.poker} or nil
    refreshMine()
    cb(true, FS.room)
end

-- Arnés -------------------------------------------------------------------------------------------------------------------------------
local function frames(n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1/30; app.dt = 1/30
        app.mx, app.my = mx or app.mx or 640, my or app.my or 360
        local ok, err = pcall(S.update, app, 1/30)
        if not ok then check(false, "update: " .. tostring(err)) end
        REC.reset(); app.hits = {}; app.blockHover = false
        ok, err = xpcall(S.draw, debug.traceback, app)
        if not ok then check(false, "draw: " .. tostring(err)) end
        if app.modal then
            app.hits = {}
            ok, err = xpcall(app.modal.draw, debug.traceback, app)
            if not ok then check(false, "modal: " .. tostring(err)) end
        end
        app.tip = nil
    end
end
local function shot(name)
    if not shots then return end
    REC.reset(); app.hits = {}
    pcall(S.draw, app)
    if app.modal then app.hits = {}; pcall(app.modal.draw, app) end
    local T = require("ui.theme")
    pcall(T.drawTooltip, app)
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
local function hit(id) for i = #app.hits, 1, -1 do if app.hits[i].id == id then return app.hits[i] end end end
local function click(id)
    local h = hit(id)
    if not h then check(false, "no hay " .. id); return false end
    h.fn(); return true
end
local function memberOf(uid) for _, m in ipairs(FS.room.members) do if m.user_id == uid then return m end end end

-- 1. sala de duelo: chips de los dos (el otro con un temporal y la baraja de sangre)
local mB = FS.member("u-b", 2); mB.is_host = false; mB.ready = false
mB.loadout = {kind = "temp", size = 12, poker = "sangre", ok = true, deck_locked = false, poker_locked = false}
local mMe = FS.member(ME, 1); mMe.is_host = true
FS.room = {room = {id = "room-1", code = "QWERTY", mode = "duel", host = ME, rules = {best_of = 1, turn_seconds = 90, max_rarity = 4},
    bet = 0, status = "lobby", max_players = 2}, members = {mMe, mB}, escrow_total = 0}
refreshMine()
app.sceneName = "lobby"; app.scene = S
S.enter(app, {state = FS.room, back = "menu"})
frames(40, 470, 260)        -- ratón sobre el chip del otro (ayuda emergente)
check(Ld.selection().deck == "saved", "empieza con el mazo guardado")
check(hit("lb_deck") ~= nil, "botón «Elegir mazo» en la cabecera")
shot("sala-lobby")

-- 2. panel de elección encima de la sala
click("lb_deck")
check(app.modal ~= nil, "«Elegir mazo» abre el panel")
frames(10, 900, 300)
check(hit("ld_saved") and hit("ld_edit") and hit("ld_pk_cristal") and hit("ld_pk_sangre") and hit("ld_pk_clasica"), "panel: mazos y barajas")
check(hit("ld_pk_dorada") == nil, "panel: solo las barajas compradas")
click("ld_pk_cristal")
check(sent[#sent] and sent[#sent].poker == "cristal" and sent[#sent].mazo == nil, "elegir baraja manda {poker}")
check(memberOf(ME).loadout.poker == "cristal", "el servidor la guarda")
frames(5, 900, 300)
shot("sala-elegir")

-- 3. editor del mazo temporal encima del panel
click("ld_edit")
local ed = Ld._editor()
check(ed ~= nil and #ed.list == 17, "editor: empieza con tu mazo online")
frames(5, 300, 300)
-- quita tres cartas, añade la mítica otra vez y pide guardarlo también como mazo online
local first = ed.list[1]
for _ = 1, 3 do click("lde_r_" .. ed.list[1]) ; frames(1, 300, 300) end
check(#Ld._editor().list == 14, "editor: quitar cartas")
local before = #Ld._editor().list
-- como en el Álbum: un clic selecciona y el doble clic mete la carta; la mítica está al final de la rejilla
Ld._editor().target = 1e6; frames(40, 300, 300)
local function dclick(id) click(id); frames(1, 300, 300); click(id); frames(1, 300, 300) end
click("lde_c_" .. MITICA); frames(1, 300, 300)
check(#Ld._editor().list == before, "editor: un clic solo selecciona")
click("lde_c_" .. MITICA); frames(1, 300, 300)
check(#Ld._editor().list == before + 1, "editor: doble clic añade carta (segunda copia de la mítica)")
frames(30, 300, 300)
dclick("lde_c_" .. MITICA)
check(#Ld._editor().list == before + 1, "editor: no más copias de las que tienes")
frames(8, 400, 330)
shot("sala-editor")
local tempList = {}
for i, id in ipairs(Ld._editor().list) do tempList[i] = id end
local savedBefore = #on.mazo
click("lde_use")
check(sent[#sent] and sent[#sent].mazo and #sent[#sent].mazo == #tempList and sent[#sent].poker == "cristal", "«Usar en esta partida» manda {mazo, poker}")
check(#on.mazo == savedBefore and on.mazo[1] == first, "el temporal NO cambia tu mazo online")
check(memberOf(ME).loadout.kind == "temp" and memberOf(ME).loadout.size == #tempList, "el servidor ve tu temporal")
frames(8, 900, 300)
shot("sala-elegir-temporal")
-- volver a tu mazo online desde el panel, y al temporal otra vez
click("ld_saved")
check(sent[#sent] and sent[#sent].mazo == nil and Ld.selection().deck == "saved", "volver al mazo online")
frames(2, 900, 300)
click("ld_temp")
check(sent[#sent] and sent[#sent].mazo and Ld.selection().deck == "temp", "volver al temporal")
click("ld_done")
check(app.modal == nil, "«Hecho» cierra el panel")
frames(10, 120, 196)
shot("sala-lobby-elegido")

-- 4. editor con «guardar también como mi mazo online»
click("lb_deck"); frames(2); click("ld_edit"); frames(2, 300, 300)
click("lde_clear"); frames(1)
check(#Ld._editor().list == 0, "vaciar")
click("lde_auto"); frames(1)
check(#Ld._editor().list >= Mz.MIN, "automático con tus cartas")
click("lde_save"); frames(1)
local auto = {}
for i, id in ipairs(Ld._editor().list) do auto[i] = id end
click("lde_use")
check(#on.mazo == #auto and on.mazo[1] == auto[1], "«guardar también» lo guarda como mazo online")
check(app.saves and app.saves > 0, "y se guarda (sync lo sube)")
app.modal = nil

-- 5. normas del anfitrión: mazo aleatorio y baraja fijada bloquean la elección
FS.room.room.rules = {best_of = 1, deck_rule = "random", poker_deck = "clasica", max_rarity = 4}
refreshMine()
for _, m in ipairs(FS.room.members) do if m.user_id ~= ME then m.loadout = publicOf(nil, FS.room.room.rules) end end
S.pollAcc = 3; frames(2)
click("lb_deck"); frames(6, 900, 300)
check(hit("ld_saved") == nil and hit("ld_temp") == nil and hit("ld_edit") == nil, "mazo bloqueado por la norma")
check(hit("ld_pk_cristal") == nil, "baraja bloqueada por la norma")
check(Ld.myPoker(app) == "clasica", "con la baraja fijada se juega con la del anfitrión")
shot("sala-bloqueado")
local n0 = #sent
Ld._send(app)
check(#sent == n0 + 1 and (sent[#sent] == false or (sent[#sent].mazo == nil and sent[#sent].poker == nil)), "bloqueado: no se manda mazo ni baraja")
app.modal = nil

-- 6. rareza máxima: tu mazo online no cumple; el anfitrión no puede empezar y se avisa
FS.room.room.rules = {best_of = 1, max_rarity = 1}
FS.room.my_loadout = nil
refreshMine()
for _, m in ipairs(FS.room.members) do if m.user_id ~= ME then m.loadout = publicOf(nil, FS.room.room.rules); m.loadout.ok = true; m.ready = true end end
on.mazo[#on.mazo] = MITICA
S.pollAcc = 3; frames(3, 120, 196)
check(Ld.problem(app, {mine = true}) ~= nil, "mazo con mítica no vale con rareza máxima común")
local hs = hit("lb_start")
check(hs == nil, "el anfitrión no puede empezar con un mazo que no cumple")
shot("sala-mazo-invalido")
click("lb_deck"); frames(2); click("ld_edit"); frames(2, 300, 300)
local okPool = true
for _, h in ipairs(app.hits) do
    local id = h.id and h.id:match("^lde_c_(.+)$")
    if id and C.byId[id].rarity > 1 then okPool = false end
end
check(okPool, "el editor solo ofrece cartas de la rareza permitida")
app.modal = nil

-- 7. relevos: filas compactas con chips
local ms = {}
for i, uid in ipairs({ME, "u-b", "u-c", "u-d"}) do
    local m = FS.member(uid, i, (i - 1) % 2 + 1); m.is_host = i == 1
    if uid ~= ME then m.loadout = {kind = i == 3 and "temp" or "saved", size = 10 + i, poker = i == 4 and "cristal" or "clasica", ok = i ~= 4} end
    ms[i] = m
end
FS.room = {room = {id = "room-2", code = "RELEVO", mode = "relay", host = ME, rules = {max_rarity = 4}, bet = 0, status = "lobby", max_players = 4},
    members = ms, escrow_total = 0}
refreshMine()
S.enter(app, {state = FS.room, back = "menu"})
frames(30, 900, 650)
check(Ld.roomId() == "room-2" and Ld.selection().deck == "saved", "sala nueva: vuelve a lo guardado")
shot("sala-relevos")

-- 7b. torneo: la inscripción también tiene «Elegir mazo» y el chip de cada inscrito
do
    local tms = {}
    for i, uid in ipairs({ME, "u-b", "u-c", "u-d", "u-e"}) do
        local m = FS.member(uid, i); m.is_host = i == 2
        if uid ~= ME then m.loadout = {kind = i == 3 and "temp" or "saved", size = 11 + i, poker = i == 5 and "sangre" or "clasica", ok = true} end
        tms[i] = m
    end
    FS.room = {room = {id = "room-t", code = "TORNEO", mode = "tournament", host = "u-b", rules = {format = "single_elim", seeding = "random", best_of = 1, max_rarity = 4},
        bet = 0, status = "lobby", max_players = 8}, members = tms, escrow_total = 0, config = {title = "Copa de prueba", show_seconds = 180, payout = "champion"}}
    refreshMine()
    Api.rpc = function(name, args, cb) if name == "room_state" then cb(true, FS.room) else cb(false, nil, {status = 0, code = "offline_test"}) end end
    local TS = require("online.scenes.tournament")
    local oldS = S
    S = TS
    app.sceneName = "tournament"; app.scene = TS
    TS.enter(app, {room_id = "room-t", back = "menu"})
    frames(30, 900, 650)
    check(hit("tw_deck") ~= nil, "torneo: «Elegir mazo» en la inscripción")
    check(Ld.roomId() == "room-t", "torneo: la elección va a la sala del torneo")
    click("tw_deck"); frames(3, 900, 300)
    check(app.modal ~= nil and hit("ld_pk_sangre") ~= nil, "torneo: el panel de elección")
    click("ld_pk_sangre")
    check(sent[#sent] and sent[#sent].poker == "sangre", "torneo: elegir baraja")
    app.modal = nil
    frames(5, 900, 650)
    shot("sala-torneo")
    S = oldS
    app.scene = S
end

-- 8. «Cancelar» compacto (en una línea, a la derecha del tiempo) y debajo
local B = require("ui.backdrop")
local function drawCompact()
    B.draw(app, "menu", .3)
    local T = require("ui.theme")
    T.panel(340, 240, 600, 200, {gold = true})
    W.block(app, {x = 640, y = 280, compact = true, text = "Esperando a los compañeros", logo = W.logo("coop"), secs = 14, size = 15,
        onCancel = function() app.cancelled = true end, cancelId = "c1"})
    W.block(app, {x = 640, y = 340, compact = true, text = "Esperando a tu rival", logo = W.logo("tournament"), secs = 7, size = 14,
        maxw = 186, cancelBelow = true, onCancel = function() app.cancelled = true end, cancelId = "c2"})
end
S.draw = (function(orig) return function(a) drawCompact() end end)(S.draw)
app.modal = nil
frames(3, 100, 100)
check(hit("c1") and hit("c2"), "Cancelar compacto (derecha y debajo)")
shot("sala-espera-compacta")

print("sala_mazos: errores=" .. #errors)
for _, e in ipairs(errors) do print(e) end
print(#errors == 0 and "SALA MAZOS OK" or "SALA MAZOS FALLO")
os.exit(#errors == 0 and 0 or 1)
