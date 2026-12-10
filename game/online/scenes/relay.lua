-- Partida de relevos por equipos (modo `relay`, mínimo 4 jugadores).
--
-- Dos equipos y una mesa de duelo 1 contra 1 por pareja. Tras cada ronda las mesas rotan y cada jugador continúa
-- la partida que dejó su compañero (hereda tablero, mano, maná, vida, mazo y póker de esa silla).
--
-- Relevo por reloj (view.timed, norma rotate_seconds): el SERVIDOR gira a todos cada view.rot_every s aunque estés a
-- mitad de turno; aquí solo se anima. Los últimos WARN_S segundos hay cuenta atrás con pulso y sonido; al girar, tu
-- tablero se desliza fuera y entra el de tu mesa nueva mientras tu retrato viaja por la fila de mesas (sin
-- animaciones de movimiento: un fundido corto). Lo que estuvieras haciendo (arrastrar, elegir objetivo, cambiar
-- póker) se cancela al cambiar de silla; una jugada en vuelo la confirma o la descarta el servidor (relay_client.lua).
--
-- Pantallas:
--   * tu mesa a pantalla completa: es el MISMO combate del juego (scenes/combat.lua) a través de la escena de duelo
--     online (scenes/match_duel.lua) con el adaptador online/relay_duel.lua; alrededor solo cambia el panel del reloj
--     (mesa, turno de la ronda y marcador de equipos);
--   * vista general: todas las mesas en pequeño con su estado, el banquillo y la animación de rotación
--     (relay_overview.lua);
--   * marcador de equipos según la condición de victoria (relay_hud.lua);
--   * aviso «heredas esta partida» y pantalla de resultado.
--
-- Llegada: app:go("relay", {room_id = ..., match_id = ..., room = <room_state opcional>, back = "menu"}).
-- Todo el trato con el servidor pasa por relay_client.lua (api.lua); aquí nada decide resultados.
local T = require("ui.theme")
local W = require("online.waitscreen")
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
local MD = require("online.scenes.match_duel")
local RD = require("online.relay_duel")
local g = love.graphics
local VS = require("online.versus")
local I = require("online.i18n")
local Idle = require("ui.idle")

local S = {}
local st

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function easeIn(t) t = math.max(0, math.min(1, t)); return t * t * t end

-- Relevo por reloj (animación del giro en tu mesa)
local WARN_S = 5                  -- segundos de cuenta atrás visible antes del giro
local SLIDE_OUT, SLIDE_IN = .45, .6   -- el tablero viejo sale y el nuevo entra (s)
local FADE_OUT, FADE_IN = .2, .25     -- sin movimiento: fundido corto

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
        args = args, back = args.back or "menu", room_id = args.room_id, room = args.room, match_id = args.match_id,
        t0 = app.t, mode = nil, manual = false, modeT = app.t, round = nil, ppl = {}, ov = O.new(app),
        view = nil, viewSeq = 0, noticeAt = nil, inherit = nil, result = nil, resultAt = nil, left = false, fetching = false,
        retry = 0, lastKey = nil, bet = 0, relevo = nil, slide = nil, tick = nil,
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

-- «Cancelar» de la espera de jugadores: la partida ya está creada, así que se confirma (relevos no tiene rendición: tu
-- equipo sigue sin ti y tus turnos pasan solos).
function S.cancelWait(app)
    if not st.match_id then S.leave(app); return end
    W.confirm(app, {title = "¿Abandonar los relevos?",
        text = "La partida ya está creada. Si te vas, tu equipo seguirá jugando sin ti y tus turnos pasarán solos.",
        yes = "Abandonar", no = "Seguir esperando", onYes = function() S.leave(app) end})
end

function S.leave(app)
    VS.stop()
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

-- ¿Se anima el giro dentro de tu mesa (deslizamiento) en vez de en la vista general? Solo con el reloj, si estabas
-- jugando tu mesa y sigues sentado después.
local function slideable(app, prevView, view)
    return view.timed and not view.over and st.mode == "table" and st.rd ~= nil and not st.manual
        and prevView ~= nil and prevView.my ~= nil and view.my ~= nil and not view.my.frozen
