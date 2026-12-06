-- Partida de relevos por equipos (modo `relay`, mínimo 4 jugadores).
--
-- Dos equipos y una mesa de duelo 1 contra 1 por pareja. Tras cada ronda las mesas rotan y cada jugador continúa
-- la partida que dejó su compañero (hereda tablero, mano, maná, vida, mazo y póker de esa silla).
--
-- Pantallas:
--   * tu mesa a pantalla completa (relay_table.lua: el aspecto y los controles del combate);
--   * vista general: todas las mesas en pequeño con su estado, el banquillo y la animación de rotación
--     (relay_overview.lua);
--   * marcador de equipos según la condición de victoria (relay_hud.lua);
--   * aviso «heredas esta partida» y pantalla de resultado.
--
-- Llegada: app:go("relay", {room_id = ..., match_id = ..., room = <room_state opcional>, back = "online_menu"}).
-- Todo el trato con el servidor pasa por relay_client.lua (api.lua); aquí nada decide resultados.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local X = require("ui.fx")
local Api = require("online.api")
local Auth = require("online.auth")
local UI = require("online.ui")
local Presence = require("online.presence")
local Client = require("online.relay_client")
local H = require("online.relay_hud")
local O = require("online.relay_overview")
local TB = require("online.relay_table")
local g = love.graphics

local S = {}
local st

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

local REASON = {
    team_hp = "Más vida total del equipo al caer la última mesa",
    round_cap = "Se acabaron las rondas: decide la vida",
    rounds = "Más rondas ganadas",
    rounds_clinched = "Rondas aseguradas antes de tiempo",
    rounds_tiebreak_hp = "Empate a rondas: decide la vida",
    last_table = "Ganó la última mesa en pie",
}

-- ---------------------------------------------------------------------------------------------
-- Entrada y salida
-- ---------------------------------------------------------------------------------------------
function S.enter(app, args)
    args = args or {}
    st = {
        args = args, back = args.back or "online_menu", room_id = args.room_id, room = args.room, match_id = args.match_id,
        t0 = app.t, mode = nil, manual = false, modeT = app.t, round = nil, ppl = {}, tb = TB.new(app), ov = O.new(app),
        view = nil, viewSeq = 0, noticeAt = nil, inherit = nil, result = nil, resultAt = nil, left = false, fetching = false,
        retry = 0, lastKey = nil, bet = 0,
    }
    -- la sala previa pasa {mode, room, members, state, match_id, room_id, back}; state = lo que devuelve room_state
    local members = args.members or (args.state and args.state.members)
    if members then st.ppl = H.people(members) end
    local room = args.room or (args.state and args.state.room) or {}
    st.bet = room.bet or 0
    st.room_id = st.room_id or room.id
    st.match_id = st.match_id or (args.state and (args.state.match_id or args.state.my_match_id))
    st.client = args.client or Client.new(app, {match_id = st.match_id})
    st.ov.remaining = function(i) return st.client:remaining(i) end
    pcall(function() Presence.set("match", "En una partida de relevos", st.room_id) end)
    if not args.client and (not members or not st.match_id) then S.fetchRoom(app) end
end

function S.leave(app)
    pcall(Presence.clear)
    pcall(function() require("online.sync").pullSoon(1) end)
    app:go(st.back)
end

-- Nombres y fotos de los jugadores (room_state) y la partida si aún no se conocía.
function S.fetchRoom(app)
    if not st.room_id or st.fetching then return end
    st.fetching = true
    Api.room_state(st.room_id, function(ok, data)
        st.fetching = false
        if ok and type(data) == "table" then
            if data.members then st.ppl = H.people(data.members) end
            st.bet = (data.room and data.room.bet) or st.bet
            local mid = st.match_id or data.my_match_id or data.match_id
            if mid and not st.client.match_id then st.client.match_id = mid; st.match_id = mid end
            st.roomOk = true
        else
            st.retry = st.retry + 1
        end
    end)
end

-- ---------------------------------------------------------------------------------------------
-- Vista nueva del servidor
-- ---------------------------------------------------------------------------------------------
local function myTable(view) return view.my and view.my.table or nil end

local function chooseMode(app, view)
    if view.over then return "overview" end
    if not view.my then return "overview" end
    if view.my.frozen then return "overview" end
    return "table"
