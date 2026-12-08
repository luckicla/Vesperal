-- Expedición cooperativa (2-4 jugadores). Una sola escena que reparte el dibujo según la fase del servidor:
--   mapa (voto de ruta) -> combate -> botín / hoguera / mercader / suceso -> mapa ... -> final.
-- Se abre desde la sala con:  app:go("coop_game", {match_id = "...", room_id = "...", members = {...}, back = "menu"})
--   match_id : partida del servidor (obligatorio)
--   room_id  : sala (para traer nombres y fotos de los compañeros si no se pasa `members`)
--   members  : opcional, lista de room_state().members {user_id, username, display_name, avatar_path}
--   back     : escena a la que volver al terminar (por defecto «menu»)
-- El cliente no decide nada: manda acciones y pinta la vista que devuelve el servidor (ver online/coop_client.lua).
local T = require("ui.theme")
local W = require("online.waitscreen")
local B = require("ui.backdrop")
local X = require("ui.fx")
local CU = require("online.coop_ui")
local Client = require("online.coop_client")
local Map = require("online.coop_map")
local Fight = require("online.coop_fight")
local Stop = require("online.coop_stop")
local g = love.graphics

local S = {}

local ERRORS = {
    insufficient_fichas = "No tienes fichas suficientes.",
    not_your_turn = "Todavía no es tu turno de elegir.",
    already_taken = "Esa reliquia ya la ha cogido otro.",
    already_owned = "Ya llevas esa reliquia.",
    stale_action = "Tu mano ha cambiado: inténtalo de nuevo.",
    version_mismatch = "La partida avanzó mientras jugabas. Mira de nuevo.",
    wrong_phase = "Eso ya no se puede hacer: la partida avanzó.",
    turn_ended = "Ya has terminado tu turno.",
    you_are_down = "Has caído en este combate.",
    match_finished = "La expedición ha terminado.",
    network = "Sin conexión. Se reintentará.",
}

local function errorText(code)
    code = tostring(code or "")
    if ERRORS[code] then return ERRORS[code] end
    if code:sub(1, 8) == "illegal:" then return "Esa jugada no es posible ahora." end
    if code == "busy" then return nil end
    return "No se ha podido hacer eso."
end

function S.enter(app, args)
    args = args or {}
    S.app = app
    S.args = args
    S.back = args.back or "menu"
    S.client = args.client or Client.new(args.match_id)
    S.view = nil
    S.phaseKey = nil
    S.ps = {t0 = app.t}
    S.votes, S.voteT = {}, {}
    S.hold = nil
    S.fx = X.new(app)
    S.f = nil
    S.t0 = app.t
    pcall(function() require("online.presence").registerScene("coop_game", "match", "En una expedición cooperativa") end)
    pcall(function() require("online.presence").registerScene("coop", "match", "En una expedición cooperativa") end)
    -- La sala previa del menú pasa {room, members, state, match_id}; otros llamadores, {room_id, members}.
    local members = args.members or (type(args.state) == "table" and args.state.members) or nil
    local roomId = args.room_id or (type(args.room) == "table" and args.room.id) or (type(args.room) == "string" and args.room) or nil
    if members then CU.setRoster(members)
    elseif roomId then
        local ok, Api = pcall(require, "online.api")
        if ok and Api.room_state then
            Api.room_state(roomId, function(good, res)
                if good and type(res) == "table" and res.members then CU.setRoster(res.members) end
            end)
        end
    end
    if args.view then S.adopt(app, args.view) end
end

function S.act(action, cb)
    local app = S.app
    S.client:act(action, function(ok, err, stale)
        if not ok then
            local msg = errorText(err)
            if S.f and msg then S.f.msg = {text = msg, t = app.t} elseif msg then app:notify(msg) end
            app:play("error")
        end
        if cb then cb(ok, err) end
    end)
end

function S.vote(row)
    local app = S.app
    local me = S.view and S.view.you
    S.act({type = "vote", row = row})
    if me then S.votes[me] = row; S.voteT[me] = app.t end
    app:play("tap")
end

function S.exit()
    S.client:stop()
    pcall(function() require("online.presence").clear() end)
    S.app:go(S.back)
end

function S.leave()
    local v = S.view
    if (v and not v.over) or (not v and S.client and S.client.match_id) then
        local done = false
        S.client:act({type = "abandon"}, function() if not done then done = true; S.exit() end end)
        S.leaveAt = S.app.t + 4          -- si no hay red, se sale igualmente
    else
        S.exit()
    end
end

