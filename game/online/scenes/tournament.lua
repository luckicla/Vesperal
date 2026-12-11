-- Escena «tournament»: torneos de 4 a 32 jugadores con cuadro animado tipo Smash.
--   Lista de torneos abiertos y los míos, crear torneo, sala de inscripción y cuadro en vivo (eliminación directa y doble,
--   liguilla, suizo y grupos con eliminatoria), aviso «te toca» con botón para entrar a mi partida y pantalla de campeón.
-- Se abre con app:go("tournament") (lista) o app:go("tournament", {room_id = ..., tournament_id = ..., back = "menu"}).
-- El servidor decide todo (supabase/functions/tournament y migración 0014): aquí solo se pide y se enseña. Ver README.md, «Torneos».
local I = require("online.i18n_torneos")
local T = require("ui.theme")
local WS = require("online.waitscreen")
local Ld = require("online.loadout")
local B = require("ui.backdrop")
local FX = require("ui.fx")
local U = require("ui.common")
local Auth = require("online.auth")
local FA = require("online.found_anim")
local Api = require("online.api")
local UI = require("online.ui")
local Model = require("online.tourney_model")
local Lay = require("online.tourney_layout")
local D = require("online.tourney_draw")
local Ls = require("online.tourney_lists")
local PV = require("online.profileview")
local W = require("online.tourney_ui")
local g = love.graphics

local S = {}

-- Modo en el registro de modos (online/modes.lua). Si el registro del menú ya trae «tournament», solo se completa.
pcall(function()
    local M = require("online.modes")
    if M.define then
        M.define("tournament", {scene = {"tournament"}, hub = "tournament", rules = {format = "single_elim", seeding = "random", best_of = 1},
            fields = M.get and M.get("tournament") and M.get("tournament").fields or {"format", "seeding", "best_of", "bet"}})
    end
end)

-- Constantes -----------------------------------------------------------------------------------------------------------
local DUEL_SCENES = {"duel", "online_duel", "match_duel"}   -- escena de duelo de la parte «duelo» (la primera que exista)
local BETS = {0, 10, 25, 50, 100, 250, 500, 1000}
local SHOW = {60, 120, 180, 300, 600, 900}
local PLAYERS_MIN, PLAYERS_MAX = 4, 32
local SEEDING_NAME = Model.SEEDING_NAME
local ERR = {
    not_authenticated = "Tu sesión ha caducado. Vuelve a entrar.", no_session = "Inicia sesión para jugar en línea.",
    unavailable = "Este dispositivo no puede conectarse todavía.", unconfigured = "El servidor todavía no está configurado.",
    network = "No hay conexión con el servidor.", not_found = "No se ha encontrado ese torneo.",
    tournament_not_found = "Ese torneo ya no existe.", not_member = "Ya no estás en ese torneo.", not_host = "Solo el anfitrión puede hacerlo.",
    invalid_bet = "Cuota no válida.", bet_too_high = "La cuota es demasiado alta.", invalid_rules = "Alguna norma no es válida.",
    invalid_config = "Alguno de los ajustes no es válido.", insufficient_gold = "No tienes oro suficiente para la cuota.",
    already_in_match = "Ya estás en una partida.", room_full = "El torneo está completo.", room_not_lobby = "El torneo ya ha empezado.",
    not_invited = "Necesitas una invitación o un amigo dentro.", not_enough_players = "Faltan jugadores: hacen falta 4 como mínimo.",
    players_not_ready = "No todos están listos.", deck_invalid = "Tu mazo no es válido para estas normas.",
    deck_rarity = "Tu mazo tiene cartas de más rareza de la permitida.", not_in_match = "Esa partida ya no es tuya.",
    match_finished = "Esa partida ya ha terminado.", mode_not_available = "Los torneos todavía no están disponibles en el servidor.",
}

-- Estado ---------------------------------------------------------------------------------------------------------------
S.view = "hub"
S.gen = 0
S.back = "menu"

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function now() return love.timer.getTime() end

local function fresh()
    S.view = "hub"
    S.tab = "open"
    S.open, S.mine, S.listState, S.listErr, S.listAt = nil, nil, "loading", nil, -99
    S.hubScroll = Ls.scroll()
    S.form = {title = {text = "", focus = false}, format = "single_elim", seeding = "random", players = 8, bet = 0, best_of = 1,
        payout = "winner", public = true, show = 180, forfeits = 2}
    S.msg, S.busy = nil, nil
    S.rs, S.cfg, S.cfgCache = nil, nil, S.cfgCache or {}
    S.memberScroll = Ls.scroll()
    S.kickUnready = false
    S.pollT = 0
    S.tid, S.t, S.dv, S.my = nil, nil, nil, nil
    S.sub = nil
    S.listScroll, S.roundState = Ls.scroll(), {}
    S.advancing, S.advAt = false, -99
    S.champSeen = false
    S.timeOff = 0
    S.fx = FX.new(S.app)
    S.rect = nil
end

local function errText(err, fallback)
    if type(err) ~= "table" then return fallback or "No se pudo completar. Inténtalo de nuevo." end
    local code = tostring(err.message or ""):match("^[%w_]+$") and tostring(err.message) or tostring(err.code or "")
    if ERR[code] then return ERR[code] end
    if err.status == 0 then return ERR[err.code] or ERR.network end
    local okE, E = pcall(require, "online.errors")
    if okE and E.text then return E.text(err, fallback) end
    return fallback or "No se pudo completar. Inténtalo de nuevo."
end

local function say(app, text, col) app:notify(I.tr(text), col) end

local function unwrap(data)
    if type(data) == "table" and data.room == nil and type(data[1]) == "table" then return data[1] end
    return data
end

-- Llamada al servidor que se descarta si la pantalla cambió mientras tanto.
local function call(name, args, cb, retries)
    local gen = S.gen
    Api.rpc(name, args or {}, function(ok, data, err)
        if gen ~= S.gen then return end
        cb(ok, data, err)
    end, {retries = retries or 0, timeout = 12})
end

-- Presencia: mientras esta escena está abierta, los amigos ven «En un torneo» (se deshace sola al cambiar de escena).
pcall(function() require("online.presence").registerScene("tournament", "lobby", "En un torneo") end)
local function setPresence(roomId) end
local function clearPresence() end

-- Escena de duelo (si la parte de duelo está en la rama).
local function duelScene()
    local ok, On = pcall(require, "online")
    if not ok or type(On) ~= "table" then return nil end
    for _, name in ipairs(DUEL_SCENES) do
        if On.hasScene and On.hasScene(name) then return name end
        if not On.hasScene then for _, n in ipairs(On.SCENES or {}) do if n == name then return name end end end
    end
end

-- Datos de la lista ----------------------------------------------------------------------------------------------------
local function loadLists(app)
    if S.listLoading then return end
    S.listLoading = true
    local pending = 2
    local function done()
        pending = pending - 1
        if pending == 0 then
            S.listLoading = false
            S.listAt = now()
            if S.open or S.mine then S.listState = "ok" end
        end
    end
    call("tournament_list_open", {limit = 40}, function(ok, data, err)
        if ok and type(data) == "table" then
            S.open = data
            for _, it in ipairs(data) do S.cfgCache[it.room_id] = {title = it.title, payout = it.payout, show_seconds = it.show_seconds, public = true} end
        else S.listErr = errText(err, "No se pudo cargar la lista de torneos."); if not S.open then S.listState = "error" end end
        done()
    end, 1)
    call("tournament_mine", {}, function(ok, data, err)
        if ok and type(data) == "table" then
            S.mine = data
            for _, it in ipairs(data) do if it.config then S.cfgCache[it.room_id] = it.config end end
        elseif not S.listErr then S.listErr = errText(err) end
        done()
    end, 1)
end

-- Navegación -----------------------------------------------------------------------------------------------------------
local function toHub(app)
    S.gen = S.gen + 1
    S.view, S.rs, S.t, S.dv, S.tid, S.my, S.msg, S.busy = "hub", nil, nil, nil, nil, nil, nil, nil
    S.listAt = -99
    clearPresence()
end

