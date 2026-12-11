-- Fanfarria al conseguir una carta foil: cuanto más raro su estilo (data/foilstyles.lua), más espectacular.
-- Solo sonidos que ya tiene el juego (audio.lua: chord, ding, rare, reveal_charge, reveal_jingle, reveal_boom, whoosh)
-- y efectos de ui/fx.lua (estallidos, anillos, confeti, destello, temblor, onda). Ninguna imagen nueva.
--
--   FF.reveal(app, fx, style, x, y, w)    lanza la fanfarria (al quedar la carta a la vista); devuelve el estado
--   FF.update(app)                         pasos retrasados de las fanfarrias en marcha (llamar cada fotograma)
--   FF.behind(app, st, x, y, w, a)         halo de color tras la carta (antes de pintarla)
--   FF.front(app, st, x, y, w, a)          chispas que orbitan la carta (después de pintarla)
--   FF.crazy(app, fx, st, x, y, w, o)     animación «muy loca» al salir un foil (o el Jester): pantalla en negro, pulsos de luz, la carta
--                                          da vueltas, onda, confeti y destellos; más intensa cuanto más raro el estilo (o.jester = la más loca)
--   FF.crazyBack / crazySpin / crazyFront  piezas de esa animación que pinta la escena (fondo, vueltas de la carta, destellos)
--   FF.jesterPlate(app, st, x, y, w, a)    cartel con el mensaje al azar del Jester
--   FF.cancel(st)                          corta los pasos retrasados de una fanfarria (al pasar a otra carta)
--   FF.plate(style, cx, y, a, o)           cartel «Foil · Aurora» con su rareza (centrado en cx); devuelve el alto
--   FF.chip(style, x, y, a, size)          etiqueta pequeña (álbum, listas); devuelve el ancho (FF.chipWidth para medirla)
-- Escalones (tier del estilo, 1..5):
--   1 Común       acorde y chispas de su color
--   2 Poco común  + campanilla y un anillo
--   3 Raro        + fanfarria «rare», dos anillos, confeti y un temblor
--   4 Épico       + carga de luz, jingle, destello de pantalla del color del estilo, tres anillos y onda
--   5 Legendario  + estallido «boom», pantalla que se apaga y vuelve en dorado, cuatro anillos, lluvia de confeti y
--                 una segunda oleada
local T = require("ui.theme")
local X = require("ui.fx")
local FS = require("data.foilstyles")
local Pf = require("ui.packfx")

local FF = {}
local pending = {}

local function motionOn(app) return not app.data or app.data.options.motion ~= false end

