-- Panel de amigos superpuesto (como el de Steam): Shift derecho en CUALQUIER pantalla (juego normal, menú, partidas
-- online, sala) lo abre o lo cierra. Se desliza desde la derecha sobre el juego atenuado y reutiliza el panel de amigos
-- del menú online (online/friendspanel.lua): foto, estado y presencia, buscador, solicitudes, Invitar y Unirse.
--   * Invitar: a tu sala si estás en una; si no, crea una sala de duelo, invita y te lleva a ella.
--     Durante una partida online no se puede invitar (la partida ya empezó): se avisa con un texto.
--   * En las partidas online NO se pausa nada: el tiempo del turno sigue corriendo (se avisa abajo).
--   * Esc o Shift derecho lo cierran; un clic fuera, también. Sin sesión, enseña el acceso a «Iniciar sesión».
-- main.lua lo engancha con app.onlineKey / onlineText / onlineRelease / onlineWheel / onlineBlocks (init.lua).
local T = require("ui.theme")

local O = {}
local st = {open = false, t0 = 0, closing = nil, panel = nil}

local PW = 460                       -- ancho del panel
local MATCH_SCENES = {match_duel = true, duel = true, coop = true, coop_game = true, relay = true, ffa = true}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function Auth() return require("online.auth") end
local function Social() return require("online.social") end

function O.isOpen() return st.open end
function O.blocks() return st.open end

local function panel()
    if not st.panel then st.panel = require("online.friendspanel").new("overlay") end
    return st.panel
end

function O.open(app)
    if st.open then return end
    st.open, st.t0, st.closing = true, app.t, nil
    if Auth().loggedIn() then pcall(function() panel():enter(app) end) end
    app:play("tap")
end

function O.close(app)
    if not st.open or st.closing then return end
    st.closing = app.t
    if st.panel then pcall(function() st.panel:setFocus(app, false) end) end
end

function O.toggle(app)
    if st.open and not st.closing then O.close(app) else O.open(app) end
end

local function inMatch(app) return MATCH_SCENES[app.sceneName or ""] == true end

-- Sala actual (para Invitar): la de la sala previa si estás en una.
local function myRoom()
    local r = Social().room
    if type(r) == "table" then
        local room = r.room or r
        if room.id and (room.status == nil or room.status == "lobby") then
            local members = {}
            for _, m in ipairs(r.members or {}) do if m.user_id then members[m.user_id] = true end end
            return room.id, members
        end
    end
    return nil
end

-- Invitar sin sala: se crea una de duelo, se invita y se va a ella.
local function inviteNew(app, f, fp)
    if st.creating then return end
    st.creating = true
    local Api = require("online.api")
    local Modes = require("online.modes")
    Api.room_create("duel", Modes.defaultRules("duel"), 0, Modes.maxPlayers("duel"), function(ok, data, err)
        if not ok then
            st.creating = false
            fp:say(app, require("online.errors").text(err, "No se pudo crear la sala."), "err")
            return
        end
        if type(data) == "table" and data.room == nil and type(data[1]) == "table" then data = data[1] end
        local rid = data and data.room and data.room.id
        Social().invite(f.user_id, rid, function(okI, _, msg)
            st.creating = false
            if not okI then app:notify(msg or require("online.i18n").tr("No se pudo invitar."), T.red) end
            st.open, st.closing = false, nil
            app:go("lobby", {state = data, back = app.sceneName == "lobby" and "menu" or (app.sceneName or "menu")})
        end)
    end)
end

local function ctxFor(app)
    local fp = panel()
    local rid, members = myRoom()
    local ctx = {room_id = rid, members = members,
        onJoin = function(state) st.open, st.closing = false, nil; app:go("lobby", {state = state, back = "menu"}) end,
        -- la ficha se abre encima de la pantalla actual (también en partida): no se sale de lo que estabas haciendo
        onProfile = function(uid) st.open, st.closing = false, nil; require("online.profileview").open(app, Social().find(uid) or {user_id = uid}) end}
    if inMatch(app) then ctx.inviteOnly = true
    elseif not rid then ctx.onInviteNew = function(f) inviteNew(app, f, fp) end end
    return ctx
end

function O.update(app, dt)
    if st.closing and app.t - st.closing > .2 then st.open, st.closing = false, nil end
    if st.open and st.panel and Auth().loggedIn() then
        pcall(function() st.panel:update(app, dt); st.panel:dragUpdate(app) end)
    end
end

