-- Ventanas del juego (diálogos, confirmaciones, avisos, esperas...): marco art/ui/intro/paneles/panel_a.png en 9 trozos
-- (esquinas a escala uniforme, bordes estirados solo a lo largo), interior propio (campo de color suave que fluye, con la paleta del
-- fondo actual) y movimiento: se inclina un poco hacia el ratón, flota, un destello recorre el marco, y
-- se abre / se cierra con animación.
--
--   V.dim(app, a)                         oscurece lo de detrás (a = opacidad máxima); sigue la animación de abrir / cerrar
--   V.begin(app, x, y, w, h, opts)        abre la ventana: (x, y, w, h) es el rectángulo «de diseño» (el que tenía el panel antiguo);
--                                         el marco crece `opts.grow` (14) px por cada lado. Lo que se dibuje después y hasta V.finish
--                                         va con la ventana (inclinación incluida) y el ratón / las zonas de clic se corrigen solos.
--   V.finish(app)                         cierra el dibujo de la ventana (main.lua lo llama también si el que dibuja se olvida)
--   V.button(app, id, label, x, y, w, h, fn, opts)   igual que T.button, con la piel de los botones del menú (Z.button):
--                                         style "danger" = rojo; el resto, el azul verdoso de siempre (gold = con pulso)
--   V.inner(x, y, w, h)                   (reservado) rectángulo útil
-- opts: key (identidad para la animación; por defecto la ventana modal actual), tilt = false (sin transformar: para ventanas con
--       recortes de pantalla o listas con scissor; solo fundido), s (escala del marco), grow, float = false.
-- Animaciones: opciones «Movimiento» apagado = sin animar y sin inclinación.
local T = require("ui.theme")
local g = love.graphics

local V = {open = nil, owner = nil, closingNow = false}

local PATH = "art/ui/intro/paneles/panel_a.png"
local IW, IH = 600, 400          -- tamaño de la imagen
local CAPX, CAPY = 60, 52        -- esquinas (adornos y gemas): lo de dentro de las franjas es uniforme
local MARG = 4                   -- margen transparente de la imagen
local INSET = 10                 -- del borde visible al interior (el anillo oscuro empieza a 10 px)
local GEMS = {{32.5, 28.5}, {566.5, 28.5}, {32.5, 370.5}, {566.5, 370.5}}   -- centros de las gemas (px de la imagen)
local FRAME_A = .9            -- opacidad del marco dorado
local KEEP_GEMS = true        -- gemas de las esquinas: solo en las pantallas de espera / carga (opts.gems)
-- gemas de las esquinas: en todas las ventanas y paneles fuera de batalla (como los botones); en batalla, solo donde se piden
local function gemsFor(opts, app, w, h)
    if not KEEP_GEMS then return false end
    if opts and opts.gems == true then return true end
    if opts and opts.gems == false then return false end
    if (w or 0) < 200 or (h or 0) < 110 then return false end   -- cajas pequeñas: sin gemas (quedaban apretadas)
    local okZ, Z = pcall(require, "ui.sello")
    return not (okZ and Z.inBattle and Z.inBattle(app))
end
local OPEN_T, CLOSE_T = .30, .16
V.CLOSE_T = CLOSE_T

local states = setmetatable({}, {__mode = "k"})

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function motionOn(app) return app.data and app.data.options and app.data.options.motion ~= false end

-- Marco: copia en memoria con el interior liso (verde azulado, semitransparente) hecho transparente ----------------
local frameImg, frameQ, frameSmooth
local gemImg, gemSmooth          -- variante CON gemas (solo ventanas y paneles grandes fuera del combate)
local function frame(smooth, gems)
    if frameImg ~= nil then
        if gems and gemImg then return (smooth and gemSmooth) or gemImg, frameQ end
        return (smooth and frameSmooth) or frameImg, frameQ
    end
    frameImg = false
    if love.filesystem.getInfo(PATH) then
        local ok, data = pcall(love.image.newImageData, PATH)
        if ok and data then
            -- relleno liso = (11, 53, 56) con alfa ~0.74; los pixeles del anillo / adornos tienen otros colores u opacidad total
            -- gemas de las esquinas fuera del todo (piedra y engaste): el rombo se rellena con el borde recto que sigue
            -- (filas de arriba/abajo o columnas de los lados) y, dentro, con el relleno del panel
            local okc, src = pcall(data.clone, data)
            if not okc or not src then src = data end
            -- copia con gemas: solo se vacía el interior
            local okg, gdata = pcall(data.clone, data)
            if okg and gdata then
                pcall(gdata.mapPixel, gdata, function(_, _, r, gg, b, a)
                    if a > .55 and a < .90 and math.abs(r - 11 / 255) < .03 and math.abs(gg - 53 / 255) < .03 and math.abs(b - 56 / 255) < .03 then
                        return r, gg, b, 0
                    end
                    return r, gg, b, a
                end)
                local okI, gi = pcall(g.newImage, gdata)
                if okI and gi then
                    gi:setFilter("nearest", "nearest"); gemImg = gi
                    local okS, gs = pcall(g.newImage, gdata)
                    if okS and gs then gs:setFilter("linear", "linear"); gemSmooth = gs end
                end
            end
            local W0, H0 = data:getDimensions()
            local RG, TB = 24, 17
            pcall(data.mapPixel, data, function(x, y, r, gg, b, a)
                for i = 1, 4 do
                    local gm = GEMS[i]
                    if math.abs(x + .5 - gm[1]) + math.abs(y + .5 - gm[2]) <= RG then
                        local sx = gm[1] < W0 / 2 and 1 or -1
                        local sy = gm[2] < H0 / 2 and 1 or -1
                        local dy = sy == 1 and y or (H0 - 1 - y)
                        local dx = sx == 1 and x or (W0 - 1 - x)
                        if dy <= dx and dy < TB then r, gg, b, a = src:getPixel(math.floor(gm[1] + sx * 44), y)
                        elseif dx < TB then r, gg, b, a = src:getPixel(x, math.floor(gm[2] + sy * 52))
                        else r, gg, b, a = src:getPixel(math.floor(gm[1] + sx * 70), math.floor(gm[2] + sy * 80)) end
                        break
                    end
                end
                if a > .55 and a < .90 and math.abs(r - 11 / 255) < .03 and math.abs(gg - 53 / 255) < .03 and math.abs(b - 56 / 255) < .03 then
                    return r, gg, b, 0
                end
                return r, gg, b, a
            end)
            local ok2, im = pcall(g.newImage, data)
            if ok2 and im then
                im:setFilter("nearest", "nearest")
                local ok3, im2 = pcall(g.newImage, data)   -- copia con filtro lineal para las escalas pequeñas (pestañas y cajas bajas)
                if ok3 and im2 then im2:setFilter("linear", "linear"); frameSmooth = im2 end
                local Q = g.newQuad
                frameImg = im
                frameQ = {
                    tl = Q(0, 0, CAPX, CAPY, IW, IH), tr = Q(IW - CAPX, 0, CAPX, CAPY, IW, IH),
                    bl = Q(0, IH - CAPY, CAPX, CAPY, IW, IH), br = Q(IW - CAPX, IH - CAPY, CAPX, CAPY, IW, IH),
                    t = Q(CAPX, 0, IW - 2 * CAPX, CAPY, IW, IH), b = Q(CAPX, IH - CAPY, IW - 2 * CAPX, CAPY, IW, IH),
                    l = Q(0, CAPY, CAPX, IH - 2 * CAPY, IW, IH), r = Q(IW - CAPX, CAPY, CAPX, IH - 2 * CAPY, IW, IH),
                }
            end
        end
    end
    return (smooth and frameSmooth) or frameImg, frameQ
