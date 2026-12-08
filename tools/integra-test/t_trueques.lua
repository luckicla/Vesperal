-- Arnés de los trueques (servidor 0038) y de volver a invitar después de una partida (0039 + online/social.lua):
--   * ficha de otro jugador con «Proponer trueque» (no con bots ni contigo; no desde la sala);
--   * editor: dos columnas, colección comerciable (la suya por trade_collection), foils aparte, reservas, oro, buscador, resumen y
--     envío (trade_create con las líneas); contraoferta (empieza con lo recibido, trade_counter);
--   * bandeja: recibidos / enviados / historial, detalle con las dos columnas, aceptar con confirmación (trade_respond), rechazar,
--     cancelar y el aviso de «ya no tiene todo»;
--   * panel de amigos: los trueques recibidos en Solicitudes y «Trueque» en un amigo; aviso rojo del menú;
--   * tutorial del bufón: sale una vez al entrar en el menú online (marca en los ajustes de la cuenta) y se repite desde Ayuda;
--   * volver a invitar: «Invitado» es por sala y se olvida al empezar la partida; en la sala nueva vuelve el botón Invitar.
-- Uso (desde tools/integra-test): SRV=<repo del servidor> texlua t_trueques.lua [shots]   -> /tmp/tq-*.png
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(11)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
app.mode = "online"
app.data.oro = 1500
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
local pulls = 0
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() pulls = pulls + 1 end, update = function() end,
    pending = function() return 0 end, onSave = function() end}
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
Api.get_cosmetics = function(ids, cb) cb(true, {}) end
Api.get_shop = function(cb) cb(true, dofile("./shopdata.lua")) end

