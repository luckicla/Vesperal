-- Pantalla de espera común de Vesperal Online (cola, salas, partidas, cooperativo, relevos, todos contra todos, torneos):
-- el logo del modo arriba, debajo el texto de espera con un cubito animado a su derecha (el conjunto centrado) y
-- debajo el tiempo que lleva esperando. Sin ligas, puntos ni barras. Cada escena pone su panel y su botón de salir.
--
--   W.block(app, {x = centroX, y = arriba, logo = "swords", text = "Buscando rival", secs = 12, color = T.gold})
--   W.block(app, {x =, y =, text =, compact = true, secs = 12})   -- versión pequeña (una línea) para avisos dentro de otras pantallas
local T = require("ui.theme")
local MU = require("online.match_ui")

local W = {}

-- Animación de espera: un cubito blanco pequeño (rejilla de 7x7 píxeles) que se va rellenando de color de fuera hacia dentro,
-- anillo a anillo; al completarse da una vuelta (flip) hacia un lado, abajo, el otro lado o arriba, y la cara nueva empieza
-- blanca y se rellena con otro color del juego (violeta de Eclipse, naranja de Ascuas, oro, turquesa de Marea, verde de Zarza).
local CUBE_COLS = {
    {.66,.42,.96}, {1.00,.56,.22}, {.98,.80,.34}, {.36,.80,.86}, {.52,.86,.42}, {.86,.30,.52},
}
local CUBE_N = 7                                       -- píxeles por lado (anillos: 4)
local CUBE_FILL, CUBE_HOLD, CUBE_FLIP = 1.25, .18, .32 -- segundos rellenando, quieto lleno y girando
local CUBE_DIRS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}}   -- derecha, abajo, izquierda, arriba

function W.drawCube(cx, cy, size, t, motion)
    local g = love.graphics
    local cycle = CUBE_FILL + CUBE_HOLD + CUBE_FLIP
    local n = motion and math.floor(t / cycle) or 0
    local p = motion and (t % cycle) or CUBE_FILL * .6
    local col = CUBE_COLS[n % #CUBE_COLS + 1]
    local rings = math.ceil(CUBE_N / 2)
    local fillP = math.min(1, p / CUBE_FILL)
    local filledRings = math.floor(fillP * rings + .0001)
    local flip = p > CUBE_FILL + CUBE_HOLD and (p - CUBE_FILL - CUBE_HOLD) / CUBE_FLIP or 0
    local dir = CUBE_DIRS[n % #CUBE_DIRS + 1]
    -- durante la vuelta: primera mitad la cara llena se aplasta hacia el lado del giro; segunda mitad aparece la cara nueva
    -- (blanca) desde el lado contrario
    local sx, sy, ox, oy = 1, 1, 0, 0
    local face = "full"
    if flip > 0 then
        local h = flip < .5 and (1 - flip * 2) or (flip * 2 - 1)
        h = h * h * (3 - 2 * h)
        local sgn = flip < .5 and 1 or -1
        if dir[1] ~= 0 then sx = math.max(.08, h); ox = dir[1] * sgn * (1 - h) * size * .5
        else sy = math.max(.08, h); oy = dir[2] * sgn * (1 - h) * size * .5 end
        face = flip < .5 and "full" or "blank"
    end
    local px = size / CUBE_N
    local w, hgt = size * sx, size * sy
    local x0, y0 = math.floor(cx + ox - w / 2 + .5), math.floor(cy + oy - hgt / 2 + .5)
    local cw, ch = w / CUBE_N, hgt / CUBE_N
    -- sombra suave y borde
    T.color({0,0,0}, .35); g.rectangle("fill", x0 + 2, y0 + 3, math.ceil(w), math.ceil(hgt))
    for i = 0, CUBE_N - 1 do
        for j = 0, CUBE_N - 1 do
            local ring = math.min(i, j, CUBE_N - 1 - i, CUBE_N - 1 - j)   -- 0 = borde, sube hacia el centro
            local c
            if face == "blank" then c = {.94,.92,.98}
            elseif face == "full" and flip > 0 then c = col
            elseif ring < filledRings then c = col
            else c = {.94,.92,.98} end
            -- un poco de relieve: borde exterior algo más oscuro, centro algo más claro
            local lit = ring == 0 and .82 or (ring >= rings - 1 and 1.08 or 1)
            T.color({math.min(1, c[1] * lit), math.min(1, c[2] * lit), math.min(1, c[3] * lit)}, 1)
            g.rectangle("fill", math.floor(x0 + i * cw + .5), math.floor(y0 + j * ch + .5),
                math.max(1, math.floor(x0 + (i + 1) * cw + .5) - math.floor(x0 + i * cw + .5)),
                math.max(1, math.floor(y0 + (j + 1) * ch + .5) - math.floor(y0 + j * ch + .5)))
        end
    end
    -- brillo de la arista superior
    T.color({1,1,1}, .35); g.rectangle("fill", x0, y0, math.ceil(w), math.max(1, math.floor(ch * .5)))
    T.color({1,1,1}, 1)
end

-- Icono del logo de cada modo (el mismo del selector de modos: online/modes.lua).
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
-- Devuelve el alto ocupado.
function W.block(app, o)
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
        if o.maxw and iconW + tw + cw + gap + cubeS > o.maxw then logo, iconW = nil, 0 end
        local total = iconW + tw + cw + gap + cubeS
        local lx = math.floor(cx - total / 2)
        if logo then T.icon(logo, lx + fs / 2, y + fs * .62, fs * .5, col) end
        T.text(o.text or "", lx + iconW, y, "ui", fs, o.textColor or T.muted, tw + 8, "left")
        if clock then T.text(clock, lx + iconW + tw + 10, y, "num", fs, T.gold, cw, "left") end
        W.drawCube(lx + iconW + tw + cw + gap + cubeS / 2, y + fs * .62, cubeS, t, motion)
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
    return 62 + 64 + 36
end

return W
