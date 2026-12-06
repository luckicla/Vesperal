-- Piezas de interfaz compartidas por las pantallas online: avatar y estado de conexión.
-- Solo usa los recursos del juego (art/retratos/jugador.png, la foto de perfil, T.*).
local T = require("ui.theme")
local V = require("ui.cardview")
local Auth = require("online.auth")
local Net = require("online.net")
local Sync = require("online.sync")
local Config = require("online.config")
local Lang = require("idioma")
local g = love.graphics

local UI = {}
local hv = {}

-- Estado de conexión: "none" (sin sesión), "connecting", "online", "offline" (con sesión pero sin servidor).
function UI.state()
    if not Auth.loggedIn() then return "none" end
    if Auth.verifying() or Sync.state == "loading" then return "connecting" end
    if Net.reachable == false or Sync.state == "error" and Net.reachable ~= true then return "offline" end
    return "online"
end

local STATE_TEXT = {
    none = "Sin sesión",
    connecting = "Conectando...",
    online = "Conectado",
    offline = "Sin conexión con el servidor",
}
function UI.stateText(st) return STATE_TEXT[st or UI.state()] end

local function stateColor(st)
    if st == "online" then return T.green end
    if st == "connecting" then return T.gold end
    if st == "offline" then return T.red end
    return T.faint
end

-- Texto de un usuario (nombres, correos): no se traduce nunca, aunque coincida con una palabra del juego.
function UI.userText(s, x, y, kind, size, c, w, align, a)
    local old = Lang.lang
    Lang.lang = "es"
    T.text(s, x, y, kind, size, c, w, align, a)
    Lang.lang = old
end
function UI.userWidth(s, kind, size)
    local old = Lang.lang
    Lang.lang = "es"
    local r = T.width(s, kind, size)
    Lang.lang = old
    return r
end

-- Recorta con «…» para que quepa en w píxeles.
function UI.fit(s, kind, size, w)
    s = tostring(s or "")
    if UI.userWidth(s, kind, size) <= w then return s end
    while #s > 1 and UI.userWidth(s .. "...", kind, size) > w do
        -- quita un carácter UTF-8 completo
        local cut = #s
        while cut > 1 and s:byte(cut) >= 0x80 and s:byte(cut) < 0xC0 do cut = cut - 1 end
        s = s:sub(1, cut - 1)
    end
    return s .. "..."
end

-- Círculo en pixel art: celdas de px unidades dentro de un radio de rc celdas, centrado en cx, cy.
local function pixelDisc(cx, cy, rc, px)
    local n = math.ceil(rc)
    local x0, y0 = math.floor(cx - rc * px + .5), math.floor(cy - rc * px + .5)
    for j = 0, 2 * n - 1 do
        for i = 0, 2 * n - 1 do
            local dx, dy = i + .5 - n, j + .5 - n
            if dx * dx + dy * dy <= rc * rc then g.rectangle("fill", x0 + i * px, y0 + j * px, px, px) end
        end
    end
end

-- Punto de estado (pixel art, como el resto del juego): borde oscuro, color y un píxel de brillo.
function UI.dot(app, cx, cy, r, st, colOverride)
    local col = colOverride or stateColor(st)
    local px = 2
    local rc = math.max(2, math.floor(r / px + .5))
    T.color({.03,.02,.05}); pixelDisc(cx, cy, rc + 1, px)
    local pulse = 0
    if st == "connecting" and app.data.options.motion then pulse = (math.sin(app.t * 5) * .5 + .5) * .5 end
    T.color(col, .7 + pulse * .3); pixelDisc(cx, cy, rc, px)
    T.color({1,1,1}, .45)
    g.rectangle("fill", math.floor(cx - rc * px + .5) + px * math.floor(rc * .5), math.floor(cy - rc * px + .5) + px * math.floor(rc * .5), px, px)
end

-- Avatar cuadrado con marco en píxeles: la foto de perfil o el retrato por defecto del juego.
function UI.avatar(app, x, y, size, alpha, hover)
    local img
    if V.hasProfile() then img = V.pixelated(V.PROFILE, 32) end
    if not img then img = T.image("art/retratos/jugador.png") end
    local a = alpha or 1
    local border = T.mix(T.goldDk, T.gold, hover or 0)
    T.rrect(x - 4, y - 4, size + 8, size + 8, 6, {.04,.02,.06}, a)
    T.rrect(x - 3, y - 3, size + 6, size + 6, 6, border, a)
    T.rrect(x - 1, y - 1, size + 2, size + 2, 4, {.04,.02,.06}, a)
    if img then
        T.drawCover(img, x, y, size, size, a)
    else
        T.rrect(x, y, size, size, 3, T.panel2, a)
    end
