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
local VS = require("online.versus")
local K = require("data.content")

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
    S.vsTried = false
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
    VS.stop()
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
        if d.victory then app:play("rare") elseif not d.abandoned then X.defeat(app, S.fx) end
    elseif k == "player_left" then
        if S.f then Fight.logLine(S, app, "Un compañero ha abandonado", T.muted) end
    end
    if S.f then Fight.event(S, app, ev) end
end

-- Presentación «VS» (online/versus.lua): el grupo contra el guardián de la expedición -------------------------
local function bossNode(v)
    local m = v and v.map
    if type(m) ~= "table" or type(m.map) ~= "table" then return nil end
    for _, col in pairs(m.map) do
        for _, n in pairs(col) do
            if type(n) == "table" and n.type == "boss" then return n end
        end
    end
end
local function maybeVersus(app, v)
    if S.vsTried or not v then return end
    S.vsTried = true
    local key = S.client and S.client.match_id
    if VS.seen(key) or v.over or v.phase ~= "map" or (v.map and v.map.pos) or type(v.team) ~= "table" then return end
    local entries = {}
    local n = #v.team
    for i, tm in ipairs(v.team) do
        local who = CU.who(tm.user_id)
        if not who.display_name and not who.username then who.display_name = CU.name(tm.user_id, tm.seat) end
        entries[#entries + 1] = {who = who, me = tm.user_id == v.you, side = 1, order = i,
            target = function()
                -- su placa del mapa (online/coop_map.lua: placas del equipo abajo)
                local pw, gap = 288, 16
                local gx = math.floor((T.W - (n * pw + (n - 1) * gap)) / 2)
                return gx + (i - 1) * (pw + gap) + 9, 568, 48
            end}
    end
    local bn = bossNode(v)
    local enemy = bn and K.enemyById[bn.enemy]
    local boss = {name = enemy and enemy.name or "La expedición", title = "Guardián de la expedición",
        portrait = enemy and (enemy.portrait or (not enemy.mod and ("art/retratos/" .. (enemy.face or enemy.id) .. ".png"))) or "art/retratos/reina.png",
        art = enemy and enemy.art or nil}
    entries[#entries + 1] = {boss = boss, side = 2, order = 99, target = bn and function()
        local x, y = Map.nodePos(bn)
        return x - 40, y - 40, 80
    end or nil}
    VS.begin(app, {key = key, mode = "coop", label = "Expedición cooperativa", cx = 640, cy = 300, entries = entries})
end

function S.update(app, dt)
    local c = S.client
    c:update(dt)
    if c.view and c.view ~= S.view then S.adopt(app, c.view) end
    maybeVersus(app, S.view)
    VS.update(dt)
    if VS.active() then return end           -- mientras se presenta, los eventos esperan
    -- eventos del servidor: votos, cambios de fase y, en combate, todas las animaciones (coop_fight.lua)
    for _, ev in ipairs(c:drain()) do
        local ok, err = pcall(dispatch, app, ev)
        if not ok and app.log then app.log("coop evento " .. tostring(ev.kind) .. ": " .. tostring(err)) end
    end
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

local function drawScene(app)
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

function S.isBattle(app) local v = S.view; return v ~= nil and v.phase == "fight" and not v.over end

function S.draw(app)
    drawScene(app)
    VS.draw()
end

-- Ratón: en combate, la mano propia se puede pulsar o arrastrar (online/coop_fight.lua); el resto son botones (app.hits).
local function skipEnd()
    if S.ps and S.ps.endfx then require("ui.endtitle").skip(S.ps.endfx); return true end
    return false
end

function S.mousepressed(app, x, y, b)
    if VS.mousepressed(x, y, b) then return true end
    if skipEnd() then return true end
    local v = S.view
    if v and v.phase == "fight" and not v.over and S.f and not S.hold then return Fight.mousepressed(S, app, x, y, b) end
    return false
end

function S.mousereleased(app, x, y, b)
    if VS.mousereleased() then return true end
    local v = S.view
    if v and v.phase == "fight" and not v.over and S.f then return Fight.mousereleased(S, app, x, y, b) end
    return false
end

function S.keypressed(app, key)
    if VS.keypressed(key) then return true end
    if skipEnd() then return true end
    local v = S.view
    if key == "escape" and W.escape(app) then return true end
    -- resumen final: Espacio / Intro equivalen al clic en cualquier sitio (no antes de que termine de entrar)
    if v and (v.over or v.phase == "end") and (key == "return" or key == "space") and S.ps and S.ps.endChecked and not S.ps.endfx
        and S.ps.t0 and app.t - S.ps.t0 > .8 then S.exit(); return true end
    if v and v.phase == "fight" and not v.over then return Fight.keypressed(S, app, key) end
    return not v      -- esperando: Escape solo pulsa «Cancelar» (nunca sale de golpe al menú)
end

return S
