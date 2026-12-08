-- Fanfarria al conseguir una carta foil: cuanto más raro su estilo (data/foilstyles.lua), más espectacular.
-- Solo sonidos que ya tiene el juego (audio.lua: chord, ding, rare, reveal_charge, reveal_jingle, reveal_boom, whoosh)
-- y efectos de ui/fx.lua (estallidos, anillos, confeti, destello, temblor, onda). Ninguna imagen nueva.
--
--   FF.reveal(app, fx, style, x, y, w)    lanza la fanfarria (al quedar la carta a la vista); devuelve el estado
--   FF.update(app)                         pasos retrasados de las fanfarrias en marcha (llamar cada fotograma)
--   FF.behind(app, st, x, y, w, a)         halo de color tras la carta (antes de pintarla)
--   FF.front(app, st, x, y, w, a)          chispas que orbitan la carta (después de pintarla)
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

local FF = {}
local pending = {}

local function motionOn(app) return not app.data or app.data.options.motion ~= false end

local function later(app, dt, fn) pending[#pending + 1] = {at = app.t + dt, fn = fn} end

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