end

-- Gemas: centelleo suave (brillo aditivo y, de vez en cuando, destello en cruz). fx..fh = rectángulo del marco, s = escala.
local function gemSparkle(fx, fy, fw, fh, s, now, ph)
    if not KEEP_GEMS then return end
    for i, gm in ipairs(GEMS) do
        local gx = fx + (gm[1] <= IW / 2 and gm[1] * s or fw - (IW - gm[1]) * s)
        local gy = fy + (gm[2] <= IH / 2 and gm[2] * s or fh - (IH - gm[2]) * s)
        local k = .5 + .5 * math.sin(now * 1.7 + i * 1.9 + ph)
        T.glow(gx, gy, 15 * s * 2 * (.8 + .25 * k), {.55, 1, .93}, .10 + .20 * k)
        local f = (now * .35 + i * .27 + ph) % 1
        if f < .12 then
            local ka = math.sin(f / .12 * math.pi)
            local r = 13 * s * (1 + ka)
            T.color({.85, 1, .95}, .75 * ka)
            local mode = g.getBlendMode()
            g.setBlendMode("add")
            g.rectangle("fill", gx - r, gy - s, r * 2, 2 * s)
            g.rectangle("fill", gx - s, gy - r, 2 * s, r * 2)
            g.setBlendMode(mode)
        end
    end
    T.color({1, 1, 1}, 1)
end

-- Marco en 9 trozos en el rectángulo exterior (x, y, w, h) (incluye el margen transparente), a escala s: las esquinas nunca se deforman.
-- each(qx, qy, dx, dy, sx, sy): se llama antes de cada trozo (origen en la imagen, destino y escala) para el destello.
local function drawFrame(x, y, w, h, s, each, gems)
    local im, q = frame(s < .5, gems)
    if not im then return false end
    local cx, cy = CAPX * s, CAPY * s
    local mw, mh = w - 2 * cx, h - 2 * cy
    if mw < 1 or mh < 1 then return false end
    local ex, ey = mw / (IW - 2 * CAPX), mh / (IH - 2 * CAPY)
    local function piece(quad, qx, qy, dx, dy, sx, sy)
        if each then each(qx, qy, dx, dy, sx, sy) end
        g.draw(im, quad, dx, dy, 0, sx, sy)
    end
    piece(q.tl, 0, 0, x, y, s, s)
    piece(q.tr, IW - CAPX, 0, x + w - cx, y, s, s)
    piece(q.bl, 0, IH - CAPY, x, y + h - cy, s, s)
    piece(q.br, IW - CAPX, IH - CAPY, x + w - cx, y + h - cy, s, s)
    piece(q.t, CAPX, 0, x + cx, y, ex, s)
    piece(q.b, CAPX, IH - CAPY, x + cx, y + h - cy, ex, s)
    piece(q.l, 0, CAPY, x, y + cy, s, ey)
    piece(q.r, IW - CAPX, CAPY, x + w - cx, y + cy, s, ey)
    return true
end

