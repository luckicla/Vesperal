-- Menú principal de Vesperal Online: es el MISMO menú del juego (scenes/menu.lua: logotipo, cartas flotantes, fondo,
-- columna de botones, barra inferior, mods y versión). scenes/menu.lua llama aquí solo en el modo online
-- (app.mode == "online") para lo que cambia:
--   * el logotipo de Vesperal Online (art/ui/logo_vesperial_online.png, que carga scenes/menu.lua; si falta, art/ui/logo_online.png;
--     si falta, el normal con el rótulo «Online»);
--   * la columna: Jugar (abre el selector de modos, online/modepanel.lua) y Bazar, Tienda, Álbum, Amigos, Clasificación,
--     Inventario (todo lo comprado, para equiparlo), Opciones y Salir, con el mismo tamaño y separación que los botones del juego;
--   * las victorias de la barra inferior son las del online;
--   * tu retrato con el marco equipado arriba a la izquierda (abre Mi cuenta).
-- En el juego normal no se carga nunca.
require("online.i18n")
local T = require("ui.theme")
local Auth = require("online.auth")
local UI = require("online.ui")
local Social = require("online.social")
local Presence = require("online.presence")
local Modes = require("online.modes")
local MP = require("online.modepanel")
local Z = require("ui.sello")
local g = love.graphics

local M = {}

local LOGO = "art/ui/logo_online.png"
local logoImg = nil

-- Logotipo de Vesperal Online (con «ONLINE» ya dibujado). nil si no está: el menú usa el normal y escribe «Online».
function M.logo()
    if logoImg == nil then
        logoImg = false
        if love.filesystem.getInfo(LOGO) then
            local img = T.pixelated(LOGO, 4)     -- algo más pixelado, como el del juego normal
            if not img then local ok, i2 = pcall(g.newImage, LOGO); if ok then i2:setFilter("linear", "linear"); img = i2 end end
            logoImg = img or false
        end
    end
    return logoImg or nil
end

function M.enter(app)
    Presence.clear()
    Social.room = nil
    MP.reset(app)
    if Auth.loggedIn() then
        pcall(Social.fetchMe)
        pcall(function() require("online.shop").refreshMine() end)   -- el marco del retrato de arriba a la izquierda
    end
end

local function logged() return Auth.loggedIn() end

-- Jugar: sin sesión lleva a iniciarla; con sesión despliega el selector de modos.
local function play(app)
    if not logged() then app:go("login", {back = "menu", next = "menu"}); return end
    MP.toggle(app)
end

local function quit(app)
    local Menu = require("scenes.menu")
    app.modal = Menu.quitModal(app, 1)
end

-- Botones de la columna (mismo reparto que el menú del juego: 2 por fila y una fila de botones secundarios).
local function items(app)
    local on = logged()
    return {
        {"Bazar", "bag", function() app:go("bazaar", {online = on, back = "menu"}) end},
        {"Tienda", "chest", function() app:go("online_shop", {back = "menu"}) end, not on or not Modes.hasScene("online_shop")},
        {"Álbum", "book", function() app:go("album") end},
        {"Amigos", "amigos", function() app:go("friends", {back = "menu"}) end, not on or not Modes.hasScene("friends"), "friends"},
        {"Clasificación", "crown", function() app:go("leaderboard", {back = "menu"}) end, not on or not Modes.hasScene("leaderboard")},
        {"Inventario", "star", function()
            if on then app:go("online_inventory", {back = "menu"}) else app:go("login", {back = "menu", next = "menu"}) end
        end, on and not Modes.hasScene("online_inventory")},
    }
end

-- Aviso rojo con el número de solicitudes e invitaciones (como el de los mods).
local function badge(x, y, n)
    T.color({.03,.02,.05}); g.circle("fill", x, y, 13, 20)
    T.color(T.red); g.circle("fill", x, y, 11, 20)
    T.text(tostring(math.min(n, 99)), x - 11, y - 8, "bold", 14, {1,1,1}, 22, "center")
end