end

-- Empieza la animación del relevo en tu mesa. El cambio de tablero (reseat) se hace a mitad, en S.update.
local function startSlide(app, prevView, view)
    local from, to = prevView.my.table, view.my.table
    local moved = from ~= to or prevView.my.side ~= view.my.side
    local dir = (to > from) and 1 or -1           -- a una mesa de número mayor, el tablero se va por la izquierda
    local motion = app.data.options.motion
    st.slide = {t0 = app.t, from = from, to = to, moved = moved, dir = dir, motion = motion, swapped = not moved,
        out = motion and SLIDE_OUT or FADE_OUT, inn = motion and SLIDE_IN or FADE_IN, team = view.team == 2 and 2 or 1}
    local sub
    if moved then
        sub = "Mesa " .. (to + 1)
        local inh = view.my.inherited
        if inh and inh.from_user then sub = sub .. " · De " .. H.name(st.ppl, inh.from_user) end
    else
        sub = "Sigues en la mesa " .. (to + 1) .. " · Rival nuevo"
    end
    X.banner(st.ov.fx, "¡Relevo!", sub, T.gold, 1.3)
    pcall(function() app:play(moved and "whoosh" or "turn") end)
    if not moved then S.syncDuel(app, view) end      -- misma silla: el tablero no cambia (solo el rival)
end

function S.onView(app, view)
    local prevView = st.view
    local prevRound = st.relevo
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
    st.lastKey = key
    -- relevo = número de giro (en el relevo clásico, igual que la ronda; estados antiguos: la ronda)
    local rk = view.relevo or view.round
    local rotated = prevRound ~= nil and rk > prevRound
    local slide = rotated and slideable(app, prevView, view)
    -- mientras el tablero viejo sale, el duelo no cambia (se cambia de silla a mitad de la animación)
    if not slide and not (st.slide and not st.slide.swapped) then S.syncDuel(app, view) end
    if prevRound == nil then
        st.relevo, st.round = rk, view.round
        st.mode = chooseMode(app, view)
        st.modeT = app.t - 1
    elseif rotated then
        local newRound = view.round > (st.round or view.round)
        st.relevo, st.round = rk, view.round
        local sub = view.timed and ("Relevo " .. rk) or ("Ronda " .. view.round)
        if view.timed and newRound then sub = "Ronda " .. view.round end
        if prevView and view.win == "rounds" then
            for ti = 1, 2 do
                if view.teams[ti].rounds_won > (prevView.teams[ti].rounds_won or 0) then
                    sub = sub .. " · Punto para " .. H.teamName(view, ti)
                end
            end
        end
        if slide then
            -- relevo por reloj jugando tu mesa: el tablero se desliza a la mesa nueva (sin pasar por la vista general)
            startSlide(app, prevView, view)
            if my and my.inherited and st.slide.moved then
                st.inherit = {from = my.inherited.from_user, at = nil, round = view.round, table = my.table, compact = true}
            end
        else
            -- ¡rotación! se pasa a la vista general y las mesas giran (con el reloj, en versión rápida)
            st.manual = false
            if O.startRotation(st.ov, app, view, sub, view.timed) then setMode(app, "overview"); st.rotWait = true
            else st.mode = chooseMode(app, view) end
            if my and my.inherited then
                st.inherit = {from = my.inherited.from_user, at = nil, round = view.round, table = my.table, compact = view.timed}
            end
        end
    elseif not st.rotWait and not st.manual then
        setMode(app, chooseMode(app, view))
    end
    if view.over and not st.result then
        st.result = view.result or {}
        st.resultAt = app.t
        setMode(app, "overview")
        local winner = view.winner_team
        -- final: la misma animación que el combate sin conexión (gran título, efectos y música); después, el panel de resultados
        st.endfx = require("ui.endtitle").new(app, {win = winner ~= 0 and view.team == winner, draw = winner == 0,
            sub = winner ~= 0 and nil or nil, dur = 2.8})
        if winner ~= 0 and view.team == winner then X.confetti(st.endfx.fx, 90, 200, 1080, T.Y0 - 20) end
    end