-- Shaders ------------------------------------------------------------------------------------------------------------
local FILL = [[
#ifdef GL_ES
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;   // en móvil LÖVE usa mediump por defecto: el remolino se rompía (casi todo negro)
#endif
#define LP mediump       // la cabecera de LÖVE declara effect() en mediump: su firma tiene que coincidir
#else
#define LP
#endif

extern vec2 size;
extern float time;
extern float seed;
extern vec3 c0;
extern vec3 c1;
extern vec3 c2;
extern float boost;
extern Image bg;        // lienzo del fondo (ui/backdrop.lua), cubre toda la ventana
extern vec2 scr;        // tamaño en píxeles reales del destino
extern float useBg;     // 0 = sin fondo (degradado a media transparencia)
extern float bgDim;     // oscurecido que lleva el fondo encima
extern float cham;      // esquina cortada a 45 grados (px): el interior sigue la forma del marco
extern vec2 uMouse;     // ratón en px locales del interior (con retraso suave)
extern vec2 uMouseVel;  // velocidad del ratón (px/s locales)
extern float uMouseK;   // 0..1: presencia del ratón sobre el panel (0 = sin efecto)
extern float taps;      // muestras del desenfoque (14 / 7 en móvil)
extern float oct;       // 1 = ondas baratas (móvil), 2 = completas
extern float wt;        // tiempo de las ondas (0 = ondas quietas)
extern float dark;      // 0..1: oscurecido extra del interior (paneles de opciones, amigos y combate)
float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) {
    vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 3; i++) { s += a * vn(p); p = p * 2.03 + vec2(7.1, 3.7); a *= 0.5; } return s; }
LP vec4 effect(LP vec4 col, Image tex, LP vec2 tc, LP vec2 sc) {
    vec2 uv = tc;
    float asp = size.x / size.y;
    vec2 p = vec2(uv.x * asp, uv.y) * 1.5 + vec2(seed * 13.0, seed * 7.0);
    float t = time * 0.05;
    vec2 q = vec2(fbm(p + vec2(t, -t * 0.6)), fbm(p + vec2(5.2, 1.3) + vec2(-t * 0.5, t * 0.8)));
    float n = fbm(p + 1.8 * q + vec2(0.0, t * 0.4));
    float lin = clamp(uv.y * 0.55 + uv.x * 0.15 + (n - 0.5) * 1.1 + 0.12, 0.0, 1.0);
    vec3 c = mix(c0, c1, smoothstep(0.0, 0.55, lin));
    c = mix(c, c2, smoothstep(0.40, 1.0, lin) * 0.8);
    float d = min(min(uv.x, 1.0 - uv.x) * size.x, min(uv.y, 1.0 - uv.y) * size.y);
    float v = smoothstep(0.0, 70.0, d);
    c *= mix(0.55, 1.0, v);
    c *= 1.0 + boost;
    c += (h21(floor(uv * size)) - 0.5) * 0.012;
    // máscara con la forma del interior del marco: rectángulo con esquinas cortadas, borde suave de 1 px
    vec2 lp = uv * size;
    float cd = min(min(lp.x + lp.y, size.x - lp.x + lp.y), min(lp.x + size.y - lp.y, size.x - lp.x + size.y - lp.y)) - cham;
    float edge = min(min(lp.x, size.x - lp.x), min(lp.y, size.y - lp.y));
    float msk = clamp(cd * 0.7071 + 0.5, 0.0, 1.0) * clamp(edge + 0.5, 0.0, 1.0);
    if (useBg < 0.5) return vec4(c * (1.0 - dark), 0.93 * msk) * col;
    // agua: desplazamiento suave del fondo (unos pocos píxeles) con ondas lentas + brillo de cáusticas muy suave
    float wk = scr.y / 720.0;
    vec2 wp = sc / wk;
    vec2 wo = vec2(sin(wp.y * 0.045 + wt * 0.9 + sin(wp.x * 0.021 + wt * 0.5) * 1.6),
                  sin(wp.x * 0.039 - wt * 0.8 + sin(wp.y * 0.026 - wt * 0.4) * 1.6));
    float ca = 0.5 + 0.5 * sin(dot(wp, vec2(0.031, 0.047)) + wt * 0.7 + wo.x * 1.3);
    if (oct > 1.5) {
        wo += 0.6 * vec2(sin(wp.x * 0.083 + wp.y * 0.052 - wt * 1.3), sin(wp.y * 0.091 - wp.x * 0.047 + wt * 1.1));
        ca = ca * (0.5 + 0.5 * sin(dot(wp, vec2(-0.057, 0.036)) - wt * 0.6 + wo.y * 1.1));
    }
    // curvatura suave cerca del borde interior: el fondo se dobla unos pocos píxeles hacia dentro
    vec2 ctr = (uv - 0.5) * size;
    float e = 1.0 - smoothstep(0.0, 22.0, d);
    vec2 bend = -normalize(ctr + vec2(0.001)) * e * e * 4.5 * wk;
    vec2 cen = sc + wo * 2.6 * wk + bend;
    // líquido que reacciona al ratón: lente suave (empuje radial) + ondas que se alejan + estela por la velocidad
    if (uMouseK > 0.001) {
        vec2 dm = lp - uMouse;
        float r2 = dot(dm, dm);
        float rl = sqrt(r2) + 0.001;
        float sg = 52.0;
        float g1 = exp(-r2 / (2.0 * sg * sg));
        float spd = clamp(length(uMouseVel) / 900.0, 0.0, 1.0);
        float ring = sin(rl * 0.13 - wt * 5.0) * exp(-rl / 85.0);
        vec2 dirm = dm / rl;
        cen += (-dirm * g1 * 7.0 + dirm * ring * (1.2 + 3.2 * spd) - uMouseVel * 0.010 * g1 * (0.4 + spd)) * wk * uMouseK;
        ca += 0.18 * g1 * uMouseK;
    }
    // desenfoque suave (esmerilado): espiral de ángulo áureo
    float rad = 8.0 * wk;
    vec3 acc = vec3(0.0);
    float wsum = 0.0;
    for (int i = 0; i < 16; i++) {
        if (float(i) >= taps) break;
        float fi = float(i) + 0.5;
        float rr = rad * sqrt(fi / taps);
        float aa = fi * 2.39996;
        vec2 suv = (cen + vec2(cos(aa), sin(aa)) * rr) / scr;
        acc += Texel(bg, clamp(suv, vec2(0.002), vec2(0.998))).rgb;
        wsum += 1.0;
    }
    vec3 wb = acc / max(wsum, 1.0) * (1.0 - bgDim);
    wb *= 0.80 + 0.45 * pow(ca, 3.0);   // cáusticas: variación de brillo discreta
    c = mix(wb * 0.85, c, 0.52);
    // toque de cristal: brillo suave arriba y borde algo más claro (sin bisel grueso)
    c += vec3(0.05, 0.055, 0.06) * (1.0 - smoothstep(0.0, 0.30, uv.y)) * (0.6 + 0.4 * ca);
    c += vec3(0.04, 0.045, 0.05) * e * e;
    c *= 1.0 - dark;
    return vec4(c, msk) * col;
}
]]
-- Destello: la posición en la ventana de cada pixel se reconstruye con los uniformes de cada trozo del marco.
local SHEEN = [[
extern vec2 org;
extern vec2 pOrg;
extern vec2 pScale;
extern vec2 qOrg;
extern vec2 isz;
extern float pos;
extern float wid;
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
    vec4 p = Texel(tex, tc);
    vec2 r = pOrg + (tc * isz - qOrg) * pScale - org;
    float d = r.x * 0.8 + r.y * 0.6;
    float x = (d - pos) / wid;
    float b = exp(-x * x);
    float l = dot(p.rgb, vec3(0.30, 0.59, 0.11));
    float k = b * (0.25 + l * 1.1) * p.a * col.a;
    return vec4(vec3(1.0, 0.93, 0.72) * k, k);
}
]]
local fillSh, sheenSh, shTried
local function shaders()
    if not shTried then
        shTried = true
        local ok, s = pcall(g.newShader, FILL)
        if ok and s then fillSh = s end
        local ok2, s2 = pcall(g.newShader, SHEEN)
        if ok2 and s2 then sheenSh = s2 end
    end
    return fillSh, sheenSh
