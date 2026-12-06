-- Panel de un modo (lo abre JUGAR en el menú online): Crear sala, Unirse con código y Partida rápida (cola).
-- Es una capa dentro de la escena online_menu (los modales del juego no reciben texto, y aquí hay un campo de código).
--   local MP = require("online.modepanel")
--   MP.open(app, "duel") ; MP.draw(app) ; MP.mousepressed/keypressed/textinput(...) ; MP.update(app, dt) ; MP.isOpen()
require("online.i18n")
local utf8 = require("utf8")
local T = require("ui.theme")
local Api = require("online.api")
local Auth = require("online.auth")
local Err = require("online.errors")
local Modes = require("online.modes")
local Presence = require("online.presence")
local I = require("online.i18n")
local g = love.graphics
local UI_ = require("online.ui")
local function UI_raw(...) return UI_.userText(...) end

local MP = {}

local st = {open = false, mode = nil, t0 = 0, code = "", focus = false, players = nil, busy = nil, msg = nil, msgT = 0,
    queue = nil, qPoll = 0, qBusy = false, closing = nil}
local rects = {}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function say(app, text, kind) st.msg, st.msgT, st.msgKind = text, app.t, kind or "err" end

function MP.isOpen() return st.open end
function MP.searching() return st.queue ~= nil end

function MP.open(app, id)
    local d = Modes.get(id)
    if not d then return end
    st.open, st.mode, st.t0, st.code, st.focus, st.busy, st.msg, st.closing = true, id, app.t, "", false, nil, nil, nil
    st.players = Modes.maxPlayers(id)
end

local function setFocus(app, on)
    st.focus = on
    pcall(love.keyboard.setKeyRepeat, on)
    if app.mobile then pcall(love.keyboard.setTextInput, on) end
end

local function cancelQueue(app, done)
    if not st.queue then if done then done() end return end
    st.queue = nil
    Presence.clear()
    Api.queue_leave(function(ok, data)
        -- si justo te habían emparejado, la partida sigue adelante
        if ok and type(data) == "table" and data.status == "matched" and data.room_id then
            MP.enterMatch(app, data.room_id)
        elseif done then done() end
    end)
end

function MP.close(app)
    if not st.open then return end
    setFocus(app, false)
    if st.queue then cancelQueue(app) end
    st.closing = app.t
end

-- Entra en la partida que la cola ha creado (duelo o ranked): se lee la sala y se abre la escena del modo.
function MP.enterMatch(app, roomId)
    Api.room_state(roomId, function(ok, data, err)
        st.queue = nil
        if not ok then say(app, Err.text(err, "No se pudo abrir la partida.")); return end
        if type(data) == "table" and data.room == nil and type(data[1]) == "table" then data = data[1] end
        st.open = false
        if not Modes.open(app, data, "online_menu") then
            app:notify("Este modo todavía no está disponible en esta versión.", T.red)
        end
    end)
end

-- Acciones -----------------------------------------------------------------------------------------------------------------
local function createRoom(app)
    local d = Modes.get(st.mode)
    if st.busy then return end
    st.busy = "create"; st.msg = nil
    Api.room_create(st.mode, Modes.defaultRules(st.mode), 0, Modes.maxPlayers(st.mode, st.players), function(ok, data, err)
        st.busy = nil
        if not ok then say(app, Err.text(err, "No se pudo crear la sala.")); return end
        if type(data) == "table" and data.room == nil and type(data[1]) == "table" then data = data[1] end
        st.open = false
        app:go("lobby", {state = data, back = "online_menu"})
    end)
end

local function joinRoom(app)
    if st.busy then return end
    if #st.code ~= 6 then say(app, "El código tiene 6 letras."); return end
    st.busy = "join"; st.msg = nil
    setFocus(app, false)
    Api.room_join(st.code, function(ok, data, err)
        st.busy = nil
        if not ok then say(app, Err.text(err, "No se pudo entrar en la sala.")); return end
        if type(data) == "table" and data.room == nil and type(data[1]) == "table" then data = data[1] end
        st.open = false
        app:go("lobby", {state = data, back = "online_menu"})
    end)
end

local function startQueue(app)
    local d = Modes.get(st.mode)
    if st.busy or st.queue or not d or not d.queue then return end
    -- pantalla de búsqueda de rival (parte «duelo»): la cola, la espera animada y la entrada a la partida
    if d.queueScene and Modes.hasScene(d.queueScene) then
        st.open = false
        setFocus(app, false)
        app:go(d.queueScene, {mode = d.queue, back = "online_menu"})
        return
    end
    st.busy = "queue"; st.msg = nil
    Api.queue_join(d.queue, nil, function(ok, data, err)
        st.busy = nil
        if not ok then say(app, Err.text(err, "No se pudo buscar partida.")); return end
        if type(data) == "table" and data.status == "matched" and data.room_id then MP.enterMatch(app, data.room_id); return end
        st.queue = {t0 = app.t}
        st.qPoll = 0
        Presence.set("online", "Buscando partida")
    end)
end