end

-- Tu mesa = el duelo online de siempre (match_duel + combat) con el adaptador de relevos.
local function setPanel(app, x, y, w)
    local view = st.view
    if not view or not view.my then return end
    local my = view.my
    local tb = view.tables[my.table + 1] or {turns = {}}
    if view.timed then
        -- relevo por reloj: lo que falta para el próximo giro (en rojo los últimos segundos)
        local rem = st.client.rotIn and st.client:rotIn() or nil
        local warn = rem ~= nil and rem <= WARN_S
        T.waveText("Mesa " .. (my.table + 1) .. " · Relevo " .. H.clock(rem), x + 16, y + 3, "ui", 14, warn and T.red or T.paper, nil, nil, nil, {seed = 8})
    else
        local quota = view.round_turns or 2
        local turn = math.min(((tb.turns or {})[my.side] or 0) + 1, quota)
        T.waveText("Mesa " .. (my.table + 1) .. " · Turno " .. turn .. " de " .. quota, x + 16, y + 3, "ui", 14, T.paper, nil, nil, nil, {seed = 8})
    end
    local mine = view.team == 2 and 2 or 1
    local a, b
    if view.win == "rounds" then a, b = view.teams[mine].rounds_won, view.teams[3 - mine].rounds_won
    else a, b = view.teams[mine].hp, view.teams[3 - mine].hp end
    T.text(tostring(a) .. " - " .. tostring(b), x + w - 16 - 100, y, "num", 18, T.gold, 100, "right")
end

function S.syncDuel(app, view)
    if not view.my then return end
    if not st.rd then
        local room = st.room or (st.args.state and st.args.state.room) or {}
        st.rd = RD.new(st.client, {room = {id = st.room_id, bet = st.bet, rules = room.rules}, ppl = st.ppl, userId = Auth.userId()})
        st.rd:setView(view)
        MD.enter(app, {client = st.rd, embedded = true, mode = "relay", match_id = st.match_id, room_id = st.room_id,
            fresh = false, kindName = "Relevos", timerInfo = setPanel,
            foeTitle = function() return H.teamName(view, view.team == 2 and 1 or 2) end,
            pauseExtra = {label = "Ver mesas", fn = function() st.manual = true; setMode(app, "overview") end}})
        MD.reseat()
        return
    end
    st.rd.ppl = st.ppl
    if st.rd:setView(view) then MD.reseat() end
end

-- Presentación «VS» (online/versus.lua) al empezar: tu equipo a la izquierda y el otro enfrente; tu retrato y el de tu
-- rival de mesa viajan a sus sitios del tablero, los demás se desvanecen.
local function maybeVersus(app, view)
    if st.vsTried or not view or not view.my or not st.rd then return end
    st.vsTried = true
    local key = st.match_id or (st.client and st.client.match_id)
    if VS.seen(key) or view.over or (tonumber(view.round) or 1) > 1 or (tonumber(view.relevo) or 1) > 1 then return end
    local myTeam = view.team or 1
    local foeUid
    for _, t in ipairs(view.tables or {}) do
        if t.idx == view.my.table then
            local other = view.my.side == "p" and "e" or "p"
            foeUid = t[other] and t[other].user_id
        end
    end
    local HERO = require("scenes.combat").HERO or {e = {x = 582, y = 58, r = 30}, p = {x = 66, y = 556, r = 40}}
    local me = Auth.userId()
    local entries = {}
    local function teamLabel(ti)
        local name, own = H.teamName(view, ti)
        return own and name or I.tr(name)        -- el nombre que puso el anfitrión no se traduce
    end
    for ti = 1, 2 do
        local tm = view.teams and view.teams[ti]
        for i, m in ipairs(tm and tm.members or {}) do
            local who = H.who(st.ppl, m.user_id)
            local p = st.ppl[m.user_id] or {}
            if not who.display_name then who.display_name = H.name(st.ppl, m.user_id) end
            local target
            if m.user_id == me then target = function() return HERO.p.x - HERO.p.r, HERO.p.y - HERO.p.r, HERO.p.r * 2 end
            elseif m.user_id == foeUid then target = function() return HERO.e.x - HERO.e.r, HERO.e.y - HERO.e.r, HERO.e.r * 2 end end
            local mesa = m.table ~= nil and (" · " .. I.f("Mesa %d", m.table + 1)) or ""
            entries[#entries + 1] = {who = who, me = m.user_id == me, side = ti == myTeam and 1 or 2,
                order = (m.user_id == me and 0 or 1) * 100 + (m.table or i),
                sub = teamLabel(ti) .. mesa, target = target}
        end
    end
    -- tu fila arriba en tu columna
    table.sort(entries, function(a, b) return a.order < b.order end)
    VS.begin(app, {key = key, mode = "relay", label = "Relevos", cx = 577, cy = 300, entries = entries})