local function later(app, dt, fn, st) pending[#pending + 1] = {at = app.t + dt, fn = fn, st = st} end

-- Corta los pasos retrasados de una fanfarria (la carta ya se ha recogido).
function FF.cancel(st)
    if not st then return end
    for i = #pending, 1, -1 do if pending[i].st == st then table.remove(pending, i) end end
    st.crazy = nil
end

function FF.update(app)
    for i = #pending, 1, -1 do
        local p = pending[i]
        if app.t >= p.at then table.remove(pending, i); pcall(p.fn) end
    end
end
function FF.busy() return #pending > 0 end
function FF.reset() pending = {} end

local GOLD = {1, .84, .42}

function FF.reveal(app, fx, style, x, y, w)
    local s = FS.byId[style] or FS.byId.foil
    local tier = s.tier
    local col = s.color
    local st = {style = s.id, tier = tier, t0 = app.t, color = col}
    x, y, w = x or 640, y or 360, w or 236
    local h = w * 1.4
    app:play("chord", 1.12 - (tier - 1) * .04)
    if fx then
        X.burst(fx, x, y, col, 14 + tier * 12, 180 + tier * 50, .7 + tier * .08, 4 + tier * .5)
        X.embers(fx, x - w / 2, y - h / 2, w, h, col, 6 + tier * 6)
    end
    if tier >= 2 then
        later(app, .12, function() app:play("ding", 1.25 + tier * .05) end)
        if fx then X.ring(fx, x, y, w * .9, col, .55) end
    end
    if tier >= 3 then
        app:play("rare", 1.1)
        if fx then
            X.shake(fx, 3 + tier)
            later(app, .18, function() X.ring(fx, x, y, w * 1.25, col, .7) end)
            later(app, .26, function() X.confetti(fx, 14 + tier * 8, x - w * 1.2, x + w * 1.2, y - h * .9) end)
        end
    end
    if tier >= 4 then
        app:play("reveal_jingle", tier >= 5 and .9 or 1.05)
        if fx then
            X.flashScreen(fx, col, tier >= 5 and .18 or .28)
            later(app, .34, function() X.ring(fx, x, y, w * 1.6, GOLD, .8); X.burst(fx, x, y, GOLD, 40, 420, 1.1, 5) end)
            if motionOn(app) then X.shockwave(app, x, y, 1.1) end
        end
    end
    if tier >= 5 then
        app:play("reveal_boom")
        if fx then
            X.shake(fx, 12)
            -- la pantalla se apaga en violeta y vuelve en dorado; segunda oleada de luz y lluvia de confeti
            X.flashScreen(fx, {.10, .04, .20}, .55)
            later(app, .30, function() X.flashScreen(fx, GOLD, .35) end)
            later(app, .45, function()
                app:play("chord", .84)
                X.ring(fx, x, y, w * 2.1, col, 1.0)
                X.burst(fx, x, y, col, 70, 520, 1.3, 6)
                X.confetti(fx, 70, x - 520, x + 520, y - h)
            end)
            later(app, .75, function() X.ring(fx, x, y, w * 2.6, GOLD, 1.1); app:play("ding", 1.6) end)
        end
    end
    return st
end

-- ===== Animación «muy loca» =====
-- Pantalla en negro, pulsos de luz del color del estilo, la carta da vueltas, ondas, confeti y destellos. Solo sonidos que ya existen
-- (whoosh, ding, chord, rare, reveal_jingle, reveal_boom). Intensidad I = escalón del estilo (1..5); el Jester es 6 y dura más.
-- Sin «movimiento» no hay vueltas, temblores ni onda de pantalla; sin «partículas» salen menos chispas (lo decide ui/fx.lua).
FF.JESTER_MSGS = {
    "¡Por fin! Llevaba tanto tiempo esperándote... Ahora soy tuyo, solo tuyo. Úsame como quieras, cariño, pero no me mires así que me pongo rojo.",
    "¿T-tú me has encontrado? ...No es que me alegre, ¿eh? Bueno, un poquito. Vale, mucho. Llévame contigo y no me sueltes.",
    "Mírate, con esas manos tan rápidas... Me has abierto y ya no hay vuelta atrás: soy todo tuyo. Trátame bien y te haré ganar, guapo.",
}
local PINK = {1, .42, .76}

local function easeOut(k) k = math.max(0, math.min(1, k)); return 1 - (1 - k) ^ 3 end

function FF.crazy(app, fx, st, x, y, w, o)
    if not st then return end
    o = o or {}
    local jester = o.jester == true
    local I = jester and 6 or st.tier
    local m = {t0 = app.t, I = I, jester = jester, color = st.color, motion = motionOn(app),
        dur = jester and 6.2 or (1.5 + .4 * I)}
    st.crazy = m
    if jester then
        st.msg = FF.JESTER_MSGS[love.math.random(#FF.JESTER_MSGS)]
        st.msgAt = app.t + 1.4
    end
    x, y, w = x or 640, y or 360, w or 236
    local h = w * 1.4
    local col = st.color
    local function L(dt, fn) later(app, dt, fn, st) end
    app:play("whoosh", .8)
    -- pulsos de luz: cada uno con su ding (sube de tono), anillo y estallido
    local pulses = jester and 10 or (2 + I)
    local gap = jester and .42 or .34
    for k = 1, pulses do
        L(.2 + (k - 1) * gap, function()
            local c2 = (k % 2 == 0) and (jester and PINK or GOLD) or col
            app:play(k % 2 == 1 and "ding" or "chord", .9 + k * .07)
            if fx then
                X.ring(fx, x, y, w * (.8 + .17 * k), c2, .7)
                X.burst(fx, x, y, c2, 8 + I * 4, 240 + I * 45, .8, 4)
                if m.motion and k % 2 == 0 then X.shake(fx, 2 + I * .8) end
            end
        end)
    end
    -- onda expansiva y confeti a mitad
    L(m.dur * .42, function()
        if I >= 3 then app:play("reveal_boom", jester and 1 or 1.05) end
        if fx then
            X.flashScreen(fx, jester and PINK or col, .3)
            X.ring(fx, x, y, w * 2.2, GOLD, 1.0)
            X.confetti(fx, 20 + I * 12, x - w * 2.2, x + w * 2.2, y - h)
            if m.motion then X.shockwave(app, x, y, 1.2) end
        end
    end)
    if I >= 2 then
        L(m.dur * .66, function()
            app:play("rare", 1.15)
            if fx then
                X.burst(fx, x, y, GOLD, 30 + I * 8, 420, 1.0, 5)
                X.confetti(fx, 14 + I * 10, x - w * 2.6, x + w * 2.6, y - h * 1.1)
            end
        end)
    end
    -- final: jingle y el último estallido
    L(m.dur - .45, function()
        app:play("reveal_jingle", jester and .95 or 1.1)
        app:play("chord", jester and .8 or 1)
        if fx then
            X.ring(fx, x, y, w * 2.8, jester and PINK or col, 1.0)
            X.burst(fx, x, y, jester and PINK or col, 40 + I * 10, 520, 1.2, 6)
            if m.motion then X.shake(fx, 5 + I) end
        end
    end)
    if jester then
        -- el Jester, además: segunda tanda de destellos y confeti, y su sonido de mítica
        L(m.dur * .2, function() app:play("rare", .9); if fx then X.confetti(fx, 40, x - 520, x + 520, y - h) end end)
        L(m.dur * .85, function() app:play("reveal_boom", .85); if fx then X.confetti(fx, 70, x - 560, x + 560, y - h * 1.2) end end)
    end
end

local function envelope(app, st)
    local m = st and st.crazy
    if not m then return nil end
    local t = app.t - m.t0
    if t >= m.dur then return nil end
    return m, t, math.min(1, t / .18) * math.min(1, (m.dur - t) / .5)
end

-- Fondo negro con pulsos de luz y rayos (se pinta antes que la carta; cubre lo que haya detrás).
function FF.crazyBack(app, st, x, y, w)
    local m, t, e = envelope(app, st)
    if not m then return end
    local I = m.I
    T.fill({0, 0, 0}, math.min(.94, .52 + .07 * I) * e * (m.motion and 1 or .6))
    local ph = t * (1.5 + .3 * I)
    local pulse = m.motion and (math.sin(ph * math.pi * 2) * .5 + .5) ^ 2 or .5
    local col = m.color
    if m.jester then   -- el Jester cambia de color al ritmo del pulso: rosa, dorado y violeta
        local h = (t * .9) % 3
        col = h < 1 and PINK or (h < 2 and GOLD or {.74, .5, 1})
    end
    T.glow(x, y, w * (2.2 + pulse * 1.3 + I * .25), col, (.34 + .46 * pulse) * e)
    Pf.rays(x, y, w * (2.2 + .2 * I), {power = .5 * e, color = col, irid = 1, cnt = 12 + I, seed = 11, t = app.t, still = not m.motion})
end

-- Vueltas de la carta: devuelve flip (-1..1, el que usa V.card), giro extra (rad) y escala; nil si ya no gira.
function FF.crazySpin(app, st)
    local m = st and st.crazy
    if not m or not m.motion then return nil end
    local t = app.t - m.t0
    local dur = m.jester and 2.1 or (.8 + .12 * m.I)
    if t < 0 or t >= dur then return nil end
    local n = m.jester and 5 or (1 + math.floor(m.I / 2))
    local k = easeOut(t / dur)
    local ang = k * n * math.pi * 2
    local wob = math.sin(t * 15) * (1 - k) * (.03 + .015 * m.I)
    return math.cos(ang), wob, 1 + math.sin(k * math.pi) * (.08 + .02 * m.I)
end

-- Destellos que cruzan la carta y estrellas que orbitan más rápido que las normales.
function FF.crazyFront(app, st, x, y, w)
    local m, t, e = envelope(app, st)
    if not m then return end
    local n = 6 + m.I * 3
    local h = w * 1.4
    local tt = m.motion and app.t or m.t0
    for i = 1, n do
        local an = tt * (1.2 + m.I * .25) * (i % 2 == 0 and 1 or -1) + i * math.pi * 2 / n
        local rr = .55 + .35 * math.sin(tt * 2 + i)
        local px, py = x + math.cos(an) * w * rr * 1.15, y + math.sin(an) * h * rr * .95
        local tw = math.max(0, math.sin(tt * 9 + i * 2.3))
        local c2 = (i % 3 == 0) and GOLD or ((m.jester and i % 3 == 1) and PINK or m.color)
        T.star(px, py, 3 + (i % 4) * 1.5, c2, tw * e)
    end
end

-- Cartel del mensaje del Jester, a la derecha de la carta (aparece tras las vueltas y se queda mientras la carta está a la vista).
function FF.jesterPlate(app, st, x, y, w, a)
    if not st or not st.msg then return end
    local k = math.min(1, (app.t - (st.msgAt or 0)) / .35)
    if k <= 0 then return end
    a = (a or 1) * k
    local bw = 380
    local bx = x + w / 2 + 36
    if bx + bw > 1262 then bx = 1262 - bw end
    local n, lh = T.lines(st.msg, "body", 17, bw - 36)
    local bh = 46 + n * lh + 14
    local by = y + 30 - (1 - k) * 12
    T.rrect(bx, by, bw, bh, 12, {.06, .02, .08}, .94 * a)
    T.rrect(bx + .5, by + .5, bw - 1, bh - 1, 12, PINK, .9 * a, "line")
    T.star(bx + 22, by + 22, 6, PINK, a)
    T.text("Jester", bx + 38, by + 10, "display", 20, PINK, bw - 60, "left", a)
    T.text(st.msg, bx + 18, by + 42, "body", 17, {1, .93, .97}, bw - 36, "left", a)
    return bh
end

-- Halo del color del estilo tras la carta: más grande y vivo cuanto más raro (respira; quieto sin animaciones).
function FF.behind(app, st, x, y, w, a)
    if not st then return end
    a = a or 1
    local k = math.min(1, (app.t - st.t0) / .4)
    local br = motionOn(app) and (.85 + .15 * math.sin(app.t * 2.4)) or 1
    local power = ({.10, .16, .24, .32, .42})[st.tier] or .1
    T.glow(x, y, w * (.75 + st.tier * .1), st.color, power * k * br * a)
    if st.tier >= 5 then T.glow(x, y, w * 1.25, GOLD, .16 * k * br * a) end
end

-- Chispas que orbitan la carta (de Raro para arriba): más y más rápidas cuanto más raro.
function FF.front(app, st, x, y, w, a)
    if not st or st.tier < 3 then return end
    a = a or 1
    local k = math.min(1, (app.t - st.t0) / .5)
    local n = st.tier * 3
    local h = w * 1.4
    local tt = motionOn(app) and app.t or st.t0
    for i = 1, n do
        local an = tt * (.5 + st.tier * .12) + i * math.pi * 2 / n
        local rx, ry = w * .66, h * .60
        local px, py = x + math.cos(an) * rx, y + math.sin(an) * ry
        local tw = .55 + .45 * math.sin(tt * 5 + i * 1.7)
        T.star(px, py, 2 + (i % 3), (i % 2 == 0 and st.tier >= 5) and GOLD or st.color, .85 * tw * k * a)
    end
end

-- Cartel con el nombre del estilo y su rareza, centrado en cx. o: {size, sub (texto debajo; false = sin), pop (0..1)}
function FF.plate(style, cx, y, a, o)
    local s = FS.byId[style]
    if not s then return 0 end
    o = o or {}
    a = a or 1
    local tier = FS.TIERS[s.tier]
    local size = o.size or 18
    local title = "Foil · " .. s.name
    local tw = T.width(title, "display", size)
    local sub = o.sub ~= false and (tier.name .. " · " .. FS.chanceText(s.id)) or nil
    local sw = sub and T.width(sub, "ui", 13) or 0
    local w = math.max(tw, sw) + 34
    local h = sub and (size + 30) or (size + 14)
    local pop = o.pop or 1
    local sc = .7 + .3 * pop
    w, h = w * sc, h * sc
    T.rrect(cx - w / 2, y, w, h, 8, {.05, .03, .09}, .90 * a)
    T.rrect(cx - w / 2 + .5, y + .5, w - 1, h - 1, 8, s.color, .85 * a, "line")
    -- estrellitas de rareza arriba, en el borde (una por escalón)
    for i = 1, s.tier do
        T.star(cx + (i - (s.tier + 1) / 2) * 11, y, 3, tier.color, .95 * a)
    end
    T.text(title, cx - w / 2, y + 5 * sc, "display", size * sc, s.color, w, "center", a)
    if sub then T.text(sub, cx - w / 2, y + (size + 9) * sc, "ui", 13 * sc, tier.color, w, "center", a) end
    return h
end

function FF.chipWidth(style, size)
    local s = FS.byId[style]
    if not s then return 0 end
    size = size or 12
    return T.width(s.name, "bold", size) + T.width(FS.TIERS[s.tier].name, "ui", size - 1) + 22
end

-- Etiqueta pequeña «Aurora · Raro» en (x, y); devuelve el ancho.
function FF.chip(style, x, y, a, size)
    local s = FS.byId[style]
    if not s then return 0 end
    a, size = a or 1, size or 12
    local tier = FS.TIERS[s.tier]
    local name = s.name
    local nw = T.width(name, "bold", size)
    local rw = T.width(tier.name, "ui", size - 1)
    local w = nw + rw + 22
    T.rrect(x, y, w, size + 8, 5, {.05, .03, .09}, .88 * a)
    T.rrect(x + .5, y + .5, w - 1, size + 7, 5, s.color, .8 * a, "line")
    T.text(name, x + 7, y + 3, "bold", size, s.color, nil, nil, a)
    T.text(tier.name, x + 15 + nw, y + 4, "ui", size - 1, tier.color, nil, nil, a)
    return w
end

return FF
