-- Efectos de shader para las cartas: foil (cuatro estilos: Foil, Holográfico, Polícromo y
-- Eclipse), barrido de luz del full art y contorno de energía del Arcano. La carta se dibuja entera en un lienzo (con un margen para el contorno)
-- y el shader trabaja sobre lo ya dibujado: solo toca los píxeles que tienen alfa, así que
-- respeta siempre la silueta real (esquinas, marcos de mods con transparencias). No usa ninguna
-- imagen nueva: todo sale del propio dibujo de la carta.
-- Todo se cuantiza a la rejilla de píxeles de la ilustración (3 unidades) y los degradados se
-- hacen con tramado ordenado, para que case con el pixel art.
local T = require("ui.theme")
local g = love.graphics

local FX = {}
FX.enabled = true
FX.MAX = 24          -- máximo de cartas con efecto por fotograma (el resto se pinta sin efecto)
FX.par = nil         -- {x, y} desplazamiento de la ilustración del full art mientras se pinta con efecto
FX.parState = {}     -- estado suavizado por carta

-- Zonas "tranquilas" (caja de texto, placa del nombre) donde el brillo se atenúa para poder leer,
-- y tamaño de la rejilla de cada tipo de carta.
local KINDS = {
    face  = {pad = 14, P = 3, Pa = 3, rad = 20, calm = {16, 291, 268, 115}, calm2 = {16, 14, 268, 34},  low = {.40, .60}},
    full  = {pad = 14, P = 3, Pa = 3, rad = 20, calm = {16, 268, 268, 138}, calm2 = {16, 14, 268, 34},  low = {.42, .60}},
    token = {pad = 26, P = 3, Pa = 6, rad = 18, calm = {16, 258, 240, 82},  calm2 = {0, 0, 0, 0},       low = {.42, 1}},
}
FX.KINDS = KINDS

local SRC = [[
const float TAU = 6.2831853;

uniform vec2 uSize;      // tamano de la carta en unidades de carta
uniform float uPad;      // margen del lienzo (para el contorno)
uniform float uP;        // pixel de la ilustracion (rejilla del foil)
uniform float uPa;       // pixel del contorno
uniform float uRad;      // radio de las esquinas
uniform vec4 uCalm;      // caja de texto (x, y, ancho, alto)
uniform vec4 uCalm2;     // segunda zona tranquila
uniform vec2 uLow;       // intensidad que queda dentro de cada zona tranquila
uniform vec2 uTilt;      // inclinacion (-1..1)
uniform vec4 uPh;        // fases (0..1): bandas, ventanas, destellos, barrido
uniform vec2 uPh2;       // franja de brillo / giro de color, paso de parpadeo
uniform vec4 uAmt;       // foil, barrido, contorno, destellos
uniform vec3 uAuraCol;   // color del contorno
uniform float uSeed;     // semilla de la carta (0..1)
uniform float uDith;     // 1 = tramado, 0 = sin tramado (cartas muy pequenas)
uniform float uStatic;   // 1 = sin parpadeo
uniform float uStyle;    // estilo del foil: 0 Foil, 1 Holografico, 2 Policromo, 3 Eclipse

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 19.19);
    return fract((p3.x + p3.y) * p3.z);
}

float b2(vec2 c) {
    vec2 m = mod(c, 2.0);
    return mod(m.x * 2.0 + m.y * 3.0, 4.0);
}

float bayer(vec2 c) {
    return (b2(c) * 4.0 + b2(floor(c * 0.5))) / 16.0 + 0.03125;
}

// Cuantiza v (0..1) a n niveles con tramado ordenado.
float qz(float v, float n, vec2 cell) {
    float x = clamp(v, 0.0, 1.0) * n;
    float f = floor(x);
    float fr = x - f;
    float up = step(bayer(cell), fr) * uDith + (1.0 - uDith) * fr;
    return (f + up) / n;
}

float inRect(vec2 p, vec4 r) {
    vec2 d = p - r.xy;
    return step(0.0, d.x) * step(d.x, r.z) * step(0.0, d.y) * step(d.y, r.w);
}

// Peso de una zona tranquila con borde difuminado y tramado (0 fuera, 1 dentro del todo).
float calmIn(vec2 p, vec4 r, vec2 cell) {
    vec2 h = r.zw * 0.5;
    vec2 dv = abs(p - r.xy - h) - h;
    float dd = max(dv.x, dv.y);
    return qz(0.35 - dd / 12.0, 3.0, cell) * step(0.5, r.z);
}