end

-- eventos de la partida (no de una mesa concreta) aunque lleven `table`
local PUBLIC = {table_closed = true, table_done = true, rotate = true, round_end = true, round_start = true, match_end = true, relay_start = true,
    relevo_end = true}

local function relayEvent(app, ev)
    local k, d = ev.kind, ev.data or {}
    local view = st.view
    if k == "table_closed" and view and not st.rotWait and not st.ov.rot then
        local fx = st.ov.fx
        local tm = d.table ~= nil and (d.table + 1) or "?"
        if fx then X.banner(fx, "Mesa " .. tm, "Esta mesa ha caído", T.red, 1.3) end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Actualización
-- ---------------------------------------------------------------------------------------------
-- ¿Estás en el banquillo (sin mesa, esperando a que juegue tu compañero)? Lo lee online/music.lua para la música.
function S.onBench()
    local v = st and st.view
    return v ~= nil and not v.over and v.my == nil and not st.result
end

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
            elseif d.table ~= nil and mine ~= nil and d.table == mine and st.rd and not (st.slide and not st.slide.swapped) then
                -- (mientras sale el tablero viejo no se anima nada: al cambiar de silla se toma la vista entera)
                st.rd:push(ev)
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
    -- relevo por reloj: a mitad del deslizamiento se cambia de silla; al acabar, la mesa nueva queda lista
    local sl = st.slide
    if sl then
        local t = app.t - sl.t0
        if not sl.swapped and t >= sl.out then
            sl.swapped = true
            if st.view then S.syncDuel(app, st.view) end
        end
        if sl.motion and sl.moved and not sl.landed and t >= sl.out + sl.inn * .7 then
            sl.landed = true
            pcall(function() app:play("turn") end)
        end
        if t >= sl.out + sl.inn + .15 then st.slide = nil end
    end
    -- red de seguridad: la rotación de la vista general nunca debe quedarse colgada (mesa congelada / «no relevo»)
    if st.rotWait and not st.ov.rot then
        st.rotWaitT = st.rotWaitT or app.t
        if app.t - st.rotWaitT > 3 and view then
            st.rotWait = false; st.rotWaitT = nil
            setMode(app, chooseMode(app, view))
            S.syncDuel(app, view)
        end
    else st.rotWaitT = nil end
    S.countdown(app)
    if view and st.mode == "table" then maybeVersus(app, view) end
    VS.update(dt)
    if st.rd then MD.update(app, dt) end          -- (mientras se presenta, el duelo no reproduce nada: match_duel lo mira)
    -- la notificación de herencia se enciende al ver la mesa
    if st.inherit and not st.inherit.at and st.mode == "table" and not st.ov.rot and not st.slide then st.inherit.at = app.t end
end

-- Cuenta atrás del relevo por reloj: un toque por segundo los últimos WARN_S segundos (cada vez más agudo).
function S.countdown(app)
    local view = st.view
    local rem = view and not view.over and st.client.rotIn and st.client:rotIn() or nil
    if not rem or rem > WARN_S or st.slide or st.ov.rot then st.tick = nil; return end
    local n = math.ceil(rem)
    if n >= 1 and n ~= st.tick then
        st.tick = n
        pcall(function() app:play(n == 1 and "ding" or "tap", 1 + (WARN_S - n) * .07) end)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Dibujo