end

-- Fondo para la translucidez: envía el lienzo del fondo y los parámetros de las ondas. Sin lienzo (o dibujando en otro lienzo de
-- distinto tamaño): useBg = 0 y el shader usa el degradado a media transparencia.
-- Estado del «líquido» de cada panel: posición del ratón con retraso, velocidad y presencia (0..1).
local liquid = {}
local liquidN = 0
local function mouseLiquid(st, app, motion, ix, iy, iw, ih)
    local now = app and app.t or 0
    local mx, my = app and app.mx, app and app.my
    local dt = math.min((app and app.dt) or 1 / 60, .1)
    if dt <= 0 then dt = 1 / 60 end
    local over = motion and mx and my and not (app and app.blockHover)
        and mx >= ix - 6 and mx <= ix + iw + 6 and my >= iy - 6 and my <= iy + ih + 6
    if st.lt == now then return st end   -- ya actualizado en este cuadro
    st.lt = now
    if over then
        local lx, ly = mx - ix, my - iy
        if (st.k or 0) < .02 or not st.px then
            st.px, st.py, st.mx, st.my, st.vx, st.vy = lx, ly, lx, ly, 0, 0
        end
        local ivx, ivy = (lx - st.mx) / dt, (ly - st.my) / dt
        local e = math.min(1, dt * 8)
        st.vx = (st.vx or 0) + (ivx - (st.vx or 0)) * e
        st.vy = (st.vy or 0) + (ivy - (st.vy or 0)) * e
        st.mx, st.my = lx, ly
        local f = math.min(1, dt * 9)
        st.px = st.px + (lx - st.px) * f
        st.py = st.py + (ly - st.py) * f
        st.k = math.min(1, (st.k or 0) + dt * 6)
    else
        st.k = math.max(0, (st.k or 0) - dt * 2.5)
        local d = math.max(0, 1 - dt * 5)
        st.vx, st.vy = (st.vx or 0) * d, (st.vy or 0) * d
    end
    return st
end
local function flatLiquid(key)
    local st = liquid[key]
    if not st then
        if liquidN > 96 then liquid = {}; liquidN = 0 end
        st = {}
        liquid[key] = st
        liquidN = liquidN + 1
    end
    return st
end

-- «Combate»: V.battle = true mientras se dibuja una mesa de combate (main.lua): paneles más oscuros, sin inclinación hacia el ratón,
-- lente del ratón casi apagada y ondas lentas y suaves. opts.calm = true/false lo fuerza en una ventana o caja concreta.
V.battle = false
local CALM_DARK, CALM_LENS, CALM_WAVE = .22, .10, .35
local function isCalm(opts)
    if opts and opts.calm ~= nil then return opts.calm end
    return V.battle
end
V.isCalm = isCalm

-- Ventanas: copia de lo ya dibujado en este fotograma (lo que la ventana tiene detrás). main.lua dibuja en un lienzo cuando
-- V.wantBehind() dice que el fotograma anterior tuvo una ventana; si no hay lienzo (primer fotograma) se usa el fondo.
local snapCanvas, behindAt = nil, -1
local frameNo = 0
function V.wantBehind()
    frameNo = frameNo + 1
    return frameNo - behindAt <= 2
end
local function snapBehind(tgt)
    local w, h = tgt:getDimensions()
    if not snapCanvas or snapCanvas:getWidth() ~= w or snapCanvas:getHeight() ~= h then
        local ok, cv = pcall(g.newCanvas, w, h)
        snapCanvas = ok and cv or false
    end
    if not snapCanvas then return nil end
    local ok = pcall(function()
        g.push("all")
        g.setCanvas(snapCanvas); g.origin(); g.setShader(); g.setScissor()
        g.setBlendMode("replace", "premultiplied"); g.setColor(1, 1, 1, 1)
        g.draw(tgt, 0, 0)
        g.pop()
    end)
    if not ok then pcall(g.pop); return nil end
    return snapCanvas