// Distancia con signo a un rectangulo redondeado centrado (negativa dentro).
float sdRound(vec2 p, vec2 b, float r) {
    vec2 d = abs(p) - b + vec2(r);
    return min(max(d.x, d.y), 0.0) + length(max(d, vec2(0.0))) - r;
}

vec3 rainbow(float h) {
    return vec3(0.5) + vec3(0.5) * cos(TAU * (vec3(h) + vec3(0.0, 0.33, 0.67)));
}

// Mezcla "pantalla": aclara sin quemar.
vec3 scr(vec3 a, vec3 b) {
    return vec3(1.0) - (vec3(1.0) - a) * (vec3(1.0) - b);
}

// Gira el tono de un color (rotacion de la crominancia en YIQ).
vec3 hueRot(vec3 c, float ang) {
    float cs = cos(ang);
    float sn = sin(ang);
    float y = dot(c, vec3(0.299, 0.587, 0.114));
    float i = dot(c, vec3(0.596, -0.274, -0.322));
    float q = dot(c, vec3(0.211, -0.523, 0.312));
    float i2 = i * cs - q * sn;
    float q2 = i * sn + q * cs;
    return vec3(y + 0.956 * i2 + 0.621 * q2, y - 0.272 * i2 - 0.647 * q2, y - 1.106 * i2 + 1.703 * q2);
}

// Perfil suave de una franja: 1 en el centro, 0 a una distancia w.
float band(float u, float w) {
    float v = 1.0 - clamp(abs(u) / w, 0.0, 1.0);
    return v * v * (3.0 - 2.0 * v);
}

vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
    vec4 t = Texel(tex, tc);
    float a = t.a;
    vec3 c = t.rgb / max(a, 0.0001);
    vec2 pc = tc * (uSize + vec2(2.0 * uPad)) - vec2(uPad);

    // rejilla de la ilustracion (los bloques de 3 empiezan en 1) y rejilla del contorno
    vec2 cell = floor((pc - vec2(1.0)) / uP);
    vec2 q = (cell + vec2(0.5)) * uP + vec2(1.0);
    vec2 uvq = q / uSize;
    vec2 cellA = floor(pc / uPa);
    vec2 qa = (cellA + vec2(0.5)) * uPa;
    float d = sdRound(qa - uSize * 0.5, uSize * 0.5, uRad);

    // zonas donde el brillo se atenua (texto)
    float wgt = 1.0;
    wgt = mix(wgt, uLow.x, calmIn(q, uCalm, cell));
    wgt = mix(wgt, uLow.y, calmIn(q, uCalm2, cell));

    // FOIL: cuatro estilos. Todos iluminan la carta entera de forma uniforme y encima
    // llevan una luz que se mueve con el angulo (raton) o con el tiempo.
    if (uAmt.x > 0.001) {
        float k = uAmt.x * wgt;
        float lum = dot(c, vec3(0.299, 0.587, 0.114));
        float diag = uvq.x * 0.8 + uvq.y * 0.7;
        float tl = dot(uTilt, vec2(0.45, 0.35));
        float inside = step(d, 0.0);
        float edge = (1.0 - clamp(-d / 10.0, 0.0, 1.0)) * inside;

        if (uStyle < 0.5) {
            // Foil: metal plateado-azulado, franja ancha de brillo con estela
            vec3 metal = vec3(lum) * vec3(0.84, 0.96, 1.18);
            c = mix(c, (c * 0.60 + metal * 0.60) * vec3(0.97, 1.02, 1.10), k * 0.68);
            float brush = floor((0.5 + 0.5 * sin(TAU * (uvq.x * 1.7 - uvq.y * 2.3) * 2.0 + uPh.y * TAU)) * 3.0) / 3.0;
            c = scr(c, vec3(0.12, 0.18, 0.29) * (0.82 + 0.18 * brush) * (1.0 - 0.45 * lum) * k);
            float pos = uPh2.x * 2.5 - 0.55 + tl;
            float env = smoothstep(0.0, 0.07, uPh2.x) * (1.0 - smoothstep(0.93, 1.0, uPh2.x));
            float u = diag - pos;
            float lv = qz(band(u, 0.34) * env, 5.0, cell);
            float core = qz(band(u, 0.075) * env, 3.0, cell);
            float lv2 = qz(band(u + 0.52, 0.11) * env, 3.0, cell);
            c = scr(c, vec3(0.50, 0.72, 1.0) * (lv * 0.66 * (0.80 + 0.35 * lum) + lv2 * 0.34) * k);
            c += vec3(0.82, 0.92, 1.0) * (core * 0.42 * k);
            c = scr(c, vec3(0.42, 0.60, 0.92) * (edge * 0.38 * uAmt.x));
        } else if (uStyle < 1.5) {
            // Holografico: rombos de arcoiris que se desplazan con el angulo, tono rosado-violeta
            vec2 dq = vec2(cell.x + cell.y, cell.x - cell.y);
            vec2 dc = floor(dq / 7.0);
            vec2 uv2 = (vec2(dc.x + dc.y, dc.x - dc.y) * 3.5 + vec2(3.5)) * 0.5 * uP / uSize;
            float dgm = uv2.x * 0.8 + uv2.y * 0.7 + tl * 0.8;
            float hq = floor(fract(dgm * 1.35 - uPh.x) * 8.0) / 8.0;
            vec3 rain = mix(rainbow(hq), vec3(0.95, 0.55, 1.0), 0.30);
            vec2 fr = mod(dq, 7.0);
            float ln = step(fr.x, 1.0) + step(fr.y, 1.0);
            float dots = step(abs(fr.x - 3.0), 0.5) * step(abs(fr.y - 3.0), 0.5);
            float wv = 0.5 + 0.5 * sin(TAU * (diag * 0.9 - uPh.x + tl * 0.6));
            float lvl = qz(0.55 + 0.45 * wv, 4.0, cell);
            c = mix(c, c * vec3(1.06, 0.90, 1.16) + vec3(0.04, 0.0, 0.07), k * 0.7);
            c = scr(c, rain * (lvl * 0.44 + 0.14) * k);
            c = scr(c, rain * (min(ln, 1.0) * 0.20 + dots * 0.26) * k);
            float pos = uPh2.x * 2.5 - 0.55 + tl;
            float env = smoothstep(0.0, 0.07, uPh2.x) * (1.0 - smoothstep(0.93, 1.0, uPh2.x));
            float lv = qz(band(diag - pos, 0.22) * env, 4.0, cell);
            c += vec3(1.0, 0.86, 1.0) * (lv * 0.22 * k);
            c = scr(c, vec3(0.80, 0.45, 1.0) * (edge * 0.34 * uAmt.x));
        } else if (uStyle < 2.5) {
            // Policromo: el tono de toda la carta gira por el arcoiris, a escalones de pixel
            float hq = qz(fract(uPh2.x + diag * 0.55 + tl * 0.5), 16.0, cell);
            vec3 r = hueRot(c, TAU * hq);
            float ly = dot(r, vec3(0.299, 0.587, 0.114));
            r = mix(vec3(ly), r, 1.40);
            c = mix(c, r, k);
            float hb = qz(fract(diag * 1.1 - uPh.x), 8.0, cell);
            c = scr(c, rainbow(hb + 0.5) * (0.26 * k));
            float pos = uPh2.x * 2.5 - 0.55 + tl;
            float env = smoothstep(0.0, 0.07, uPh2.x) * (1.0 - smoothstep(0.93, 1.0, uPh2.x));
            float lv = qz(band(diag - pos, 0.26) * env, 4.0, cell);
            c = scr(c, rainbow(hq + 0.15) * lv * 0.55 * k);
            c += vec3(1.0, 0.96, 0.92) * (qz(band(diag - pos, 0.06) * env, 3.0, cell) * 0.22 * k);
            c = scr(c, rainbow(hq + 0.5) * (edge * 0.34 * uAmt.x));
        } else {
            // Eclipse: oscurece, brillo morado que late en el borde y velo dorado
            float pulse = 0.5 + 0.5 * sin(TAU * uPh.z * 2.0);
            vec3 night = vec3(lum) * vec3(0.50, 0.42, 0.72);
            c = mix(c, c * vec3(0.66, 0.56, 0.82) * 0.92 + night * 0.18, k * 0.9);
            float pos = uPh2.x * 2.5 - 0.55 + tl;
            float env = smoothstep(0.0, 0.07, uPh2.x) * (1.0 - smoothstep(0.93, 1.0, uPh2.x));
            float lvg = qz(band(diag - pos, 0.30) * env, 4.0, cell);
            c = scr(c, vec3(1.0, 0.76, 0.28) * lvg * 0.26 * k);
            float rg = (1.0 - clamp(-d / 20.0, 0.0, 1.0)) * inside;
            rg = rg * rg;
            float lvr = qz(rg * (0.60 + 0.40 * pulse), 4.0, cellA);
            c = scr(c, vec3(0.62, 0.26, 1.0) * lvr * 0.95 * uAmt.x);
            float ln = (1.0 - clamp(-d / 4.0, 0.0, 1.0)) * inside;
            c = scr(c, vec3(0.95, 0.80, 0.45) * qz(ln * (0.5 + 0.5 * pulse), 2.0, cellA) * 0.40 * uAmt.x);
        }
    }

    // DESTELLOS: estrellitas en cruz de pixeles que aparecen y se apagan (doradas y mas
    // frecuentes en el Eclipse)
    if (uAmt.w > 0.5) {
        float ecl = step(2.5, uStyle);
        float cs = uP * 8.0;
        vec2 sc2 = floor(pc / cs);
        float r1 = hash21(sc2 + vec2(uSeed * 31.0));
        float r2 = hash21(sc2 * 1.7 + vec2(5.3));
        float r3 = hash21(sc2 * 2.3 + vec2(9.1));
        float r4 = hash21(sc2 * 3.1 + vec2(1.7));
        vec2 ctr = (sc2 + vec2(0.32) + vec2(0.36) * vec2(r2, r3)) * cs;
        vec2 cq = (floor(ctr / uP) + vec2(0.5)) * uP;
        vec2 dd = abs(q - cq) / uP;
        float wlife = mix(0.22, 0.40, ecl);
        float life = fract(uPh.z * mix(1.0, 2.0, ecl) + r1);
        float tri = 1.0 - abs(life / (wlife * 0.5) - 1.0);
        tri = clamp(tri, 0.0, 1.0) * step(life, wlife);
        float armL = step(0.6, tri) + ecl * step(0.9, tri);
        float sh = step(dd.y, 0.5) * step(dd.x, armL + 0.5);
        float sv = step(dd.x, 0.5) * step(dd.y, armL + 0.5);
        float star = max(sh, sv) * step(0.25, tri) * step(mix(0.78, 0.50, ecl), r4) * step(0.95, wgt) * uAmt.x;
        vec3 scol = mix(vec3(1.0, 0.97, 0.88), vec3(1.0, 0.82, 0.38), ecl);
        c = mix(c, scol, star * 0.9);
    }

    // FULL ART: barrido de luz lento y suave
    if (uAmt.y > 0.001) {
        float s = uvq.x * 0.55 + uvq.y * 0.85 + uTilt.x * 0.10;
        float pos = -0.4 + uPh.w * 3.0;
        float core = 1.0 - clamp(abs(s - pos) / 0.20, 0.0, 1.0);
        float lv = qz(core, 3.0, cell);
        float wsw = mix(1.0, 0.35, calmIn(q, uCalm, cell));
        c += vec3(1.0, 0.92, 0.78) * (lv * 0.26 * uAmt.y * wsw * (1.0 - 0.25 * uAmt.x));
    }

    c = clamp(c, 0.0, 1.0);
    vec4 res = vec4(c * a, a);

    // ARCANO: contorno de energia alrededor del borde
    if (uAmt.z > 0.001 && d > -uPa * 3.0) {
        float ang = atan(qa.y - uSize.y * 0.5, qa.x - uSize.x * 0.5 + 0.37);
        float e1 = sin(ang * 3.0 + TAU * uPh.z + uSeed * 6.0);
        float e2 = sin(ang * 5.0 - TAU * uPh.x + uSeed * 17.0);
        float w01 = 0.5 + 0.5 * (0.6 * e1 + 0.4 * e2);
        w01 = w01 * w01 * (3.0 - 2.0 * w01);
        float jit = hash21(cellA + vec2(uPh2.y));
        float reach = (1.0 + 2.5 * w01) * (1.0 + (jit - 0.5) * 0.5 * (1.0 - uStatic));
        reach = min(reach, 3.5) * uPa;
        float glow = clamp(1.0 - max(d, 0.0) / reach, 0.0, 1.0);
        float lvl = qz(glow * (0.55 + 0.45 * w01), 4.0, cellA);
        float aa = lvl * uAmt.z * 0.62 * step(-0.5, d);
        vec3 acol = mix(uAuraCol * vec3(1.0, 0.92, 0.85), vec3(1.0, 0.96, 0.78), lvl * w01 * 0.6);
        // un borde interior apenas encendido
        float rimIn = (1.0 - clamp(-d / (uPa * 2.0), 0.0, 1.0)) * step(d, 0.0);
        vec3 inner = uAuraCol * (rimIn * 0.14 * uAmt.z * (0.4 + 0.6 * w01));
        res.rgb = clamp(res.rgb + inner * a, 0.0, 1.0);
        res.rgb = res.rgb + acol * aa * (1.0 - a);
        res.a = a + aa * (1.0 - a);
    }
    return res * color;
}
]]

