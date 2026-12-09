-- Presencia: latido mientras hay sesión (ONLINE.md, secciones 3 y 4).
--
-- Con el servidor 0046 el latido es la RPC `pulse` cada 30 s (10 s con el panel de amigos a la vista): además de la presencia
-- trae los contadores de invitaciones y trueques y, solo si han cambiado (firma), la lista de amigos, la de invitaciones y
-- la de trueques abiertos. Así el menú hace UNA petición cada 30 s en vez de cuatro sondeos sueltos (social.lua y trades.lua
-- se apuntan con P.provide). Si el servidor no tiene `pulse` (sin desplegar) se vuelve a heartbeat cada 15 s, como antes.
-- En partida no hace falta latir: cada consulta de la partida (long-polling) renueva la presencia en el servidor y el
-- cliente de partida lo avisa con P.touched().
--
--   where: "offline" en el juego normal; "online", "lobby" o "match" en el online.
--   detail: texto corto que ven los amigos (en español; en inglés lo traduce lang_en_online.lua).
--   room_id: sala o partida en la que estás.
--
-- Por defecto se deduce de la escena actual. Las pantallas online lo fijan con
-- Presence.set(where, detail, room_id) al entrar y Presence.clear() al salir, o registran
-- su escena una vez con Presence.registerScene(nombre, where, detail).
local Auth = require("online.auth")
local Api = require("online.api")
local Mode = require("appmode")

local P = {}

P.INTERVAL = 15             -- latido sin pulse (servidor viejo)
P.PULSE_INTERVAL = 30       -- pulse en los menús (el servidor puede proponer otro con `interval`)
P.PULSE_FAST = 10           -- pulse con el panel de amigos a la vista
P.TOUCH_VALID = 40          -- tras P.touched() (consulta de partida que renovó la presencia) no se late durante este rato
P.where, P.detail, P.room_id = "offline", nil, nil   -- último valor enviado (informativo)
P.invites = nil              -- invitaciones pendientes según el último latido (nil = aún no se sabe)
P.pulse = nil                -- true: el servidor tiene pulse; false: no (se usa heartbeat); nil: aún no se sabe

local providers = {}         -- nombre -> {sig = function() -> firma|nil, apply = function(lista, firma), fast = function() -> bool}
local touchedAt = nil

local override = nil          -- {where, detail, room_id}
local scenes = {}             -- nombre de escena -> {where=, detail=}  (texto o función(app))
local acc, lastKey, sending = 0, nil, false
local sinceChange = 99

-- Detalles del juego normal (se traducen en lang_en_online.lua)
local OFFLINE_DETAIL = {
    menu = "En el menú", bazaar = "En el Bazar", album = "Mirando su álbum", options = "En las opciones",
    stats = "Mirando sus estadísticas", newrun = "Preparando una expedición", mods = "En los mods", help = "Leyendo la ayuda",
}
local RUN_SCENES = {map=1, combat=1, reward=1, shop=1, rest=1, event=1, summary=1, cashout=1}

function P.registerScene(name, where, detail)
    scenes[name] = {where = where, detail = detail}
end

-- Fija la presencia a mano (se envía enseguida si cambió).
function P.set(where, detail, room_id)
    override = {where = where, detail = detail, room_id = room_id}
end
function P.clear() override = nil end

local function resolve(v, app)
    if type(v) == "function" then local ok, r = pcall(v, app); return ok and r or nil end
    return v
end

-- Qué se enviaría ahora mismo.
function P.current(app)
    if override then return override.where or "offline", override.detail, override.room_id end
    local name = app and app.sceneName
    local reg = name and scenes[name]
    if reg then return resolve(reg.where, app) or "online", resolve(reg.detail, app), nil end
    -- Vesperal Online: las pantallas de datos personales (álbum, opciones, bazar...) también son «en línea»
    if Mode.online() then return "online", "En el menú online", nil end
    if RUN_SCENES[name] then return "offline", "En una expedición", nil end
    return "offline", OFFLINE_DETAIL[name] or OFFLINE_DETAIL.menu, nil
end

-- Listas que viajan en el pulso: social.lua (amigos, invitaciones) y trades.lua (trueques) se apuntan aquí.
--   sig(): firma de lo que ya tienes ("" si nada; nil = no la quiero); apply(lista, firma): llegó una lista nueva.
function P.provide(name, spec) providers[name] = spec end