end

local function sendBg(fsh, app, motion, st, ix, iy, iw, ih, cham, dark, calm, behind)
    pcall(fsh.send, fsh, "dark", math.max(0, math.min(.8, (dark or 0) + (calm and CALM_DARK or 0))))
    if st then
        mouseLiquid(st, app, motion, ix, iy, iw, ih)
        local vx = clamp(st.vx or 0, -1800, 1800)
        local vy = clamp(st.vy or 0, -1800, 1800)
        pcall(function()
            fsh:send("uMouse", {st.px or 0, st.py or 0}); fsh:send("uMouseVel", {vx, vy})
            fsh:send("uMouseK", motion and (st.k or 0) * (calm and CALM_LENS or 1) or 0)
        end)
    else
        pcall(function() fsh:send("uMouse", {0, 0}); fsh:send("uMouseVel", {0, 0}); fsh:send("uMouseK", 0) end)
    end
    pcall(fsh.send, fsh, "cham", cham or 0)
    local use = false
    local okB, B = pcall(require, "ui.backdrop")
    if okB and B.canvas then
        local cv, _, _, dim = B.canvas()
        local pw, ph = g.getDimensions()
        if g.getPixelDimensions then pw, ph = g.getPixelDimensions() end
        local tgt = g.getCanvas and g.getCanvas()
        local snap
        if behind then
            behindAt = frameNo
            if tgt and tgt.getPixelWidth and tgt:getPixelWidth() == pw and tgt:getPixelHeight() == ph then snap = snapBehind(tgt) end
            if snap then cv, dim = snap, 0 end
        end
        if cv and (snap or not tgt or (tgt.getPixelWidth and tgt:getPixelWidth() == pw and tgt:getPixelHeight() == ph)) then
            use = pcall(function()
                fsh:send("bg", cv)
                fsh:send("scr", {pw, ph})
                fsh:send("bgDim", dim or .25)
                fsh:send("oct", (app and app.mobile) and 1 or 2)
                fsh:send("taps", (app and app.mobile) and 7 or 14)
                fsh:send("wt", motion and (app and app.t or 0) * (calm and CALM_WAVE or 1) or 0)
            end)
        end
    end
    pcall(fsh.send, fsh, "useBg", use and 1 or 0)
    return use
end

-- Pixel blanco en memoria (sin PNG): sirve para pintar el interior con el shader, con coordenadas de textura 0..1.
local whiteImg
local function white()
    if whiteImg == nil then
        whiteImg = false
        local ok, d = pcall(love.image.newImageData, 1, 1)
        if ok and d then
            pcall(d.setPixel, d, 0, 0, 1, 1, 1, 1)
            local ok2, im = pcall(g.newImage, d)
            if ok2 and im then im:setFilter("linear", "linear"); whiteImg = im end
        end
    end
    return whiteImg
end

-- Paleta: c0 / c1 / c2 del fondo actual, llevadas a luminancias de ~15 %, 19 % y 25 % (oscuro: el texto se lee bien) ------------
local function lum(c) return c[1] * .299 + c[2] * .587 + c[3] * .114 end
local function norm(c, target)
    local r, gg, b = c[1] + .035, c[2] + .035, c[3] + .035
    local l = r * .299 + gg * .587 + b * .114
    local k = target / l
    r, gg, b = math.min(.9, r * k), math.min(.9, gg * k), math.min(.9, b * k)
    -- si un canal se recortó, la luminancia se queda corta: se reparte el resto en gris
    local l2 = r * .299 + gg * .587 + b * .114
    if l2 < target then local d = target - l2; r, gg, b = r + d, gg + d, b + d end
    return {r, gg, b}
end
local palT, palC0, palC1, palC2
local function palette(app)
    if palT == (app.t or 0) and palC0 then return palC0, palC1, palC2 end
    local ok, B = pcall(require, "ui.backdrop")
    local a, b, c
    if ok and B.palette then
        local ok2, c0, c1, c2 = pcall(B.palette, app)
        if ok2 and c0 then a, b, c = c0, c1, c2 end
    end
    a = a or {.04, .02, .08}; b = b or {.12, .05, .24}; c = c or {.42, .16, .56}
    palT = app.t or 0
    palC0, palC1, palC2 = norm(a, .15), norm(b, .19), norm(c, .25)
    return palC0, palC1, palC2
end

-- Estado de cada ventana --------------------------------------------------------------------------------------------
local function state(app, key)
    local st = states[key]
    local now = app.t or 0
    if not st or (not st.closeAt and not V.closingNow and now - st.last > .5) then
        st = {t0 = now, last = now, tx = 0, ty = 0, seed = math.random() * 3, ph = math.random() * 6.28}
        states[key] = st
    end
    if not V.closingNow then st.last = now end
    return st
end

local function outBack(k)
    local c1 = 1.25
    local c3 = c1 + 1
    return 1 + c3 * (k - 1) ^ 3 + c1 * (k - 1) ^ 2
end

-- progreso de vida: devuelve escala, opacidad
local function life(app, st)
    if not motionOn(app) then return 1, st.closeAt and 0 or 1 end
    local now = app.t or 0
    if st.closeAt then
        local k = clamp((now - st.closeAt) / CLOSE_T, 0, 1)
        return 1 - .07 * k * k, 1 - k
    end
    local k = clamp((now - st.t0) / OPEN_T, 0, 1)
    return .86 + .14 * outBack(k), clamp(k * 3.4, 0, 1)
