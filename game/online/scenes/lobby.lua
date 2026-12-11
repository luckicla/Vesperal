-- Sala previa común a todos los modos (ONLINE.md §6). Escena «lobby»: app:go("lobby", {state = <room_state>, back = "menu"}).
--   * Jugadores con foto, nombre y «listo» (en Relevos, dos columnas de equipo); el anfitrión puede expulsar.
--   * Normas: las edita el anfitrión (el resto las ve) con los controles del juego; las propias de cada modo salen del
--     registro online/modes.lua. Apuesta de oro con el oro disponible y el bote.
--   * Código de sala para compartir, invitar amigos (panel lateral), salir, listo / empezar con cuenta atrás.
--   * Cada uno elige SU mazo y SU baraja de póker sin salir de la sala (online/loadout.lua): «Elegir mazo» en la cabecera de
--     Jugadores o el chip de su fila abren el panel (mazo online, mazo temporal con su editor, barajas de póker); en cada
--     fila se ve lo que ha elegido cada uno (caja de su baraja de póker y cartas del mazo). Las normas del anfitrión mandan.
--   * Al empezar abre la escena del modo registrada en modes.lua con {mode, room, members, state, match_id, ...}.
--   (No hay chat: el servidor no tiene ningún RPC para ello.)
require("online.i18n")
local T = require("ui.theme")
local VW = require("ui.ventana")
local WS = require("online.waitscreen")
local B = require("ui.backdrop")
local U = require("ui.common")
local Auth = require("online.auth")
local Api = require("online.api")
local UI = require("online.ui")
local Av = require("online.avatars")
local Err = require("online.errors")
local Modes = require("online.modes")
local Social = require("online.social")
local FP = require("online.friendspanel")
local PV = require("online.profileview")
local Cos = require("online.cosmetics")
local Presence = require("online.presence")
local Ld = require("online.loadout")
local I = require("online.i18n")
local g = love.graphics
local S = {}

local friends = FP.new("lf")

S.state, S.rules, S.bet = nil, {}, 0
S.back = "menu"
S.t0 = 0
S.pollAcc, S.polling = 0, false
S.dirty, S.editSeq, S.sendAt, S.sending = false, 0, nil, false
S.msg, S.msgT, S.msgKind = nil, 0, "err"
S.drawer, S.drawerOpen = 0, false
S.plScroll, S.plTarget, S.ruScroll, S.ruTarget = 0, 0, 0, 0
S.countdown = nil
S.busy = false
S.left = false

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function copyTable(t) local r = {}; for k, v in pairs(t or {}) do r[k] = type(v) == "table" and copyTable(v) or v end; return r end
local function unwrap(v)
    if type(v) == "table" and v.room == nil and type(v[1]) == "table" then return v[1] end
    return v
end

Presence.registerScene("lobby", "lobby", "En una sala")

-- Estado ----------------------------------------------------------------------------------------------------
local function me() return Auth.userId() end
local function room() return S.state and S.state.room or {} end
local function members() return S.state and S.state.members or {} end
local function isHost() return room().host ~= nil and room().host == me() end
local function def() return Modes.get(room().mode) or {label = tostring(room().mode or "?"), icon = "question", fields = {}, min = 2, max = 2} end
local function myMember()
    for _, m in ipairs(members()) do if m.user_id == me() then return m end end
end
local function hostMember()
    for _, m in ipairs(members()) do if m.is_host then return m end end
end

local function say(app, text, kind)
    S.msg, S.msgT, S.msgKind = text, app.t, kind or "err"
end

local function updateSocial()
    local set = {}
    for _, m in ipairs(members()) do set[m.user_id] = true end
    if room().id then Social.room = {id = room().id, members = set, mode = room().mode} end
end

local applyState
applyState = function(app, st)
    st = unwrap(st)
    if type(st) ~= "table" or type(st.room) ~= "table" then return end
    S.state = st
    Ld.bind(app, {room_id = st.room.id, rules = function() return room().rules or {} end,
        apply = function(data) S.changedAt = app.t; applyState(app, data) end, refresh = function() S.pollSoon = true end})
    Ld.sync(st)
    if not S.dirty then
        S.rules = copyTable(st.room.rules or {})
        S.bet = tonumber(st.room.bet) or 0
    end
    updateSocial()
    if st.room.status == "playing" and not S.countdown then
        S.countdown = {t0 = app.t, dur = 3, state = st}
        Presence.set("match", "En una partida", st.room.id)
    elseif st.room.status == "finished" then
        S.leaveNow(app, "La partida ya ha terminado.")
    end
end

-- Salir de la escena sin avisar al servidor (la sala ya no existe o te han echado).
function S.leaveNow(app, text)
    if S.left then return end
    S.left = true
    Social.forgetInvites(room().id)
    Social.room = nil
    Presence.clear()
    if text then app:notify(text, T.gold) end
    app:go(S.back or "menu")
end

local function leave(app)
    if S.left or S.countdown then return end
    local id = room().id
    S.left = true
    S.busy = true
    Social.forgetInvites(id)
    Social.room = nil
    Presence.clear()
    if id then Api.room_leave(id, function() end) end
    app:go(S.back or "menu")