local shader
local function getShader()
    if shader == nil then
        local ok, s = pcall(g.newShader, SRC)
        shader = ok and s or false
        if not ok then print("cardfx: el shader no compila (" .. tostring(s) .. "), las cartas se pintan sin efecto") end
    end
    return shader
end

-- Lienzos reutilizables: uno por tamaño (se pintan y se usan al instante, así que se comparten).
local pool, poolN = {}, 0
local function getCanvas(w, h)
    local key = w .. "x" .. h
    local cv = pool[key]
    if cv == nil then
        if poolN >= 8 then for k in pairs(pool) do pool[k] = nil end; poolN = 0 end
        local ok, c = pcall(g.newCanvas, w, h, {dpiscale = 1})
        cv = ok and c or false
        if cv then cv:setFilter("linear", "linear") end
        pool[key] = cv
        poolN = poolN + 1
    end
    return cv
end

-- Resolución del lienzo: la escala real en pantalla redondeada hacia arriba a pasos de ~26 %.
local LOG2 = math.log(2)
local function bucket(ppu)
    local k = 2 ^ (math.ceil(math.log(math.max(ppu, .05)) / LOG2 * 3 - .02) / 3)
    return math.max(.4, math.min(3, k))
end

local used, hooked = 0, false
function FX.beginFrame() used = 0; hooked = true end