end

-- Oscurece el fondo (sigue a la ventana al abrir y cerrar).
function V.dim(app, a)
    local key = V.owner or app.modal or "dim"
    local st = state(app, key)
    local _, al = life(app, st)
    T.fill({.02, .01, .03}, (a or .75) * al)
end

-- Matrices ----------------------------------------------------------------------------------------------------------
-- p' = L (p - c) + c + o, con L = R * Sh * S (misma composición que push/translate/rotate/shear/scale/translate)
local function mkMatrix(cx, cy, ox, oy, rot, kx, ky, sc)
    local cr, sr = math.cos(rot), math.sin(rot)
    -- R * Sh = [cr -sr; sr cr] * [1 kx; ky 1]
    local a = cr - sr * ky
    local b = sr + cr * ky
    local c = cr * kx - sr
    local d = sr * kx + cr
    a, b, c, d = a * sc, b * sc, c * sc, d * sc
    return {a = a, b = b, c = c, d = d, cx = cx, cy = cy, ox = ox, oy = oy}
end
local function apply(m, x, y)
    local dx, dy = x - m.cx, y - m.cy
    return m.a * dx + m.c * dy + m.cx + m.ox, m.b * dx + m.d * dy + m.cy + m.oy
end
local function invert(m, x, y)
    local det = m.a * m.d - m.b * m.c
    if math.abs(det) < 1e-9 then return x, y end
    local dx, dy = x - m.cx - m.ox, y - m.cy - m.oy
    return (m.d * dx - m.c * dy) / det + m.cx, (-m.b * dx + m.a * dy) / det + m.cy
end