end

function S.enter(app, args)
    args = args or {}
    S.back = args.back or "menu"
    if S.back == "lobby" then S.back = "menu" end
    S.t0 = app.t
    S.left, S.busy, S.countdown, S.msg = false, false, nil, nil
    S.dirty, S.sendAt, S.sending, S.pollAcc, S.polling = false, nil, false, 0, false
    S.enteredAt, S.changedAt, S.lastBody = app.t, app.t, nil
    S.drawer, S.drawerOpen = 0, false
    S.plScroll, S.plTarget, S.ruScroll, S.ruTarget = 0, 0, 0, 0
    S.state = nil
    friends:enter(app)
    local st = unwrap(args.state)
    if type(st) == "table" and st.room then
        applyState(app, st)
        if st.room.status ~= "playing" then Presence.set("lobby", "En una sala", st.room.id) end
    elseif args.room_id then
        Api.room_state(args.room_id, function(ok, data)
            if ok then S.changedAt = app.t; applyState(app, data); Presence.set("lobby", "En una sala", args.room_id)
            else S.leaveNow(app, "No se pudo abrir la sala.") end
        end)
    else
        S.leaveNow(app)
    end
end

-- Red -----------------------------------------------------------------------------------------------------------
-- Sondeo de la sala: cada 3 s mientras se mueve (alguien entra, sale, cambia de equipo, de mazo o se prepara) y en el
-- primer medio minuto; si lleva rato quieta, cada 6 s (y 10 s pasado un minuto). Tus propias acciones ya devuelven el
-- estado nuevo y piden uno enseguida.
-- Con la ventana en segundo plano, siempre el ritmo lento.
S.POLL_FAST, S.POLL_IDLE, S.POLL_SLEEP = 3, 6, 10
function S.pollEvery(app)
    local t = app.t
    local okN, Net = pcall(require, "online.net")
    if okN and Net.unfocused and Net.unfocused() then return S.POLL_SLEEP end
    local quiet = t - (S.changedAt or S.enteredAt or t)
    if quiet < 30 or t - (S.enteredAt or t) < 30 then return S.POLL_FAST end
    if quiet < 60 then return S.POLL_IDLE end
    return S.POLL_SLEEP
end

local function poll(app)
    local id = room().id
    if not id or S.polling or S.left then return end
    S.polling = true
    Api.room_state(id, function(ok, data, err, res)
        S.polling = false
        if S.left or app.sceneName ~= "lobby" then return end
        if ok then
            -- ¿cambió algo? (para sondear deprisa solo mientras la sala se mueve)
            -- (sin la hora del servidor ni la de los latidos, que cambian siempre)
            local body = res and type(res.body) == "string" and res.body
                :gsub('"server_time"%s*:%s*"[^"]*"', ""):gsub('"updated_at"%s*:%s*"[^"]*"', "") or nil
            if body == nil or body ~= S.lastBody then S.lastBody, S.changedAt = body, app.t end
            applyState(app, data)
            return
        end
        local code = Err.code(err)
        if code == "not_member" or code == "not_found" then
            S.leaveNow(app, "Ya no estás en esa sala.")
        end
    end)
end

local function sendRules(app)
    local id = room().id
    if not id or S.sending then return end
    S.sending = true
    local seq = S.editSeq
    local rules = copyTable(S.rules)
    Api.room_update_rules(id, rules, S.bet, function(ok, data, err)
        S.sending = false
        if app.sceneName ~= "lobby" then return end
        if seq == S.editSeq then S.dirty, S.sendAt = false, nil end
        if ok then S.changedAt = app.t; applyState(app, data)
        else
            say(app, Err.text(err, "No se pudieron guardar las normas."))
            S.dirty, S.sendAt = false, nil
            poll(app)
        end
    end)
end

local function edit(app, key, value)
    if key == "bet" then
        S.bet = value
        S.rules.bet = value
    elseif value == false then S.rules[key] = nil
    else S.rules[key] = value end
    S.dirty = true
    S.editSeq = S.editSeq + 1
    S.sendAt = app.t + .45
end

local function action(app, fn, ...)
    if S.busy or S.left or S.countdown then return end
    S.busy = true
    fn(...)
end

local function toggleReady(app)
    local m = myMember()
    if not m or S.busy then return end
    S.busy = true
    Api.room_set_ready(room().id, not m.ready, function(ok, data, err)
        S.busy = false
        if ok then S.changedAt = app.t; applyState(app, data) else say(app, Err.text(err)) end
    end)
end

local function setTeam(app, team)
    if S.busy then return end
    S.busy = true
    Api.room_set_team(room().id, team, function(ok, data, err)
        S.busy = false
        if ok then S.changedAt = app.t; applyState(app, data) else say(app, Err.text(err)) end
    end)
end

local function kick(app, uid)
    if S.busy then return end
    S.busy = true
    Api.room_kick(room().id, uid, function(ok, data, err)
        S.busy = false
        if ok then S.changedAt = app.t; applyState(app, data) else say(app, Err.text(err)) end
    end)
end