-- Una carta fuera de la pantalla (o del recorte de una lista) no gasta efecto.
local function visible(x, y, w, h)
    local m = math.max(w, h) * .75
    if x < T.X0 - m or x > T.X1 + m or y < T.Y0 - m or y > T.Y1 + m then return false end
    local sx, sy, sw, sh = g.getScissor()
    if sx then
        local s = T.screenScale
        local x0, y0 = sx / s + T.X0, sy / s + T.Y0
        local x1, y1 = x0 + sw / s, y0 + sh / s
        if x < x0 - m or x > x1 + m or y < y0 - m or y > y1 + m then return false end
    end
    return true
end

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

-- Estilos de foil. Cada carta tiene uno estable: el guardado en el perfil (app.data.foilStyle[id])
-- o, si no hay, uno elegido por un hash del id (así todas las vistas coinciden).
FX.STYLES = {"foil", "holo", "poly", "eclipse"}
FX.STYLE_NAMES = {foil = "Foil", holo = "Holográfico", poly = "Polícromo", eclipse = "Eclipse"}
local STYLE_IDX = {foil = 0, holo = 1, poly = 2, eclipse = 3}

-- Devuelve el índice del estilo (0..3). saved: nombre ("holo"...) o número 0..3 guardado, o nil.
function FX.styleIndex(id, saved)
    local n = (type(saved) == "string" and STYLE_IDX[saved]) or (type(saved) == "number" and saved >= 0 and saved < 4 and math.floor(saved)) or nil
    if n then return n end
    local h = 17
    for i = 1, #(id or "") do h = (h * 37 + id:byte(i)) % 65521 end
    return (h * 7 + math.floor(h / 4)) % 4
end

function FX.styleOf(id, saved) return FX.STYLES[FX.styleIndex(id, saved) + 1] end

function FX.seedOf(id)
    local n = 0
    for i = 1, #(id or "") do n = (n * 31 + id:byte(i)) % 997 end
    return n / 997
end