function MP.update(app, dt)
    if st.closing and app.t - st.closing > .2 then st.open, st.closing = false, nil end
    if st.msg and app.t - st.msgT > 5 then st.msg = nil end
    if st.queue and st.open then
        st.qPoll = st.qPoll + dt
        if st.qPoll >= 1.5 and not st.qBusy then
            st.qPoll = 0
            st.qBusy = true
            Api.queue_poll(function(ok, data, err)
                st.qBusy = false
                if not st.queue then return end
                if not ok then
                    if err and err.status ~= 0 then st.queue = nil; Presence.clear(); say(app, Err.text(err)) end
                    return
                end
                if type(data) ~= "table" then return end
                if data.status == "matched" and data.room_id then
                    st.queue = nil
                    MP.enterMatch(app, data.room_id)
                elseif data.status == "idle" then
                    st.queue = nil
                    Presence.clear()
                    say(app, "No se ha encontrado rival. Inténtalo de nuevo.")
                end
            end)
        end
    end
end

-- Entrada ------------------------------------------------------------------------------------------------------------------------
function MP.textinput(app, text)
    if not st.open or not st.focus or st.busy then return false end
    local c = st.code
    for _, cp in utf8.codes(text) do
        local ch = utf8.char(cp):upper()
        if ch:match("^[A-Z]$") and #c < 6 then c = c .. ch end
    end
    st.code = c
    st.msg = nil
    return true
end

function MP.keypressed(app, key)
    if not st.open then return false end
    if key == "escape" then
        if st.focus then setFocus(app, false) else MP.close(app) end
        return true
    end
    if st.focus then
        if key == "backspace" then st.code = st.code:sub(1, #st.code - 1); st.msg = nil
        elseif key == "return" or key == "kpenter" then joinRoom(app)
        elseif key == "v" and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
            local ok, clip = pcall(love.system.getClipboardText)
            if ok and clip then MP.textinput(app, (clip:gsub("[%s%-]+", ""))) end
        end
        return true
    end
    return true
end

function MP.mousepressed(app, x, y, b)
    if not st.open then return false end
    if st.focus then
        local r = rects.field
        if not (r and T.inside(r.x, r.y, r.w, r.h, x, y)) then setFocus(app, false) end
    end
    local p = rects.panel
    if b == 1 and p and not T.inside(p.x, p.y, p.w, p.h, x, y) and not st.busy then MP.close(app); return true end
    return false
end

-- Dibujo -----------------------------------------------------------------------------------------------------------------------------
local PW = 700

local function card(x, y, w, h)
    T.rrect(x, y, w, h, 10, {.05,.03,.08}, .6)
    T.rrect(x, y, w, h, 10, {.12,.09,.17}, .96)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 10, T.line, 1, "line")
end