local function startGame(app)
    if S.busy then return end
    S.busy = true
    if S.dirty then sendRules(app) end
    Api.room_start(room().id, function(ok, data, err)
        S.busy = false
        if ok then S.changedAt = app.t; applyState(app, data) else say(app, Err.text(err)); poll(app) end
    end)
end

-- Por qué no se puede empezar todavía (o nil).
local function startBlock(app)
    local d, ms = def(), members()
    local n = #ms
    if n < (d.min or 2) then return I.f("Faltan jugadores (%d/%d).", n, d.min or 2) end
    if room().mode == "relay" then
        if n % 2 ~= 0 then return "Los equipos necesitan los mismos jugadores." end
        local t1, t2 = 0, 0
        for _, m in ipairs(ms) do if m.team == 1 then t1 = t1 + 1 else t2 = t2 + 1 end end
        if t1 ~= t2 then return "Los equipos no están igualados." end
    end
    -- mazos: el tuyo con tus datos; el de los demás, según el servidor
    for _, m in ipairs(ms) do
        local mine = m.user_id == me()
        if Ld.problem(app, mine and {mine = true} or m) then
            if mine then return "Tu mazo no cumple las normas: pulsa «Elegir mazo»." end
            return I.f("El mazo de %s no cumple las normas.", Social.nameOf(m))
        end
    end
    local waiting = 0
    for _, m in ipairs(ms) do if not m.is_host and not m.ready then waiting = waiting + 1 end end
    if waiting > 0 then return I.f("Esperando a que estén listos (%d).", waiting) end
    if not Modes.available(d) then return "No se ha podido cargar este modo." end
    return nil
end

function S.update(app, dt)
    if S.left then return end
    if S.countdown then
        local c = S.countdown
        if app.t - c.t0 >= c.dur and not c.done then
            c.done = true
            Social.forgetInvites(c.state and c.state.room and c.state.room.id)
            Social.room = nil
            if not Modes.open(app, c.state, S.back) then
                S.left = true
                Presence.clear()
                app:notify("Este modo todavía no está disponible en esta versión.", T.red)
                app:go(S.back or "menu")
            end
        end
        return
    end
    friends:update(app, dt)
    S.pollAcc = S.pollAcc + dt
    if S.pollSoon then S.pollSoon = nil; S.pollAcc = 99 end
    if S.pollAcc >= S.pollEvery(app) then S.pollAcc = 0; poll(app) end
    if S.sendAt and app.t >= S.sendAt and not S.sending then S.sendAt = nil; sendRules(app) end
    if S.msg and app.t - S.msgT > 5 then S.msg = nil end
    S.plScroll = S.plScroll + (S.plTarget - S.plScroll) * math.min(1, dt * 14)
    S.ruScroll = S.ruScroll + (S.ruTarget - S.ruScroll) * math.min(1, dt * 14)
    local tgt = S.drawerOpen and 1 or 0
    S.drawer = S.drawer + (tgt - S.drawer) * math.min(1, dt * 12)
    if math.abs(tgt - S.drawer) < .004 then S.drawer = tgt end
end

-- Dibujo ------------------------------------------------------------------------------------------------------------
local PLX, PLY, PLW, PLH = 40, 104, 600, 482
local RUX, RUY, RUW, RUH = 660, 104, 580, 482

local function pill(x, y, text, col, tcol, w)
    local tw = T.width(text, "ui", 12)
    w = w or tw + 22
    T.rrect(x, y, w, 22, 9, {.03,.02,.05}, .9)
    T.rrect(x + 1, y + 1, w - 2, 20, 8, col, 1)
    local nt = T.noOutline; T.noOutline = true
    T.text(text, x, y + 3, "ui", 12, tcol or {.05,.1,.06}, w, "center")
    T.noOutline = nt
    return w
end

-- Cabecera: modo y código de sala.
local function drawHeader(app)
    local d = def()
    T.rrect(46, 24, 56, 56, 10, {.05,.03,.08}, .95)
    T.rrect(46.5, 24.5, 55, 55, 10, T.goldDk, 1, "line")
    T.icon(d.icon or "question", 74, 52, 22, T.gold)
    T.text(d.label, 116, 20, "display", 38, T.gold, 520)
    local hm = hostMember()
    T.text("Sala previa", 118, 66, "ui", 15, T.muted)
    if hm then
        local x = 118 + T.width("Sala previa", "ui", 15) + 8
        T.text("·", x, 66, "ui", 15, T.muted)
        x = x + 14
        T.text("Anfitrión:", x, 66, "ui", 15, T.muted)
        x = x + T.width("Anfitrión:", "ui", 15) + 6
        UI.userText(UI.fit(Social.nameOf(hm), "ui", 15, 220), x, 66, "ui", 15, T.paper, 220)
    end
    -- código
    local bx, by, bw, bh = 846, 20, 394, 66
    T.rrect(bx, by, bw, bh, 10, {.05,.03,.08}, .95)
    T.rrect(bx + .5, by + .5, bw - 1, bh - 1, 10, T.goldDk, 1, "line")
    T.text("Código de sala", bx + 16, by + 8, "ui", 12, T.muted, 200)
    local code = room().code or "------"
    T.spaced(code, bx + 14, by + 24, "display", 32, T.gold, 230, "left", .22)
    T.button(app, "lb_copy", "Copiar", bx + bw - 116, by + 13, 100, 40, function()
        pcall(love.system.setClipboardText, code)
        app:notify(I.f("Código copiado: %s", code), T.gold)
    end, {style = "normal", size = 16})
