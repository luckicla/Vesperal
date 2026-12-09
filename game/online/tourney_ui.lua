-- Torneos: piezas de interfaz sueltas (fichas, contadores, campo de texto, interruptor y cabecera).
-- Se apoyan en ui/theme.lua y ui/common.lua; no dibujan nada con código que no sea texto, paneles y botones del juego.
local I = require("online.i18n_torneos")
local utf8 = require("utf8")
local T = require("ui.theme")
local U = require("ui.common")
local UI = require("online.ui")
local g = love.graphics

local W = {}
local anim = {}

local function ease(id, target, dt, speed)
    anim[id] = (anim[id] or 0) + (target - (anim[id] or 0)) * math.min(1, dt * (speed or 14))
    return anim[id]
end

-- Cabecera: título, subtítulo y botón de volver. Todo cabe en una franja de 80 px.
function W.header(app, title, sub, backLabel, backFn, titleW, userTitle)
    if userTitle then
        UI.userText(UI.fit(title, "display", 32, titleW or 700), 40, 18, "display", 32, T.gold, titleW or 700)   -- nombre puesto por un jugador: no se traduce
    else
        T.text(title, 40, 18, "display", 32, T.gold, titleW or 700)
    end
    if sub and sub ~= "" then T.text(sub, 42, 62, "ui", 16, T.muted, (titleW or 700) + 140) end
    T.button(app, "tw_back", backLabel or "Volver", 1100, 20, 140, 40, backFn, {style = "ghost", size = 17})
end

-- Ficha seleccionable.
function W.chip(app, id, label, x, y, w, h, selected, fn, opts)
    opts = opts or {}
    T.button(app, id, label, x, y, w, h, fn, {style = selected and "gold" or "ghost", size = opts.size or 15, selected = selected,
        r = 7, disabled = opts.disabled, icon = opts.icon})
end

-- Contador con - y +. text = lo que se ve en medio.
function W.stepper(app, id, x, y, w, text, minus, plus, opts)
    opts = opts or {}
    local bw = 44
    T.button(app, id .. "_m", "-", x, y, bw, 40, minus, {style = "ghost", size = 22, r = 7, disabled = opts.noMinus})
    T.rrect(x + bw + 6, y, w - 2 * bw - 12, 40, 7, {.05,.04,.08}, .95)
    T.rrect(x + bw + 6.5, y + .5, w - 2 * bw - 13, 39, 7, T.line, 1, "line")
    if opts.coin then
        local tw = T.width(text, "bold", 19)
        local cx = x + w / 2 - (tw + 26) / 2
        T.icon("coin", cx + 9, y + 20, 9, T.gold)
        T.text(text, cx + 26, y + 8, "bold", 19, T.gold)
    else
        T.text(text, x + bw + 6, y + 8, "bold", 19, T.paper, w - 2 * bw - 12, "center")
    end
    T.button(app, id .. "_p", "+", x + w - bw, y, bw, 40, plus, {style = "ghost", size = 22, r = 7, disabled = opts.noPlus})
end

-- Interruptor con rótulo. Devuelve nada; fn se llama al pulsar.
function W.switch(app, id, x, y, on, fn, label, labelW)
    local k = ease("sw" .. id, on and 1 or 0, app.dt, 12)
    U.pixelSwitch(app, x, y, k, false)
    T.hit(app, x - 4, y - 4, 60, 32, fn, id)
    if label then T.text(label, x + 66, y + 3, "ui", 15, T.paper, labelW or 400) end
end

-- Campo de texto de una línea. st = {text, focus}. Devuelve el rectángulo para que la escena sepa dónde está.
function W.field(app, st, id, x, y, w, hint, onFocus)
    local h = 40
    local focused = st.focus
    local over = T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover
    local k = ease("fld" .. id, focused and 1 or (over and .5 or 0), app.dt, 14)
    T.rrect(x, y, w, h, 7, {.05,.04,.08}, .95)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 7, T.mix(T.line, T.gold, k), 1, "line")
    local txt = st.text or ""
    while #txt > 1 and UI.userWidth(txt, "bold", 18) > w - 24 do txt = txt:sub((utf8.offset(txt, 2) or 2)) end
    if txt == "" and not focused and hint then
        UI.userText(hint, x + 12, y + 11, "ui", 14, T.faint, w - 24)
    else
        T.noWave = true
        UI.userText(txt, x + 12, y + 8, "bold", 18, T.paper, w - 24)
        T.noWave = false
        if focused and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then
            T.color(T.gold)
            g.rectangle("fill", x + 13 + UI.userWidth(txt, "bold", 18), y + 8, 2, h - 16)
        end
    end
    T.hit(app, x, y, w, h, onFocus, id)
    return {x = x, y = y, w = w, h = h}
end

-- Texto escrito en un campo (limpia los caracteres de control y respeta UTF-8).
function W.typeInto(st, text, maxLen)
    local s = st.text or ""
    for _, cp in utf8.codes(text) do
        local c = utf8.char(cp)
        if cp >= 32 and cp ~= 127 and (utf8.len(s) or #s) + 1 <= maxLen then s = s .. c end
    end
    st.text = s
end

function W.backspace(st)
    local s = st.text or ""
    if #s > 0 then st.text = s:sub(1, (utf8.offset(s, -1) or 1) - 1) end
end

-- Texto de oro con la moneda del juego (art/iconos/coin.png). Devuelve el ancho usado.
function W.gold(x, y, amount, size, align, w, col)
    local txt = tostring(amount)
    size = size or 16
    local tw = T.width(txt, "bold", size)
    local total = tw + size * 1.25
    local sx = x
    if align == "right" and w then sx = x + w - total elseif align == "center" and w then sx = x + (w - total) / 2 end
    T.icon("coin", sx + size * .5, y + size * .62, size * .5, T.gold)
    T.text(txt, sx + size * 1.25, y, "bold", size, col or T.gold)
    return total
end

-- Minutos y segundos: 125 -> "2:05".
function W.clock(sec)
    sec = math.max(0, math.floor(sec + .5))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

return W
