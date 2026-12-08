-- Presencia: latido (heartbeat) cada 15 s mientras hay sesión (ONLINE.md, secciones 3 y 4).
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

P.INTERVAL = 15
P.where, P.detail, P.room_id = "offline", nil, nil   -- último valor enviado (informativo)
P.invites = nil              -- invitaciones pendientes según el último latido (nil = aún no se sabe)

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

local function send(app)
    local w, d, r = P.current(app)
    local key = tostring(w) .. "|" .. tostring(d) .. "|" .. tostring(r)
    sending = true
    Api.heartbeat(w, d, r, function(ok, data)
        sending = false
        if ok then
            P.where, P.detail, P.room_id = w, d, r
            -- el latido devuelve cuántas invitaciones a salas tienes pendientes (online/social.lua las pide al cambiar)
            if type(data) == "table" and tonumber(data.invites) then P.invites = tonumber(data.invites) end
            -- y cuántos trueques abiertos te han propuesto (0039; online/trades.lua pide la bandeja al cambiar)
            if type(data) == "table" and tonumber(data.trades) then P.trades = tonumber(data.trades) end
        end
    end)
    lastKey = key
    acc = 0
    sinceChange = 0
end

function P.update(app, dt)
    if not Auth.loggedIn() or not Api.available() then lastKey = nil; return end
    acc = acc + dt
    sinceChange = sinceChange + dt
    if sending then return end
    local w, d, r = P.current(app)
    local key = tostring(w) .. "|" .. tostring(d) .. "|" .. tostring(r)
    -- inmediato si cambió (con un mínimo de 1 s entre envíos); si no, cada 15 s
    if acc >= P.INTERVAL or (key ~= lastKey and sinceChange >= 1) then send(app) end
end

function P.reset() acc, lastKey, sending, override, P.invites, P.trades = 0, nil, false, nil, nil, nil end

return P