end

-- Una fila de jugador.
local function drawMember(app, m, x, y, w, h, compact, vp)
    local over = T.inside(x, y, w, h, app.mx, app.my) and T.inside(vp.x, vp.y, vp.w, vp.h, app.mx, app.my) and not app.blockHover
    T.rrect(x, y, w, h, 8, {.05,.03,.08}, .55)
    T.rrect(x, y, w, h, 8, over and {.18,.13,.24} or {.13,.10,.18}, .96)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, m.ready and {.30,.60,.36} or T.line, 1, "line")
    local av = compact and 38 or 44
    local ax, ay = x + 10, y + (h - av) / 2
    -- retrato con el marco equipado (room_state trae `cosmetics` de cada miembro)
    local frame = PV.eqOf(m).frame
    if m.user_id == me() then frame = require("online.shop").mine().frame or frame end
    Cos.avatar(app, ax, ay, av, frame, 1, 0, m.user_id ~= me() and m or nil)
    local right = x + w - 10
    local isMe = m.user_id == me()
    if isHost() and not isMe and not S.countdown then
        right = right - 32
        T.button(app, "lb_kick" .. m.user_id, "", right, y + (h - 32) / 2, 32, 32, function()
            local name = Social.nameOf(m)
            app.modal = {
                outside = function() app.modal = nil end,
                draw = function()
                    VW.dim(app, .7)
                    local mw = 460
                    local q = I.f("¿Expulsar a %s de la sala?", name)
                    local nb, lb = T.lines(q, "display", 24, mw - 60)
                    local mh = 32 + nb * lb + 24 + 48 + 28
                    local x0, y0 = T.W / 2 - mw / 2, math.floor(T.H / 2 - mh / 2)
                    VW.begin(app, x0, y0, mw, mh)
                    UI.userText(q, x0 + 30, y0 + 28, "display", 24, T.gold, mw - 60, "center")
                    local byy = y0 + 28 + nb * lb + 24
                    VW.button(app, "kk_no", "Cancelar", T.W / 2 - 200, byy, 190, 48, function() app.modal = nil end, {style = "ghost", size = 16})
                    VW.button(app, "kk_yes", "Expulsar", T.W / 2 + 10, byy, 190, 48, function() app.modal = nil; kick(app, m.user_id) end, {style = "danger", size = 17})
                end,
            }
        end, {style = "danger", icon = "x", size = 14, r = 6})
        right = right - 8
    end
    local label, col, tcol
    if m.is_host then label, col, tcol = "ANFITRIÓN", T.gold, {.2,.1,.02}
    elseif m.ready then label, col, tcol = "LISTO", T.green, {.04,.14,.07}
    else label, col, tcol = "ESPERANDO", {.30,.26,.36}, T.paper end
    local pw = T.width(label, "ui", 12) + 22
    pill(right - pw, y + (h - 22) / 2, label, col, tcol)
    -- su mazo y su baraja de póker (el tuyo se pulsa para cambiarlo)
    local chipW = Ld.chipWidth(app, m, isMe, compact)
    if chipW > 0 then
        local ch = compact and 38 or 42
        Ld.chip(app, m, right - pw - 10 - chipW, y + (h - ch) / 2, ch, {mine = isMe, compact = compact, clip = vp,
            onClick = (isMe and not S.countdown) and function() Ld.open(app) end or nil})
        pw = pw + chipW + 10
    end
    local nameW = right - pw - 10 - (ax + av + 12)
    UI.userText(UI.fit(Social.nameOf(m), "bold", compact and 16 or 18, nameW), ax + av + 12, y + (compact and 9 or 11), "bold", compact and 16 or 18, T.paper, nameW)
    if m.username and Social.nameOf(m) ~= m.username then
        UI.userText(UI.fit("@" .. m.username, "ui", 13, nameW), ax + av + 12, y + (compact and 30 or 35), "ui", 13, T.muted, nameW)
    else
        local kind, st = Social.status(m.presence)
        T.text(st, ax + av + 12, y + (compact and 30 or 35), "ui", 13, T.faint, nameW)
    end
    -- pulsar el retrato o el nombre abre su ficha (con sus cosméticos)
    PV.hit(app, m, ax - 2, y + 4, right - pw - 10 - ax, h - 8, {clip = vp})
end

local function drawEmptySeat(app, x, y, w, h, withInvite)
    T.rrect(x, y, w, h, 8, {.07,.05,.10}, .6)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, {.26,.20,.32}, .8, "line")
    local tw = withInvite and w - 140 or w - 40
    T.text(w < 300 and "Libre" or "Esperando jugador...", x + 20, y + (h - 18) / 2, "ui", 15, T.faint, tw)
    if withInvite and not S.countdown then
        T.button(app, "lb_inv_seat", "Invitar", x + w - 104, y + (h - 34) / 2, 94, 34, function() S.drawerOpen = true end, {style = "ghost", size = 15})
    end