end

-- Fichero de estado del menú principal: avatar + nombre + punto de estado, arriba a la
-- izquierda. Mide 64 px de ancho como máximo para no tocar el logotipo ni los botones
-- (que empiezan en x = 80). Solo se dibuja si hay servidor configurado o sesión.
local function drawChip(app, onClick)
    if not (Config.ok() or Auth.loggedIn()) then return end
    local st = UI.state()
    local size = 44
    local x0 = T.X0 + 12
    local y0 = T.Y0 + 10
    local ax, ay = x0 + 10, y0 + 4
    local over = T.inside(x0 - 4, y0 - 4, 72, size + 8 + 26, app.mx, app.my) and not app.blockHover and not app.modal
    hv.chip = (hv.chip or 0) + ((over and 1 or 0) - (hv.chip or 0)) * math.min(1, app.dt * 14)
    UI.avatar(app, ax, ay - hv.chip, size, st == "none" and .6 or 1, hv.chip)
    UI.dot(app, ax + size - 3, ay + size - 3 - hv.chip, 6, st)
    local label = Auth.loggedIn() and (Auth.username() or "...") or "Entrar"
    if Auth.loggedIn() then
        UI.userText(UI.fit(label, "ui", 12, 64), x0, ay + size + 7, "ui", 12, T.paper, 64, "center")
    else
        T.text(label, x0, ay + size + 7, "ui", 12, T.muted, 64, "center")
    end
    T.hit(app, x0 - 4, y0 - 4, 72, size + 8 + 26, onClick)
    if over then
        local body = UI.stateText(st)
        if st == "none" then body = body .. ". Pulsa para iniciar sesión."
        elseif Sync.pending() > 0 then body = body .. " · " .. Sync.pending() .. " cambios por enviar" end
        T.tooltip(app, "Vesperal Online", body, {x = x0 + 78, y = y0, w = 280})
    end
end

-- Botón de amigos del menú principal del juego normal (icono art/iconos/amigos.png), justo debajo de la ficha de
-- conexión. Lleva una marca roja con las solicitudes de amistad e invitaciones pendientes.
local function drawFriendsButton(app)
    if not Auth.loggedIn() or app.modal then return end
    local Social = require("online.social")
    local sz = app.mobile and 60 or 52
    local x = T.X0 + 12 + (72 - sz) / 2 - 4
    local y = T.Y0 + 98
    local over = T.button(app, "m_friends", "", x, y, sz, sz, function()
        -- el mismo panel superpuesto que Shift derecho (en el móvil, este botón es la forma de abrirlo)
        local okO, O = pcall(require, "online.overlay")
        if okO then O.open(app) else app:go("friends", {back = "menu"}) end
    end,
        {icon = "amigos", size = app.mobile and 30 or 26, style = "ghost", r = 12})
    local n = Social.incomingCount() + #Social.invites
    if n > 0 then
        local bx, by = x + sz - 6, y + 6
        T.color({.03,.02,.05}); g.circle("fill", bx, by, 12, 20)
        T.color(T.red); g.circle("fill", bx, by, 10, 20)
        T.text(tostring(math.min(n, 99)), bx - 11, by - 8, "bold", 13, {1,1,1}, 22, "center")
    end
    if over then
        T.tooltip(app, "Amigos", n > 0 and "Tienes solicitudes o invitaciones pendientes." or "Busca jugadores, mira qué hacen e invítalos a tu sala.",
            {x = x + sz + 12, y = y, w = 260})
    end
end

-- Para el menú principal (con pcall: nada de esto debe poder romper el menú).
function UI.menuChip(app)
    local ok = pcall(drawChip, app, function() app:go("login", {back = "menu"}) end)
    pcall(drawFriendsButton, app)
    return ok
end

-- Para otras pantallas online: UI.chip(app, onClick).
function UI.chip(app, onClick)
    return pcall(drawChip, app, onClick or function() app:go("login", {back = app.sceneName}) end)
end

return UI