function MP.draw(app)
    rects = {}
    if not st.open then return end
    local d = Modes.get(st.mode)
    if not d then return end
    local k = app.data.options.motion and ease((app.t - st.t0) / .22) or 1
    if st.closing then k = k * (1 - ease((app.t - st.closing) / .2)) end
    local old = T.gAlpha
    T.gAlpha = old * k
    T.fill({.02,.01,.03}, .88)
    local entries = {}
    for _, e in ipairs(d.entries or {}) do entries[e] = true end
    local nsec = (entries.create and 1 or 0) + (entries.join and 1 or 0) + (entries.quick and 1 or 0)
    local descN, descLH = T.lines(d.desc or "", "body", 16, PW - 80)
    local secH, gap = 84, 12
    local ph = 26 + 48 + 8 + descN * descLH + 18 + nsec * secH + (nsec - 1) * gap + 12 + 36 + 14 + 48 + 22
    local px, py = (T.W - PW) / 2, math.floor((T.H - ph) / 2) + (1 - k) * 14
    rects.panel = {x = px, y = py, w = PW, h = ph}
    T.panel(px, py, PW, ph, {gold = true})
    local ok = Modes.available(d)
    -- título
    T.icon(d.icon or "question", px + 52, py + 50, 22, T.gold)
    T.text(d.label, px + 88, py + 26, "display", 36, T.gold, PW - 130)
    local cy = py + 26 + 48 + 8
    T.text(d.desc or "", px + 40, cy, "body", 16, T.paper, PW - 80)
    cy = cy + descN * descLH + 18
    local cx, cw = px + 24, PW - 48
    local locked = not ok
    -- sección: crear sala
    if entries.create then
        card(cx, cy, cw, secH)
        T.text("Crear sala", cx + 20, cy + 14, "bold", 19, T.paper, 216)
        T.text("Eliges las normas y esperas a tus amigos.", cx + 20, cy + 40, "ui", 14, T.muted, 216)
        local p = d.players or {min = 2, max = 2, default = 2}
        local bx = cx + cw - 20 - 190
        T.button(app, "mp_create", "Crear sala", bx, cy + 20, 190, 48, function() createRoom(app) end,
            {style = "gold", size = 19, disabled = locked or st.busy ~= nil or st.queue ~= nil})
        if p.max > p.min then
            local step = p.step or 1
            local sx = bx - 16 - 176
            T.text("Jugadores", sx, cy + 8, "ui", 13, T.muted, 176, "center")
            T.button(app, "mp_pl_m", "<", sx, cy + 30, 36, 36, function() st.players = math.max(p.min, st.players - step) end,
                {style = "ghost", size = 18, font = "bold", disabled = st.players <= p.min})
            local label = tostring(st.players)
            T.text(label, sx + 40, cy + 33, "bold", 22, T.gold, 96, "center")
            T.button(app, "mp_pl_p", ">", sx + 140, cy + 30, 36, 36, function() st.players = math.min(p.max, st.players + step) end,
                {style = "ghost", size = 18, font = "bold", disabled = st.players >= p.max})
            if p.perTeam then
                T.text(I.f("%d por equipo", math.floor(st.players / 2)), sx, cy + 68, "ui", 12, T.faint, 176, "center")
            end
        end
        cy = cy + secH + gap
    end
    -- sección: unirse con código
    if entries.join then
        card(cx, cy, cw, secH)
        T.text("Unirse con código", cx + 20, cy + 14, "bold", 19, T.paper, 250)
        T.text("Escribe el código de 6 letras de la sala.", cx + 20, cy + 40, "ui", 14, T.muted, 250)
        local bx = cx + cw - 20 - 140
        local fw = 190
        local fx = bx - 12 - fw
        rects.field = {x = fx, y = cy + 20, w = fw, h = 48}
        local over = T.inside(fx, cy + 20, fw, 48, app.mx, app.my) and not app.blockHover
        st.fa = (st.fa or 0) + (((st.focus and 1) or (over and .5 or 0)) - (st.fa or 0)) * math.min(1, app.dt * 14)
        T.rrect(fx, cy + 20, fw, 48, 7, {.05,.04,.08}, .95)
        T.rrect(fx + .5, cy + 20.5, fw - 1, 47, 7, T.mix(T.line, T.gold, st.fa), 1, "line")
        if st.code == "" and not st.focus then
            T.text("ABCDEF", fx, cy + 31, "display", 22, T.faint, fw, "center", .5)
        else
            local nt = T.noOutline; T.noOutline = true
            T.spaced(st.code, fx + 8, cy + 30, "display", 24, T.paper, fw - 16, "center", .3)
            T.noOutline = nt
            if st.focus and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then
                local tw = st.code == "" and 0 or (T.width(st.code, "display", 24) + .3 * 24 * (#st.code - 1))
                T.color(T.gold); g.rectangle("fill", fx + fw / 2 + tw / 2 + 4, cy + 30, 2, 28)
            end
        end
        T.hit(app, fx, cy + 20, fw, 48, function() setFocus(app, true) end)
        T.button(app, "mp_join", "Unirse", bx, cy + 20, 140, 48, function() joinRoom(app) end,
            {style = "normal", size = 18, disabled = locked or st.busy ~= nil or #st.code ~= 6 or st.queue ~= nil})
        cy = cy + secH + gap
    end
    -- sección: partida rápida (cola)
    if entries.quick then
        card(cx, cy, cw, secH)
        local title = d.queue == "ranked" and "Buscar partida clasificatoria" or "Partida rápida"
        T.text(title, cx + 20, cy + 14, "bold", 19, T.paper, 380)
        if st.queue then
            local secs = math.floor(app.t - st.queue.t0)
            local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
            UI_raw(I.tr("Buscando rival") .. dots .. " " .. string.format("%d:%02d", math.floor(secs / 60), secs % 60), cx + 20, cy + 44, "ui", 15, T.gold, 380)
            T.button(app, "mp_qcancel", "Cancelar", cx + cw - 20 - 190, cy + 20, 190, 48, function() cancelQueue(app) end, {style = "danger", size = 18})
        else
            local hint = d.queue == "ranked" and "Rival de tu nivel. Puntuación Elo, sin apuesta." or "Te emparejamos con otro jugador al instante."
            T.text(hint, cx + 20, cy + 42, "ui", 14, T.muted, 380)
            T.button(app, "mp_queue", "Buscar partida", cx + cw - 20 - 190, cy + 20, 190, 48, function() startQueue(app) end,
                {style = "gold", size = 18, disabled = locked or st.busy ~= nil})
        end
        cy = cy + secH + gap
    end
    cy = cy - gap + 12
    -- mensaje (zona fija de 2 líneas)
    local msg, col
    if locked then msg, col = "Este modo está en preparación.", T.muted
    elseif st.busy then
        msg, col = I.tr(st.busy == "create" and "Creando la sala" or st.busy == "join" and "Entrando en la sala" or "Buscando rival") .. string.rep(".", math.floor(app.t * 2.5) % 4), T.gold
    elseif st.msg then msg, col = st.msg, T.red end
    if msg then T.text(msg, px + 40, cy, "ui", 15, col, PW - 80, "center") end
    cy = cy + 36 + 14
    T.button(app, "mp_close", "Cerrar", px + PW / 2 - 100, cy, 200, 48, function() MP.close(app) end,
        {style = "ghost", size = 17, disabled = st.queue ~= nil and false})
    T.gAlpha = old
end

return MP