-- Cambio de vista --------------------------------------------------------------------------
function S.adopt(app, view)
    local old = S.view
    S.view = view
    local key = tostring(view.phase) .. "#" .. tostring(view.phase_n)
    if key ~= S.phaseKey then
        local prev = old and old.phase
        S.phaseKey = key
        S.ps = {t0 = app.t}
        S.voteT = S.hold and S.voteT or {}
        if view.phase == "map" then
            S.votes, S.voteT = {}, {}
            S.hold = nil
        end
        if view.phase == "fight" then
            Fight.enter(S, app)
            if S.hold then S.f.cursor = math.max(S.f.cursor, S.hold.t1) end
        elseif prev == "fight" then
            S.f = nil
        end
        if view.phase == "end" then S.hold = nil end
    end
    if view.phase == "map" and view.map then
        for uid, row in pairs(view.map.votes or {}) do
            if S.votes[uid] ~= row then S.votes[uid] = row; S.voteT[uid] = S.voteT[uid] or app.t end
        end
    end
end

local function dispatch(app, ev)
    local d = ev.data or {}
    local k = ev.kind
    if k == "vote" then
        if S.votes[d.user] ~= d.row then S.votes[d.user] = d.row; S.voteT[d.user] = app.t end
    elseif k == "vote_result" then
        S.hold = {t0 = app.t, t1 = app.t + (app.data.options.motion and 2.4 or .9), row = d.row, col = d.col, tie = d.tie}
        app:play("confirm")
    elseif k == "event_vote" then
        S.voteT[d.user] = S.voteT[d.user] or app.t
    elseif k == "act_start" then
        X.banner(S.fx, "Acto " .. (d.act or "?"), "El camino continúa", T.gold, 1.6)
    elseif k == "node_enter" then
        -- el cambio de pantalla ya cuenta el resto
    elseif k == "expedition_end" then
        app:play(d.victory and "rare" or "death")
    elseif k == "player_left" then
        if S.f then Fight.logLine(S, app, "Un compañero ha abandonado", T.muted) end
    end
    if S.f then Fight.event(S, app, ev) end
end

function S.update(app, dt)
    local c = S.client
    c:update(dt)
    if c.view and c.view ~= S.view then S.adopt(app, c.view) end
    for _, ev in ipairs(c:drain()) do pcall(dispatch, app, ev) end
    if S.hold and app.t > S.hold.t1 then S.hold = nil end
    if S.leaveAt and app.t > S.leaveAt then S.leaveAt = nil; S.exit() end
    X.update(S.fx, dt)
    if S.f and S.view and S.view.phase == "fight" then Fight.update(S, app, dt) end
end

-- «Cancelar» de las esperas de compañeros: si la expedición ya está creada, se confirma y se abandona (los compañeros siguen).
function S.cancelWait()
    if not S.client or not S.client.match_id then S.exit(); return end
    W.confirm(S.app, {title = "¿Abandonar la expedición?",
        text = "La expedición ya está creada. Si te vas, tus compañeros seguirán sin ti.",
        yes = "Abandonar", no = "Seguir esperando", onYes = function() S.leave() end})
end

local function loading(app)
    B.draw(app, "map", .3)
    local el = W.elapsed(app, "coop")
    W.block(app, {x = T.W / 2, y = 200, logo = W.logo("coop"), text = "Esperando compañeros", secs = el, t = el,
        onCancel = function() S.cancelWait() end, cancelId = "cp_leave"})
end

function S.draw(app)
    local v = S.view
    if not v then loading(app); CU.netNotice(app, S.client); return end
    local ph = v.phase
    if S.hold and v.map and ph ~= "map" then
        Map.draw(S, app, v.map, S.hold)
    elseif v.over or ph == "end" then Stop.finish(S, app)
    elseif ph == "map" then Map.draw(S, app, v.map, nil)
    elseif ph == "fight" then Fight.draw(S, app)
    elseif ph == "loot" then Stop.loot(S, app)
    elseif ph == "rest" then Stop.rest(S, app)
    elseif ph == "shop" then Stop.shop(S, app)
    elseif ph == "event" then Stop.event(S, app)
    else loading(app) end
    X.drawBanners(S.fx)
    CU.netNotice(app, S.client)
end

-- Ratón: en combate, la mano propia se puede pulsar o arrastrar (online/coop_fight.lua); el resto son botones (app.hits).
function S.mousepressed(app, x, y, b)
    local v = S.view
    if v and v.phase == "fight" and not v.over and S.f and not S.hold then return Fight.mousepressed(S, app, x, y, b) end
    return false
end

function S.mousereleased(app, x, y, b)
    local v = S.view
    if v and v.phase == "fight" and not v.over and S.f then return Fight.mousereleased(S, app, x, y, b) end
    return false
end

function S.keypressed(app, key)
    local v = S.view
    if key == "escape" and W.escape(app) then return true end
    if v and v.phase == "fight" and not v.over then return Fight.keypressed(S, app, key) end
    return not v      -- esperando: Escape solo pulsa «Cancelar» (nunca sale de golpe al menú)
end

return S
