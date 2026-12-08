-- Datos sociales compartidos por el panel de amigos, la escena de amigos, la sala previa y los avisos:
-- lista de amigos con presencia, solicitudes, invitaciones pendientes y acciones. Todo asíncrono con api.lua.
require("online.i18n")
local Api = require("online.api")
local Auth = require("online.auth")
local Err = require("online.errors")
local I = require("online.i18n")

local Social = {}

Social.friends = {}          -- friends_list(): entradas {user_id, username, display_name, avatar_path, status, direction, presence, joinable}
Social.loaded = false
Social.loading = false
Social.invites = {}          -- my_invites(): {id, room_id, room_code, mode, bet, created_at, from = {user_id, username, display_name, avatar_path}}
Social.watch = 0             -- >0 mientras hay un panel de amigos a la vista (se refresca más a menudo)
Social.invited = {}          -- "<sala>|<user_id>" -> momento en que se le invitó a ESA sala (para mostrar «Invitado» un rato)
Social.INVITED_SHOW = 45     -- segundos que se enseña «Invitado» antes de volver a dejar invitar (el servidor renueva la misma)
Social.INTERVAL_IDLE, Social.INTERVAL_WATCH = 45, 8
Social.INVITE_POLL = 30      -- sondeo de seguridad de invitaciones (el latido avisa antes cuando llegan)

local accF, accI, lastHB = 0, 0, nil
local searchSeq = 0
local listeners = {}