-- Dibujo de la ventana -----------------------------------------------------------------------------------------------
function V.begin(app, x, y, w, h, opts)
    if V.open then V.finish(app) end
    opts = opts or {}
    local key = opts.key or V.owner or app.modal or "ventana"
    local st = state(app, key)
    local now = app.t or 0
    local dt = math.min(app.dt or 1 / 60, .1)
    local motion = motionOn(app)
    local grow = opts.grow or 14
    local X, Y, W, H = math.floor(x - grow + .5), math.floor(y - grow + .5), math.floor(w + 2 * grow + .5), math.floor(h + 2 * grow + .5)
    local s = opts.s or ((W < 250 or H < 150) and .5 or 1)
    local cx, cy = X + W / 2, Y + H / 2
    local scale, alpha = life(app, st)
    local mx, my = app.mx or cx, app.my or cy
    -- inclinación y flotado
    local ox, oy, rot, kx, ky = 0, 0, 0, 0, 0
    local calm = isCalm(opts)
    local tiltOn = motion and opts.tilt ~= false and not calm
    if motion then
        if not st.closeAt then
            local tx = clamp((mx - 640) / 640, -1, 1)
            local ty = clamp((my - 360) / 360, -1, 1)
            local e = math.min(1, dt * 6)
            st.tx = st.tx + (tx - st.tx) * e
            st.ty = st.ty + (ty - st.ty) * e
        end
        if tiltOn then
            ox = st.tx * 5
            oy = st.ty * 4
            rot = st.tx * .007
            ky = st.tx * .010
            kx = st.ty * .010
            if opts.float ~= false then
                ox = ox + math.sin(now * .55 + st.ph) * 1.0
                oy = oy + math.sin(now * .85 + st.ph * 1.7) * 2.0
            end
        end
    end
    if opts.tilt == false then scale = 1 end
    local m = mkMatrix(cx, cy, ox, oy, rot, kx, ky, scale)
    st.drew = true
    local rec = {m = m, hits0 = #app.hits, mx = app.mx, my = app.my, ga = T.gAlpha, st = st, flat = (opts.tilt == false)}
    V.open = rec
    g.push()
    if not rec.flat or scale ~= 1 or ox ~= 0 or oy ~= 0 then
        g.translate(cx + ox, cy + oy)
        g.rotate(rot)
        g.shear(kx, ky)
        g.scale(scale, scale)
        g.translate(-cx, -cy)
        -- el ratón y las zonas de clic, en el espacio de diseño de la ventana
        if app.mx then app.mx, app.my = invert(m, app.mx, app.my) end
    else
        rec.identity = true
    end
    T.gAlpha = (T.gAlpha or 1) * alpha

    -- sombra
    T.rrect(X + 4, Y + 12, W, H, 10, {0, 0, 0}, .32)
    T.rrect(X + 1, Y + 6, W + 0, H, 10, {0, 0, 0}, .22)
    -- interior (campo de color que fluye)
    local ix, iy, iw, ih = X + INSET * s, Y + INSET * s, W - 2 * INSET * s, H - 2 * INSET * s
    local c0, c1, c2 = palette(app)
    local fsh, ssh = shaders()
    local drawn = false
    local wimg = white()
    if fsh and wimg and iw > 4 and ih > 4 then
        local okS = pcall(function()
            fsh:send("size", {iw, ih})
            fsh:send("time", motion and now or 0); fsh:send("seed", st.seed)
            fsh:send("c0", c0); fsh:send("c1", c1); fsh:send("c2", c2); fsh:send("boost", 0)
        end)
        if okS then
            sendBg(fsh, app, motion, st, ix, iy, iw, ih, 12 * s, opts.dark, calm, true)
            g.setShader(fsh)
            T.color({1, 1, 1}, 1)
            g.draw(wimg, ix, iy, 0, iw, ih)
            g.setShader()
            drawn = true
        else
            g.setShader()
        end
    end
    if not drawn then
        -- sin shader: degradado vertical con los colores de la paleta
        T.color(c1, .93); g.rectangle("fill", ix, iy, iw, ih)
        T.vgrad(ix, iy, iw, ih * .55, c0, .85 * .93)
        T.vgrad(ix, iy + ih * .5, iw, ih * .5, c2, .55 * .93, true)
    end
    -- marco (un poquito translúcido)
    T.color({1, 1, 1}, FRAME_A)
    local fx, fy, fw, fh = X - MARG * s, Y - MARG * s, W + 2 * MARG * s, H + 2 * MARG * s
    local gems = gemsFor(opts, app, w, h)
    if not drawFrame(fx, fy, fw, fh, s, nil, gems) then
        T.rrect(X - 2, Y - 2, W + 4, H + 4, 6, T.goldDk, 1, "line")
    end
    T.color({1, 1, 1}, 1)
    if motion and alpha > .9 then
        if gems then gemSparkle(fx, fy, fw, fh, s, now, st.ph) end
        -- destello que recorre el marco cada pocos segundos
        if ssh and frame() then
            local period = 5.5
            local ph = ((now + st.ph) % period) / period
            local run = .22
            if ph < run then
                local diag = fw * .8 + fh * .6
                local k = ph / run
                local okS = pcall(function()
                    ssh:send("org", {fx, fy}); ssh:send("isz", {IW, IH})
                    ssh:send("pos", -60 + (diag + 120) * k); ssh:send("wid", 38 * math.max(.6, s))
                end)
                if okS then
                    local mode, am = g.getBlendMode()
                    g.setBlendMode("add", "premultiplied")
                    g.setShader(ssh)
                    T.color({1, 1, 1}, 1)
                    drawFrame(fx, fy, fw, fh, s, function(qx, qy, dx, dy, sx, sy)
                        pcall(function() ssh:send("qOrg", {qx, qy}); ssh:send("pOrg", {dx, dy}); ssh:send("pScale", {sx, sy}) end)
                    end, gems)
                    g.setShader()
                    g.setBlendMode(mode, am)
                else
                    g.setShader()
                end
            end
        end
    end
    T.color({1, 1, 1}, 1)
    return rec
end

function V.finish(app)
    local rec = V.open
    if not rec then return end
    V.open = nil
    g.pop()
    T.gAlpha = rec.ga
    local m = rec.m
    app.mx, app.my = rec.mx, rec.my
    if not rec.identity and not V.closingNow then
        -- las zonas de clic nacieron en el espacio de diseño: pasan a la pantalla (caja que envuelve al rectángulo transformado)
        for i = rec.hits0 + 1, #app.hits do
            local h = app.hits[i]
            if h and h.w and not h.mapped then
                local x0, y0 = apply(m, h.x, h.y)
                local x1, y1 = apply(m, h.x + h.w, h.y)
                local x2, y2 = apply(m, h.x, h.y + h.h)
                local x3, y3 = apply(m, h.x + h.w, h.y + h.h)
                local mnx, mxx = math.min(x0, x1, x2, x3), math.max(x0, x1, x2, x3)
                local mny, mxy = math.min(y0, y1, y2, y3), math.max(y0, y1, y2, y3)
                h.x, h.y, h.w, h.h, h.mapped = mnx, mny, mxx - mnx, mxy - mny, true
            end
        end
    end
end

-- Por si quien dibuja se olvida del finish (o falla a medias): main.lua lo llama tras cada ventana modal / escena.
function V.cleanup(app)
    if V.open then V.finish(app) end
end

-- Cierre animado de las ventanas modales (main.lua): cuando app.modal pasa a nil, se sigue dibujando la ventana un momento.
-- V.track(app) va tras dibujar el modal actual; V.drawClosing(app) cuando ya no hay modal.
function V.track(app, modal)
    V.lastModal = modal
    V.lastScene = app.sceneName
end
function V.drawClosing(app)
    local m = V.lastModal
    if not m then return end
    local st = states[m]
    if not st or not motionOn(app) or app.trans or V.lastScene ~= app.sceneName or not m.draw or not st.drew then
        V.lastModal = nil
        return
    end
    st.closeAt = st.closeAt or app.t
    if (app.t - st.closeAt) >= CLOSE_T then V.lastModal = nil; return end
    local n = #app.hits
    local keep = app.modal
    V.closingNow, V.owner = true, m
    app.hits = app.hits or {}
    local ok = pcall(m.draw, app)
    V.cleanup(app)
    V.closingNow, V.owner = false, nil
    app.modal = keep
    for i = #app.hits, n + 1, -1 do app.hits[i] = nil end   -- la ventana que se va no recibe clics
    if not ok then V.lastModal = nil end
end
-- Cajas planas y pestañas ------------------------------------------------------------------------------------------------
-- Escala del marco según el tamaño de la caja: 1 (ventanas), .5 (cajas medianas) o .25 (pestañas y filas bajas, filtro lineal).
local function flatScale(w, h)
    if h >= 260 and w >= 300 then return 1 end
    if h >= 110 and w >= 140 then return .5 end
    if h >= 30 and w >= 40 then return .25 end
    return nil
end
V.flatScale = flatScale

-- Margen interior seguro de una caja plana a la escala de su marco: grosor del marco (INSET a escala) + aire para el texto.
-- Con escala nil (caja demasiado pequeña: dibujo antiguo) devuelve el margen del dibujo antiguo.
local PAD_AIR = 7
local function padFor(s)
    if not s then return 8 end
    return math.floor(INSET * s + .5) + PAD_AIR
end
-- V.inner(w, h): margen (px) que el texto debe dejar a cada lado en una caja w x h; devuelve también la escala del marco.
function V.inner(w, h)
    local s = flatScale(w, h)
    return padFor(s), s
end
-- V.fitBox(w, contentH): altura de caja que contiene un contenido de alto contentH con margen seguro, y ese margen.
-- La escala del marco depende de la altura de la caja y la altura, de la escala: se itera (hasta estabilizar).
function V.fitBox(w, contentH)
    local pad = padFor(flatScale(w, contentH + 16))
    local h = contentH + 2 * pad
    for _ = 1, 3 do
        local p2 = padFor(flatScale(w, h))
        if p2 <= pad then break end
        pad = p2; h = contentH + 2 * pad
    end
    return h, pad
end

-- Caja plana con el marco nuevo y el interior de colores del fondo (sin inclinación). Devuelve false si no cabe (el llamador usa
-- el dibujo antiguo). opts: alpha, boost (-1..1: más claro / más oscuro), hl (realza el marco en dorado), seed.
function V.flat(app, x, y, w, h, opts)
    app = app or _G.VESPERAL
    if not app or not app.data then return false end
    opts = opts or {}
    local s = opts.s or flatScale(w, h)
    if not s then return false end
    local fsh = shaders()
    local wimg = white()
    if not (fsh and wimg and frame()) then return false end
    local calm = isCalm(opts)
    local X, Y, W, H = math.floor(x + .5), math.floor(y + .5), math.floor(w + .5), math.floor(h + .5)
    local ga = T.gAlpha or 1
    T.gAlpha = ga * (opts.alpha or 1)
    local c0, c1, c2 = palette(app)
    local ins = math.floor(INSET * s + .5)
    local ix, iy, iw, ih = X + ins, Y + ins, W - 2 * ins, H - 2 * ins
    local mg = math.floor(MARG * s + .5)
    local FX, FY, FW, FH = X - mg, Y - mg, W + 2 * mg, H + 2 * mg
    local motion = motionOn(app)
    local ok = pcall(function()
        fsh:send("size", {iw, ih}); fsh:send("time", motion and (app.t or 0) or 0)
        fsh:send("seed", opts.seed or ((X * .013 + Y * .007) % 3))
        fsh:send("c0", c0); fsh:send("c1", c1); fsh:send("c2", c2); fsh:send("boost", opts.boost or 0)
    end)
    if ok and iw > 2 and ih > 2 then
        sendBg(fsh, app, motion, flatLiquid(X .. ":" .. Y .. ":" .. W .. ":" .. H), ix, iy, iw, ih, 12 * s, opts.dark, calm)
        g.setShader(fsh)
        T.color({1, 1, 1}, 1)
        g.draw(wimg, ix, iy, 0, iw, ih)
        g.setShader()
    end
    local gems = KEEP_GEMS and opts ~= nil and opts.gems == true   -- paneles de contenido: sin gemas (tapaban títulos y contadores)
    T.color({1, 1, 1}, FRAME_A)
    drawFrame(FX, FY, FW, FH, s, nil, gems)
    T.color({1, 1, 1}, 1)
    if gems and motion and s >= .3 then gemSparkle(FX, FY, FW, FH, s, app.t or 0, (X * .013 + Y * .007) % 6) end
    if opts.hl then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        T.color({.95, .62, .12}, .6)
        drawFrame(FX, FY, FW, FH, s, nil, gems)
        T.color({1, .8, .4}, .25)
        drawFrame(FX, FY, FW, FH, s, nil, gems)
        g.setBlendMode(mode)
    end
    T.gAlpha = ga
    return true
end

local tabHover = {}
-- Pestaña / selector (botón con `selected`): caja plana; la activa, más clara y con el marco dorado; las demás, más apagadas.
function V.tab(app, id, label, x, y, w, h, fn, o)
    o = o or {}
    local sel = o.selected == true
    local enabled = fn ~= nil and not o.disabled
    if o.disabled then require("ui.cursor").noHit(app, x, y, w, h) end   -- cursor «prohibido» encima
    local over = enabled and T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover
    local hv = tabHover[id] or 0
    hv = hv + ((over and 1 or 0) - hv) * math.min(1, (app.dt or .016) * 14)
    tabHover[id] = hv
    local boost = sel and .45 or (-.38 + .30 * hv)
    if not enabled and not sel then boost = -.55 end
    if not V.flat(app, x, y, w, h, {boost = boost, hl = sel or hv > .5}) then return false end
    local size = o.size or (h < 34 and 15 or 17)
    local kind = o.font or "ui"
    local txt = sel and {1, .92, .62} or (enabled and {.86, .83, .92} or {.5, .47, .55})
    while size > 11 and T.width(label, kind, size) > w - 14 - (o.icon and size or 0) do size = size - 1 end
    local f = T.font(kind, size)
    local ty = y + (h - f:getHeight()) / 2 + 1
    local pressed = over and love.mouse.isDown(1)
    if pressed then ty = ty + 1 end
    if o.content then
        o.content(x, y, w, h, txt, hv)
    elseif o.icon then
        local tw = label ~= "" and f:getWidth(label) or 0
        local iw = size * 1.05
        local sx = x + (w - (tw + iw + (label ~= "" and 8 or 0))) / 2
        T.icon(o.icon, sx + iw / 2, y + h / 2 + 1, size * .52, o.iconColor or txt)
        if label ~= "" then T.shadowText(label, sx + iw + 8, ty, kind, size, txt) end
    else
        T.shadowText(label, x + 6, ty, kind, size, txt, w - 12, "center")
    end
    if enabled then app.hits[#app.hits + 1] = {x = x, y = y, w = w, h = h, fn = fn, id = id} end
    return true, over, 0
end

-- Botones con la piel del menú ----------------------------------------------------------------------------------------
function V.button(app, id, label, x, y, w, h, fn, o)
    return T.button(app, id, label, x, y, w, h, fn, o)
end

return V
