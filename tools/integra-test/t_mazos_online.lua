-- Mazos propios de Vesperal Online (logic/mazo.lua: Mz.data, online/sync.lua: inventory.online / save_online_decks).
-- Usa el love.load real de main.lua con los stubs de LÖVE y un servidor falso (Api.rpc) en memoria. Comprueba:
--   * offline: nada cambia (Mz.data = el perfil, el álbum no crea d.online, nada de online sube);
--   * online: la primera vez crea su mazo como COPIA del actual y lo sube; luego es independiente;
--   * editar en online no toca el mazo normal y al revés (también en lo que sube al servidor);
--   * otro ordenador (perfil vacío): baja los mazos online y los normales cada uno a su sitio;
--   * la colección compartida valida el mazo online (se quita lo que ya no tienes y se avisa);
--   * las cartas de mods no entran en el mazo online; la baraja de póker elegida debe ser tuya.
-- Uso: texlua t_mazos_online.lua   (desde tools/integra-test)
dofile("./lovestub.lua")
local ROOT = (os.getenv("GAME") or "../../game"):gsub("/*$", "") .. "/"
local realGetenv = os.getenv
local ENV = {}
os.getenv = function(k) if ENV[k] ~= nil then return ENV[k] or nil end return realGetenv(k) end
love.event = {quit = function() end, push = function() end}
rawset(love.graphics, "getScissor", function() return nil end)