-- Botones principales del menú del juego en una columna que empieza en y (los del juego: Jugar, rejilla y secundarios).
local function drawMain(app, BX, BW, y, mob, anim)
    local gapX = mob and 22 or 14
    local rowH, btnH, minorH = mob and 76 or 60, mob and 60 or 50, mob and 48 or 40
    local cw = (BW - gapX) / 2
    for i, it in ipairs(items(app)) do
        local bx = BX + ((i - 1) % 2) * (cw + gapX)
        local by = y + math.floor((i - 1) / 2) * rowH
        local ox, a = anim(i)
        local old = T.gAlpha
        T.gAlpha = old * a
        Z.button(app, "m_" .. it[1], it[1], bx + ox, by, cw, btnH, it[3], {kind = "normal", icon = it[2], size = mob and 22 or 20, disabled = it[4]})
        if it[5] == "friends" and logged() then
            local n = Social.incomingCount() + #(Social.invites or {}) + require("online.trades").incomingCount()
            if n > 0 then badge(bx + ox + cw - 6, by + 4, n) end
        end
        T.gAlpha = old
    end
    local sw, sh = mob and 172 or 150, mob and 42 or 36
    local sx = BX + (BW - (2 * sw + gapX)) / 2
    local my2 = y + 3 * rowH + (mob and 14 or 10)
    local ox, a = anim(7)
    local old = T.gAlpha
    T.gAlpha = old * a
    Z.button(app, "m_options", "Opciones", sx + ox, my2, sw, sh, function() app:go("options") end, {kind = "peq", size = mob and 17 or 15})
    Z.button(app, "m_quit", "Salir", sx + sw + gapX + ox, my2, sw, sh, function() quit(app) end, {kind = "peq", size = mob and 17 or 15})
    T.gAlpha = old
end

-- Columna completa (desde el botón Jugar). Con el selector abierto, los modos ocupan el sitio de la rejilla.
function M.column(app, BX, BW, y, mob)
    local open = MP.view() ~= "main"
    local gridY = y + (mob and 92 or 82)
    MP.layout(BX, BW, y, gridY, mob)
    -- rejilla principal: entra y sale deslizándose hacia la izquierda mientras el selector cae desde Jugar
    local out = MP.mainOut(app)       -- 0 visible .. 1 fuera
    if out < 1 then
        local n0 = #app.hits
        local block = app.blockHover
        if open then app.blockHover = true end
        drawMain(app, BX, BW, gridY, mob, function(i)
            local k = math.max(0, math.min(1, out * 1.6 - (i - 1) * .06))
            return -36 * k * k, 1 - k
        end)
        app.blockHover = block
        if open then for i = #app.hits, n0 + 1, -1 do app.hits[i] = nil end end
    end
    MP.draw(app)
    -- Jugar (o el modo elegido) encima: los modos salen de debajo del botón
    if MP.view() == "mode" then
        MP.drawHeader(app, BX, y, BW, 66)
    else
        Z.button(app, "m_new", "Jugar", BX, y, BW, 66, function() play(app) end,
            {kind = "grande", size = 28, font = "display", pulse = not open, selected = open, recolor = Z.HUE.gold})
    end
end

-- Victorias de la barra inferior: las del online (las de las expediciones son de Vesperal). En el sitio de las del juego
-- (x, y del texto de 18 px) y sin pasarse del borde de la barra (maxW): si no cabe, letra algo más pequeña.
function M.drawWins(app, x, y, maxW)
    local st = Social.me and Social.me.stats
    local text = (st and tonumber(st.wins) or 0) .. " victorias online"
    local size = 18
    while size > 14 and T.width(text, "ui", size) > maxW do size = size - 1 end
    T.text(text, x, y + math.floor((18 - size) / 2), "ui", size, T.paper)
end

-- Ficha de la cuenta (arriba a la izquierda) y lo que va por encima del menú.
function M.overlay(app)
    local dx, dy = require("ui.idle").par(app, 1.5)   -- parallax casi imperceptible; los hits no se mueven
    love.graphics.push(); love.graphics.translate(dx, dy)
    UI.chip(app)
    love.graphics.pop()
end

function M.mousepressed(app, x, y, b) return MP.mousepressed(app, x, y, b) end
function M.textinput(app, text) return MP.textinput(app, text) end

function M.keypressed(app, key)
    if MP.keypressed(app, key) then return true end
    if key == "return" or key == "kpenter" then play(app); return true end
    if key == "escape" then quit(app); return true end
end

return M