-- Una consulta de la partida acaba de renovar tu presencia en el servidor (long-polling): no hace falta latir.
function P.touched() touchedAt = love and love.timer and love.timer.getTime() or os.clock() end
local function clock() return love and love.timer and love.timer.getTime() or os.clock() end

local function afterBeat(w, d, r, data)
    P.where, P.detail, P.room_id = w, d, r
    -- el latido devuelve cuántas invitaciones a salas tienes pendientes (online/social.lua las pide al cambiar)
    if type(data) == "table" and tonumber(data.invites) then P.invites = tonumber(data.invites) end
    -- y cuántos trueques abiertos te han propuesto (0039; online/trades.lua pide la bandeja al cambiar)
    if type(data) == "table" and tonumber(data.trades) then P.trades = tonumber(data.trades) end
end

local function sendHeartbeat(w, d, r)
    sending = true
    Api.heartbeat(w, d, r, function(ok, data)
        sending = false
        if ok then afterBeat(w, d, r, data) end
    end)
end

local function sigOf(name)
    local p = providers[name]
    if not p or not p.sig then return nil end
    local ok, v = pcall(p.sig)
    return ok and v or nil
end

local LIST_KEY = {friends = "friends", invites = "invite_list", trades = "trade_list"}

local function sendPulse(w, d, r)
    -- en Vesperal Online, las listas del pulso (amigos, invitaciones, trueques) se apuntan al cargar su módulo
    if Mode.online() then
        pcall(require, "online.social")
        pcall(require, "online.trades")
    end
    sending = true
    Api.pulse(w, d, r, sigOf("friends"), sigOf("invites"), sigOf("trades"), function(ok, data, err)
        sending = false
        if not ok then
            local code = err and tostring(err.code or "") or ""
            -- servidor sin 0046: la función no existe (PGRST202 / 404). Se vuelve a heartbeat para siempre
            if code == "PGRST202" or code == "42883" or (err and err.status == 404) then
                P.pulse = false
                sendHeartbeat(w, d, r)
            end
            return
        end
        P.pulse = true
        afterBeat(w, d, r, data)
        if type(data) ~= "table" then return end
        local iv = tonumber(data.interval)
        if iv and iv >= 10 and iv <= 300 then P.PULSE_INTERVAL = iv end
        for name, key in pairs(LIST_KEY) do
            local p = providers[name]
            local sig = data[name .. "_sig"]
            if p and p.apply and sig ~= nil then
                local list = data[key]
                if type(list) == "table" then pcall(p.apply, list, sig)
                elseif p.same then pcall(p.same, sig) end
            end
        end
    end)
end

local function send(app)
    local w, d, r = P.current(app)
    local key = tostring(w) .. "|" .. tostring(d) .. "|" .. tostring(r)
    if P.pulse == false then sendHeartbeat(w, d, r) else sendPulse(w, d, r) end
    lastKey = key
    acc = 0
    sinceChange = 0
end

-- ¿Alguna lista pide pulsos rápidos (panel de amigos a la vista)?
local function wantFast()
    -- (con la ventana en segundo plano nadie mira el panel de amigos: latido normal)
    local okN, Net = pcall(require, "online.net")
    if okN and Net.unfocused and Net.unfocused() then return false end
    for _, p in pairs(providers) do
        if p.fast then local ok, v = pcall(p.fast); if ok and v then return true end end
    end
    return false
end

-- Segundos entre latidos ahora mismo.
function P.interval()
    if P.pulse == false then return P.INTERVAL end
    if wantFast() then return P.PULSE_FAST end
    return P.PULSE_INTERVAL
end

function P.update(app, dt)
    if not Auth.loggedIn() or not Api.available() then lastKey = nil; return end
    acc = acc + dt
    sinceChange = sinceChange + dt
    if sending then return end
    local w, d, r = P.current(app)
    local key = tostring(w) .. "|" .. tostring(d) .. "|" .. tostring(r)
    -- inmediato si cambió (con un mínimo de 1 s entre envíos); si no, cada P.interval() s
    if key ~= lastKey and sinceChange >= 1 then send(app); return end
    if acc >= P.interval() then
        -- en partida la consulta de la partida ya renueva la presencia: sin latidos mientras siga haciéndolo
        if touchedAt and clock() - touchedAt < P.TOUCH_VALID and not wantFast() then acc = 0; return end
        send(app)
    end
end

function P.reset()
    acc, lastKey, sending, override, P.invites, P.trades = 0, nil, false, nil, nil, nil
    touchedAt = nil
end

return P
