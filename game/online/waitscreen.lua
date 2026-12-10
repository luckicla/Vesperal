-- Pantalla de espera común de Vesperal Online (cola, salas, partidas, cooperativo, relevos, todos contra todos, torneos):
-- el logo del modo arriba, debajo el texto de espera con tres puntitos animados a su derecha (el conjunto centrado) y
-- debajo el tiempo que lleva esperando y, debajo del tiempo, el botón «Cancelar» (rojo, grande, siempre en el mismo sitio).
-- Sin ligas, puntos ni barras. Cada escena pone su panel; el botón lo dibuja este módulo para que sea idéntico en todas.
--
--   W.block(app, {x = centroX, y = arriba, logo = "swords", text = "Buscando rival", secs = 12, color = T.gold,
--                 onCancel = function() ... end, cancelLabel = "Cancelar"})
--   W.block(app, {x =, y =, text =, compact = true, secs = 12, onCancel = fn})   -- versión pequeña (una línea) para avisos
--                                                     dentro de otras pantallas; el botón, pequeño, a la derecha del tiempo
--   W.escape(app)   -- en keypressed: Escape pulsa el «Cancelar» de la espera grande que se está viendo (true si lo hizo)
--   W.confirm(app, {title, text, yes, no, onYes})   -- confirmación común (salir de una partida que ya está en juego)
local T = require("ui.theme")
local VW = require("ui.ventana")
local MU = require("online.match_ui")

local W = {}

-- Indicador de espera: tres puntitos que suben y bajen en ola, rápido (estilo de los chats). Mismo nombre de función que
-- tenía el cubito para no tocar a quien lo usa: W.drawCube(cx, cy, size, t, motion) dibuja los tres puntos centrados en
-- (cx, cy) dentro de un ancho «size». Sin animaciones (Opciones): los tres quietos.
local DOT_PERIOD = .9          -- segundos por ola completa
local DOT_LAG = .14            -- retraso entre un punto y el siguiente (segundos)

function W.drawCube(cx, cy, size, t, motion)
    local g = love.graphics
    local r = math.max(2, math.floor(size * .11 + .5))         -- radio de cada punto
    local step = math.floor(size / 3 + .5)
    local amp = size * .22                                     -- altura del salto
    for i = 0, 2 do
        local x = math.floor(cx + (i - 1) * step + .5)
        local y, a = cy, .55
        if motion then
            local ph = ((t - i * DOT_LAG) % DOT_PERIOD) / DOT_PERIOD
            -- el salto ocupa el primer 55 % del ciclo (sube y baja suave); el resto, en reposo
            local up = ph < .55 and math.sin(ph / .55 * math.pi) or 0
            y = cy - up * amp
            a = .45 + .55 * up
        end
        y = math.floor(y + .5)
        T.color({0,0,0}, .3); g.rectangle("fill", x - r + 1, y - r + 2, r * 2, r * 2)
        T.color({.96,.93,1}, a); g.rectangle("fill", x - r, y - r, r * 2, r * 2)
        T.color({1,1,1}, a * .5); g.rectangle("fill", x - r, y - r, r * 2, math.max(1, math.floor(r * .6)))
    end
    T.color({1,1,1}, 1)
end

function W.logo(mode)
    local ok, Modes = pcall(require, "online.modes")
    local d = ok and Modes.defs and Modes.defs[mode]
    return d and d.icon or "swords"
end

-- Segundos que lleva una espera identificada por `key`: se reinicia solo si la pantalla deja de dibujarse un momento.
local starts = {}
function W.elapsed(app, key)
    local s = starts[key]
    if not s or app.t - s.last > 1.5 then s = {t0 = app.t}; starts[key] = s end
    s.last = app.t
    return app.t - s.t0
end

local function trText(s)
    local ok, I = pcall(require, "idioma")
    return ok and I.tr and I.tr(s) or s
end

-- o = {x = centro horizontal, y = borde superior, logo = nombre de icono de art/iconos, color = color del logo,
--      text = texto de espera, secs = segundos esperando (nil: sin tiempo), t = reloj de la animación, compact = true}
-- Botón «Cancelar» de las esperas: rojo (danger), siempre el mismo tamaño y estilo.
W.CANCEL_W, W.CANCEL_H = 260, 56
local active = nil        -- {fn, t}: el «Cancelar» de la espera grande dibujada en el último fotograma (para Escape)

local function cancelButton(app, o, x, y, w, h, size)
    local label = o.cancelLabel or "Cancelar"
    VW.button(app, o.cancelId or "ws_cancel", label, x, y, w, h, o.onCancel,
        {style = "danger", size = size, disabled = o.cancelDisabled})
end

-- Escape = el botón «Cancelar» de la espera que hay en pantalla. Devuelve true si lo ha pulsado.
function W.escape(app)
    local a = active
    if a and app.t - a.t <= .25 and not app.modal then
        active = nil
        a.fn()
        return true
    end
    return false
end

-- Hay una espera con «Cancelar» en pantalla (dibujada en el último fotograma).
function W.cancellable(app)
    return active ~= nil and app.t - active.t <= .25
end

-- Confirmación común de las esperas que ya son una partida en juego: o = {title, text, yes, no, onYes, onNo}.
function W.confirm(app, o)
    local ow = T.waveAmp
    T.waveAmp = ow * .3
    local ok, r = pcall(W.confirmBody, app, o)
    T.waveAmp = ow
    if not ok then error(r, 0) end
    return r