end

local function setMode(app, mode)
    if st.mode == mode then return end
    st.mode, st.modeT = mode, app.t
end

function S.onView(app, view)
    local prevView = st.view
    local prevRound = st.round
    local prevKey = st.lastKey
    local my = view.my
    local key = my and (tostring(my.table) .. my.side .. view.round) or "none" .. view.round
    st.view = view
    for _, t in ipairs(view.tables) do for _, sd in ipairs({"p", "e"}) do
        for _, u in ipairs(t[sd].lanes or {}) do if type(u) == "table" then u.kw = u.kw or {} end end
    end end
    if my then for _, sd in ipairs({"p", "e"}) do
        for l = 1, 4 do local u = my.view.sides[sd].lanes[l]; if type(u) == "table" then u.kw = u.kw or {} end end
    end end
    -- cambio de silla o de ronda: empieza de cero con la mesa que heredas
    if key ~= prevKey then
        TB.reset(st.tb, app)
        st.lastKey = key
    end
    if prevRound == nil then
        st.round = view.round
        st.mode = chooseMode(app, view)
        st.modeT = app.t - 1
    elseif view.round > prevRound then
        -- ¡rotación! se pasa a la vista general y las mesas giran
        st.round = view.round
        st.manual = false
        local sub = "Ronda " .. view.round
        if prevView and view.win == "rounds" then
            for ti = 1, 2 do
                if view.teams[ti].rounds_won > (prevView.teams[ti].rounds_won or 0) then
                    sub = sub .. " · Punto para " .. H.teamName(view, ti)
                end
            end
        end
        if O.startRotation(st.ov, app, view, sub) then setMode(app, "overview"); st.rotWait = true
        else st.mode = chooseMode(app, view) end
        if my and my.inherited then st.inherit = {from = my.inherited.from_user, at = nil, round = view.round, table = my.table} end
    elseif not st.rotWait and not st.manual then
        setMode(app, chooseMode(app, view))
    end
    if view.over and not st.result then
        st.result = view.result or {}
        st.resultAt = app.t
        setMode(app, "overview")
        local winner = view.winner_team
        if winner ~= 0 and view.team == winner then
            X.confetti(st.ov.fx, 90, 200, 1080, -20)
            pcall(function() app:play("win") end)
        end
    end
end

-- eventos de la partida (no de una mesa concreta) aunque lleven `table`
local PUBLIC = {table_closed = true, table_done = true, rotate = true, round_end = true, round_start = true, match_end = true, relay_start = true}

local function relayEvent(app, ev)
    local k, d = ev.kind, ev.data or {}
    local view = st.view
    if k == "table_closed" and view and not st.rotWait and not st.ov.rot then
        local fx = st.mode == "table" and st.tb.fx or st.ov.fx
        local tm = d.table ~= nil and (d.table + 1) or "?"
        if fx then X.banner(fx, "Mesa " .. tm, "Esta mesa ha caído", T.red, 1.3) end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Actualización