function Social.on(fn) listeners[#listeners + 1] = fn end
local function emit(ev, data) for _, fn in ipairs(listeners) do pcall(fn, ev, data) end end

local function asList(v)
    if type(v) ~= "table" then return {} end
    return v
end

-- Amigos ---------------------------------------------------------------------------------------------
function Social.refreshFriends(cb)
    if not Api.available() then if cb then cb(false) end return end
    if Social.loading then if cb then cb(false) end return end
    Social.loading = true
    Api.friends_list(function(ok, data)
        Social.loading = false
        if ok then
            Social.friends = asList(data)
            Social.loaded = true
            emit("friends", Social.friends)
        end
        accF = 0
        if cb then cb(ok) end
    end)
end

-- Solo los amigos aceptados / solicitudes recibidas / enviadas.
function Social.list(direction)
    local out = {}
    for _, f in ipairs(Social.friends) do if f.direction == direction then out[#out + 1] = f end end
    return out
end
function Social.incomingCount() return #Social.list("incoming") end
function Social.find(uid)
    for _, f in ipairs(Social.friends) do if f.user_id == uid then return f end end
end

-- Estado de presencia -> clase (para el color) y texto en español.
local DETAIL_TEXT = {cola = "Buscando partida"}
function Social.status(p)
    p = type(p) == "table" and p or {}
    local w, d = p.where, p.detail
    if type(d) ~= "string" or d == "" then d = nil end
    if d and DETAIL_TEXT[d] then d = DETAIL_TEXT[d] end
    local tr = I.tr
    if w == "launcher" then return "launcher", tr("En el launcher")
    elseif w == "offline" then
        if d then return "game", tr("Jugando") .. " · " .. tr(d) end
        return "offline", tr("Desconectado")
    elseif w == "online" then return "online", d and (tr("En línea") .. " · " .. tr(d)) or tr("En línea")
    elseif w == "lobby" then return "lobby", tr("En una sala")
    elseif w == "match" then return "match", tr("En una partida")
    end
    return "offline", tr("Desconectado")
end

-- Nombre que se enseña de un usuario: el nombre visible si lo tiene distinto, si no el usuario.
function Social.nameOf(u)
    if type(u) ~= "table" then return "?" end
    return u.display_name and u.display_name ~= "" and u.display_name or u.username or "?"
end

-- Acciones -----------------------------------------------------------------------------------------------
local function done(cb)
    return function(ok, data, err)
        if ok then Social.refreshFriends() end
        if cb then cb(ok, data, err and Err.text(err) or nil) end
    end
end
function Social.request(uid, cb) Api.friend_request(uid, done(cb)) end
function Social.respond(uid, accept, cb) Api.friend_respond(uid, accept and true or false, done(cb)) end
function Social.remove(uid, cb) Api.friend_remove(uid, done(cb)) end
-- «Invitado» va por SALA y dura poco: antes era por jugador y 10 minutos, así que después de una partida (sala nueva) el amigo
-- seguía saliendo como «Invitado», sin botón, y no se le podía volver a invitar.
local function invKey(uid, room_id) return tostring(room_id) .. "|" .. tostring(uid) end
function Social.invite(uid, room_id, cb)
    Api.invite_send(uid, room_id, function(ok, data, err)
        if ok then Social.invited[invKey(uid, room_id)] = love.timer.getTime() end
        if cb then cb(ok, data, err and Err.text(err) or nil, err) end
    end)
end
function Social.invitedRecently(uid, room_id)
    if not room_id then return false end
    local t = Social.invited[invKey(uid, room_id)]
    return t ~= nil and love.timer.getTime() - t < Social.INVITED_SHOW
end
-- Ya no hay que recordar a quién se invitó a esa sala (se salió de ella, empezó la partida o terminó).
function Social.forgetInvites(room_id)
    if not room_id then Social.invited = {}; return end
    local pre = tostring(room_id) .. "|"
    for k in pairs(Social.invited) do if k:sub(1, #pre) == pre then Social.invited[k] = nil end end
end

-- Autocompletado: search_users(prefix, 8). cb(ok, lista | mensaje). Solo llega la última búsqueda.
function Social.search(prefix, cb)
    searchSeq = searchSeq + 1
    local my = searchSeq
    Api.search_users(prefix, 8, function(ok, data, err)
        if my ~= searchSeq then return end
        if ok then cb(true, asList(data)) else cb(false, Err.text(err)) end
    end)
end
function Social.cancelSearch() searchSeq = searchSeq + 1 end

-- Invitaciones ----------------------------------------------------------------------------------------
local invitesBusy = false
function Social.refreshInvites(cb)
    if not Api.available() then if cb then cb(false) end return end
    -- una sola a la vez: antes, mientras llegaba la respuesta, cada fotograma lanzaba otra igual (3-10 por sondeo)
    if invitesBusy then if cb then cb(false) end return end
    invitesBusy = true
    Api.my_invites(function(ok, data)
        invitesBusy = false
        if ok then
            Social.invites = asList(data)
            emit("invites", Social.invites)
        end
        accI = 0
        if cb then cb(ok) end
    end)
end

-- Responde a una invitación. Al aceptar, cb recibe el estado de la sala (room_state).
function Social.respondInvite(id, accept, cb)
    Api.invite_respond(id, accept and true or false, function(ok, data, err)
        for i, inv in ipairs(Social.invites) do if inv.id == id then table.remove(Social.invites, i); break end end
        emit("invites", Social.invites)
        if cb then cb(ok, data, err and Err.text(err) or nil, err) end
    end)
end

-- Entrar en la sala de un amigo (Unirse). cb(ok, estado, mensaje)
function Social.join(roomId, cb)
    Api.room_join(roomId, function(ok, data, err)
        if cb then cb(ok, data, err and Err.text(err) or nil) end
    end)
end

-- Bucle ---------------------------------------------------------------------------------------------------
local Presence
function Social.update(app, dt)
    if not Auth.loggedIn() or not Api.available() then lastHB = nil; return end
    if not Presence then Presence = require("online.presence") end
    accF = accF + dt
    accI = accI + dt
    -- con el pulso (servidor 0046) los amigos y las invitaciones llegan en el latido cuando cambian: sin sondeos propios
    if Presence.pulse == true then
        lastHB = Presence.invites
        if Social.watch > 0 then Social.watch = 0 end
        return
    end
    local every = Social.watch > 0 and Social.INTERVAL_WATCH or Social.INTERVAL_IDLE
    if not Social.loaded and not Social.loading and accF > 2 then Social.refreshFriends()
    elseif accF >= every then Social.refreshFriends() end
    -- invitaciones: el latido trae el número de pendientes; solo se piden cuando cambia
    local n = Presence.invites
    if n ~= nil and n ~= lastHB then
        lastHB = n
        if n > 0 or #Social.invites > 0 then Social.refreshInvites() end
    elseif accI >= Social.INVITE_POLL then
        Social.refreshInvites()
    end
    if Social.watch > 0 then Social.watch = 0 end   -- cada panel lo vuelve a pedir en cada fotograma
end

-- Perfil propio (get_profile del propio id: estadísticas online, liga, marco y título). Social.me se refresca al pedirlo.
-- Sin `force`, si se pidió hace menos de ME_TTL s se reutiliza (volver al menú no lo pide otra vez; al terminar una partida
-- se olvida: Social.meStale(), para ver la puntuación nueva).
Social.me = nil
Social.ME_TTL = 90
local meAt = nil
function Social.meStale() meAt = nil end
function Social.fetchMe(cb, force)
    local uid = Auth.userId()
    if not uid or not Api.available() then if cb then cb(false) end return end
    local t = love and love.timer and love.timer.getTime() or os.clock()
    if not force and Social.me and meAt and t - meAt < Social.ME_TTL then if cb then cb(true, Social.me) end return end
    meAt = t
    Api.get_profile(uid, function(ok, data)
        if ok then
            if type(data) == "table" and data.id == nil and type(data[1]) == "table" then data = data[1] end
            Social.me = data
        else
            meAt = nil
        end
        if cb then cb(ok, Social.me) end
    end)
end

-- Los paneles llaman a esto al dibujarse.
function Social.watching() Social.watch = 1 end

function Social.reset()
    Social.friends, Social.invites, Social.loaded, Social.loading = {}, {}, false, false
    Social.me, Social.room = nil, nil
    Social.invited = {}
    Social.friendsSig, Social.invitesSig = nil, nil
    accF, accI, lastHB = 0, 0, nil
    invitesBusy = false
    meAt = nil
end

-- Listas del pulso (presence.lua, servidor 0046): llegan solas cuando cambian.
Social.friendsSig, Social.invitesSig = nil, nil
do
    local okP, P = pcall(require, "online.presence")
    if okP and P.provide then
        P.provide("friends", {
            sig = function() return Social.friendsSig or "" end,
            apply = function(list, sig)
                Social.friendsSig = sig
                Social.friends = asList(list)
                Social.loaded = true
                accF = 0
                emit("friends", Social.friends)
            end,
            same = function(sig) Social.friendsSig = sig end,
            fast = function() return Social.watch > 0 end,
        })
        P.provide("invites", {
            sig = function() return Social.invitesSig or "" end,
            apply = function(list, sig)
                Social.invitesSig = sig
                Social.invites = asList(list)
                accI = 0
                emit("invites", Social.invites)
            end,
            same = function(sig) Social.invitesSig = sig end,
        })
    end
end

Auth.on(function(ev)
    if ev == "logout" or ev == "expired" then Social.reset() end
end)

return Social