-- ---------------------------------------------------------------------------------------------
local function leaveButton(app)
    T.button(app, "rl_leave", "Continuar", T.W / 2 - 130, 520, 260, 58, function() S.leave(app) end, {style = "gold", size = 21})
end

local function drawResult(app, view)
    local E = require("ui.endtitle")
    if st.endfx then
        if E.active(app, st.endfx) then E.draw(app, st.endfx); return end
        st.endfx = nil
        st.resultAt = app.t
    end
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
    T.panel(px, py, pw, ph, {gold = true, alpha = .97 * k, dark = .15})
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
    local dur = inh.compact and 2.6 or 5
    if t > dur then st.inherit = nil; return end
    local k = math.min(ease(t / .4), ease((dur - t) / .5))
    if inh.compact then
        -- relevo por reloj: aviso breve arriba, sin tapar el tablero (cada pocos segundos hay uno)
        local name = H.name(st.ppl, inh.from)
        local head = "Heredas la partida de "
        local hw = T.width(head, "ui", 16)
        local nm = UI.fit(name, "ui", 16, 220)
        local pw = hw + UI.userWidth(nm, "ui", 16) + 92
        local px, py = T.W / 2 - pw / 2, 74 - (1 - k) * 16
        T.panel(px, py, pw, 46, {r = 10, gold = true, alpha = .95 * k})
        local art = H.heroArt(view.tables[(inh.table or 0) + 1] and view.tables[inh.table + 1][view.my and view.my.side or "p"].deck)
        H.portrait(st.ppl, inh.from, px + 30, py + 23, 15, view.team == 2 and 2 or 1, art, k)
        T.text(head, px + 56, py + 13, "ui", 16, T.gold, hw + 4, "left", k)
        UI.userText(nm, px + 56 + hw, py + 13, "ui", 16, T.paper, pw - hw - 60, "left", k)
        return
    end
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
    elseif view.timed then msg = "Estás en el banquillo"
    else msg = "Estás en el banquillo esta ronda" end
    T.text(msg, 56, 52, "ui", 14, T.paper, 240)
    local sub
    if view.over then sub = ""
    elseif view.my and view.my.frozen then sub = "Girarán cuando acaben todas"
    elseif view.my then sub = "Pulsa tu mesa para jugar"
    elseif view.timed then sub = "Entrarás en el próximo relevo si hay sitio"
    else sub = "Entrarás al girar si hay sitio" end
    -- relevo por reloj: cuánto falta para el próximo giro
    local rem = view.timed and not view.over and c.rotIn and c:rotIn() or nil
    if rem then
        local warn = rem <= WARN_S
        T.text("Relevo " .. H.clock(rem), 56, 22, "num", 17, warn and T.red or T.muted, 238, "right")
    end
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

-- la mesa de relevos es un combate (paneles oscuros y calmados); la vista general, no
function S.isBattle(app) return st ~= nil and st.mode == "table" and not (st.view and st.view.over) end

function S.draw(app)
    local view = st.view
    local k = 1
    if st.mode then k = app.data.options.motion and ease((app.t - st.modeT) / .3) or 1 end
    local tableMode = st.mode == "table" and view and view.my and st.rd
    if not tableMode then B.draw(app, "menu", .30) end
    if not view then
        local bh = W.block(app, {x = T.W / 2, y = 200, logo = W.logo("relay"), text = "Esperando jugadores",
            secs = app.t - st.t0, t = app.t - st.t0, onCancel = function() S.cancelWait(app) end, cancelId = "rl_cancel"})
        if st.client.err then T.text("Reintentando...", 0, 200 + bh + 18, "ui", 17, T.muted, T.W, "center") end
        drawConnection(app)
        return
    end
    local old = T.gAlpha
    T.gAlpha = old * k
    local ctx = {view = view, my = view.my, ppl = st.ppl, client = st.client}
    if tableMode and st.slide then
        S.drawSlide(app, view)
    elseif tableMode then
        MD.draw(app)          -- el combate del juego tal cual (fondo, mesa, mano, póker, botones y reloj)
        X.draw(st.ov.fx)
        X.drawBanners(st.ov.fx)
    else
        O.draw(app, st.ov, view, st.ppl, function(idx) st.manual = true; setMode(app, "table") end)
        Idle.begin(app, false)   -- rótulos con onda por letra (ui/idle.lua)
        local ok, err = pcall(drawOverviewHud, app, view)
        Idle.finish()
        if not ok then error(err, 0) end
    end
    T.gAlpha = old
    S.drawCountdown(app, view)
    if not st.ov.rot and not st.slide then drawInherit(app, view) end
    if st.result and view.over then drawResult(app, view) end
    drawConnection(app)
    VS.draw()