-- ---------------------------------------------------------------------------------------------
function S.update(app, dt)
    local c = st.client
    if c.update then c:update(dt) end
    if not c.match_id and st.room_id and not st.fetching then
        st.retryT = (st.retryT or 0) + dt
        if st.retryT > 3 then st.retryT = 0; S.fetchRoom(app) end
    end
    if c.viewSeq ~= st.viewSeq and c.view then
        st.viewSeq = c.viewSeq
        S.onView(app, c.view)
    end
    local view = st.view
    -- eventos
    local evs = c.drain and c:drain() or {}
    if view then
        local mine = myTable(view)
        for _, ev in ipairs(evs) do
            local d = ev.data or {}
            if PUBLIC[ev.kind] then
                relayEvent(app, {kind = ev.kind, data = d})
            elseif d.table ~= nil and mine ~= nil and d.table == mine then
                st.tb.queue[#st.tb.queue + 1] = {kind = ev.kind, data = d}
            end
        end
    end
    -- animaciones
    local rotDone = O.update(st.ov, app, dt)
    if rotDone and view then
        st.rotWait = false
        local mode = chooseMode(app, view)
        setMode(app, mode)
        if mode == "table" and st.inherit then st.inherit.at = app.t end
    end
    if view and view.my and st.mode == "table" then
        TB.update(st.tb, app, dt, {view = view, my = view.my, ppl = st.ppl, client = c})
    end
    -- la notificación de herencia se enciende al ver la mesa
    if st.inherit and not st.inherit.at and st.mode == "table" and not st.ov.rot then st.inherit.at = app.t end
end

-- ---------------------------------------------------------------------------------------------
-- Dibujo
-- ---------------------------------------------------------------------------------------------
local function leaveButton(app)
    T.button(app, "rl_leave", "Continuar", T.W / 2 - 130, 520, 260, 58, function() S.leave(app) end, {style = "gold", size = 21})
end

local function drawResult(app, view)
    local k = ease((app.t - st.resultAt) / .5)
    if not st.resultDone then st.resultDone = true end
    T.fill({.02,.01,.03}, .62 * k)
    local winner = view.winner_team
    local mineTeam = view.team
    local win = winner ~= 0 and winner == mineTeam
    local draw = winner == 0
    local col = draw and T.paper or (win and T.gold or T.red)
    T.glow(T.W / 2, 250, 380, col, .28 * k)
    local pw, ph = 700, 470
    local px, py = (T.W - pw) / 2, 150 - (1 - k) * 24
    T.panel(px, py, pw, ph, {gold = true, alpha = .97 * k})
    T.shadowText(draw and "Empate" or (win and "Victoria" or "Derrota"), px, py + 24, "display", 72, col, pw, "center", k)
    if not draw then
        T.text("Gana el equipo", px, py + 112, "ui", 17, T.muted, pw, "center", k)
        H.teamLabel(view, winner, px, py + 134, pw, "display", 34)
        local names = {}
        for _, m in ipairs(view.teams[winner].members or {}) do names[#names + 1] = H.name(st.ppl, m.user_id) end
        UI.userText(UI.fit(table.concat(names, ", "), "ui", 15, pw - 80), px + 40, py + 178, "ui", 15, T.muted, pw - 80, "center", k)
    else
        T.text("Ningún equipo se impone. Las apuestas se devuelven.", px + 40, py + 120, "ui", 17, T.muted, pw - 80, "center", k)
    end
    local reason = REASON[(view.result and view.result.reason) or ""] or ""
    if reason ~= "" then T.text(reason, px + 40, py + 210, "ui", 17, T.paper, pw - 80, "center", k) end
    -- marcador final
    local t1, t2 = view.teams[1], view.teams[2]
    local line = (view.win == "rounds") and ("Rondas  " .. t1.rounds_won .. "  -  " .. t2.rounds_won) or ("Vida  " .. t1.hp .. "  -  " .. t2.hp)
    T.text(line, px + 40, py + 244, "num", 22, T.gold, pw - 80, "center", k)
    -- apuesta
    local bet = st.bet or 0
    if bet > 0 then
        local delta = draw and 0 or (win and bet or -bet)
        local txt = draw and "Apuesta devuelta" or (win and ("Apuesta ganada: +" .. bet) or ("Apuesta perdida: -" .. bet))
        T.icon("coin", px + pw / 2 - T.width(txt, "ui", 19) / 2 - 18, py + 292, 10, T.gold)
        T.text(txt, px + 40, py + 281, "ui", 19, delta >= 0 and T.green or T.red, pw - 80, "center", k)
    end
    T.button(app, "rl_review", "Ver las mesas", px + pw / 2 - 130, py + ph - 156, 260, 44, function() st.result = nil; st.resultSeen = true end,
        {style = "ghost", size = 16})
    T.button(app, "rl_leave", "Continuar", px + pw / 2 - 130, py + ph - 96, 260, 58, function() S.leave(app) end, {style = "gold", size = 21})
end

-- Panel «Heredas esta partida»
local function drawInherit(app, view)
    local inh = st.inherit
    if not inh or not inh.at then return end
    local t = app.t - inh.at
    local dur = 5
    if t > dur then st.inherit = nil; return end
    local k = math.min(ease(t / .4), ease((dur - t) / .5))
    local pw, ph = 560, 150
    local px, py = 303, 250 - (1 - k) * 20
    T.panel(px, py, pw, ph, {gold = true, alpha = .97 * k})
    local art = H.heroArt(view.tables[(inh.table or 0) + 1] and view.tables[inh.table + 1][view.my and view.my.side or "p"].deck)
    H.portrait(st.ppl, inh.from, px + 78, py + ph / 2, 30, view.team == 2 and 2 or 1, art, k)
    T.text("Heredas esta partida", px + 150, py + 18, "display", 32, T.gold, pw - 170, "left", k)
    local lw = T.width("De ", "ui", 19)
    T.text("De ", px + 150, py + 62, "ui", 19, T.muted, lw + 4, "left", k)
    UI.userText(UI.fit(H.name(st.ppl, inh.from), "ui", 19, pw - 170 - lw), px + 150 + lw, py + 62, "ui", 19, T.paper, pw - 170 - lw, "left", k)
    T.text("Su tablero, su mano, su maná y su vida pasan a ti.", px + 150, py + 92, "ui", 14, T.muted, pw - 170, "left", k)
    T.hit(app, px, py, pw, ph, function() st.inherit = nil end)
end

local function drawConnection(app)
    local c = st.client
    if (c.fails or 0) >= 3 then
        local txt = "Sin conexión con el servidor. Reintentando..."
        local w = T.width(txt, "ui", 16) + 40
        T.panel(T.W / 2 - w / 2, 8, w, 36, {r = 8, fill = {.12,.05,.06}, border = {.6,.2,.2}})
        T.text(txt, T.W / 2 - w / 2, 15, "ui", 16, T.red, w, "center")
    end
end

-- HUD alrededor de tu mesa: ficha de la mesa, marcador, tiempo y botón de turno
local function drawTableHud(app, view)
    local my = view.my
    local v = my.view
    local me = my.side
    local tb = view.tables[my.table + 1]
    local c = st.client
    -- ficha de la mesa (izquierda)
    T.panel(20, 14, 230, 106, {r = 10, fill = {.07,.05,.10}})
    T.text("Mesa " .. (my.table + 1), 36, 20, "display", 26, T.gold, 120)
    local quota = view.round_turns or 2
    T.text("Turno " .. math.min((tb.turns[me] or 0) + 1, quota) .. " de " .. quota, 150, 28, "ui", 14, T.muted, 90, "right")
    local foe = me == "p" and "e" or "p"
    T.text("Rival", 36, 60, "ui", 13, T.faint, 78)
    UI.userText(UI.fit(H.name(st.ppl, tb[foe].user_id), "ui", 16, 118), 118, 58, "ui", 16, T.paper, 120)
    local _, hero = H.heroArt(tb[me].deck)
    T.text("Héroe", 36, 82, "ui", 13, T.faint, 78)
    T.text(hero or "", 118, 80, "ui", 15, T.paper, 124)
    -- marcador (derecha)
    H.scoreboard(app, 912, 8, 356, 96, view)
    -- botones: vista general y tiempo
    T.button(app, "rl_overview", "Ver mesas", 912, 114, 170, 42, function() st.manual = true; setMode(app, "overview") end, {style = "ghost", size = 17})
    local rem = c:remaining(my.table)
    local clockTxt = rem and H.clock(rem) or ""
    T.panel(1094, 114, 174, 42, {r = 8, fill = {.07,.05,.10}})
    T.text("Tiempo", 1108, 126, "ui", 13, T.muted, 70)
    T.text(clockTxt, 1170, 120, "num", 22, (rem and rem < 10 and my.can_act) and T.red or T.paper, 90, "right")
    -- turno
    local myTurn = my.can_act and not c:pending()
    local label = my.frozen and "Mesa en espera" or (my.can_act and "Terminar turno" or "Turno rival")
    T.button(app, "end_turn", label, 950, 170, 272, 64, myTurn and function()
        st.tb.sel = nil
        c:act({type = "end_turn"})
    end or nil, {style = "gold", size = 22, font = "display", pulse = myTurn})
    local pk = v.sides[me].poker
    if my.can_act and pk and not pk.used and (pk.handCount or 0) > 0 then
        local pul = .6 + .4 * math.sin(app.t * 5)
        T.text("Baza sin usar: el rival ganará +2 de potencia", 950, 240, "ui", 12, T.red, 272, "center", pul)
    elseif my.frozen then
        T.text("Esperando a las demás mesas", 950, 240, "ui", 12, T.muted, 272, "center")
    else
        T.text("Espacio", 950, 240, "ui", 12, T.faint, 272, "center")
    end
    -- progreso de turnos de la ronda
    T.text("Ronda " .. view.round .. " · cada silla juega " .. quota .. (quota == 1 and " turno" or " turnos"), 912, 276, "ui", 13, T.faint, 356, "center")
end

local function drawOverviewHud(app, view)
    local c = st.client
    H.scoreboard(app, 330, 14, 620, 96, view)
    -- estado propio (izquierda)
    T.panel(40, 14, 270, 96, {r = 10, fill = {.07,.05,.10}})
    T.text("Vista general", 56, 20, "display", 22, T.gold, 240)
    local msg
    if view.over then msg = "Partida terminada"
    elseif view.my and view.my.frozen then msg = "Tu mesa ya ha jugado esta ronda"
    elseif view.my then msg = "Estás en la mesa " .. (view.my.table + 1)
    else msg = "Estás en el banquillo esta ronda" end
    T.text(msg, 56, 52, "ui", 14, T.paper, 240)
    local sub
    if view.over then sub = ""
    elseif view.my and view.my.frozen then sub = "Girarán cuando acaben todas"
    elseif view.my then sub = "Pulsa tu mesa para jugar"
    else sub = "Entrarás al girar si hay sitio" end
    T.text(sub, 56, 74, "ui", 12, T.muted, 240)
    -- botón para volver a la mesa
    if view.my and not view.over then
        T.button(app, "rl_to_table", "Mi mesa", 970, 20, 250, 48, function() st.manual = true; setMode(app, "table") end,
            {style = "gold", size = 20, pulse = not view.my.frozen and not st.ov.rot})
    end
    if view.over then
        T.button(app, "rl_leave2", "Continuar", 970, 20, 250, 48, function() S.leave(app) end, {style = "gold", size = 20})
    end
end

function S.draw(app)
    local view = st.view
    local k = 1
    if st.mode then k = app.data.options.motion and ease((app.t - st.modeT) / .3) or 1 end
    local tableMode = st.mode == "table" and view and view.my
    B.draw(app, tableMode and "combat" or "menu", tableMode and .35 or .30)
    if not view then
        T.text("Preparando la partida...", 0, 320, "display", 34, T.gold, T.W, "center")
        T.text(st.client.err and "Reintentando..." or "Esperando al servidor", 0, 372, "ui", 17, T.muted, T.W, "center")
        drawConnection(app)
        return
    end
    local old = T.gAlpha
    T.gAlpha = old * k
    local ctx = {view = view, my = view.my, ppl = st.ppl, client = st.client}
    if tableMode then
        TB.draw(st.tb, app, ctx)
        drawTableHud(app, view)
    else
        O.draw(app, st.ov, view, st.ppl, function(idx) st.manual = true; setMode(app, "table") end)
        drawOverviewHud(app, view)
    end
    T.gAlpha = old
    if not st.ov.rot then drawInherit(app, view) end
    if st.result and view.over then drawResult(app, view) end
    drawConnection(app)
end

-- ---------------------------------------------------------------------------------------------
-- Entrada
-- ---------------------------------------------------------------------------------------------
function S.mousepressed(app, x, y, b)
    local view = st.view
    if not view or st.result then return false end
    if st.mode == "table" and view.my then
        return TB.mousepressed(st.tb, app, {view = view, my = view.my, ppl = st.ppl, client = st.client}, x, y, b)
    end
    return false
end

function S.mousereleased(app, x, y, b)
    local view = st.view
    if view and st.mode == "table" and view.my then
        TB.mousereleased(st.tb, app, {view = view, my = view.my, ppl = st.ppl, client = st.client}, x, y, b)
    end
end

function S.mousemoved(app, x, y)
    if st.mode == "table" then TB.mousemoved(st.tb, app, x, y) end
end

function S.keypressed(app, key)
    local view = st.view
    if not view then return false end
    if key == "tab" and not view.over and view.my then
        st.manual = true
        setMode(app, st.mode == "table" and "overview" or "table")
        return true
    end
    if st.mode == "table" and view.my and not st.result then
        return TB.keypressed(st.tb, app, {view = view, my = view.my, ppl = st.ppl, client = st.client}, key)
    end
    if (key == "return" or key == "space") and view.over then S.leave(app); return true end
    return false
end

return S