local function leaveScene(app)
    S.gen = S.gen + 1
    clearPresence()
    app:go(S.back or "menu")
end

local openTournament, openRoom, fetchTournament, withdraw

local function setRoom(app, data)
    data = unwrap(data)
    if type(data) ~= "table" or not data.room then return false end
    local cfg = data.config or S.cfgCache[data.room.id] or {}
    S.cfgCache[data.room.id] = cfg
    S.rs, S.cfg = data, cfg
    -- tu mazo y tu baraja de póker para el torneo (online/loadout.lua): se eligen en la inscripción
    Ld.bind(app, {room_id = data.room.id, rules = function() return S.rs and S.rs.room and S.rs.room.rules or {} end,
        apply = function(st) if S.view == "room" then setRoom(app, st) end end, refresh = function() S.pollT = 0 end})
    Ld.sync(data)
    S.view = "room"
    S.pollT = 3
    setPresence(data.room.id)
    return true
end

function openRoom(app, roomId)
    S.view, S.busy, S.msg = "loading", "load", nil
    call("room_state", {room_id = roomId}, function(ok, data, err)
        S.busy = nil
        if not ok then say(app, errText(err, "No se pudo abrir el torneo."), T.red); toHub(app); return end
        data = unwrap(data)
        if data.tournament_id or (data.room and data.room.status == "playing") then
            if data.tournament_id then openTournament(app, data.tournament_id, roomId) else toHub(app) end
        else
            setRoom(app, data)
        end
    end, 1)
end

-- Torneo en marcha ----------------------------------------------------------------------------------------------------
local function tabsFor(format)
    if format == "round_robin" then return {{"table", "Clasificación"}, {"rounds", "Jornadas"}} end
    if format == "swiss" then return {{"table", "Clasificación"}, {"rounds", "Rondas"}} end
    if format == "groups_then_elim" then return {{"groups", "Grupos"}, {"rounds", "Jornadas"}, {"ko", "Eliminatoria"}} end
    return {{"bracket", "Cuadro"}}
end