end

-- Relevo por reloj: tu tablero sale hacia un lado y entra el de la mesa nueva por el otro; arriba, la fila de mesas
-- con tu retrato viajando de la vieja a la nueva. Sin movimiento (opciones): fundido corto, sin viaje.
function S.drawSlide(app, view)
    local sl = st.slide
    local t = app.t - sl.t0
    local old = T.gAlpha
    local dx, a = 0, 1
    if not sl.moved then
        a = 1
    elseif not sl.swapped or t < sl.out then
        local k = t / sl.out
        if sl.motion then dx, a = -sl.dir * T.W * easeIn(k), 1 - .6 * k else a = 1 - k end
    else
        local k = (t - sl.out) / sl.inn
        if sl.motion then dx, a = sl.dir * T.W * (1 - ease(k)), .4 + .6 * ease(k) else a = ease(k) end
    end
    B.draw(app, "combat", .3)
    g.push()
    g.translate(math.floor(dx), 0)
    T.gAlpha = old * math.max(0, math.min(1, a))
    MD.draw(app)
    g.pop()
    T.gAlpha = old
    app.hits = {}                  -- durante el giro no se puede pulsar nada del tablero
    -- fila de mesas con tu retrato viajando
    if sl.moved and sl.motion then
        local n = #view.tables
        local cw, gap = 74, 10
        local total = n * cw + (n - 1) * gap
        local x0, y0 = T.W / 2 - total / 2, 14
        local dur = sl.out + sl.inn
        local fade = math.min(ease(t / .2), ease((dur + .15 - t) / .25))
        T.panel(x0 - 14, y0 - 6, total + 28, 52, {r = 10, fill = {.06,.045,.09}, alpha = .92 * fade})
        for i = 1, n do
            local tb = view.tables[i]
            local cx = x0 + (i - 1) * (cw + gap)
            local hot = (i - 1) == sl.to and t >= dur * .7
            T.rrect(cx, y0, cw, 40, 7, tb.open and {.12,.09,.16} or {.05,.04,.06}, .95 * fade)
            T.rrect(cx + .5, y0 + .5, cw - 1, 39, 7, hot and T.gold or {.36,.30,.44}, (hot and .9 or .5) * fade, "line")
            T.text(tostring(i), cx, y0 + 9, "display", 20, tb.open and (hot and T.gold or T.muted) or T.faint, cw, "center", fade)
        end
        local function chip(idx) return x0 + idx * (cw + gap) + cw / 2, y0 + 20 end
        local sx, sy = chip(sl.from)
        local ex, ey = chip(sl.to)
        local k = ease((t - .08) / (dur * .78))
        local x = sx + (ex - sx) * k
        local y = sy + (ey - sy) * k + 30 * math.sin(k * math.pi)       -- arco hacia abajo, sobre el tablero
        local sc = 1 + .35 * math.sin(k * math.pi)
        local col = sl.team == 1 and {.4,.8,.95} or {1,.45,.4}
        T.glow(x, y, 34 * sc, col, .4 * fade)
        local me = Auth.userId()
        local art = H.heroArt(view.my and view.tables[view.my.table + 1] and view.tables[view.my.table + 1][view.my.side].deck or "starter")
        H.portrait(st.ppl, me, x, y, 15 * sc, sl.team, art, fade)
    end
    X.draw(st.ov.fx)
    X.drawBanners(st.ov.fx)
