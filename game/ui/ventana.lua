-- Ventanas del juego (diálogos, confirmaciones, avisos, esperas...): marco art/ui/intro/paneles/panel_a.png en 9 trozos
-- (esquinas a escala uniforme, bordes estirados solo a lo largo), interior propio (campo de color suave que fluye, con la paleta del
-- fondo actual) y movimiento: se inclina un poco hacia el ratón, flota, las gemas centellean, un destello recorre el marco, y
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
local OPEN_T, CLOSE_T = .30, .16
V.CLOSE_T = CLOSE_T

local states = setmetatable({}, {__mode = "k"})

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function motionOn(app) return app.data and app.data.options and app.data.options.motion ~= false end

-- Marco: copia en memoria con el interior liso (verde azulado, semitransparente) hecho transparente ----------------
local frameImg, frameQ, frameSmooth
local function frame(smooth)
    if frameImg ~= nil then return (smooth and frameSmooth) or frameImg, frameQ end
    frameImg = false
    if love.filesystem.getInfo(PATH) then
        local ok, data = pcall(love.image.newImageData, PATH)
        if ok and data then
            -- relleno liso = (11, 53, 56) con alfa ~0.74; los pixeles del anillo / adornos tienen otros colores u opacidad total
            pcall(data.mapPixel, data, function(_, _, r, gg, b, a)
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

-- Marco en 9 trozos en el rectángulo exterior (x, y, w, h) (incluye el margen transparente), a escala s: las esquinas nunca se deforman.
-- each(qx, qy, dx, dy, sx, sy): se llama antes de cada trozo (origen en la imagen, destino y escala) para el destello.
local function drawFrame(x, y, w, h, s, each)
    local im, q = frame(s < .5)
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
extern vec2 size;
extern float time;
extern float seed;
extern vec3 c0;
extern vec3 c1;
extern vec3 c2;
extern float boost;
float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p) {
    vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { float a = 0.5, s = 0.0; for (int i = 0; i < 3; i++) { s += a * vn(p); p = p * 2.03 + vec2(7.1, 3.7); a *= 0.5; } return s; }
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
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
    return vec4(c, 1.0) * col;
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
    local tiltOn = motion and opts.tilt ~= false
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
        T.color(c1, 1); g.rectangle("fill", ix, iy, iw, ih)
        T.vgrad(ix, iy, iw, ih * .55, c0, .85)
        T.vgrad(ix, iy + ih * .5, iw, ih * .5, c2, .55, true)
    end
    -- marco
    T.color({1, 1, 1}, 1)
    local fx, fy, fw, fh = X - MARG * s, Y - MARG * s, W + 2 * MARG * s, H + 2 * MARG * s
    if not drawFrame(fx, fy, fw, fh, s) then
        T.rrect(X - 2, Y - 2, W + 4, H + 4, 6, T.goldDk, 1, "line")
    end
    if motion and alpha > .9 then
        -- gemas: centelleo suave (brillo aditivo y, de vez en cuando, destello en cruz)
        for i, gm in ipairs(GEMS) do
            local gx = fx + (gm[1] <= IW / 2 and gm[1] * s or fw - (IW - gm[1]) * s)
            local gy = fy + (gm[2] <= IH / 2 and gm[2] * s or fh - (IH - gm[2]) * s)
            local k = .5 + .5 * math.sin(now * 1.7 + i * 1.9 + st.ph)
            T.glow(gx, gy, 15 * s * 2 * (.8 + .25 * k), {.55, 1, .93}, .10 + .20 * k)
            local f = (now * .35 + i * .27 + st.ph) % 1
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
                    end)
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
        g.setShader(fsh)
        T.color({1, 1, 1}, 1)
        g.draw(wimg, ix, iy, 0, iw, ih)
        g.setShader()
    end
    T.color({1, 1, 1}, 1)
    drawFrame(FX, FY, FW, FH, s)
    if opts.hl then
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        T.color({.95, .62, .12}, .6)
        drawFrame(FX, FY, FW, FH, s)
        T.color({1, .8, .4}, .25)
        drawFrame(FX, FY, FW, FH, s)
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