local fails = 0
local function check(cond, msg) if not cond then fails = fails + 1; print("FALLO: " .. msg) else print("ok: " .. msg) end end
local function list(t) local o = {}; for _, v in ipairs(t or {}) do o[#o + 1] = v end; return table.concat(o, ",") end
local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = type(v) == "table" and copy(v) or v end; return o end

-- Servidor falso -------------------------------------------------------------------------------------------------
local SRV, CALLS
local function newServer(opts)
    local K = require("data.content")
    local Mz = require("logic.mazo")
    local col = {}
    for _, id in ipairs(Mz.GIFT) do col[id] = (col[id] or 0) + 1 end
    for id, n in pairs(opts.extraCards or {}) do col[id] = n end
    SRV = {gold = 777, collection = col, decks = {decks = {starter = true}, pokerDecks = {clasica = true, cristal = true},
        mazo = copy(K.deckById.starter.cards), deck = "starter", poker = "clasica"}, online = opts.online}
end
local function stateJson()
    local rows = {}
    local ids = {}
    for id in pairs(SRV.collection) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do rows[#rows + 1] = {card_id = id, count = SRV.collection[id], foils = 0, fullarts = 0} end
    return {gold = SRV.gold, collection = rows, imported = true,
        inventory = {decks = copy(SRV.decks), cosmetics = {}, online = SRV.online and copy(SRV.online) or nil},
        settings = {data = {}}, profile = {id = "u-1", username = "luna"}}
end
local function fakeRpc(name, args, cb)
    CALLS[#CALLS + 1] = {name = name, args = args}
    local function ok(d) if cb then cb(true, d, nil, {}) end end
    if name == "get_my_state" then return ok(stateJson())
    elseif name == "save_inventory" then
        if args.decks.mazo then SRV.decks.mazo = copy(args.decks.mazo) end
        return ok({})
    elseif name == "save_online_decks" then
        SRV.online = SRV.online or {}
        for _, k in ipairs({"mazo", "deck", "poker"}) do if args.decks[k] ~= nil then SRV.online[k] = copy(type(args.decks[k]) == "table" and args.decks[k] or {args.decks[k]})
            if k ~= "mazo" then SRV.online[k] = args.decks[k] end end end
        return ok(SRV.online)
    end
    return ok({})
end
local function callCount(name) local n = 0; for _, c in ipairs(CALLS) do if c.name == name then n = n + 1 end end; return n end
local function lastCall(name) for i = #CALLS, 1, -1 do if CALLS[i].name == name then return CALLS[i] end end end

-- Arranque ------------------------------------------------------------------------------------------------------------
local function boot(env, opts)
    for _, f in ipairs({"perfil.dat", "perfil.bak", "online_queue.dat"}) do os.remove("./save/" .. f) end
    for k in pairs(package.loaded) do
        if k:match("^online") or k:match("^scenes") or k == "main" or k == "idioma" or k == "appmode" or k == "logic.mazo" then package.loaded[k] = nil end
    end
    ENV = env
    _VESPERAL_BOOT = nil
    _G.love.load, _G.love.update, _G.love.draw = nil, nil, nil
    _G.love.keypressed, _G.love.mousepressed = nil, nil
    CALLS = {}
    newServer(opts or {})
    if env.VESPERAL_SESSION_FILE then
        local f = assert(io.open(env.VESPERAL_SESSION_FILE, "wb"))
        f:write('{"access_token":"tok","refresh_token":"ref","expires_at":' .. (os.time() + 3000) .. ',"user":{"id":"u-1","username":"luna"}}')
        f:close()
    end
    assert(loadfile(ROOT .. "main.lua"))()
    local Api = require("online.api")
    Api.rpc = fakeRpc
    Api.available = function() return true end
    love.load()
    local app = _G.VESPERAL
    app.notices = {}
    local notify = app.notify
    app.notify = function(self, msg, ...) self.notices[#self.notices + 1] = msg; return notify(self, msg, ...) end
    return app
end

local errs = {}
local function frames(app, n)
    for _ = 1, n do
        local ok, e = pcall(love.update, 1 / 60)
        if not ok then errs[#errs + 1] = "update(" .. tostring(app.sceneName) .. "): " .. tostring(e) end
        ok, e = pcall(love.draw)
        if not ok then errs[#errs + 1] = "draw(" .. tostring(app.sceneName) .. "): " .. tostring(e) end
    end
end
local function goAndWait(app, name, args) app:go(name, args); frames(app, 40); return app.sceneName end
local function pull(app)
    local Sync = require("online.sync")
    local done
    Sync.pull(function(ok) done = ok end)
    return done
end
local function tick(secs) require("online.sync").update(secs) end

local SESSION = "./save/sesion-test.json"
local Mz, K

------------------------------------------------------------------------------------------------------------------------
print("-- VESPERAL (offline): sin cambios")
local app = boot({VESPERAL_START = false, VESPERAL_SESSION_FILE = SESSION})
Mz, K = require("logic.mazo"), require("data.content")
check(app.mode == "offline", "modo offline")
check(Mz.data(app) == app.data, "offline: Mz.data(app) es el perfil de siempre")
check(rawget(app.data, "online") == nil, "offline: no existe d.online")
check(pull(app), "offline con sesión: la sincronización normal sigue funcionando")
check(list(app.data.mazo) == list(K.deckById.starter.cards), "offline: el mazo es el del servidor (normal)")
check(rawget(app.data, "online") == nil, "offline: tras sincronizar sigue sin d.online (no se crea)")
check(callCount("save_online_decks") == 0, "offline: no se sube ningún mazo online")
goAndWait(app, "album", {mode = "mazo"}); frames(app, 5)
goAndWait(app, "album", {mode = "decks"}); frames(app, 5)
check(app.sceneName == "album" and rawget(app.data, "online") == nil, "offline: el álbum (Mazo y Barajas) no crea mazos online")
app.data.mazo[#app.data.mazo] = nil
app:save(); tick(5)
check(callCount("save_inventory") == 1 and #lastCall("save_inventory").args.decks.mazo == 16, "offline: editar el mazo sube el normal (save_inventory, 16 cartas)")
check(callCount("save_online_decks") == 0, "offline: ... y no sube nada online")
local before = Mz.ensure(app.data)
check(before == 0, "offline: ensure devuelve 0 si no sobra nada")
-- (las comunes de serie cuentan siempre como tuyas: se prueba con una carta que no lo sea)
local C0 = require("data.cards")
local gone
for _, c in ipairs(C0.list) do if not c.mod and (c.rarity > 1 or c.set) then gone = c.id; break end end
app.data.collection[gone] = 1
app.data.mazo[#app.data.mazo + 1] = gone
local n0 = #app.data.mazo
local copies = Mz.count(app.data, gone)
app.data.collection[gone] = 0
check(Mz.ensure(app.data) == copies and #app.data.mazo == n0 - copies, "offline: ensure quita lo que ya no tienes (como siempre)")
check(#app.notices == 0, "offline: sin avisos nuevos")

------------------------------------------------------------------------------------------------------------------------
print("-- VESPERAL ONLINE: primera vez = copia; luego independiente")
app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = SESSION})
Mz, K = require("logic.mazo"), require("data.content")
check(app.mode == "online", "modo online")
check(pull(app), "online: get_my_state aplicado")
check(rawget(app.data, "online") ~= nil, "online: tras sincronizar existe d.online (copia)")
local o = Mz.data(app)
check(o ~= app.data and o == app.data.online, "online: Mz.data(app) devuelve los datos online")
check(list(o.mazo) == list(K.deckById.starter.cards) and #o.mazo == 17, "online: el mazo online empieza como copia de los 17 del normal")
check(o.mazo ~= app.data.mazo, "online: ... pero es otra lista (no la misma tabla)")
check(o.deck == "starter" and o.poker == "clasica", "online: baraja de héroe y de póker por defecto")
check(o.collection == app.data.collection and o.foils == app.data.foils, "online: la colección es la compartida (misma tabla)")
tick(5)
check(callCount("save_online_decks") == 1, "online: la copia se sube al servidor aparte (save_online_decks)")
check(SRV.online and #SRV.online.mazo == 17, "online: el servidor guarda los 17 online")
check(callCount("save_inventory") == 0, "online: sin tocar el mazo normal no se sube el normal")
-- Álbum online
goAndWait(app, "album", {mode = "mazo"}); frames(app, 5)
goAndWait(app, "album", {mode = "decks"}); frames(app, 5)
check(app.sceneName == "album", "online: el álbum se dibuja (Mazo y Barajas) sin errores")
-- editar el online
local removed = o.mazo[#o.mazo]
Mz.remove(o, removed); Mz.remove(o, o.mazo[#o.mazo])
app:save(); tick(5)
check(#o.mazo == 15 and #app.data.mazo == 17, "online: editar el online no toca el normal (15 y 17)")
check(callCount("save_online_decks") == 2 and #lastCall("save_online_decks").args.decks.mazo == 15, "online: se sube el online editado (15 cartas)")
check(callCount("save_inventory") == 0 and #SRV.decks.mazo == 17, "online: el servidor sigue con los 17 del normal")
-- editar el normal (como si se hiciera en Vesperal): no toca el online
Mz.remove(app.data, app.data.mazo[1])
app:save(); tick(5)
check(#o.mazo == 15 and #app.data.mazo == 16, "normal: editar el normal no toca el online (15 y 16)")
check(callCount("save_inventory") == 1 and #lastCall("save_inventory").args.decks.mazo == 16, "normal: se sube el normal (save_inventory, 16)")
check(callCount("save_online_decks") == 2, "normal: ... y no se vuelve a subir el online")
check(#SRV.online.mazo == 15, "servidor: el online sigue con 15")
-- vaciar el online (lista vacía): debe viajar como lista
o.mazo = {}
app:save(); tick(5)
local lc = lastCall("save_online_decks")
check(callCount("save_online_decks") == 3 and #lc.args.decks.mazo == 0, "online: vaciar el mazo online se sube (lista vacía)")
-- baraja de póker
o.poker = "cristal"
app:save(); tick(5)
check(lastCall("save_online_decks").args.decks.poker == "cristal" and SRV.online.poker == "cristal", "online: la baraja de póker elegida se sube")
check(SRV.decks.poker == "clasica", "online: ... y la del normal no cambia")
o.poker = "no_la_tengo"
check(Mz.data(app).poker == "clasica", "online: una baraja de póker que no es tuya vuelve a la clásica")
-- mazo automático en online usa la colección compartida y no toca el normal
local nBefore = #app.data.mazo
Mz.auto(o); check(#o.mazo == 17 and #app.data.mazo == nBefore, "online: Automático monta el online (17) y deja el normal")

------------------------------------------------------------------------------------------------------------------------
print("-- OTRO ORDENADOR: baja los mazos online y los normales cada uno a su sitio")
-- dos cartas que NO son del regalo inicial (el juego siempre deja al jugador las del regalo)
local C0 = require("data.cards")
local Mz0 = require("logic.mazo")
local gift = {}
for _, id in ipairs(Mz0.GIFT) do gift[id] = true end
local X = {}
for _, c in ipairs(C0.list) do if not gift[c.id] and not c.mod and not c.set and #X < 2 then X[#X + 1] = c.id end end
local ONL = {mazo = {"s1_1", "s1_1", "s2_1", "s2_2", "s3_1", "s3_2", "s4_1", "s1_2", "s3_3", "s1_3", "s4_4", "s1_5", X[1], X[1], X[2]}, deck = "starter", poker = "cristal"}
local EXTRA = {[X[1]] = 2, [X[2]] = 1}
app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = SESSION}, {online = copy(ONL), extraCards = EXTRA})
Mz, K = require("logic.mazo"), require("data.content")
check(pull(app), "otro ordenador (online): estado aplicado")
o = Mz.data(app)
check(list(o.mazo) == list(ONL.mazo) and o.poker == "cristal", "otro ordenador: el mazo y la baraja online vienen del servidor (15 cartas, cristal)")
check(list(app.data.mazo) == list(K.deckById.starter.cards), "otro ordenador: el normal es el del servidor (17), no el online")
tick(5)
check(callCount("save_online_decks") == 0 and callCount("save_inventory") == 0, "otro ordenador: no sube nada (ya coincide)")
-- el mismo servidor, ahora desde el juego normal
app = boot({VESPERAL_START = false, VESPERAL_SESSION_FILE = SESSION}, {online = copy(ONL), extraCards = EXTRA})
Mz, K = require("logic.mazo"), require("data.content")
check(pull(app), "otro ordenador (offline): estado aplicado")
check(Mz.data(app) == app.data and list(app.data.mazo) == list(K.deckById.starter.cards), "otro ordenador (offline): Vesperal usa el normal (17)")
check(rawget(app.data, "online") and list(app.data.online.mazo) == list(ONL.mazo), "otro ordenador (offline): los online quedan guardados para cuando abras Vesperal Online")
tick(5)
check(callCount("save_online_decks") == 0 and callCount("save_inventory") == 0, "otro ordenador (offline): no sube nada")

------------------------------------------------------------------------------------------------------------------------
print("-- COLECCIÓN COMPARTIDA: el mazo online se corrige y se avisa")
app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = SESSION}, {online = copy(ONL), extraCards = EXTRA})
Mz = require("logic.mazo")
check(pull(app), "estado aplicado")
check(#app.data.online.mazo == 15 and #app.notices == 0, "mazo online de 15 sin avisos")
-- el servidor deja de tener dos cartas del mazo online (el normal no las usa)
SRV.collection[X[2]] = nil
SRV.collection[X[1]] = 1          -- el mazo online lleva 2 copias
CALLS = {}
check(pull(app), "estado con colección distinta aplicado")
local still = {}
for _, id in ipairs(app.data.online.mazo) do still[id] = (still[id] or 0) + 1 end
check(not still[X[2]] and (still[X[1]] or 0) == 1 and #app.data.online.mazo == 13, "online: se quitan las cartas que ya no tienes (queda en 13)")
local warned = false
for _, m in ipairs(app.notices) do if m:find("mazo online", 1, true) then warned = true end end
check(warned, "online: se avisa de que se quitaron cartas")
tick(5)
check(callCount("save_online_decks") == 1 and #lastCall("save_online_decks").args.decks.mazo == 13, "online: el mazo corregido se sube")
-- entrar al Álbum con el mazo ya limpio: sin aviso repetido
app.notices = {}
goAndWait(app, "album", {mode = "mazo"}); frames(app, 3)
check(#app.notices == 0, "online: el Álbum no repite el aviso")
-- una carta de mod no entra en el mazo online
local C = require("data.cards")
-- una carta de mod (simulada) no entra en el mazo online, aunque la tengas en la colección
C.byId["m:fake"] = {id = "m:fake", mod = "m", rarity = 1, cost = 1, suit = 1, type = "unit", name = "Fake"}
app.data.collection["m:fake"] = 3
check(Mz.available(app.data.online, "m:fake") == 0 and Mz.available(app.data, "m:fake") == 3, "online: una carta de mod no entra en el mazo online (en el normal sí)")
C.byId["m:fake"] = nil

------------------------------------------------------------------------------------------------------------------------
print("-- primera vez con mazo normal que lleva una carta de mod: la copia no la lleva")
app = boot({VESPERAL_START = "online", VESPERAL_SESSION_FILE = SESSION})
Mz = require("logic.mazo")
app.data.mazo[#app.data.mazo + 1] = "mod:carta"
local c2 = Mz.online(app.data)
check(list(c2.mazo):find("mod:", 1, true) == nil, "copia inicial sin cartas de mods")

check(#errs == 0, "ninguna escena falla al actualizarse ni al dibujarse" .. (#errs > 0 and (": " .. errs[1]) or ""))
print(fails == 0 and "TODO BIEN" or ("FALLOS: " .. fails))
os.exit(fails == 0 and 0 or 1)