local function rect(app)
    local k = app.data.options.motion and ease((app.t - st.t0) / .22) or 1
    if st.closing then k = k * (1 - ease((app.t - st.closing) / .2)) end
    local x = T.W - (PW + 16) * k
    return x, 16, PW, T.H - 32, k
end

function O.draw(app)
    if not st.open then return end
    local x, y, w, h, k = rect(app)
    -- el juego queda atenuado detrás; los clics del fondo no llegan (main.lua da antes el clic al panel)
    app.hits = {}
    app.tip = nil
    app.blockHover = false
    T.fill({.02, .01, .03}, .62 * k)
    T.panel(x, y, w, h, {gold = true, dark = .15})
    T.text("Amigos", x + 22, y + 14, "display", 30, T.gold, w - 150)
    T.button(app, "ov_close", "Cerrar", x + w - 22 - 110, y + 16, 110, 38, function() O.close(app) end, {style = "ghost", size = 15})
    local foot = 30
    T.text("Shift derecho o Esc para cerrar", x + 20, y + h - 26, "ui", 12, T.faint, w - 40, "center")
    if inMatch(app) then
        foot = 52
        T.text("La partida sigue: el tiempo del turno no se detiene.", x + 20, y + h - 48, "ui", 13, T.muted, w - 40, "center")
    end
    if not Auth().loggedIn() then
        T.text("Inicia sesión para ver a tus amigos e invitarlos a jugar.", x + 30, y + 150, "ui", 18, T.paper, w - 60, "center")
        T.button(app, "ov_login", "Iniciar sesión", x + w / 2 - 120, y + 230, 240, 50, function()
            st.open, st.closing = false, nil
            app:go("login", {back = app.sceneName or "menu"})
        end, {style = "gold", size = 18})
    else
        pcall(function() panel():draw(app, x, y + 64, w, h - 72 - foot, ctxFor(app)) end)
    end
    T.drawTooltip(app)
end

-- Entrada (devuelven true si el panel se queda el evento) -------------------------------------------------------------
function O.key(app, key)
    if key == "rshift" then O.toggle(app); return true end
    if not st.open then return false end
    if st.panel and Auth().loggedIn() then
        local ok, used = pcall(st.panel.keypressed, st.panel, app, key)
        if ok and used then return true end
    end
    if key == "escape" then O.close(app) end
    return true                         -- con el panel abierto, ninguna tecla llega al juego
end

function O.text(app, text)
    if not st.open then return false end
    if st.panel and Auth().loggedIn() then pcall(st.panel.textinput, st.panel, app, text) end
    return true
end

function O.click(app, x, y, b)
    if not st.open then return false end
    local px, py, pw, ph = rect(app)
    if not T.inside(px, py, pw, ph, x, y) then
        if b == 1 then O.close(app) end
        return true
    end
    if st.panel and Auth().loggedIn() then
        local ok, used = pcall(st.panel.mousepressed, st.panel, app, x, y, b)
        if ok and used then return true end
    end
    if b == 1 then app.clickHits(x, y) end
    return true
end

function O.release(app, x, y, b)
    if not st.open then return false end
    if st.panel then pcall(st.panel.mousereleased, st.panel, app, x, y, b) end
    return true
end

function O.wheel(app, dx, dy)
    if not st.open then return false end
    if st.panel then pcall(st.panel.wheelmoved, st.panel, app, dx, dy) end
    return true
end

-- Engancha el panel a main.lua (se llama siempre al arrancar, haya o no servidor configurado).
function O.install(app)
    if app.__overlay then return end
    app.__overlay = true
    app.onlineKey = O.key
    app.onlineText = O.text
    app.onlineRelease = O.release
    app.onlineWheel = O.wheel
    app.onlineBlocks = O.blocks
    app.onlineDraw = function(a)
        pcall(function() require("online.cosfx").liveDraw(a) end)   -- efecto de entrada/victoria equipado (encima de la escena)
        if O.noticesDraw then pcall(O.noticesDraw, a) end
        O.draw(a)
    end
    app.onlineClick = function(a, x, y, b)
        if O.click(a, x, y, b) then return true end
        if O.noticesClick then return O.noticesClick(a, x, y, b) end
        return false
    end
    if not app.onlineUpdate then app.onlineUpdate = function(dt) O.update(app, dt) end end
end

-- Avisos de invitación (online/notices.lua): se dibujan debajo del panel y reciben el clic después.
function O.setNotices(draw, click) O.noticesDraw, O.noticesClick = draw, click end

return O