-- o: {kind, W, H, fn, foil, foilStyle (nombre o 0..3), sweep, aura (color), seed, x, y, w (ancho en pantalla), motion, particles, mx, my, tilt}
-- Devuelve true si ha pintado la carta con efecto (si no, quien llama la pinta normal).
function FX.card(o)
    if not FX.enabled then return false end
    local K = KINDS[o.kind]
    local sh = K and getShader()
    if not sh then return false end
    local oa, od, ol = T.gAlpha, T.gDim, T.localScale
    if oa < .03 then return false end
    local W, H = o.W, o.H
    if not visible(o.x, o.y, o.w, o.w * H / W) then return false end
    if hooked and used >= FX.MAX then return false end

    local pad = o.aura and K.pad or 0
    local dpi = g.getDPIScale and g.getDPIScale() or 1
    local ppu = T.screenScale * ol * dpi
    local k = bucket(ppu)
    local Wp, Hp = W + 2 * pad, H + 2 * pad
    local cw, ch = math.ceil(Wp * k), math.ceil(Hp * k)
    local cv = getCanvas(cw, ch)
    if not cv then return false end
    used = used + 1

    local motion = o.motion ~= false
    local sparks = o.particles ~= false and motion
    local seed = o.seed or 0
    local t = motion and love.timer.getTime() or 4.0
    local function ph(f, off) return (t * f + off) % 1 end

    -- inclinación: la que pase la vista, o la del ratón respecto al centro de la carta
    local tx, ty = 0, 0
    if motion then
        if o.tilt then tx, ty = o.tilt[1] or 0, o.tilt[2] or 0
        elseif o.mx and o.my then
            local dx, dy = (o.mx - o.x) / (o.w * 1.3), (o.my - o.y) / (o.w * 1.3 * H / W)
            local kk = clamp(1.6 - math.sqrt(dx * dx + dy * dy) * 1.1, 0, 1)
            tx, ty = clamp(dx, -1, 1) * kk, clamp(dy, -1, 1) * kk
        end
        -- profundidad del full art: sigue al ratón con suavidad (sin saltos ni vaivén propio)
        if o.sweep then
            local key = o.id or seed
            local pv = FX.parState[key] or {x = 0, y = 0, t = t}
            local dt = math.min(.1, math.max(0, t - (pv.t or t)))
            local kk = 1 - math.exp(-dt * 6)
            pv.x = pv.x + (tx - pv.x) * kk
            pv.y = pv.y + (ty - pv.y) * kk
            pv.t = t
            FX.parState[key] = pv
            FX.par = {x = clamp(pv.x, -1, 1), y = clamp(pv.y, -1, 1)}
        else
            FX.par = nil
        end
    else
        FX.par = nil
    end

    -- 1) la carta entera, sin alfa ni atenuación globales, al lienzo
    g.push("all")
    local ok, err = pcall(function()
        g.setCanvas(cv)
        g.setStencilTest()
        g.setScissor()
        g.setShader()
        g.setBlendMode("alpha")
        g.origin()
        g.clear(0, 0, 0, 0)
        g.scale(cw / Wp, ch / Hp)
        g.translate(pad, pad)
        T.gAlpha, T.gDim = 1, 1
        T.localScale = (cw / Wp) / T.screenScale
        o.fn()
    end)
    g.pop()
    T.gAlpha, T.gDim, T.localScale = oa, od, ol
    FX.par = nil
    if not ok then error(err, 0) end

    -- 2) el lienzo con el shader encima de la carta (mezcla premultiplicada)
    local function send(name, ...) pcall(sh.send, sh, name, ...) end
    send("uSize", {W, H}); send("uPad", pad); send("uP", K.P); send("uPa", K.Pa); send("uRad", K.rad)
    send("uCalm", K.calm); send("uCalm2", K.calm2); send("uLow", K.low)
    send("uTilt", {tx, ty})
    send("uPh", {ph(.16, seed * .7), ph(.06, seed * .3), ph(.22, seed * .5), motion and ph(1 / 7, seed * .9) or .22})
    -- uPh2.x: franja de brillo / giro de color (sin movimiento: franja quieta a media carta)
    send("uPh2", {motion and ph(.14, seed * .4) or (.34 + seed * .2), motion and sparks and (math.floor(t * 6) % 64) or 0})
    send("uStyle", FX.styleIndex(o.id, o.foilStyle))
    send("uAmt", {o.foil and 1 or 0, o.sweep and 1 or 0, o.aura and 1 or 0, (o.foil and sparks) and 1 or 0})
    send("uAuraCol", o.aura or {1, 1, 1})
    send("uSeed", seed)
    send("uDith", ppu * K.P >= 1.6 and 1 or 0)
    send("uStatic", (motion and sparks) and 0 or 1)
    local prevSh = g.getShader()
    local bm, am = g.getBlendMode()
    local r, gg, b, al = g.getColor()
    g.setShader(sh)
    g.setBlendMode("alpha", "premultiplied")
    g.setColor(od * oa, od * oa, od * oa, oa)
    g.draw(cv, -pad, -pad, 0, Wp / cw, Hp / ch)
    g.setShader(prevSh)
    g.setBlendMode(bm, am)
    g.setColor(r, gg, b, al)
    return true
end

return FX