end

-- Cuenta atrás del relevo: los últimos WARN_S segundos, un número grande que late arriba y un marco que pulsa en el
-- borde de la pantalla; a cero, «¡Relevo!» hasta que el servidor gira (manda su reloj, no el nuestro).
function S.drawCountdown(app, view)
    if st.slide or st.ov.rot or view.over or st.result then return end
    local rem = st.client.rotIn and st.client:rotIn() or nil
    if not rem or rem > WARN_S then return end
    local motion = app.data.options.motion
    local n = math.ceil(rem)
    local frac = rem - math.floor(rem)                -- 1 -> 0 dentro de cada segundo
    local beat = motion and (frac > .75 and (frac - .75) * 4 or 0) or 0
    local urgent = 1 - rem / WARN_S
    -- marco que pulsa
    local p = motion and (.5 + .5 * math.sin(app.t * 9)) or .6
    g.setLineWidth(6)
    T.rrect(T.X0 + 4, T.Y0 + 4, (T.X1 - T.X0) - 8, (T.Y1 - T.Y0) - 8, 14, n <= 2 and T.red or T.gold, (.12 + .30 * urgent) * p, "line")
    g.setLineWidth(1)
    -- número (o «¡Relevo!» a cero)
    local cx = st.mode == "table" and 577 or T.W / 2
    local w, h = 230, 70
    local x, y = cx - w / 2, st.mode == "table" and 8 or 112
    T.panel(x, y, w, h, {r = 12, fill = {.06,.04,.08}, border = n <= 2 and T.red or T.goldDk, alpha = .94})
    if rem <= 0.05 then
        local a = motion and (.7 + .3 * math.sin(app.t * 12)) or 1
        T.shadowText("¡Relevo!", x, y + 14, "display", 36, T.gold, w, "center", a)
        return
    end
    T.text("Relevo en", x + 18, y + 24, "ui", 17, T.muted, 110, "left")
    local size = 44 + 4 * math.floor(3 * beat + .5)          -- latido (tamaños de 4 en 4: pocas fuentes distintas)
    T.shadowText(tostring(n), x + 120, y + 35 - size * .55, "display", size, n <= 2 and T.red or T.gold, 90, "center")
end

-- ---------------------------------------------------------------------------------------------
-- Entrada
-- ---------------------------------------------------------------------------------------------
function S.mousepressed(app, x, y, b)
    if VS.mousepressed(x, y, b) then return true end
    if st.endfx and st.result then require("ui.endtitle").skip(st.endfx); return true end
    local view = st.view
    if not view or st.result then return false end
    if st.slide then return true end              -- relevo en marcha: el tablero no responde
    if st.mode == "table" and view.my and st.rd then return MD.mousepressed(app, x, y, b) end
    return false
end

function S.mousereleased(app, x, y, b)
    if VS.mousereleased() then return end
    local view = st.view
    if st.slide then return end
    if view and st.mode == "table" and view.my and st.rd then MD.mousereleased(app, x, y, b) end
end

function S.mousemoved(app, x, y)
    if st.mode == "table" and st.rd then MD.mousemoved(app, x, y) end
end

function S.keypressed(app, key)
    if VS.keypressed(key) then return true end
    if st.endfx and st.result then require("ui.endtitle").skip(st.endfx); return true end
    local view = st.view
    if not view then
        if key == "escape" then W.escape(app) end
        return true
    end
    if key == "tab" and not view.over and view.my then
        st.manual = true
        setMode(app, st.mode == "table" and "overview" or "table")
        return true
    end
    if st.mode == "table" and view.my and not st.result and st.rd then return MD.keypressed(app, key) end
    if (key == "return" or key == "space") and view.over then S.leave(app); return true end
    return false
end

-- Para las pruebas (tools/integra-test/t_relay.lua).
S._state = function() return st end

return S