local C = require("data.cards")
-- cartas de prueba: unas cuantas del juego con distinta rareza
local POOL = {}
for _, c in ipairs(C.list) do if not c.mod and c.id:match("^s%d_%d+$") then POOL[#POOL + 1] = c end end
local function pick(r, skip) for _, c in ipairs(POOL) do if c.rarity == r and c.id ~= skip then return c.id end end end
local MYTH, RARE, COMMON = pick(3), pick(2), pick(1)
local ARC = pick(4)
local RARE2 = pick(2, RARE)
local calls = {}
local function call(s) calls[#calls + 1] = s end
local function called(prefix) for _, c in ipairs(calls) do if c:sub(1, #prefix) == prefix then return c end end end

-- Servidor falso de trueques (mismas reglas básicas que 0038) -----------------------------------------------------------
local PART = {
    ["u-b"] = {id = "u-b", username = "selene", display_name = "Selene", avatar_path = nil, cosmetics = {frame = "frame:laurel"}},
    ["u-c"] = {id = "u-c", username = "brisa", display_name = "Brisa", avatar_path = nil, cosmetics = {}},
    ["u-d"] = {id = "u-d", username = "corvo", display_name = "Corvo", avatar_path = nil, cosmetics = {}},
}
local COLL = {
    me = {user_id = ME, cards = {
        {card_id = MYTH, variant = "foil", qty = 1}, {card_id = MYTH, variant = "normal", qty = 2},
        {card_id = RARE, variant = "normal", qty = 3}, {card_id = COMMON, variant = "normal", qty = 4},
        {card_id = ARC, variant = "full", qty = 1}},
        reserved = {{card_id = COMMON, variant = "normal", qty = 1}}, reserved_gold = 200},
    ["u-b"] = {user_id = "u-b", cards = {
        {card_id = RARE2, variant = "normal", qty = 5}, {card_id = ARC, variant = "normal", qty = 1},
        {card_id = MYTH, variant = "foil", qty = 2}, {card_id = COMMON, variant = "normal", qty = 2}}},
}
local NOW = "2026-12-08T12:00:00Z"
local function L(id, var, q) local c = C.byId[id]; return {card_id = id, variant = var or "normal", qty = q or 1, attrs = {}, name = c.name, rarity = c.rarity, suit = c.suit} end
local TRADES = {
    {id = "t-in", status = "open", mine = false, partner = PART["u-c"], from_user = "u-c", to_user = ME,
        give = {L(ARC, "normal"), L(RARE2, "normal", 2)}, want = {L(MYTH, "foil")}, give_gold = 150, want_gold = 0,
        created_at = NOW, expires_at = "2026-12-10T09:00:00Z", server_time = NOW, can_accept = true},
    {id = "t-bad", status = "open", mine = false, partner = PART["u-d"], from_user = "u-d", to_user = ME,
        give = {L(COMMON, "normal", 3)}, want = {L(RARE, "normal")}, give_gold = 0, want_gold = 40,
        created_at = NOW, expires_at = "2026-12-11T12:00:00Z", server_time = NOW, can_accept = false, problem = "from_lacks_card"},
    {id = "t-out", status = "open", mine = true, partner = PART["u-b"], from_user = ME, to_user = "u-b",
        give = {L(COMMON, "normal")}, want = {L(COMMON, "normal")}, give_gold = 200, want_gold = 0,
        created_at = NOW, expires_at = "2026-12-09T08:00:00Z", server_time = NOW, can_accept = false},
}
local HISTORY = {
    {id = "t-h1", status = "accepted", mine = true, partner = PART["u-b"], give = {L(RARE, "normal")}, want = {L(ARC, "normal")},
        give_gold = 300, want_gold = 0, created_at = NOW, decided_at = NOW, expires_at = NOW, server_time = NOW, parent_id = "t-x"},
    {id = "t-h2", status = "declined", mine = false, partner = PART["u-c"], give = {L(COMMON, "normal")}, want = {}, give_gold = 0, want_gold = 50,
        created_at = NOW, decided_at = NOW, expires_at = NOW, server_time = NOW},
    {id = "t-h3", status = "expired", mine = true, partner = PART["u-d"], give = {}, want = {L(RARE2, "normal")}, give_gold = 80, want_gold = 0,
        created_at = NOW, decided_at = NOW, expires_at = NOW, server_time = NOW},
}
local function find(id) for _, t in ipairs(TRADES) do if t.id == id then return t end end end
local function copyLines(ls) local out = {}; for _, l in ipairs(ls or {}) do out[#out + 1] = L(l.card_id, l.variant, l.qty) end; return out end
Api.trade_collection = function(uid, cb) call("trade_collection " .. tostring(uid)); cb(true, COLL[uid or "me"] or {user_id = uid, cards = {}}) end
Api.my_trades = function(scope, lim, cb)
    call("my_trades " .. tostring(scope))
    if scope == "history" then cb(true, HISTORY) else
        local out = {}
        for _, t in ipairs(TRADES) do if t.status == "open" then out[#out + 1] = t end end
        cb(true, out)
    end
end
local nextId = 1
Api.trade_create = function(to, give, want, gg, wg, cb)
    call(string.format("trade_create %s give=%d want=%d gg=%d wg=%d", to, #give, #want, gg, wg))
    if (#give == 0 and gg == 0) or (#want == 0 and wg == 0) then cb(false, nil, {status = 400, message = "trade_empty"}); return end
    local t = {id = "t-new" .. nextId, status = "open", mine = true, partner = PART[to], from_user = ME, to_user = to, give = copyLines(give), want = copyLines(want),
        give_gold = gg, want_gold = wg, created_at = NOW, expires_at = "2026-12-11T12:00:00Z", server_time = NOW, can_accept = false}
    nextId = nextId + 1
    TRADES[#TRADES + 1] = t
    LASTCREATE = {give = give, want = want}
    cb(true, t)
end
Api.trade_counter = function(id, give, want, gg, wg, cb)
    call(string.format("trade_counter %s give=%d want=%d gg=%d wg=%d", id, #give, #want, gg, wg))
    local o = find(id); o.status = "countered"
    local t = {id = "t-ctr", status = "open", mine = true, partner = o.partner, give = copyLines(give), want = copyLines(want), give_gold = gg, want_gold = wg,
        created_at = NOW, expires_at = "2026-12-11T12:00:00Z", server_time = NOW, parent_id = id}
    TRADES[#TRADES + 1] = t
    cb(true, t)
end
Api.trade_respond = function(id, accept, cb)
    call("trade_respond " .. id .. " " .. tostring(accept))
    local t = find(id)
    if not t or t.status ~= "open" then cb(false, nil, {status = 400, message = "trade_not_open"}); return end
    if accept and not t.can_accept then cb(false, nil, {status = 400, message = "trade_they_lack"}); return end
    t.status = accept and "accepted" or "declined"
    table.insert(HISTORY, 1, t)
    cb(true, t)
end
Api.trade_cancel = function(id, cb) call("trade_cancel " .. id); local t = find(id); t.status = "cancelled"; table.insert(HISTORY, 1, t); cb(true, t) end
-- perfiles públicos
Api.get_public_profile = function(uid, username, cb)
    if uid == "u-bot" then cb(true, {id = "u-bot", username = "u_bot", display_name = "Rival", is_bot = true, cosmetics = {}, items = {}, stats = {}, friendship = "none"}) return end
    local p = PART[uid] or {id = uid, username = tostring(uid), display_name = tostring(uid)}
    cb(true, {id = p.id, username = p.username, display_name = p.display_name, cosmetics = p.cosmetics or {}, items = {},
        stats = {rating = 1300, wins = 10, losses = 4, league = "Plata"}, friendship = uid == "u-b" and "accepted" or "none", is_self = uid == ME})
end
-- invitaciones
local sentInv = {}
Api.invite_send = function(uid, rid, cb) call("invite_send " .. uid .. " " .. rid); sentInv[#sentInv + 1] = rid .. "|" .. uid; cb(true, {invite_id = "inv-" .. #sentInv}) end
Api.my_invites = function(cb) cb(true, {}) end

local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
for _, e in ipairs(On.errors) do print("error al registrar escena: " .. e) end
assert(#On.errors == 0, "escenas online sin cargar")
assert(app.scenes.trade and app.scenes.trades, "las escenas trade y trades deben estar registradas")
local shots = arg[1] == "shots"
local errors = {}
local function check(cond, msg) if not cond then errors[#errors + 1] = "FALLO: " .. msg; print("FALLO: " .. msg) end end
local cur, curName
app.went = nil
function app:go(name, args) self.went = {name, args} end
local function enter(modname, args, sceneName)
    cur, curName = require(modname), sceneName or modname
    app.sceneName = sceneName or modname:match("[^.]+$")
    app.scene = cur
    app.went, app.modal, app.guide = nil, nil, nil
    local ok, err = xpcall(cur.enter, debug.traceback, app, args)
    if not ok then errors[#errors + 1] = curName .. ".enter: " .. tostring(err) end
end
local Ov = require("online.overlay")
Ov.install(app)
local Gd = require("ui.guide")
local function draw()
    REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
    local ok, err = xpcall(cur.draw, debug.traceback, app)
    if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
    if app.guide then local okG, eG = xpcall(Gd.draw, debug.traceback, app); if not okG then errors[#errors + 1] = "guide: " .. tostring(eG) end end
    local ok2, err2 = pcall(app.onlineDraw, app)
    if not ok2 then errors[#errors + 1] = "overlay.draw: " .. tostring(err2) end
    if app.modal then
        app.hits = {}
        local ok3, e3 = xpcall(app.modal.draw, debug.traceback, app)
        if not ok3 then errors[#errors + 1] = "modal: " .. tostring(e3) end
    end
    T_drawTip = require("ui.theme").drawTooltip
    pcall(T_drawTip, app)
end
local Tut = require("online.tutorial")
local Tr = require("online.trades")
local function frames(n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        app.mx, app.my = mx or app.mx or 640, my or app.my or 360
        if cur.update then local ok, err = xpcall(cur.update, debug.traceback, app, 1/30); if not ok then errors[#errors + 1] = curName .. ".update: " .. tostring(err) end end
        pcall(Ov.update, app, 1/30)
        local okT, eT = pcall(Tut.update, app, 1/30); if not okT then errors[#errors + 1] = "tutorial.update: " .. tostring(eT) end
        local okR, eR = pcall(Tr.update, app, 1/30); if not okR then errors[#errors + 1] = "trades.update: " .. tostring(eR) end
        draw()
    end
end
local function shot(name)
    if not shots then return end
    draw()
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    os.remove("./" .. name .. ".log")
    print("captura /tmp/" .. name .. ".png")
end
local function click(id)
    for i = #app.hits, 1, -1 do local h = app.hits[i]; if h.id == id then h.fn(); return true end end
    return false
end
local function hasHit(prefix)
    for _, h in ipairs(app.hits) do if type(h.id) == "string" and h.id:sub(1, #prefix) == prefix then return h end end
end
local function hoverHit(id)
    local h = hasHit(id)
    if h then frames(8, h.x + h.w / 2, h.y + h.h / 2) end
    return h
end
local PV = require("online.profileview")
local FP = require("online.friendspanel")
local Social = require("online.social")

-- 1. Ficha de otro jugador: «Proponer trueque» -------------------------------------------------------------------------
app.data.options.tut_online_amigos = true      -- el tutorial se prueba aparte (8)
enter("online.scenes.leaderboard", {back = "menu"})
frames(5)
PV.open(app, {user_id = "u-b", username = "selene"}, {full = true})
frames(12)
check(hasHit("pv_trade") ~= nil, "la ficha de Selene tiene «Proponer trueque»")
check(hasHit("pv_full") ~= nil and hasHit("pv_close") ~= nil, "la ficha sigue teniendo Perfil completo y Cerrar")
shot("tq-0-ficha")
assert(click("pv_trade"), "pulsar Proponer trueque")
check(app.went and app.went[1] == "trade" and PV.uidOf(app.went[2].partner) == "u-b" and app.went[2].back == "leaderboard",
    "Proponer trueque abre el editor con Selene y vuelve a la clasificación")
app.modal = nil
PV.open(app, {user_id = "u-bot"}); frames(6)
check(not hasHit("pv_trade"), "con un rival automático no hay trueque")
app.modal = nil
PV.open(app, {user_id = ME}); frames(6)
check(not hasHit("pv_trade"), "contigo no hay trueque")
app.modal = nil
-- desde la sala no se sale al editor
FS.room = {room = {id = "room-1", code = "QWERTY", mode = "duel", host = ME, rules = {}, bet = 0, status = "lobby", max_players = 2},
    members = {FS.member(ME, 1)}, escrow_total = 0}
enter("online.scenes.lobby", {state = FS.room, back = "menu"})
frames(5)
PV.open(app, {user_id = "u-b"}); frames(6)
check(not hasHit("pv_trade"), "en la sala no se ofrece el trueque (se saldría de la sala)")
app.modal = nil

-- 2. Editor -------------------------------------------------------------------------------------------------------------
local TS = require("online.scenes.trade")
enter("online.scenes.trade", {partner = {user_id = "u-b", username = "selene", display_name = "Selene"}, back = "leaderboard"}, "trade")
frames(20)
check(called("trade_collection nil") and called("trade_collection u-b"), "carga las dos colecciones comerciables")
check(#TS.list("give") == 5, "tu colección: 5 copias distintas (la foil aparte) (" .. #TS.list("give") .. ")")
check(TS.avail("give", COMMON, "normal") == 3, "lo reservado en otros trueques no está libre")
check(TS.freeGold(app) == 1300, "oro libre = 1500 - 200 reservado (" .. TS.freeGold(app) .. ")")
check(TS.problem(app) ~= nil and not hasHit("tq_send") , "sin nada elegido no se puede enviar")
assert(click("tq_card_give_" .. MYTH .. "|foil"), "ofrecer la mítica foil")
check(not click("tq_card_give_" .. MYTH .. "|foil") or TS.lines("give")[1].qty == 1, "no se ofrecen más foils de las que tienes")
frames(2)
assert(click("tq_card_want_" .. RARE2 .. "|normal"), "pedir una rara")
frames(2); click("tq_card_want_" .. RARE2 .. "|normal"); frames(2); click("tq_card_want_" .. RARE2 .. "|normal")
frames(2); assert(click("tq_card_want_" .. ARC .. "|normal"), "pedir su arcano")
frames(2); assert(click("tq_ggive+100"), "+100 de oro"); frames(2); click("tq_ggive+100")
frames(10)
local wl = TS.lines("want")
check(#wl == 2 and wl[1].qty == 3, "pide 3 raras y 1 arcano")
check(TS.cols.give.gold == 200, "da 200 de oro")
check(TS.problem(app) == nil, "ya se puede enviar (" .. tostring(TS.problem(app)) .. ")")
hoverHit("tq_card_want_" .. MYTH .. "|foil")
shot("tq-1-editor")
-- buscador
assert(click("tq_s_want"), "pulsar el buscador de su colección")
local name = Lang.tr(C.byId[RARE2].name)
TS.textinput(app, name:sub(1, 4):lower())
frames(6)
check(#TS.list("want") >= 1 and #TS.list("want") < 4, "el buscador filtra su colección (" .. #TS.list("want") .. ")")
shot("tq-2-buscador")
TS.keypressed(app, "escape"); check(TS.focus == nil, "Esc suelta el buscador")
TS.cols.want.search = ""
-- quitar una copia pulsando lo elegido
frames(3)
assert(click("tq_sel_want_" .. RARE2 .. "|normal"), "quitar una rara de lo pedido")
check(TS.lines("want")[1].qty == 2, "queda 2 raras")
-- oro escrito a mano, con tope de oro libre
click("tq_g_give"); TS.textinput(app, "99999"); frames(2)
check(TS.cols.give.gold == 1300, "el oro que das no pasa de tu oro libre (" .. TS.cols.give.gold .. ")")
TS.keypressed(app, "backspace"); TS.keypressed(app, "backspace"); TS.keypressed(app, "backspace"); TS.keypressed(app, "return")
check(TS.cols.give.gold == 1, "borrar cifras (" .. TS.cols.give.gold .. ")")
TS.cols.give.gold = 200
frames(3)
assert(click("tq_send"), "Enviar propuesta")
frames(3)
check(called("trade_create u-b give=1 want=2 gg=200 wg=0"), "trade_create con 1 línea dada, 2 pedidas y 200 de oro (" .. tostring(called("trade_create")) .. ")")
check(LASTCREATE and LASTCREATE.give[1].variant == "foil" and LASTCREATE.give[1].card_id == MYTH, "la copia ofrecida es la foil")
check(app.went and app.went[1] == "trades" and app.went[2].tab == "out", "al enviar va a la bandeja, a Enviados")

-- 3. Bandeja --------------------------------------------------------------------------------------------------------------
local TB = require("online.scenes.trades")
enter("online.scenes.trades", {back = "menu", open = "t-in"}, "trades")
frames(20)
check(TB.tab == "in" and TB.current().id == "t-in", "abre el trueque pedido en Recibidos")
check(#Tr.incoming() == 2 and Tr.incomingCount() == 2, "2 recibidos abiertos")
check(hasHit("tqs_accept") and hasHit("tqs_counter") and hasHit("tqs_decline"), "un recibido tiene Aceptar, Contraofertar y Rechazar")
shot("tq-3-bandeja")
assert(click("tqs_accept"), "Aceptar")
frames(8)
check(app.modal ~= nil and hasHit("tqs_yes"), "pide confirmación")
shot("tq-4-confirmar")
assert(click("tqs_yes"), "confirmar")
frames(10)
check(called("trade_respond t-in true"), "trade_respond aceptando")
check(pulls > 0, "al aceptar se vuelven a pedir colección y oro (sync)")
check(TB.tab == "history" and TB.current() and TB.current().status == "accepted", "el trato hecho pasa al historial")
shot("tq-5-trato")
-- uno que ya no se puede hacer: Aceptar apagado y el motivo
TB.tab, TB.sel = "in", "t-bad"; frames(8)
check(not hasHit("tqs_accept"), "si a Corvo le faltan cartas, Aceptar está apagado")
check(TB.problemText(Tr.find("t-bad")):find("Corvo", 1, true), "se dice qué pasa")
shot("tq-6-no-se-puede")
assert(click("tqs_decline"), "Rechazar"); frames(5)
check(called("trade_respond t-bad false"), "trade_respond rechazando")
-- enviados: cancelar
TB.tab, TB.sel = "out", "t-out"; frames(8)
assert(click("tqs_cancel"), "Cancelar propuesta"); frames(5)
check(called("trade_cancel t-out"), "trade_cancel")
-- historial
assert(click("tqs_tab_history"), "pestaña Historial"); frames(10)
check(#TB.list() >= 3, "historial con los cerrados")
shot("tq-7-historial")

-- 4. Contraoferta ----------------------------------------------------------------------------------------------------------
local incoming = {id = "t-c", status = "open", mine = false, partner = PART["u-b"], from_user = "u-b", to_user = ME,
    give = {L(RARE2, "normal", 2)}, want = {L(MYTH, "foil"), L(RARE, "normal")}, give_gold = 0, want_gold = 100,
    created_at = NOW, expires_at = "2026-12-10T12:00:00Z", server_time = NOW, can_accept = true}
TRADES[#TRADES + 1] = incoming
enter("online.scenes.trade", {counter = incoming, back = "trades"}, "trade")
frames(15)
check(#TS.lines("give") == 2 and TS.cols.give.gold == 100 and TS.lines("want")[1].qty == 2, "la contraoferta empieza con lo que te pidieron y lo que te daban")
click("tq_sel_give_" .. RARE .. "|normal"); frames(2)
click("tq_card_want_" .. ARC .. "|normal"); frames(5)
shot("tq-8-contraoferta")
assert(click("tq_send"), "Enviar contraoferta"); frames(3)
check(called("trade_counter t-c give=1 want=2 gg=100 wg=0"), "trade_counter (" .. tostring(called("trade_counter")) .. ")")

-- 5. Panel de amigos: trueques recibidos y «Trueque» en un amigo ----------------------------------------------------------
TRADES[#TRADES + 1] = {id = "t-c2", status = "open", mine = false, partner = PART["u-b"], from_user = "u-b", to_user = ME,
    give = {L(RARE2, "normal", 1)}, want = {L(COMMON, "normal")}, give_gold = 0, want_gold = 0,
    created_at = NOW, expires_at = "2026-12-10T12:00:00Z", server_time = NOW, can_accept = true}
enter("online.scenes.friends", {back = "menu"})
frames(10)
check(hasHit("fr_trades"), "la escena Amigos tiene el botón Trueques")
assert(click("fr_tr"), "pestaña Solicitudes"); frames(10)
check(hasHit("fr_trades") and hasHit("fr_tvt-c2"), "Solicitudes enseña los trueques recibidos con «Ver»")
shot("tq-9-amigos")
click("fr_tvt-c2")
check(app.went and app.went[1] == "trades" and app.went[2].open == "t-c2", "Ver abre la bandeja en ese trueque")
click("fr_tf"); frames(5)
local P = FP.new("x")
-- fila ampliada de un amigo: Perfil, Trueque y Quitar
enter("online.scenes.friends", {back = "menu"}); frames(10)
local row
for _, h in ipairs(app.hits) do if type(h.id) ~= "string" and h.w > 500 and h.h > 50 and h.y > 200 and not row then row = h end end
if row then row.fn() end
frames(10)
check(hasHit("fr_tq"), "un amigo ampliado tiene «Trueque»")
shot("tq-10-amigo")
-- aviso rojo del menú (amigos) con los trueques recibidos
local MM = require("online.mainmenu")

-- 6. Volver a invitar después de una partida ------------------------------------------------------------------------------
local friend = {user_id = "u-b", username = "selene", display_name = "Selene", status = "accepted", direction = "friend", presence = {where = "online"}}
local fp = FP.new("inv")
local a1 = fp:friendActions(app, friend, {room_id = "room-1", members = {[ME] = true}})
check(type(a1) == "table" and a1[1] and a1[1][2] == "Invitar", "en la sala 1 se puede invitar")
a1[1][3]()
frames(2)
local a2 = fp:friendActions(app, friend, {room_id = "room-1", members = {[ME] = true}})
check(a2 and a2.note == "Invitado", "recién invitado sale «Invitado»")
-- la sala 1 empieza (cuenta atrás de la sala previa) y termina la partida
FS.room = {room = {id = "room-1", code = "QWERTY", mode = "duel", host = ME, rules = {}, bet = 0, status = "lobby", max_players = 2},
    members = {FS.member(ME, 1), FS.member("u-b", 2)}, escrow_total = 0}
enter("online.scenes.lobby", {state = FS.room, back = "menu"})
frames(3)
local play = {room = {id = "room-1", code = "QWERTY", mode = "duel", host = ME, rules = {}, bet = 0, status = "playing", max_players = 2},
    members = FS.room.members, escrow_total = 0}
FS.room = play
pcall(function() require("online.scenes.lobby")._apply = nil end)
Api.room_state = function(id, cb) cb(true, play) end
frames(240)       -- sondeo -> «playing» -> cuenta atrás de 3 s -> la partida
check(Social.invitedRecently("u-b", "room-1") == false, "al empezar la partida se olvida a quién se invitó a esa sala")
-- después de la partida: sala nueva
local a3 = fp:friendActions(app, friend, {room_id = "room-2", members = {[ME] = true}})
check(type(a3) == "table" and a3[1] and a3[1][2] == "Invitar", "en la sala nueva vuelve a salir Invitar (antes: «Invitado» 10 minutos)")
a3[1][3](); frames(2)
check(called("invite_send u-b room-2"), "se le vuelve a invitar a la sala nueva")
-- y en la misma sala, pasado un rato, también se puede repetir
CLOCK = CLOCK + 60; app.t = app.t + 60
local a4 = fp:friendActions(app, friend, {room_id = "room-2", members = {[ME] = true}})
check(type(a4) == "table" and a4[1] and a4[1][2] == "Invitar", "pasado el rato se puede reenviar la invitación")

-- 7. Tutorial del bufón ------------------------------------------------------------------------------------------------------
app.data.options.tut_online_amigos = nil
local saves0 = app.saves or 0
enter("scenes.menu", {}, "menu")
frames(60)
check(app.guide ~= nil and app.guide.lines == Tut.LINES, "al entrar en el menú online sale el bufón")
check(app.data.options.tut_online_amigos == true and (app.saves or 0) > saves0, "queda marcado en los ajustes de la cuenta (y se guarda)")
local seenShift = false
for _, l in ipairs(Tut.LINES) do if (type(l) == "table" and l.text or l):find("Mayús derecho", 1, true) then seenShift = true end end
check(seenShift, "explica Mayús derecho")
frames(30)
shot("tq-11-bufon")
for _ = 1, 4 do if app.guide then Gd.advance(app) end; if app.guide then Gd.advance(app) end end
frames(2)
check(app.guide == nil or app.guide.i > 3, "se avanza con clics")
app.guide = nil
enter("scenes.menu", {}, "menu")
frames(60)
check(app.guide == nil, "no vuelve a salir")
-- desde Ayuda
enter("scenes.help", {back = "options"}, "help")
frames(5)
assert(click("hp_tut"), "Ayuda tiene el recorrido del bufón")
-- (el recorrido señala los botones del menú: desde Ayuda primero lleva al menú)
if app.sceneName ~= "menu" then enter("scenes.menu", {}, "menu") end
frames(30)
check(app.guide ~= nil, "Ayuda vuelve a enseñar la explicación del bufón")
shot("tq-12-ayuda")
app.guide = nil

-- 8. Inglés: nada sin traducir en el editor y la bandeja -------------------------------------------------------------------
pcall(Lang.set, "en"); app.data.options.language = "en"
local untranslated, outputs = {}, {}
local origTr = Lang.tr
Lang.tr = function(s)
    local r = origTr(s)
    if type(s) == "string" then
        if r ~= s then outputs[r] = true
        elseif s:find("%a%a") and not s:find("^[%d%s%p]+$") then untranslated[s] = true end
    end
    return r
end
enter("online.scenes.trade", {partner = {user_id = "u-b", username = "selene", display_name = "Selene"}, back = "menu"}, "trade")
frames(5); click("tq_card_give_" .. MYTH .. "|foil"); click("tq_card_want_" .. RARE2 .. "|normal"); frames(5)
hoverHit("tq_card_want_" .. MYTH .. "|foil")
shot("tq-13-editor-en")
enter("online.scenes.trades", {back = "menu"}, "trades")
frames(10)
for _, tb in ipairs({"in", "out", "history"}) do click("tqs_tab_" .. tb); frames(5); for _, t in ipairs(TB.list()) do TB.sel = t.id; frames(2) end end
for _, l in ipairs(Tut.LINES) do Lang.tr(l) end
Lang.tr = origTr
pcall(Lang.set, "es"); app.data.options.language = "es"
local CARDN = {}
for _, c in ipairs(POOL) do CARDN[c.name] = true end
local list = {}
local EN = dofile("../../game/lang_en_trueques.lua")
local pats = {}
for k in pairs(EN) do if k:find("%%[ds]") then pats[#pats + 1] = "^" .. k:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%%[ds]", ".+") .. "$" end end
for s in pairs(untranslated) do
    local tmpl = false
    for _, p in ipairs(pats) do if s:find(p) then tmpl = true end end
    -- solo cuenta lo que sigue en español: frases del diccionario de trueques sin traducir o con letras del español
    local function es(x) return EN[x] ~= nil and EN[x] ~= x end
    local spanish = es(s) or s:find("[\195][\161\169\173\179\186\177]") or s:find("\194[\191\161]")
    for piece in (s .. " · "):gmatch("(.-)%s*[·+:\n]%s*") do if es(piece) then spanish = true end end
    if spanish and not outputs[s] and not CARDN[s] and not tmpl and not s:find("^@") then list[#list + 1] = s end
end
table.sort(list)
for _, s in ipairs(list) do print("SIN TRADUCIR: " .. s) end
check(#list == 0, #list .. " textos sin traducir")

print(string.format("trueques: errores=%d llamadas=%d", #errors, #calls))
local seen = {}
for _, e in ipairs(errors) do if not seen[e] then seen[e] = true; print("  " .. e) end end
assert(#errors == 0, "hay errores en los trueques")
print("TRUEQUES OK")
