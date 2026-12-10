-- Amigos: buscador con autocompletado, solicitudes, lista con estado en directo, invitar y unirse a su sala.
-- Escena «friends»; se abre con app:go("friends", {back = "menu"}). El contenido es el panel reutilizable
-- online/friendspanel.lua (el mismo que usa la sala previa como panel lateral).
require("online.i18n")
local T = require("ui.theme")
local B = require("ui.backdrop")
local UI = require("online.ui")
local Auth = require("online.auth")
local Api = require("online.api")
local Social = require("online.social")
local FP = require("online.friendspanel")
local PV = require("online.profileview")
local Presence = require("online.presence")
local Mode = require("appmode")
local S = {}

local panel = FP.new("fr")
S.back = "menu"
S.t0 = 0

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

-- Presencia: Vesperal Online siempre está «en línea».
Presence.registerScene("friends", "online", "Mirando sus amigos")

function S.enter(app, args)
    args = args or {}
    S.back = args.back or Mode.home()
    if S.back == "friends" or S.back == "login" then S.back = Mode.home() end
    S.t0 = app.t
    panel:enter(app)
end

local function leave(app) app:go(S.back or Mode.home()) end

local PW, PH = 760, 584
local function ctxFor(app)
    local room = Social.room
    return {
        room_id = room and room.id or nil,
        members = room and room.members or nil,
        onJoin = function(state) app:go("lobby", {state = state, back = S.back}) end,
        onProfile = function(uid) PV.open(app, Social.find(uid) or {user_id = uid}, {full = true, backArgs = {back = S.back}}) end,
    }
end

function S.update(app, dt) panel:update(app, dt) end

function S.draw(app)
    B.draw(app, "menu", .35)
    local k = app.data.options.motion and ease((app.t - S.t0) / .35) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    T.text("Amigos", 56, 36, "display", 42, T.gold)
    T.text("Busca jugadores, mira qué hacen y juega con ellos.", 58, 90, "ui", 17, T.muted)
    T.button(app, "fr_back", "Volver", 1110, 38, 130, 42, function() leave(app) end, {style = "ghost", size = 17})
    local px, py = (T.W - PW) / 2, 112 - (1 - k) * 16
    T.panel(px, py, PW, PH, {gold = true, dark = .15})
    if not Auth.loggedIn() then
        T.text("Inicia sesión para ver a tus amigos.", px + 40, py + 150, "ui", 20, T.paper, PW - 80, "center")
        T.button(app, "fr_login", "Iniciar sesión", px + PW / 2 - 130, py + 220, 260, 52, function() app:go("login", {back = "friends"}) end,
            {style = "gold", size = 19})
    else
        -- cabecera: tú
        UI.avatar(app, px + 24, py + 16, 40, 1, 0)
        UI.dot(app, px + 24 + 38, py + 16 + 38, 5, UI.state())
        UI.userText(UI.fit(Auth.username() or "...", "bold", 20, 320), px + 78, py + 16, "bold", 20, T.paper, 320)
        T.text(UI.stateText(), px + 78, py + 41, "ui", 14, T.muted, 320)
        T.button(app, "fr_me", "Mi perfil", px + PW - 24 - 150, py + 18, 150, 38, function() app:go("profile", {back = "friends", backArgs = {back = S.back}}) end,
            {style = "normal", size = 16})
        do   -- bandeja de trueques (con el aviso rojo de los recibidos)
            local Tr = require("online.trades")
            local bx = px + PW - 24 - 150 - 166
            T.button(app, "fr_trades", "Trueques", bx, py + 18, 156, 38, function() app:go("trades", {back = "friends", backArgs = {back = S.back}}) end,
                {style = "normal", size = 16, icon = Tr.icon("trueque")})
            local n = Tr.incomingCount()
            if n > 0 then
                T.color({.03,.02,.05}); love.graphics.circle("fill", bx + 150, py + 20, 12, 20)
                T.color(T.red); love.graphics.circle("fill", bx + 150, py + 20, 10, 20)
                T.text(tostring(math.min(n, 99)), bx + 139, py + 12, "bold", 13, {1,1,1}, 22, "center")
            end
        end
        T.color(T.line, .6); love.graphics.rectangle("fill", px + 20, py + 68, PW - 40, 1)
        if not Api.available() then
            T.text("Sin conexión con el servidor.", px + 40, py + 200, "ui", 18, T.muted, PW - 80, "center")
        else
            panel:draw(app, px, py + 76, PW, PH - 84, ctxFor(app))
        end
    end
    T.gAlpha = old
end

function S.mousepressed(app, x, y, b) return panel:mousepressed(app, x, y, b) end
function S.mousereleased(app, x, y, b) return panel:mousereleased(app, x, y, b) end
function S.textinput(app, text) panel:textinput(app, text) end
function S.wheelmoved(app, dx, dy) panel:wheelmoved(app, dx, dy) end
function S.keypressed(app, key)
    if panel:keypressed(app, key) then return true end
    if key == "escape" then leave(app); return true end
end

return S