local function setRect(tabs)
    local y = (#tabs > 1) and 142 or 104
    S.rect = {x = 24, y = y, w = 1232, h = 636 - y}      -- debajo, de 644 a 680, queda la franja de controles del zoom
    if S.dv then S.dv.rect = {x = S.rect.x, y = S.rect.y, w = S.rect.w, h = S.rect.h} end
end

local function selectTab(app, key)
    S.sub = key
    S.hubScroll = Ls.scroll()
    S.listScroll = Ls.scroll()
    local fmt = S.t and S.t.tournament.format
    local stages = key == "ko" and {"ko"} or (key == "bracket" and (fmt == "double_elim" and {"w", "l", "f"} or {"main"}))
    if stages and S.dv then D.setView(S.dv, key, stages, true) end
end

local function myUid() return Auth.userId() end

local function openChampion(app, uid, instant) end

local function onEvent(app, ev)
    local me = myUid()
    local b = S.dv and S.dv.display
    if not b or not me then return end
    local m = D.findMatch(b, ev.id or "")
    if ev.kind == "start" and m and (m.a == me or m.b == me) then
        say(app, "¡Te toca! Entra a tu partida.", T.gold)
        app:play("turn")
    elseif ev.kind == "done" and m and (m.a == me or m.b == me) then
        if ev.winner == me then say(app, "Has ganado tu partida.", T.green); app:play("win")
        elseif ev.loser == me then say(app, "Has perdido tu partida.", T.red) end
    end
end

local function applyTournament(app, data, first)
    local t = data.tournament
    S.t, S.my = data, data.my
    S.timeOff = (Model.parseTime(data.server_time) or os.time()) - now()
    S.cfg = data.config or S.cfg
    if data.room then S.cfgCache[data.room.id] = S.cfg end
    local me = myUid()
    if not S.dv then
        S.dv = D.new(S.app)
        S.dv.onEvent = function(ev) onEvent(S.app, ev) end
        S.dv.onChampion = function(uid) openChampion(S.app, uid) end
        S.dv.onClickNode = function(id)
            local nd = S.dv.layout and S.dv.layout.nodes[id]
            if not nd then return end
            -- con la partida ya de cerca, pulsar a un jugador abre su ficha (con sus cosméticos); si no, se acerca
            local app = S.app
            local m = D.findMatch(S.dv.display, id)
            if m and S.dv.cam.z >= .9 and app then
                local _, wy = D.toWorld(S.dv, app.mx, app.my)
                local ry = wy - nd.y - D.STRIP
                local side = (ry >= 0 and ry < D.ROW and "a") or (ry >= D.ROW and ry < 2 * D.ROW and "b") or nil
                local uid = side and m[side]
                if uid then PV.open(app, S.dv.players[uid] or {user_id = uid}); return end
            end
            D.focus(S.dv, nd, math.max(S.dv.cam.tz, 1.05))
        end
    end
    D.setPlayers(S.dv, data.players, me)
    local tabs = tabsFor(t.format)
    setRect(tabs)
    local bracket = t.bracket or {}
    local firstTime = not S.dv.display
    if firstTime then
        local default = tabs[1][1]
        if t.format == "groups_then_elim" then
            for _, r in ipairs(bracket.rounds or {}) do if r.stage == "ko" then default = "ko" end end
        end
        selectTab(app, default)
    end
    D.setBracket(S.dv, bracket, not firstTime)
    -- el cuadro de eliminatoria de los grupos aparece cuando se crea: cambia de pestaña sola una vez
    if t.format == "groups_then_elim" and not S.koShown then
        for _, r in ipairs(bracket.rounds or {}) do
            if r.stage == "ko" and S.sub == "groups" and not firstTime then S.koShown = true; selectTab(app, "ko") end
        end
    end
    if firstTime and bracket.champion and not S.champSeen then
        S.champSeen = true
        openChampion(app, bracket.champion, true)
    end
end

local function advance(app)
    if S.advancing or not S.tid then return end
    S.advancing, S.advAt = true, now()
    local gen = S.gen
    Api.tournament_advance(S.tid, function(ok, data, err)
        if gen ~= S.gen then return end
        S.advancing = false
        if ok then fetchTournament(app) end
    end)
end

function fetchTournament(app, first)
    if S.fetching or not S.tid then return end
    S.fetching = true
    local gen = S.gen
    Api.rpc("tournament_get", {tournament_id = S.tid}, function(ok, data, err)
        S.fetching = false
        if gen ~= S.gen then return end
        if not ok then
            if first then say(app, errText(err, "No se pudo abrir el torneo."), T.red); toHub(app) end
            S.netErr = true
            return
        end
        S.netErr = false
        applyTournament(app, data, first)
        local stale = data.stale
        if stale and now() - S.advAt > 3 then advance(app) end
    end, {retries = first and 1 or 0, timeout = 12})
end

function openTournament(app, tid, roomId)
    S.gen = S.gen + 1
    S.view, S.tid, S.t, S.dv, S.msg, S.busy, S.koShown = "play", tid, nil, nil, nil, nil, false
    S.champSeen = false
    S.pollT = 0
    S.sub = nil
    S.advAt = -99
    S.fx = FX.new(app)
    if roomId then setPresence(roomId) end
    fetchTournament(app, true)
end

-- Entrar a mi partida: se «presenta» (checkin) y se abre la escena de duelo de la parte de duelo.
--   app:go(<escena de duelo>, {mode = "duel", match_id = <partida>, my_match_id = <partida>, tournament = true,
--          tournament_id = <torneo>, tournament_room = <sala del torneo>, opponent = <user_id>,
--          back = "tournament", back_args = {tournament_id = ..., room_id = ...}})
-- Al terminar, la escena de duelo vuelve con app:go(args.back, args.back_args) y esta pantalla reanuda el torneo.
local function enterMyMatch(app)
    local my = S.my
    if not my or not my.match_id then say(app, "Tu partida todavía no está lista.", T.muted); return end
    local scene = duelScene()
    if not scene then
        say(app, "La pantalla de duelo todavía no está disponible en esta versión.", T.red)
        return
    end
    if S.entering then return end
    S.entering = true
    call("tournament_checkin", {match_id = my.match_id}, function(ok, data, err)
        S.entering = false
        if not ok then
            say(app, errText(err, "No se pudo entrar en la partida."), T.red)
            fetchTournament(app)
            return
        end
        local roomId = S.t and S.t.tournament and S.t.tournament.room_id
        S.gen = S.gen + 1
        local function go()
            app:go(scene, {mode = "duel", match_id = my.match_id, my_match_id = my.match_id, tournament = true, tournament_id = S.tid,
                tournament_room = roomId, opponent = my.opponent, back = "tournament", back_args = {tournament_id = S.tid, room_id = roomId, back = S.back}})
        end
        -- «¡Rival encontrado!» (≤1.5 s, saltable) antes de entrar en la partida
        local okA = pcall(function()
            local pl = S.dv and S.dv.players or {}
            local op = pl[my.opponent] or {}
            local me = Auth.userId()
            FA.start(app, {kind = "rival", me = me, onDone = go})
            FA.setPeople({{user_id = me, display_name = Auth.username()},
                {user_id = my.opponent, display_name = op.display_name or op.name or op.username, username = op.username,
                 avatar_path = op.avatar_path or op.avatar}})
        end)
        if not okA then go() end
    end)
end
S.enterMyMatch = enterMyMatch

-- Pantalla de campeón --------------------------------------------------------------------------------------------------
function openChampion(app, uid, instant)
    local b = S.dv and S.dv.display or (S.t and S.t.tournament.bracket) or {}
    local me = myUid()
    local t0 = app.t
    local sx = 640
    FX.confetti(S.fx, 140, T.X0, T.X1, T.Y0 - 20)
    FX.burst(S.fx, 640, 250, T.gold, 40, 320, 1.2, 7)
    FX.shockwave(app, 640, 280, 1.6)
    app:play("win")
    local lastBurst = 0
    local function close() app.modal = nil end
    app.modal = {
        outside = close,
        draw = function()
            local k = ease((app.t - t0) / .6)
            T.fill({.02,.01,.04}, .82 * k)
            local u = S.dv and S.dv.players[uid] or {}
            -- rayos de luz detrás del retrato
            local mode = g.getBlendMode()
            g.setBlendMode("add")
            T.glow(640, 250, 330 + 18 * math.sin(app.t * 2), T.gold, .30 * k)
            T.glow(640, 250, 170, {1,.95,.7}, .25 * k)
            g.setBlendMode(mode)
            if app.data.options.particles and app.t - lastBurst > 1.1 then
                lastBurst = app.t
                FX.burst(S.fx, 640 + (love.math.random() - .5) * 520, 160 + love.math.random() * 160, T.gold, 14, 160, .8, 5)
            end
            -- podio: segundo y tercero a los lados
            local places = {}
            for _, p in ipairs(b.placements or {}) do places[p.place] = places[p.place] or p.user_id end
            local function side(place, cx)
                local pu = places[place]
                if not pu then return end
                local pl = S.dv.players[pu]
                local r = 38
                local y0 = 262 - (1 - k) * 30
                T.text(place .. ".º", cx - 60, y0 - 34, "display", 24, place == 2 and {.86,.88,.94} or {.86,.62,.38}, 120, "center", k)
                D.portrait(app, pl, cx - r, y0, r * 2, k, pu == me)
                UI.userText(UI.fit(Model.nameOf(S.dv.players, pu), "ui", 16, 170), cx - 85, y0 + r * 2 + 10, "ui", 16, T.paper, 170, "center", k)
                if k > .9 then PV.hit(app, pl or {user_id = pu}, cx - 85, y0, 170, r * 2 + 34) end
            end
            side(2, 360); side(3, 920)
            -- campeón
            local size = 150
            local bob = app.data.options.motion and math.sin(app.t * 2) * 4 or 0
            local py = 150 - (1 - k) * 40 + bob
            T.rrect(640 - size / 2 - 7, py - 7, size + 14, size + 14, 8, T.goldDk, k)
            T.rrect(640 - size / 2 - 4, py - 4, size + 8, size + 8, 6, T.gold, k)
            D.portrait(app, u, 640 - size / 2, py, size, k, uid == me)
            T.icon("crown", 640, py - 20 + bob, 26, T.gold, k)
            T.shadowText("CAMPEÓN", 0, 318, "display", 84, T.gold, 1280, "center", k)
            UI.userText(UI.fit(Model.nameOf(S.dv.players, uid), "display", 36, 700), 290, 410, "display", 36, T.paper, 700, "center", k)
            if k > .9 then PV.hit(app, u or {user_id = uid}, 640 - size / 2, py, size, size) end
            -- premio
            local pot = (S.t and S.t.escrow_total) or 0
            local cfg = S.cfg or {}
            local prize = 0
            for _, p in ipairs(Model.payout(b.placements, cfg.payout == "podium" and "podium" or "winner", pot)) do
                if p.user_id == me then prize = p.gold end
            end
            if uid == me then
                T.text("¡Eres el campeón del torneo!", 0, 462, "ui", 20, T.gold, 1280, "center", k)
            end
            if pot > 0 and (prize > 0 or uid == me) then
                T.text("Tu premio", 440, 500, "ui", 16, T.muted, 400, "right", k)
                W.gold(860 - 400 + 410, 496, prize, 24, "left", nil, T.gold)
            elseif pot > 0 then
                T.text("El bote se ha repartido entre el podio.", 0, 500, "ui", 16, T.muted, 1280, "center", k)
            end
            T.button(app, "tw_c_view", "Ver el cuadro", 400, 580, 220, 52, close, {style = "ghost", size = 18})
            T.button(app, "tw_c_exit", "Salir", 660, 580, 220, 52, function() close(); toHub(app) end, {style = "gold", size = 20, font = "display", pulse = true})
            FX.draw(S.fx)
            FX.drawBanners(S.fx)
        end,
    }
end

-- Acciones del anfitrión y de los jugadores ------------------------------------------------------------------------
local function createTournament(app)
    if S.busy then return end
    local f = S.form
    S.busy, S.msg = "create", nil
    local title = (f.title.text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    call("tournament_create", {
        rules = {format = f.format, seeding = f.seeding, best_of = f.best_of},
        bet = f.bet, max_players = f.players,
        config = {title = title, public = f.public, show_seconds = f.show, max_forfeits = f.forfeits, payout = f.payout},
    }, function(ok, data, err)
        S.busy = nil
        if not ok then S.msg = errText(err, "No se pudo crear el torneo."); return end
        f.title.focus = false
        if not setRoom(app, data) then S.msg = "No se pudo crear el torneo." end
    end)
end

local function joinTournament(app, it)
    if S.busy then return end
    if it.joined then openRoom(app, it.room_id); return end
    S.busy = "join"
    call("tournament_join", {room_id = it.room_id}, function(ok, data, err)
        S.busy = nil
        if not ok then say(app, errText(err, "No se pudo entrar en el torneo."), T.red); S.listAt = -99; return end
        if not setRoom(app, data) then openRoom(app, it.room_id) end
    end)
end

local function leaveRoom(app)
    if not S.rs then return toHub(app) end
    local id = S.rs.room.id
    S.busy = "leave"
    call("room_leave", {room_id = id}, function(ok, data, err)
        S.busy = nil
        if not ok then say(app, errText(err, "No se pudo salir."), T.red); return end
        toHub(app)
    end)
end

local function setReady(app, ready)
    if S.busy or not S.rs then return end
    S.busy = "ready"
    call("room_set_ready", {room_id = S.rs.room.id, ready = ready}, function(ok, data, err)
        S.busy = nil
        if not ok then say(app, errText(err, "No se pudo cambiar tu estado."), T.red); return end
        for _, m in ipairs(S.rs.members or {}) do if m.user_id == myUid() then m.ready = ready end end
    end)
end

local function startTournament(app)
    if S.busy or not S.rs then return end
    S.busy, S.msg = "start", nil
    call("tournament_start", {room_id = S.rs.room.id, kick_unready = S.kickUnready}, function(ok, data, err)
        S.busy = nil
        if not ok then S.msg = errText(err, "No se pudo empezar el torneo."); return end
        data = unwrap(data)
        local removed = type(data.removed) == "table" and #data.removed or 0
        if removed > 0 then say(app, string.format(I.tr("%d jugadores han salido de la inscripción."), removed), T.gold) end
        if data.tournament_id then openTournament(app, data.tournament_id, S.rs.room.id)
        else openRoom(app, S.rs.room.id) end
    end)
end

-- Entrada ---------------------------------------------------------------------------------------------------------------
function S.enter(app, args)
    args = args or {}
    S.app = app
    fresh()
    S.t0 = app.t
    S.back = args.back or "menu"
    if S.back == "tournament" then S.back = "menu" end
    if not Api.available() then return end
    if args.tournament_id then
        openTournament(app, args.tournament_id, args.room_id)
    elseif args.room_id or (args.room and args.room.id) then
        openRoom(app, args.room_id or args.room.id)
    elseif args.state and args.state.tournament_id then
        openTournament(app, args.state.tournament_id, args.state.room and args.state.room.id)
    else
        loadLists(app)
    end
end

function S.leave() clearPresence() end

-- Actualización ---------------------------------------------------------------------------------------------------------
function S.update(app, dt)
    S.app = app
    if FA.active() then FA.update(app, dt) end
    FX.update(S.fx, dt)
    if S.view == "hub" then
        if Api.available() and now() - S.listAt > 8 and not S.listLoading then loadLists(app) end
    elseif S.view == "room" and S.rs then
        S.pollT = S.pollT - dt
        if S.pollT <= 0 and not S.polling then
            S.pollT = 3
            S.polling = true
            local id = S.rs.room.id
            call("room_state", {room_id = id}, function(ok, data, err)
                S.polling = false
                if S.view ~= "room" then return end
                if not ok then
                    local msg = errText(err)
                    if err and (err.message == "not_member" or err.message == "not_found") then say(app, "Ya no estás en ese torneo.", T.red); toHub(app) end
                    return
                end
                data = unwrap(data)
                if data.tournament_id or (data.room and data.room.status == "playing") then
                    if data.tournament_id then openTournament(app, data.tournament_id, id) end
                    return
                end
                S.rs.members, S.rs.room, S.rs.escrow_total = data.members, data.room, data.escrow_total
            end, 1)
        end
    elseif S.view == "play" and S.tid then
        local dv = S.dv
        if dv then D.update(dv, app, dt) end
        S.pollT = S.pollT - dt
        local fast = S.my and S.my.match_id
        if S.pollT <= 0 and not S.fetching then
            S.pollT = fast and 2.5 or 4
            fetchTournament(app)
            -- empuja el avance aunque el servidor no lo marque, por si dos clientes se pisan (cada 20 s)
            if now() - S.advAt > 20 and S.t and not S.t.tournament.finished then advance(app) end
        end
    end
end

-- Dibujo ----------------------------------------------------------------------------------------------------------------
local function clampHits(app, from, x0, y0, x1, y1)
    for i = #app.hits, from, -1 do
        local h = app.hits[i]
        local nx0, ny0 = math.max(h.x, x0), math.max(h.y, y0)
        local nx1, ny1 = math.min(h.x + h.w, x1), math.min(h.y + h.h, y1)
        if nx1 <= nx0 or ny1 <= ny0 then table.remove(app.hits, i)
        else h.x, h.y, h.w, h.h = nx0, ny0, nx1 - nx0, ny1 - ny0 end
    end
end

local function titleOf(item, hostName)
    local t = item.title
    if t and t ~= "" then return t end
    return hostName and (I.tr("Torneo de") .. " " .. hostName) or I.tr("Torneo")
end

local function rulesLine(fmt, seeding, bestOf)
    return string.format("%s · %s · %s", I.tr(Model.FORMAT_NAME[fmt] or fmt or "?"), I.tr(SEEDING_NAME[seeding] or ""), I.f("Mejor de %d", bestOf or 1))
end

local STATUS_TXT = {lobby = "Inscripción abierta", playing = "En juego"}

local function goldBox(app)
    local oro = app.data and app.data.oro
    if oro then
        T.text("Tu oro", 820, 30, "ui", 14, T.muted, 80, "right")
        W.gold(910, 26, require("ui.oro").on() and require("ui.oro").SYMBOL or oro, 20, "left")
    end
end

local function drawHub(app, k)
    W.header(app, "Torneos", "Cuadros de 4 a 32 jugadores: entra en uno abierto o crea el tuyo.", "Volver", function() leaveScene(app) end, 760)
    goldBox(app)
    local openN, mineN = S.open and #S.open or 0, S.mine and #S.mine or 0
    T.button(app, "tw_tab_open", I.f("Abiertos (%d)", openN), 40, 100, 190, 40, function() S.tab = "open"; S.hubScroll = Ls.scroll() end,
        {style = S.tab == "open" and "gold" or "ghost", size = 16, selected = S.tab == "open", r = 7})
    T.button(app, "tw_tab_mine", I.f("Mis torneos (%d)", mineN), 242, 100, 210, 40, function() S.tab = "mine"; S.hubScroll = Ls.scroll() end,
        {style = S.tab == "mine" and "gold" or "ghost", size = 16, selected = S.tab == "mine", r = 7})
    T.button(app, "tw_refresh", "Actualizar", 466, 100, 130, 40, function() S.listAt = -99 end, {style = "ghost", size = 15, r = 7, disabled = S.listLoading})
    T.button(app, "tw_new", "Crear torneo", 990, 94, 250, 52, function() S.view = "create"; S.msg = nil end,
        {style = "gold", size = 21, font = "display", pulse = true})
    -- panel de la lista
    local px, py, pw, ph = 40, 160, 1200, 520
    T.panel(px, py, pw, ph, {gold = true})
    local list = S.tab == "open" and S.open or S.mine
    if not list then
        local txt = S.listState == "error" and (S.listErr or "No se pudo cargar la lista de torneos.") or "Buscando torneos..."
        T.text(txt, px, py + ph / 2 - 14, "ui", 20, S.listState == "error" and T.red or T.muted, pw, "center")
        return
    end
    if #list == 0 then
        T.text(S.tab == "open" and "No hay torneos abiertos ahora mismo." or "No estás inscrito en ningún torneo.", px, py + ph / 2 - 50, "display", 28, T.muted, pw, "center")
        T.text(S.tab == "open" and "Crea el primero y avisa a tus amigos." or "Entra en uno abierto o crea el tuyo.", px, py + ph / 2 - 6, "ui", 18, T.faint, pw, "center")
        return
    end
    local rowH, pitch = 88, 96
    local vx, vy, vw, vh = px + 14, py + 14, pw - 52, ph - 28
    Ls.update(app, S.hubScroll, #list * pitch, vh, app.dt)
    U.scissorVirtual(vx - 4, vy, vw + 8, vh)
    for i, it in ipairs(list) do
        local y = vy + (i - 1) * pitch - S.hubScroll.y
        if y + rowH > vy - 4 and y < vy + vh + 4 then
            local n0 = #app.hits
            local over = T.inside(vx, y, vw, rowH, app.mx, app.my) and not app.blockHover and not app.modal and app.my > vy and app.my < vy + vh
            T.rrect(vx, y + 3, vw, rowH, 9, {0,0,0}, .3)
            T.rrect(vx - 1, y - 1, vw + 2, rowH + 2, 9, over and T.goldDk or {.30,.24,.38}, 1)
            T.rrect(vx, y, vw, rowH, 8, over and {.12,.09,.16} or {.095,.07,.13}, 1)
            if S.tab == "open" then
                local host = it.host or {}
                local hostName = host.display_name and host.display_name ~= "" and host.display_name or host.username
                D.portrait(app, host, vx + 18, y + 20, 48, 1, host.user_id == myUid())
                UI.userText(UI.fit(titleOf(it, hostName), "display", 22, 480), vx + 86, y + 10, "display", 22, T.gold, 480)
                T.text(rulesLine(it.format, it.seeding, it.best_of), vx + 86, y + 42, "ui", 15, T.paper, 560)
                T.text("Anfitrión", vx + 86, y + 64, "ui", 13, T.muted)
                local aw = T.width("Anfitrión", "ui", 13)
                UI.userText(UI.fit(hostName or "?", "ui", 13, 180), vx + 86 + aw + 6, y + 64, "ui", 13, T.paper)
                T.text(I.f("Plazo: %d min", math.floor((it.show_seconds or 180) / 60)), vx + 330, y + 64, "ui", 13, T.muted, 160)
                -- plazas
                T.text(I.f("%d / %d jugadores", it.players or 0, it.max_players or 0), 740, y + 14, "ui", 16, T.paper, 190)
                T.bar(740, y + 42, 170, 9, it.players or 0, math.max(1, it.max_players or 1), T.green, nil, 1)
                T.text(it.payout == "podium" and "Reparto: podio" or "Reparto: campeón", 740, y + 60, "ui", 13, T.muted, 190)
                -- cuota y bote
                T.text("Cuota", 946, y + 12, "ui", 12, T.muted, 100)
                if (it.bet or 0) > 0 then W.gold(946, y + 28, it.bet, 20) else T.text("Gratis", 946, y + 28, "bold", 20, T.green) end
                if (it.pot or 0) > 0 then
                    T.text("Bote", 946, y + 56, "ui", 12, T.muted, 100)
                    W.gold(990, y + 54, it.pot, 15, "left", nil, T.paper)
                end
                local afford = (it.bet or 0) <= (app.data.oro or math.huge)
                local full = (it.players or 0) >= (it.max_players or 0)
                local label = it.joined and "Abrir" or (full and "Completo" or "Inscribirme")
                T.button(app, "tw_join" .. i, label, vx + vw - 150, y + 20, 134, 48,
                    (not S.busy and (it.joined or (not full and afford))) and function() joinTournament(app, it) end or nil,
                    {style = it.joined and "ghost" or "gold", size = 16, r = 8})
                if not it.joined and not afford and (it.bet or 0) > 0 then
                    T.text("Te falta oro", vx + vw - 150, y + 70, "ui", 11, T.red, 134, "center")
                end
            else
                UI.userText(UI.fit(titleOf(it, nil), "display", 22, 520), vx + 20, y + 12, "display", 22, T.gold, 520)
                T.text(Model.FORMAT_NAME[it.format] or "", vx + 20, y + 46, "ui", 15, T.paper, 400)
                local st = it.out and "Eliminado" or (STATUS_TXT[it.status] or "")
                local col = it.out and T.red or (it.status == "playing" and T.blue or T.gold)
                T.rrect(vx + 20, y + 66, T.width(st, "ui", 12) + 22, 17, 4, {.04,.03,.06}, 1)
                T.text(st, vx + 31, y + 67, "ui", 12, col)
                if (it.max_players or 0) > 0 then T.text(I.f("%d / %d jugadores", it.players or 0, it.max_players), 760, y + 30, "ui", 16, T.paper, 220) end
                T.button(app, "tw_open" .. i, "Abrir", vx + vw - 150, y + 20, 134, 48, function()
                    if it.tournament_id then openTournament(app, it.tournament_id, it.room_id) else openRoom(app, it.room_id) end
                end, {style = "gold", size = 17, r = 8})
            end
            clampHits(app, n0 + 1, vx, vy, vx + vw, vy + vh)
        end
    end
    g.setScissor()
    Ls.bar(app, S.hubScroll, px + pw - 30, vy, vh)
end

-- Crear ---------------------------------------------------------------------------------------------------------------
local function idxOf(list, v) for i, x in ipairs(list) do if x == v then return i end end return 1 end

local function drawCreate(app, k)
    local f = S.form
    W.header(app, "Crear torneo", "Elige el formato y las normas. Después podrás invitar y empezar cuando haya 4 jugadores o más.", "Volver",
        function() f.title.focus = false; S.view = "hub"; S.msg = nil end, 760)
    goldBox(app)
    local lx, ly, lw, lh = 40, 100, 760, 580
    T.panel(lx, ly, lw, lh, {gold = true})
    local cx, cw = lx + 26, lw - 52
    local y = ly + 18
    T.text("Nombre del torneo", cx, y, "ui", 14, T.muted)
    S.nameRect = W.field(app, f.title, "name", cx, y + 20, cw, I.tr("Opcional (hasta 24 letras)"), function() f.title.focus = true end)
    y = y + 74
    T.text("Formato", cx, y, "ui", 14, T.muted)
    local chipW = (cw - 16) / 3
    for i, fm in ipairs(Model.FORMATS) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        W.chip(app, "tw_f" .. i, Model.FORMAT_NAME[fm], cx + col * (chipW + 8), y + 20 + row * 46, chipW, 40, f.format == fm,
            function() f.format = fm end, {size = 14})
    end
    y = y + 20 + 92 + 12
    -- sembrado y mejor de
    local half = (cw - 24) / 2
    T.text("Sembrado", cx, y, "ui", 14, T.muted)
    for i, sd in ipairs({"random", "rating"}) do
        W.chip(app, "tw_s" .. i, SEEDING_NAME[sd], cx + (i - 1) * (half / 2 + 4), y + 20, half / 2 - 4, 40, f.seeding == sd, function() f.seeding = sd end)
    end
    T.text("Mejor de", cx + half + 24, y, "ui", 14, T.muted)
    for i, bo in ipairs({1, 3, 5}) do
        W.chip(app, "tw_b" .. i, I.f("%d duelo" .. (bo > 1 and "s" or ""), bo), cx + half + 24 + (i - 1) * (half / 3 + 2), y + 20, half / 3 - 4, 40, f.best_of == bo,
            function() f.best_of = bo end, {size = 14})
    end
    y = y + 76
    -- plazas y cuota
    T.text("Plazas", cx, y, "ui", 14, T.muted)
    W.stepper(app, "tw_pl", cx, y + 20, half, I.f("%d jugadores", f.players),
        function() f.players = math.max(PLAYERS_MIN, f.players - 1) end, function() f.players = math.min(PLAYERS_MAX, f.players + 1) end,
        {noMinus = f.players <= PLAYERS_MIN, noPlus = f.players >= PLAYERS_MAX})
    T.text("Cuota de inscripción", cx + half + 24, y, "ui", 14, T.muted)
    local bi = idxOf(BETS, f.bet)
    W.stepper(app, "tw_bet", cx + half + 24, y + 20, half, f.bet == 0 and I.tr("Gratis") or tostring(f.bet),
        function() f.bet = BETS[math.max(1, bi - 1)] end, function() f.bet = BETS[math.min(#BETS, bi + 1)] end,
        {noMinus = bi <= 1, noPlus = bi >= #BETS, coin = f.bet > 0})
    y = y + 76
    -- reparto y plazo
    T.text("Reparto del bote", cx, y, "ui", 14, T.muted)
    for i, po in ipairs({"winner", "podium"}) do
        W.chip(app, "tw_po" .. i, po == "winner" and "Campeón" or "Podio", cx + (i - 1) * (half / 2 + 4), y + 20, half / 2 - 4, 40, f.payout == po,
            function() f.payout = po end)
    end
    T.text("Plazo para presentarse", cx + half + 24, y, "ui", 14, T.muted)
    local si = idxOf(SHOW, f.show)
    W.stepper(app, "tw_sh", cx + half + 24, y + 20, half, I.f("%d min", math.floor(f.show / 60)),
        function() f.show = SHOW[math.max(1, si - 1)] end, function() f.show = SHOW[math.min(#SHOW, si + 1)] end,
        {noMinus = si <= 1, noPlus = si >= #SHOW})
    y = y + 76
    W.switch(app, "tw_pub", cx + 4, y + 28, f.public, function() f.public = not f.public end,
        f.public and "Público: aparece en la lista" or "Privado: solo con el código", 280)
    T.text("Faltas para quedar fuera", cx + half + 24, y, "ui", 14, T.muted)
    W.stepper(app, "tw_fo", cx + half + 24, y + 20, half, tostring(f.forfeits),
        function() f.forfeits = math.max(1, f.forfeits - 1) end, function() f.forfeits = math.min(5, f.forfeits + 1) end,
        {noMinus = f.forfeits <= 1, noPlus = f.forfeits >= 5})

    -- resumen
    local rx, ry, rw, rh = 820, 100, 420, 580
    T.panel(rx, ry, rw, rh, {gold = true})
    local ix, iw = rx + 24, rw - 48
    T.text(Model.FORMAT_NAME[f.format], ix, ry + 20, "display", 26, T.gold, iw)
    T.text(Model.FORMAT_DESC[f.format], ix, ry + 58, "body", 15, T.paper, iw)
    local est = Model.estimate(f.format, f.players)
    local yy = ry + 172
    T.divider(ix, yy - 12, iw)
    local function stat(label, value, gold)
        T.text(label, ix, yy, "ui", 15, T.muted, 220)
        if gold then W.gold(ix, yy - 2, value, 18, "right", iw)
        else T.text(value, ix, yy - 1, "bold", 17, T.paper, iw, "right") end
        yy = yy + 28
    end
    stat("Jugadores", tostring(f.players))
    stat("Partidas del torneo", tostring(math.floor(est.matches)))
    stat("Rondas", tostring(est.rounds))
    stat("Cada jugador juega", est.perMin == est.perMax and tostring(est.perMin) or I.f("%d a %d", est.perMin, est.perMax))
    stat("Cuota por jugador", f.bet == 0 and I.tr("Gratis") or tostring(f.bet), f.bet > 0)
    local pot = f.bet * f.players
    stat("Bote con el cupo lleno", pot > 0 and tostring(pot) or "-", pot > 0)
    T.divider(ix, yy + 2, iw)
    yy = yy + 16
    if pot > 0 then
        local shares = Model.payout({{user_id = "a", place = 1}, {user_id = "b", place = 2}, {user_id = "c", place = 3}},
            f.payout == "podium" and "podium" or "winner", pot)
        for i, s in ipairs(shares) do
            T.text(i .. ".º", ix, yy, "ui", 15, T.muted, 60)
            W.gold(ix, yy - 2, s.gold, 17, "right", iw)
            yy = yy + 26
        end
    else
        T.text("Sin cuota: se juega por la gloria.", ix, yy, "ui", 15, T.muted, iw)
    end
    -- mensaje y botón
    if S.msg then T.text(S.msg, ix, ry + rh - 124, "ui", 15, T.red, iw, "center") end
    T.button(app, "tw_create", S.busy == "create" and "Creando..." or "Crear torneo", ix, ry + rh - 90, iw, 60,
        (not S.busy) and function() createTournament(app) end or nil, {style = "gold", size = 24, font = "display", pulse = not S.busy})
end

-- Sala de inscripción ---------------------------------------------------------------------------------------------------
local function infoRow(label, value, y, x, w)
    T.text(label, x, y, "ui", 15, T.muted, 160)
    T.text(value, x + 150, y - 1, "bold", 16, T.paper, w - 150, "right")
end

local function drawRoom(app, k)
    local rs, cfg = S.rs, S.cfg or {}
    local room = rs.room
    local me = myUid()
    local rules = room.rules or {}
    local members = rs.members or {}
    local host = room.host == me
    local hostName
    for _, m in ipairs(members) do if m.user_id == room.host then hostName = m.display_name ~= "" and m.display_name or m.username end end
    W.header(app, titleOf(cfg, hostName), I.f("%d / %d jugadores inscritos", #members, room.max_players or 0), "Volver",
        function() toHub(app) end, 700, true)
    goldBox(app)
    -- jugadores
    local px, py, pw, ph = 40, 100, 780, 580
    T.panel(px, py, pw, ph, {gold = true})
    T.text("Inscritos", px + 24, py + 16, "display", 22, T.gold, 300)
    local bad = Ld.problem(app, {mine = true}) ~= nil
    T.button(app, "tw_deck", "Elegir mazo", px + pw - 24 - 186, py + 12, 186, 36, function() Ld.open(app) end,
        {style = bad and "danger" or "normal", icon = "deck", size = 16, pulse = bad})
    local vx, vy, vw, vh = px + 20, py + 56, pw - 56, ph - 72
    local cols, cw, chh, gap = 3, 232, 56, 12
    local rowsN = math.ceil(#members / cols)
    Ls.update(app, S.memberScroll, rowsN * (chh + gap), vh, app.dt)
    U.scissorVirtual(vx - 4, vy - 4, vw + 8, vh + 8)
    for i, m in ipairs(members) do
        local x = vx + ((i - 1) % cols) * (cw + gap)
        local y = vy + math.floor((i - 1) / cols) * (chh + gap) - S.memberScroll.y
        if y + chh > vy - 6 and y < vy + vh + 6 then
            local mine = m.user_id == me
            T.rrect(x - 1, y - 1, cw + 2, chh + 2, 8, mine and T.goldDk or {.36,.28,.44}, 1)
            T.rrect(x, y, cw, chh, 7, mine and {.13,.10,.12} or {.115,.085,.16}, 1)
            D.portrait(app, m, x + 10, y + 8, 40, 1, mine)
            local nm = m.display_name ~= "" and m.display_name or m.username
            local chipW = Ld.chipWidth(app, m, mine, true)
            if chipW > 0 then
                Ld.chip(app, m, x + cw - chipW - 8, y + 9, 38, {mine = mine, compact = true, clip = {x = vx, y = vy, w = vw, h = vh},
                    onClick = mine and function() Ld.open(app) end or nil})
            end
            local nameW = cw - 70 - (m.is_host and 22 or 0) - (chipW > 0 and chipW + 8 or 0)
            UI.userText(UI.fit(nm, "ui", 15, nameW), x + 60, y + 10, "ui", 15, mine and T.gold or T.paper)
            if m.is_host then T.icon("crown", x + 60 + math.min(nameW, UI.userWidth and UI.userWidth(nm, "ui", 15) or nameW) + 12, y + 18, 8, T.gold) end
            local ready = m.ready or m.is_host
            T.text(ready and "LISTO" or "ESPERANDO", x + 60, y + 32, "ui", 11, ready and T.green or T.faint, cw - 70)
        end
    end
    g.setScissor()
    Ls.bar(app, S.memberScroll, px + pw - 30, vy, vh)
    if #members < PLAYERS_MIN then
        T.text(I.f("Faltan %d jugadores para empezar.", PLAYERS_MIN - #members), vx, py + ph - 40, "ui", 14, T.muted, vw, "center")
    end
    -- datos
    local rx, ry, rw, rh = 840, 100, 400, 580
    T.panel(rx, ry, rw, rh, {gold = true})
    local ix, iw = rx + 24, rw - 48
    T.text(Model.FORMAT_NAME[rules.format] or "", ix, ry + 18, "display", 24, T.gold, iw)
    local yy = ry + 62
    infoRow("Sembrado", SEEDING_NAME[rules.seeding] or "-", yy, ix, iw); yy = yy + 28
    infoRow("Mejor de", tostring(rules.best_of or 1), yy, ix, iw); yy = yy + 28
    infoRow("Plazo", I.f("%d min", math.floor((cfg.show_seconds or 180) / 60)), yy, ix, iw); yy = yy + 28
    infoRow("Reparto", cfg.payout == "podium" and I.tr("Podio") or I.tr("Campeón"), yy, ix, iw); yy = yy + 28
    T.text("Cuota", ix, yy, "ui", 15, T.muted, 160)
    if (room.bet or 0) > 0 then W.gold(ix, yy - 2, room.bet, 17, "right", iw) else T.text("Gratis", ix, yy - 1, "bold", 16, T.green, iw, "right") end
    yy = yy + 28
    T.text("Bote actual", ix, yy, "ui", 15, T.muted, 160)
    W.gold(ix, yy - 2, (room.bet or 0) * #members, 17, "right", iw, T.paper); yy = yy + 40
    T.divider(ix, yy - 14, iw)
    -- código para invitar
    if room.code then
        T.text("Código para invitar", ix, yy, "ui", 14, T.muted, iw, "center")
        T.spaced(room.code, ix, yy + 22, "display", 34, T.gold, iw, "center", .3)
        T.button(app, "tw_copy", "Copiar código", ix + 90, yy + 70, iw - 180, 36, function()
            pcall(love.system.setClipboardText, room.code); say(app, "Código copiado.", T.gold)
        end, {style = "ghost", size = 14, r = 7})
    end
    -- botones
    local by = ry + rh - 24
    if host then
        W.switch(app, "tw_kick", ix + 4, by - 190, S.kickUnready, function() S.kickUnready = not S.kickUnready end,
            "Quitar a los que no estén listos", iw - 70)
        if S.msg then T.text(S.msg, ix, by - 150, "ui", 14, T.red, iw, "center") end
        local ok = #members >= PLAYERS_MIN and not S.busy
        T.button(app, "tw_start", S.busy == "start" and "Empezando..." or "Empezar torneo", ix, by - 114, iw, 60, ok and function() startTournament(app) end or nil,
            {style = "gold", size = 24, font = "display", pulse = ok})
        T.button(app, "tw_leave", "Salir del torneo", ix, by - 44, iw, 44, function() leaveRoom(app) end,
            {style = "danger", size = 15, disabled = S.busy ~= nil, r = 8})
    else
        local mm
        for _, m in ipairs(members) do if m.user_id == me then mm = m end end
        local ready = mm and mm.ready
        T.text("El anfitrión empieza el torneo cuando haya jugadores suficientes.", ix, by - 150, "ui", 14, T.muted, iw, "center")
        T.button(app, "tw_ready", ready and "Ya no estoy listo" or "Estoy listo", ix, by - 114, iw, 60, (not S.busy) and function() setReady(app, not ready) end or nil,
            {style = ready and "ghost" or "green", size = 22, font = "display", pulse = not ready})
        T.button(app, "tw_leave", "Salir del torneo", ix, by - 44, iw, 44, function() leaveRoom(app) end,
            {style = "danger", size = 15, disabled = S.busy ~= nil, r = 8})
    end
end

-- Cuadro en vivo -------------------------------------------------------------------------------------------------------
local function serverNow() return now() + S.timeOff end

-- «Cancelar» de las esperas del torneo (rival o siguiente ronda): retirarse, con confirmación.
withdraw = function(app)
    local tid = S.tid
    if not tid then return end
    WS.confirm(app, {title = "¿Retirarte del torneo?",
        text = "Pierdes tu partida de ahora y todas las que te queden. El torneo sigue sin ti.",
        yes = "Retirarme", no = "Seguir en el torneo", onYes = function()
            Api.tournament_withdraw(tid, function(ok, data, err)
                if not ok then say(app, errText(err, "No se pudo salir."), T.red); return end
                toHub(app)
            end)
        end})
end

-- Tarjeta «mi partida» de la cabecera.
local function drawMyCard(app, b, state)
    local x, y, w, h = 520, 12, 570, 76
    local my = S.my
    local pulse = (math.sin(app.t * 4) * .5 + .5)
    if state == "playing" and my and my.match_id then
        T.rrect(x - 3, y - 3, w + 6, h + 6, 11, T.gold, .25 + .35 * pulse)
        T.panel(x, y, w, h, {r = 10, border = T.gold, fill = {.12,.085,.05}})
        T.text("¡Te toca!", x + 18, y + 8, "display", 24, T.gold, 190)
        local opp = my.opponent and S.dv and S.dv.players[my.opponent]
        if opp then
            T.text("Rival", x + 18, y + 44, "ui", 13, T.muted, 50)
            UI.userText(UI.fit(Model.nameOf(S.dv.players, my.opponent), "ui", 15, 130), x + 56, y + 43, "ui", 15, T.paper)
            PV.hit(app, opp, x + 52, y + 40, 140, 22)
        end
        local line
        local col = T.paper
        if my.checked_in then line, col = nil, T.muted
        else
            local by = Model.parseTime(my.show_by)
            if by then
                local left = by - serverNow()
                if left > 0 then line = I.f("Preséntate en %s", W.clock(left)); col = left < 30 and T.red or T.paper
                else line, col = "Plazo agotado: se decide en breve.", T.red end
            else line = "Entra cuanto antes." end
        end
        if line then T.text(line, x + 200, y + 10, "ui", 14, col, 190, "left")
        else
            WS.block(app, {x = x + 290, y = y + 8, compact = true, text = "Esperando a tu rival", logo = WS.logo("tournament"),
                secs = WS.elapsed(app, "tw_rival"), maxw = 186, size = 14, onCancel = function() withdraw(app) end,
                cancelBelow = true, cancelId = "tw_cancel"})
        end
        T.button(app, "tw_enter", "Entrar a mi partida", x + w - 188, y + 13, 172, 50, function() enterMyMatch(app) end,
            {style = "gold", size = 16, r = 9, pulse = true, disabled = S.entering})
        return
    end
    T.panel(x, y, w, h, {r = 10, fill = {.08,.06,.11}})
    if state == "champion" then
        T.text("¡Eres el campeón!", x + 18, y + 20, "display", 26, T.gold, w - 36, "center")
    elseif state == "waiting" or state == "idle" then
        T.text("Sigues en el torneo", x + 18, y + 12, "display", 22, T.paper, w - 36, "center")
        WS.block(app, {x = x + w / 2, y = y + 44, compact = true, text = "Esperando la siguiente ronda", logo = WS.logo("tournament"),
            secs = WS.elapsed(app, "tw_round"), maxw = w - 36, size = 14, onCancel = function() withdraw(app) end, cancelId = "tw_cancel"})
    elseif state == "out" then
        T.text("Has quedado fuera", x + 18, y + 12, "display", 22, T.red, w - 36, "center")
        local place
        for _, p in ipairs(b.placements or {}) do if p.user_id == myUid() then place = p.place end end
        T.text(place and I.f("Terminas en el puesto %d.", place) or "Puedes seguir viendo el cuadro.", x + 18, y + 44, "ui", 14, T.muted, w - 36, "center")
    else
        T.text("Estás viendo el torneo", x + 18, y + 20, "display", 22, T.muted, w - 36, "center")
    end
end

-- Franja de controles bajo el cuadro (no tapa nada del cuadro): zoom, encajar, ir a mi partida y ayuda de ratón.
local function overlayButtons(app)
    local r = S.rect
    local y = 644
    local x = r.x + r.w
    local function btn(id, label, w, fn)
        x = x - w
        T.button(app, id, label, x, y, w, 34, fn, {style = "ghost", size = 14, r = 7})
        x = x - 8
    end
    btn("tw_mine", "Mi partida", 120, function() D.focusMine(S.dv) end)
    btn("tw_fit", "Encajar", 100, function() D.fit(S.dv) end)
    btn("tw_zp", "+", 44, function() D.zoomBy(S.dv, 1.3) end)
    btn("tw_zm", "-", 44, function() D.zoomBy(S.dv, 1 / 1.3) end)
    T.text(string.format("%d%%", math.floor(S.dv.cam.z * 100 + .5)), r.x + 4, y + 8, "bold", 15, T.muted, 56, "left")
    T.text("Rueda: zoom  ·  Arrastrar: mover  ·  Clic en una partida: acercar", r.x + 64, y + 9, "ui", 13, T.faint, 560, "left")
end

local function drawBody(app, b)
    local t = S.t
    local r = S.rect
    local sub = S.sub
    local ctx = {players = S.dv.players, me = myUid()}
    -- zona visible de las listas: fuera de ella no se pulsa a nadie (online/tourney_lists.lua abre su ficha)
    ctx.clip = {x = r.x + 16, y = r.y + 12, w = r.w - 52, h = (680 - r.y) - 24}
    if sub == "bracket" or sub == "ko" then
        if sub == "ko" and not S.dv.layout then
            T.panel(r.x, r.y, r.w, r.h, {r = 10})
            T.text("La eliminatoria empezará cuando terminen los grupos.", r.x, r.y + r.h / 2 - 12, "ui", 20, T.muted, r.w, "center")
            return
        end
        D.draw(S.dv, app)
        overlayButtons(app)
        if S.dv.hover and not app.modal and not S.dv.drag then D.drawTip(S.dv, app, S.dv.hover) end
        return
    end
    r = {x = r.x, y = r.y, w = r.w, h = 680 - r.y}
    T.panel(r.x, r.y, r.w, r.h, {r = 10})
    local view = {x = r.x + 20, y = r.y + 16, w = r.w - 60, h = r.h - 32}
    if sub == "table" then
        local tabs = Model.tables(b)
        if #tabs == 0 then T.text("La clasificación aparecerá cuando empiece el torneo.", r.x, r.y + r.h / 2 - 12, "ui", 20, T.muted, r.w, "center"); return end
        local rows = tabs[1].rows
        Ls.update(app, S.listScroll, Ls.tableHeight(#rows) + 8, view.h, app.dt)
        U.scissorVirtual(view.x - 4, view.y - 4, view.w + 8, view.h + 8)
        local tw = math.min(view.w, 1000)
        -- (sin transformaciones: así las zonas pulsables de cada fila están donde se ven)
        Ls.drawTable(app, ctx, rows, view.x + (view.w - tw) / 2, view.y - S.listScroll.y, tw, {swiss = b.format == "swiss"})
        g.setScissor()
        Ls.bar(app, S.listScroll, r.x + r.w - 32, view.y, view.h)
    elseif sub == "groups" then
        local tabs = Model.tables(b)
        if #tabs == 0 then T.text("Los grupos aparecerán cuando empiece el torneo.", r.x, r.y + r.h / 2 - 12, "ui", 20, T.muted, r.w, "center"); return end
        U.scissorVirtual(view.x - 4, view.y - 4, view.w + 8, view.h + 8)
        local content = Ls.drawGroups(app, ctx, tabs, view.x, view.y, view.w, S.listScroll)
        g.setScissor()
        Ls.update(app, S.listScroll, content, view.h, app.dt)
        Ls.bar(app, S.listScroll, r.x + r.w - 32, view.y, view.h)
    elseif sub == "rounds" then
        local rounds = Ls.roundsFor(b)
        local content = Ls.drawRounds(app, ctx, rounds, S.roundState, view.x, view.y, view.w, view.h, S.listScroll)
    end
end

local function drawPlay(app, k)
    local t = S.t
    if not t or not S.dv or not S.dv.display then
        W.header(app, "Torneo", nil, "Volver", function() toHub(app) end)
        T.text(S.netErr and "No hay conexión con el servidor. Reintentando..." or "Abriendo el torneo...", 0, 340, "ui", 22, S.netErr and T.red or T.muted, 1280, "center")
        return
    end
    local b = S.dv.display
    local cfg = S.cfg or {}
    local host
    for _, p in ipairs(t.players or {}) do if p.user_id == (t.room and t.room.host) then host = p end end
    local hostName = host and (host.display_name ~= "" and host.display_name or host.username)
    local sub = string.format("%s · %s", I.f("%d jugadores", #(b.players or {})), I.tr(Model.FORMAT_NAME[t.tournament.format] or ""))
    W.header(app, titleOf(cfg, hostName), nil, "Volver", function() toHub(app) end, 470, true)
    T.text(sub, 42, 62, "ui", 15, T.muted, 470)
    if #tabsFor(t.tournament.format) == 1 and (t.escrow_total or 0) > 0 then
        local sw = T.width(sub, "ui", 15)
        T.text("· Bote", 42 + sw + 6, 62, "ui", 15, T.muted)
        W.gold(42 + sw + 6 + T.width("· Bote", "ui", 15) + 8, 60, t.escrow_total, 16, "left")
    end
    local state = Model.playerState(b, myUid())
    drawMyCard(app, b, state)
    -- pestañas
    local tabs = tabsFor(t.tournament.format)
    if #tabs > 1 then
        for i, tb in ipairs(tabs) do
            T.button(app, "tw_sub" .. i, tb[2], 40 + (i - 1) * 168, 100, 160, 34, function() selectTab(app, tb[1]) end,
                {style = S.sub == tb[1] and "gold" or "ghost", size = 15, selected = S.sub == tb[1], r = 7})
        end
        -- ronda y premio, a la derecha de las pestañas
        local pot = (t.escrow_total or 0)
        local x = 1240
        if pot > 0 then
            local tw = T.width(tostring(pot), "bold", 17) + 24
            x = x - tw
            W.gold(x, 106, pot, 17, "left")
            T.text("Bote", x - 56, 108, "ui", 14, T.muted, 50, "right")
        end
    end
    if b.format == "swiss" or b.format == "round_robin" then
        local rounds = Ls.roundsFor(b)
        if #rounds > 0 then
            local total = b.swiss_total or #rounds
            T.text(I.f("Ronda %d de %d", math.min(#rounds, Ls.currentRound(rounds)), total), 640, 108, "ui", 15, T.muted, 300, "left")
        end
    end
    drawBody(app, b)
end

function S.draw(app)
    S.app = app
    B.draw(app, "menu", .25)
    local k = app.data.options.motion and ease((app.t - (S.t0 or app.t)) / .35) or 1
    S.t0 = S.t0 or app.t
    if not Api.available() then
        W.header(app, "Torneos", nil, "Volver", function() leaveScene(app) end)
        T.panel(280, 240, 720, 200, {gold = true})
        T.text("Necesitas una sesión iniciada para entrar en torneos.", 300, 300, "display", 26, T.gold, 680, "center")
        T.text("Inicia sesión desde el menú online y vuelve aquí.", 300, 372, "ui", 17, T.muted, 680, "center")
        return
    end
    local view = S.view
    if view == "hub" then drawHub(app, k)
    elseif view == "create" then drawCreate(app, k)
    elseif view == "room" and S.rs then drawRoom(app, k)
    elseif view == "play" then drawPlay(app, k)
    else
        W.header(app, "Torneos", nil, "Volver", function() toHub(app) end)
        T.text("Abriendo...", 0, 340, "ui", 22, T.muted, 1280, "center")
    end
    FA.draw(app)
end

-- Entrada del usuario ------------------------------------------------------------------------------------------------------
function S.mousepressed(app, x, y, b)
    if S.view == "create" and S.form.title.focus and S.nameRect and not T.inside(S.nameRect.x, S.nameRect.y, S.nameRect.w, S.nameRect.h, x, y) then
        S.form.title.focus = false
        pcall(love.keyboard.setKeyRepeat, false)
    end
    if S.view == "play" and S.dv and (S.sub == "bracket" or S.sub == "ko") then return D.mousepressed(S.dv, app, x, y, b) end
    return false
end

function S.mousereleased(app, x, y, b)
    if S.view == "play" and S.dv then D.mousereleased(S.dv, app, x, y, b) end
end

function S.wheelmoved(app, dx, dy)
    if S.view == "hub" then Ls.wheel(S.hubScroll, dy)
    elseif S.view == "room" then Ls.wheel(S.memberScroll, dy)
    elseif S.view == "play" and S.dv then
        if S.sub == "bracket" or S.sub == "ko" then D.wheel(S.dv, app, dy) else Ls.wheel(S.listScroll, dy) end
    end
end

function S.textinput(app, text)
    if S.view == "create" and S.form.title.focus then W.typeInto(S.form.title, text, 24) end
end

function S.keypressed(app, key)
    if S.view == "create" and S.form.title.focus then
        if key == "backspace" then W.backspace(S.form.title)
        elseif key == "return" or key == "kpenter" or key == "escape" or key == "tab" then S.form.title.focus = false
        elseif key == "v" and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
            local ok, clip = pcall(love.system.getClipboardText)
            if ok and clip then W.typeInto(S.form.title, (clip:gsub("[\r\n]+", "")), 24) end
        end
        return true
    end
    if key == "escape" then
        if S.view == "hub" then leaveScene(app)
        elseif S.view == "create" then S.view = "hub"
        else toHub(app) end
        return true
    end
    if S.view == "play" and S.dv and (S.sub == "bracket" or S.sub == "ko") then return D.key(S.dv, key) end
    return false
end

return S