end

local function drawPlayers(app)
    T.panel(PLX, PLY, PLW, PLH, {gold = true})
    local ms = members()
    local r = room()
    T.text("Jugadores", PLX + 22, PLY + 14, "display", 24, T.gold, 300)
    local count = #ms .. " / " .. tostring(r.max_players or "?")
    T.text(count, PLX + PLW - 22 - 120, PLY + 20, "bold", 19, T.paper, 120, "right")
    -- tu mazo y tu baraja de póker para esta partida (panel encima de la sala)
    local cw = T.width(count, "bold", 19)
    local bad = Ld.problem(app, {mine = true}) ~= nil
    T.button(app, "lb_deck", "Elegir mazo", PLX + PLW - 22 - cw - 16 - 186, PLY + 12, 186, 36, function() Ld.open(app) end,
        {style = bad and "danger" or "normal", icon = "deck", size = 16, disabled = S.countdown ~= nil or myMember() == nil,
         pulse = bad and not S.countdown})
    local ly = PLY + 56
    local footerH = 38
    local lh = PLH - 56 - footerH - 6
    local vp = {x = PLX + 12, y = ly, w = PLW - 24, h = lh}
    S.plVp = vp
    local maxp = tonumber(r.max_players) or #ms
    local relay = r.mode == "relay"
    local rowH, gap = relay and 56 or 62, 6
    local hits0 = #app.hits
    U.scissorVirtual(vp.x - 2, vp.y, vp.w + 4, vp.h)
    local contentH = 0
    if relay then
        local cw = (vp.w - 12 - ((S.plMax or 0) > 0 and 14 or 0)) / 2
        local per = math.max(1, math.floor(maxp / 2))
        local mine = myMember()
        local names = type(r.rules) == "table" and r.rules.team_names or nil
        for t = 1, 2 do
            local cx = vp.x + (t - 1) * (cw + 12)
            local cy = ly - S.plScroll
            local list = {}
            for _, m in ipairs(ms) do if m.team == t then list[#list + 1] = m end end
            local tname = (type(names) == "table" and type(names[t]) == "string" and names[t] ~= "") and names[t] or nil
            if tname then UI.userText(UI.fit(tname, "bold", 17, cw - 150), cx + 4, cy + 4, "bold", 17, T.gold, cw - 150)
            else T.text(I.f("Equipo %d", t), cx + 4, cy + 4, "bold", 17, T.gold, cw - 150) end
            T.text(#list .. "/" .. per, cx + 4 + math.min(cw - 150, tname and UI.userWidth(tname, "bold", 17) or T.width(I.f("Equipo %d", t), "bold", 17)) + 10, cy + 6, "ui", 15, T.muted)
            local can = mine and mine.team ~= t and #list < per and not S.countdown
            if mine and mine.team ~= t then
                T.button(app, "lb_team" .. t, "Unirme", cx + cw - 104, cy - 2, 104, 30, function() setTeam(app, t) end,
                    {style = "ghost", size = 14, disabled = not can})
            end
            cy = cy + 34
            for i = 1, per do
                local m = list[i]
                if m then drawMember(app, m, cx, cy, cw, rowH, true, vp)
                else drawEmptySeat(app, cx, cy, cw, rowH, false) end
                cy = cy + rowH + gap
            end
            contentH = math.max(contentH, 34 + per * (rowH + gap))
        end
    else
        local cy = ly - S.plScroll
        for _, m in ipairs(ms) do
            if cy + rowH >= ly - 4 and cy <= ly + lh + 4 then drawMember(app, m, vp.x, cy, vp.w - ((S.plMax or 0) > 0 and 12 or 0), rowH, false, vp) end
            cy = cy + rowH + gap
            contentH = contentH + rowH + gap
        end
        local free = maxp - #ms
        if free > 0 then
            if maxp <= 8 then
                for i = 1, free do
                    if cy + rowH >= ly - 4 and cy <= ly + lh + 4 then drawEmptySeat(app, vp.x, cy, vp.w - ((S.plMax or 0) > 0 and 12 or 0), rowH, i == 1) end
                    cy = cy + rowH + gap
                    contentH = contentH + rowH + gap
                end
            else
                T.text(I.f("%d plazas libres", free), vp.x, cy + 6, "ui", 15, T.muted, vp.w, "center")
                contentH = contentH + 34
            end
        end
    end
    g.setScissor()
    FP.clipHits(app, hits0, vp)
    local max = math.max(0, contentH - lh)
    S.plMax = max
    S.plTarget = math.max(0, math.min(max, S.plTarget))
    if max > 0 then
        local bx = PLX + PLW - 12 - 4
        T.rrect(bx, ly, 6, lh, 3, {.03,.02,.05}, .8)
        local kh = math.max(28, lh * lh / contentH)
        local ky = ly + (lh - kh) * (S.plScroll / max)
        T.rrect(bx, ky, 6, kh, 3, T.goldDk, 1)
    end
    -- pie: apuesta y bote
    local fy = PLY + PLH - footerH
    T.color(T.line, .6); g.rectangle("fill", PLX + 20, fy - 2, PLW - 40, 1)
    if (tonumber(r.bet) or 0) > 0 then
        T.icon("coin", PLX + 32, fy + 19, 10, T.gold)
        local pot = r.bet * #ms
        T.text(I.f("Apuesta de %d oro por jugador. Bote: %d oro.", r.bet, pot), PLX + 50, fy + 9, "ui", 15, T.gold, PLW - 80)
    else
        T.text("Partida sin apuesta.", PLX + 24, fy + 9, "ui", 15, T.muted, PLW - 48)
    end
end

-- Normas -----------------------------------------------------------------------------------------------------------
local BET_STEPS = {0, 10, 25, 50, 100, 250, 500, 1000}

local function findIdx(opts, val)
    for i, o in ipairs(opts) do if o[1] == val then return i end end
    if type(val) == "number" then
        local best, bd
        for i, o in ipairs(opts) do
            if type(o[1]) == "number" then
                local dd = math.abs(o[1] - val)
                if not bd or dd < bd then best, bd = i, dd end
            end
        end
        return nil, best
    end
end

local function fitLabel(s, kind, w)
    for sz = 17, 13, -1 do if T.width(s, kind, sz) <= w then return sz end end
    return 13
end

local CW = 290   -- ancho del control de una norma

local function drawChoice(app, key, x, y, f, val, editable, onChange)
    local opts = f.options
    local idx, near = findIdx(opts, val)
    local label = idx and opts[idx][2] or tostring(val == false and "Normal" or val)
    if editable then
        local cur = idx or near or 1
        T.button(app, "lb_l" .. key, "<", x, y, 34, 34, function() local o = opts[math.max(1, cur - 1)]; if o then onChange(o[1]) end end,
            {style = "ghost", size = 18, font = "bold", disabled = cur <= 1 and idx ~= nil})
        T.rrect(x + 38, y, CW - 76, 34, 6, {.05,.04,.08}, .95)
        T.rrect(x + 38.5, y + .5, CW - 77, 33, 6, T.line, 1, "line")
        local sz = fitLabel(label, "bold", CW - 90)
        T.text(label, x + 44, y + (34 - sz * 1.2) / 2 + 1, "bold", sz, T.gold, CW - 88, "center")
        T.button(app, "lb_r" .. key, ">", x + CW - 34, y, 34, 34, function() local o = opts[math.min(#opts, cur + 1)]; if o then onChange(o[1]) end end,
            {style = "ghost", size = 18, font = "bold", disabled = cur >= #opts and idx ~= nil})
    else
        local sz = fitLabel(label, "bold", CW)
        T.text(label, x, y + (34 - sz * 1.2) / 2 + 1, "bold", sz, T.paper, CW, "right")
    end
end

local function drawSwitch(app, key, x, y, val, editable, onChange)
    S.sw = S.sw or {}
    local a = S.sw[key]
    if a == nil then a = val and 1 or 0 end
    a = a + ((val and 1 or 0) - a) * math.min(1, app.dt * 14)
    S.sw[key] = a
    local sx = x + CW - 52
    U.pixelSwitch(app, sx, y + 5, a, not editable)
    if editable then T.hit(app, sx - 4, y, 60, 34, function() onChange(not val) end) end
    if not editable then
        local t = val and "Sí" or "No"
        T.text(t, x, y + 6, "bold", 17, T.paper, CW - 64, "right")
    end
end

local function betOpts(gold)
    local cap = math.min(Modes.MAX_BET, math.max(0, gold))
    local out = {}
    for _, v in ipairs(BET_STEPS) do
        if v <= cap or v == 0 then out[#out + 1] = {v, v == 0 and "Sin apuesta" or (v .. " oro")} end
    end
    return out
end

local function drawRules(app)
    T.panel(RUX, RUY, RUW, RUH, {gold = true})
    local d = def()
    local r = room()
    local host = isHost() and not d.fixed and not S.countdown
    T.text("Normas", RUX + 22, RUY + 14, "display", 24, T.gold, 300)
    local sub = d.fixed and "Normas fijas de la clasificatoria." or (isHost() and "Tú decides las normas." or "Solo el anfitrión puede cambiarlas.")
    T.text(sub, RUX + RUW - 22 - 300, RUY + 22, "ui", 14, T.muted, 300, "right")
    local ly = RUY + 56
    local lh = RUH - 56 - 12
    local vp = {x = RUX + 12, y = ly, w = RUW - 24, h = lh}
    S.ruVp = vp
    local rules = host and S.rules or (r.rules or {})
    local gold = tonumber(app.data.oro) or 0
    local hits0 = #app.hits
    U.scissorVirtual(vp.x - 2, vp.y, vp.w + 4, vp.h)
    local cy = ly - S.ruScroll
    local total = 0
    local x0 = vp.x + 10
    local cx = vp.x + vp.w - CW - 16 - ((S.ruMax or 0) > 0 and 8 or 0)
    for _, key in ipairs(d.fields or {}) do
        local f = Modes.FIELDS[key]
        if f and (not f.when or f.when(rules)) then
            local rowH = 44
            local isBet = f.kind == "bet"
            local extra = 0
            local infoText, il
            if isBet and (host and r.mode ~= "ranked" or (tonumber(r.bet) or 0) > 0) then
                local pot = (host and S.bet or tonumber(r.bet) or 0) * #members()
                local curBet = host and S.bet or tonumber(r.bet) or 0
                local oroTxt = require("ui.oro").on() and require("ui.oro").SYMBOL or nil   -- oro infinito: «∞»
                infoText = (oroTxt and (curBet > 0 and I.f("Tu oro: %s. Bote: %d oro.", oroTxt, pot) or I.f("Tu oro: %s.", oroTxt))
                    or (curBet > 0 and I.f("Tu oro: %d. Bote: %d oro.", gold, pot) or I.f("Tu oro: %d.", gold))) ..
                    " " .. I.tr("La apuesta se bloquea al empezar y la gana el ganador.")
                local n, lhh = T.lines(infoText, "ui", 13, vp.w - 62)
                il = n * lhh
                extra = il + 6
            end
            if cy + rowH + extra >= ly - 4 and cy <= ly + lh + 4 then
                T.rrect(vp.x, cy, vp.w - ((S.ruMax or 0) > 0 and 10 or 0), rowH + extra - 4, 8, {.11,.08,.15}, .8)
                local labelW = cx - x0 - 10
                T.text(f.label, x0 + 6, cy + 11, "ui", 16, T.paper, labelW)
                local ctrlY = cy + 5
                if f.kind == "switch" then
                    local v = rules[key]; if v == nil then v = f.default end
                    drawSwitch(app, key, cx, ctrlY, v and true or false, host, function(nv) edit(app, key, nv) end)
                elseif isBet then
                    local cur = host and S.bet or tonumber(r.bet) or 0
                    drawChoice(app, key, cx, ctrlY, {options = betOpts(gold)}, cur, host, function(nv) edit(app, "bet", nv) end)
                else
                    local v = rules[key]; if v == nil then v = f.default end
                    drawChoice(app, key, cx, ctrlY, f, v, host, function(nv) edit(app, key, nv) end)
                end
                if infoText then
                    T.icon("coin", x0 + 14, cy + rowH + 4 + 8, 8, T.gold)
                    T.text(infoText, x0 + 30, cy + rowH - 2, "ui", 13, T.muted, vp.w - 62)
                end
            end
            cy = cy + rowH + extra + 2
            total = total + rowH + extra + 2
        end
    end
    g.setScissor()
    FP.clipHits(app, hits0, vp)
    local max = math.max(0, total - lh)
    S.ruMax = max
    S.ruTarget = math.max(0, math.min(max, S.ruTarget))
    if max > 0 then
        local bx = RUX + RUW - 12 - 6
        T.rrect(bx, ly, 6, lh, 3, {.03,.02,.05}, .8)
        local kh = math.max(28, lh * lh / total)
        local ky = ly + (lh - kh) * (S.ruScroll / max)
        T.rrect(bx, ky, 6, kh, 3, T.goldDk, 1)
    end
end

-- Barra inferior ----------------------------------------------------------------------------------------------------------------
local function drawBottom(app)
    local by = 606
    T.button(app, "lb_leave", "Salir de la sala", 40, by + 6, 190, 54, function() leave(app) end,
        {style = "danger", size = 17, disabled = S.countdown ~= nil})
    T.button(app, "lb_invite", "Invitar amigos", 244, by + 6, 220, 54, function() S.drawerOpen = not S.drawerOpen end,
        {style = "normal", size = 17, icon = "amigos", disabled = S.countdown ~= nil})
    -- mensaje de la zona central (2 líneas fijas)
    local zx, zw = 480, 380
    local text, col
    local block = startBlock(app)
    if S.msg then text, col = S.msg, T.red
    elseif isHost() then
        if block then text, col = block, T.muted else text, col = "Todo listo. Puedes empezar.", T.green end
    else
        local m = myMember()
        local why = Ld.problem(app, {mine = true})
        if why then text, col = I.tr("Tu mazo no cumple las normas de la sala:") .. " " .. I.tr(why), T.red
        elseif m and m.ready then text, col = "Esperando a que el anfitrión empiece.", T.muted
        else text, col = "Pulsa «Estoy listo» cuando quieras jugar.", T.muted end
    end
    if col == T.muted and text:sub(1, 9) == "Esperando" then
        -- espera (a que estén listos / a que el anfitrión empiece): bloque común compacto
        WS.block(app, {x = zx + zw / 2, y = by + 6 + 17, compact = true, text = text, logo = WS.logo(room().mode),
            secs = WS.elapsed(app, "lobby" .. tostring(room().id) .. text), maxw = zw, size = 15})
    else
        local n, lhh = T.lines(text, "ui", 15, zw)
        T.text(text, zx, by + 6 + (54 - math.min(n, 2) * lhh) / 2, "ui", 15, col, zw, "center")
    end
    -- listo / empezar
    local bx, bw = 876, 364
    if isHost() then
        T.button(app, "lb_start", "EMPEZAR", bx, by, bw, 60, function() startGame(app) end,
            {style = "gold", size = 28, font = "display", disabled = block ~= nil or S.busy or S.countdown ~= nil, pulse = block == nil and not S.busy and not S.countdown})
    else
        local m = myMember()
        local ready = m and m.ready
        T.button(app, "lb_ready", ready and "Quitar «listo»" or "ESTOY LISTO", bx, by, bw, 60, function() toggleReady(app) end,
            {style = ready and "ghost" or "gold", size = ready and 20 or 26, font = ready and "ui" or "display", disabled = m == nil or S.busy or S.countdown ~= nil,
             pulse = not ready and not S.busy and not S.countdown})
    end
end

-- Panel lateral de amigos (invitar).
local DW = 420
local function drawerX(e) return T.X1 - (DW + 14) * e end
local function drawDrawer(app)
    local e = ease(S.drawer)
    if e <= 0.001 then return end
    local x = drawerX(e)
    T.fill({.02,.01,.03}, .45 * e)
    local y, h = 92, 612
    T.panel(x, y, DW, h, {gold = true})
    T.text("Invitar amigos", x + 20, y + 12, "display", 24, T.gold, DW - 80)
    T.button(app, "lb_dclose", "", x + DW - 48, y + 12, 34, 34, function() S.drawerOpen = false end, {style = "ghost", icon = "x", size = 16, r = 6})
    local set = {}
    for _, m in ipairs(members()) do set[m.user_id] = true end
    friends:draw(app, x + 4, y + 54, DW - 8, h - 62, {
        room_id = room().id, members = set, inviteOnly = true,
        onJoin = function(state) app:go("lobby", {state = state, back = S.back}) end,
        onProfile = function(uid) PV.open(app, Social.find(uid) or {user_id = uid}) end,
    })
end

local function drawCountdown(app)
    local c = S.countdown
    if not c then return end
    local k = app.t - c.t0
    local old = T.gAlpha
    T.fill({.02,.01,.03}, math.min(.9, k * 2))
    local n = math.max(1, math.ceil(c.dur - k))
    local frac = (c.dur - k) % 1
    local motion = app.data.options.motion
    local sz = motion and (96 + 40 * (1 - ease(1 - frac))) or 110
    local a = math.min(1, k * 4)
    T.text("La partida empieza", 0, T.H / 2 - 150, "display", 34, T.gold, T.W, "center", a)
    T.text(tostring(n), 0, T.H / 2 - sz * .6, "display", sz, T.paper, T.W, "center", a)
    local d = def()
    if (tonumber(room().bet) or 0) > 0 then
        T.text(I.f("Apuesta bloqueada: %d oro", room().bet), 0, T.H / 2 + 100, "bold", 20, T.gold, T.W, "center", a)
    end
    T.gAlpha = old
end

function S.draw(app)
    B.draw(app, "menu", .35)
    if not S.state then
        T.text("Abriendo la sala...", 0, T.H / 2 - 12, "ui", 22, T.muted, T.W, "center")
        return
    end
    local k = app.data.options.motion and ease((app.t - S.t0) / .35) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    local oldBlock = app.blockHover
    local overlay = S.drawer > .01 or S.countdown
    if overlay then app.blockHover = true end
    drawHeader(app)
    drawPlayers(app)
    drawRules(app)
    drawBottom(app)
    T.gAlpha = old
    if overlay then
        -- nada de lo de debajo puede pulsarse mientras hay un panel encima
        app.hits = {}
        app.blockHover = oldBlock
    end
    drawDrawer(app)
    drawCountdown(app)
end

-- Entrada -------------------------------------------------------------------------------------------------------------------------------
function S.mousepressed(app, x, y, b)
    if S.countdown then return true end
    if S.drawer > .5 then
        if friends:mousepressed(app, x, y, b) then return true end
        if b == 1 and x < drawerX(1) - 4 then S.drawerOpen = false; return true end
    end
    return false
end
function S.mousereleased(app, x, y, b)
    if S.drawer > .5 then return friends:mousereleased(app, x, y, b) end
end
function S.textinput(app, text) if S.drawer > .5 then friends:textinput(app, text) end end
function S.wheelmoved(app, dx, dy)
    if S.drawer > .5 then friends:wheelmoved(app, dx, dy); return end
    local function over(vp) return vp and T.inside(vp.x, vp.y, vp.w, vp.h, app.mx, app.my) end
    if over(S.plVp) then S.plTarget = math.max(0, math.min(S.plMax or 0, S.plTarget - dy * 50))
    elseif over(S.ruVp) then S.ruTarget = math.max(0, math.min(S.ruMax or 0, S.ruTarget - dy * 50)) end
end
function S.keypressed(app, key)
    if S.countdown then return true end
    if S.drawer > .5 and friends:keypressed(app, key) then return true end
    if key == "escape" then
        if S.drawerOpen then S.drawerOpen = false else leave(app) end
        return true
    end
end

return S