end
function W.confirmBody(app, o)
    app.modal = {
        outside = function() app.modal = nil; if o.onNo then o.onNo() end end,
        draw = function()
            VW.dim(app, .78)
            local mw = 520
            local title = o.title or "¿Abandonar la partida?"
            local text = o.text or ""
            local nb, lb = T.lines(text, "ui", 17, mw - 80)
            local mh = 28 + 44 + 16 + nb * lb + 30 + 56 + 30
            local x0, y0 = math.floor(T.W / 2 - mw / 2), math.floor(T.H / 2 - mh / 2)
            VW.begin(app, x0, y0, mw, mh)
            T.text(title, x0, y0 + 28, "display", 32, T.red, mw, "center")
            T.text(text, x0 + 40, y0 + 28 + 44 + 16, "ui", 17, T.paper, mw - 80, "center")
            local by = y0 + mh - 30 - 56
            local bw = (mw - 100) / 2
            VW.button(app, "ws_conf_no", o.no or "Seguir esperando", x0 + 40, by, bw, 56, function()
                app.modal = nil; if o.onNo then o.onNo() end
            end, {style = "gold", size = 18})
            VW.button(app, "ws_conf_yes", o.yes or "Abandonar", x0 + 60 + bw, by, bw, 56, function()
                app.modal = nil; o.onYes()
            end, {style = "danger", size = 18})
            VW.finish(app)
        end,
    }
end

-- Devuelve el alto ocupado.
function W.block(app, o)
    if not o.compact then require("ui.cursor").hint(app, "esperar", true) end   -- cursor «esperar» (salvo sobre un botón)
    local ow = T.waveAmp
    T.waveAmp = ow * .3     -- pantallas de espera: la onda apenas se nota
    local ok, r = pcall(W.blockBody, app, o)
    T.waveAmp = ow
    if not ok then error(r, 0) end
    return r
end
function W.blockBody(app, o)
    local motion = app.data.options.motion
    local t = o.t or app.t
    local cx, y = o.x, o.y
    local col = o.color or T.gold
    if o.compact then
        local fs = o.size or 15
        local label = trText(o.text or "")
        local f = T.font("ui", fs)
        local tw = f:getWidth(label)
        local clock = o.secs and MU.clock(math.floor(o.secs))
        local cw = clock and (f:getWidth(clock) + 10) or 0
        local cubeS = math.floor(fs * 1.05)
        local gap = 10
        local logo = o.logo
        local iconW = logo and (fs + 8) or 0
        local below = o.onCancel and o.cancelBelow
        local bw = o.onCancel and (T.width(o.cancelLabel or "Cancelar", "ui", fs) + fs + 40) or 0
        local bgap = o.onCancel and 16 or 0
        if below then bw, bgap = 0, 0 end
        if o.maxw and iconW + tw + cw + gap + cubeS + bgap + bw > o.maxw then logo, iconW = nil, 0 end
        local total = iconW + tw + cw + gap + cubeS + bgap + bw
        local lx = math.floor(cx - total / 2)
        if logo then T.icon(logo, lx + fs / 2, y + fs * .62, fs * .5, col) end
        T.text(o.text or "", lx + iconW, y, "ui", fs, o.textColor or T.muted, tw + 8, "left")
        if clock then T.text(clock, lx + iconW + tw + 10, y, "num", fs, T.gold, cw, "left") end
        W.drawCube(lx + iconW + tw + cw + gap + cubeS / 2, y + fs * .62, cubeS, t, motion)
        if o.onCancel then
            local bh = math.floor(fs * 1.9 + 2)
            if below then
                -- sin sitio a la derecha: el mismo botón, debajo de la línea y centrado
                local w = T.width(o.cancelLabel or "Cancelar", "ui", fs) + fs + 40
                cancelButton(app, o, math.floor(cx - w / 2), y + fs + 8, w, bh, fs)
                return fs + 8 + bh
            end
            cancelButton(app, o, lx + total - bw, math.floor(y + fs * .62 - bh / 2), bw, bh, fs)
        end
        return fs + 6
    end
    local fs = o.size or 34
    local label = trText(o.text or "")
    local tw = T.font("display", fs):getWidth(label)
    local cubeS, gap = 28, 18
    local total = tw + gap + cubeS
    local lx = math.floor(cx - total / 2)
    local ly = y + 62
    if o.logo then T.icon(o.logo, cx, y + 28, 26, col) end
    T.text(o.text or "", lx, ly, "display", fs, T.paper, tw + 8, "left")
    W.drawCube(lx + tw + gap + cubeS / 2, ly + fs * .58, cubeS, t, motion)
    if o.secs then T.text(MU.clock(math.floor(o.secs)), cx - 150, ly + 64, "num", 30, T.gold, 300, "center") end
    if o.onCancel then
        -- «Cancelar», debajo del tiempo: el mismo botón en todas las esperas (y Escape lo pulsa)
        cancelButton(app, o, math.floor(cx - W.CANCEL_W / 2), ly + 64 + 54, W.CANCEL_W, W.CANCEL_H, 20)
        if not o.cancelDisabled and o.escape ~= false then active = {fn = o.onCancel, t = app.t} end
        return 62 + 64 + 54 + W.CANCEL_H
    end
    return 62 + 64 + 36
end

return W
