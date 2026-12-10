-- Quemado de cartas con shader. La carta se dibuja entera en un lienzo (igual que ui/cardfx.lua) y
-- el shader trabaja sobre lo ya dibujado: nace de 2-3 focos y avanza con un frente irregular
-- (ruido fractal). Justo antes del frente hay un borde incandescente (amarillo, naranja, rojo
-- oscuro) y detrás un chamuscado marrón/negro; por detrás del frente la carta ya no existe (alfa 0).
-- Todo se cuantiza a la rejilla de 3 unidades de la carta, así que casa con el pixel art, y solo
-- toca los píxeles que ya tienen alfa: respeta las esquinas redondeadas. No usa ninguna imagen
-- nueva. Pavesas y humo salen del sistema de partículas del juego (ui/fx.lua), pegadas al frente.
-- Si el shader no compila, B.draw devuelve false y quien llama usa la animación antigua.
local T = require("ui.theme")
local V = require("ui.cardview")
local g = love.graphics

local B = {}
B.PAD = 8            -- margen del lienzo (unidades de carta)
local P = 3          -- rejilla de píxeles de la carta
local NZ = 0.022     -- escala del ruido (por unidad de carta)

local SRC = [[
uniform vec2 uSize;      // tamano de la carta en unidades de carta
uniform float uPad;      // margen del lienzo
uniform float uP;        // pixel de la rejilla
uniform float uK;        // progreso del quemado (0..1)
uniform float uReach;    // alcance de los frentes (unidades de carta)
uniform float uSeed;     // semilla del ruido
uniform float uTime;     // reloj para el titileo de las brasas
uniform vec3 uF0;        // foco: x, y, retraso (0..1)
uniform vec3 uF1;
uniform vec3 uF2;
uniform vec3 uPh;        // fase de la ondulacion de cada foco

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 19.19);
    return fract((p3.x + p3.y) * p3.z);
}

float vn(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Ruido fractal de 4 octavas (0..1). La version en Lua de ui/burn.lua hace lo mismo.
float fbm(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    for (int j = 0; j < 4; j++) {
        s += a * vn(p);
        p = p * 2.0 + vec2(5.2, 1.7);
        a *= 0.5;
    }
    return s / 0.9375;
}

// Distancia (en celdas) de este pixel al frente de un foco, y cuanto ha crecido ya su borde.
vec2 focus(vec3 f, float ph, vec2 q, float nz, float jit) {
    float t = (uK - f.z) / (1.0 - f.z);
    if (t <= 0.0) return vec2(99.0, 1.0);
    vec2 dv = q - f.xy;
    float ang = atan(dv.y, dv.x + 0.0001);
    float warp = 1.0 + 0.16 * sin(ang * 3.0 + ph) + 0.09 * sin(ang * 7.0 + ph * 2.0);
    float dn = length(dv) / uReach * warp * (1.0 + 0.5 * (nz - 0.5));
    float r = pow(max(t, 0.0001), 1.25);
    float ramp = 0.15 + 0.85 * clamp(t * 6.0, 0.0, 1.0);
    return vec2((dn - r) * uReach / uP + jit, ramp);
}

vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
    vec4 tx = Texel(tex, tc);
    float a = tx.a;
    if (a <= 0.0) return vec4(0.0);
    vec3 c = tx.rgb / max(a, 0.0001);
    vec2 pc = tc * (uSize + vec2(2.0 * uPad)) - vec2(uPad);

    // celda de 3 unidades (los bloques empiezan en 1, como en el foil)
    // sin pixelar: coordenadas continuas a la resolución real del lienzo (cell solo sirve de semilla de brasas)
    vec2 cell = floor((pc - vec2(1.0)) / uP);
    vec2 q = pc;

    float nz = fbm(q * 0.022 + vec2(uSeed, uSeed * 0.7));
    float n2 = vn(q * 0.11 + vec2(3.7, uSeed));
    float jit = (vn(pc * 0.35 + vec2(uSeed, 1.3)) - 0.5) * 1.4;

    vec2 r0 = focus(uF0, uPh.x, q, nz, jit);
    vec2 r1 = focus(uF1, uPh.y, q, nz, jit);
    vec2 r2 = focus(uF2, uPh.z, q, nz, jit);
    float gn = min(r0.x / r0.y, min(r1.x / r1.y, r2.x / r2.y));

    // detras del frente: ya no hay carta
    if (gn <= 0.0) return vec4(0.0);

    float INC = 2.5;     // anchura del borde incandescente (celdas)
    float CHW = 10.0;    // anchura del chamuscado
    vec3 res = c;

    if (gn < INC) {
        // borde incandescente: amarillo, naranja, rojo oscuro (escalones)
        float x = clamp(gn / INC + (n2 - 0.5) * 0.30, 0.0, 1.0);
        res = vec3(1.0, 0.93, 0.50);
        res = mix(res, vec3(1.0, 0.55, 0.10), smoothstep(0.26, 0.34, x));
        res = mix(res, vec3(0.55, 0.12, 0.03), smoothstep(0.58, 0.66, x));
    } else if (gn < INC + CHW) {
        // chamuscado: marron cerca del frente, casi negro pegado al borde, con manchas
        float s = 1.0 - (gn - INC) / CHW;
        s = clamp(s * (0.65 + 0.7 * n2), 0.0, 1.0);
        vec3 burnt = mix(vec3(0.30, 0.16, 0.07), vec3(0.06, 0.03, 0.02), s);
        res = mix(c * vec3(1.0, 0.92, 0.80), burnt, s * 0.95);
        // brasas sueltas que titilan en la zona chamuscada
        float e = hash21(cell + vec2(floor(uTime * 9.0) * 1.7, 4.0));
        float inner = step(gn, INC + CHW * 0.55);
        res = mix(res, vec3(1.0, 0.58, 0.14), step(0.94, e) * inner);
    }

    res = clamp(res, 0.0, 1.0);
    return vec4(res * a, a) * color;
}
]]

local shader
local function getShader()
    if shader == nil then
        local ok, s = pcall(g.newShader, SRC)
        shader = ok and s or false
        if not ok then print("burn: el shader no compila (" .. tostring(s) .. "), se usa el quemado antiguo") end
    end
    return shader
end

-- Un único lienzo reutilizable (la carta se pinta y se usa al instante). Se libera al terminar.
local canvas, canvasKey
local function getCanvas(w, h)
    local key = w .. "x" .. h
    if canvas and canvasKey == key then return canvas end
    canvas, canvasKey = nil, nil
    local ok, c = pcall(g.newCanvas, w, h, {dpiscale = 1})
    if not ok or not c then return nil end
    c:setFilter("linear", "linear")
    canvas, canvasKey = c, key
    return canvas
end

function B.release() canvas, canvasKey = nil, nil end

function B.available() return getShader() and true or false end

-- Ruido en Lua con la misma fórmula que el shader (solo sirve para colocar las partículas) ------
local floor = math.floor
local atan2 = math.atan2 or math.atan
local function fract(x) return x - floor(x) end

local function hash21(x, y)
    local ax, ay = fract(x * 0.1031), fract(y * 0.1031)
    local az = ax
    local d = ax * (ay + 19.19) + ay * (az + 19.19) + az * (ax + 19.19)
    ax, ay, az = ax + d, ay + d, az + d
    return fract((ax + ay) * az)
end

local function vn(x, y)
    local ix, iy = floor(x), floor(y)
    local fx, fy = x - ix, y - iy
    local ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    local a, b = hash21(ix, iy), hash21(ix + 1, iy)
    local c, d = hash21(ix, iy + 1), hash21(ix + 1, iy + 1)
    local top, bot = a + (b - a) * ux, c + (d - c) * ux
    return top + (bot - top) * uy
end

local function fbm(x, y)
    local s, a = 0, .5
    for _ = 1, 4 do
        s = s + a * vn(x, y)
        x, y = x * 2 + 5.2, y * 2 + 1.7
        a = a * .5
    end
    return s / .9375
end

-- Distancia normalizada de un punto al foco f (la misma que usa el shader) y radio del frente.
local function distN(st, f, x, y)
    local dx, dy = x - f.x, y - f.y
    local ang = atan2(dy, dx + 0.0001)
    local warp = 1 + .16 * math.sin(ang * 3 + f.ph) + .09 * math.sin(ang * 7 + f.ph * 2)
    local nz = fbm(x * NZ + st.seed, y * NZ + st.seed * .7)
    return math.sqrt(dx * dx + dy * dy) / st.reach * warp * (1 + .5 * (nz - .5))
end

local function frontR(f, k)
    local t = (k - f.d) / (1 - f.d)
    if t <= 0 then return nil end
    return math.max(t, 1e-4) ^ 1.25
end

-- Estado de un quemado: 2-3 focos al azar sobre la carta (en unidades de carta) -------------------
function B.new()
    local CW, CH = V.CW, V.CH
    local rnd = love.math.random
    local st = {seed = rnd() * 20, foci = {}, last = nil}
    local n = rnd(2, 3)
    for i = 1, 3 do
        if i <= n then
            st.foci[i] = {x = CW / 2 + (rnd() - .5) * CW * .8, y = CH / 2 + (rnd() - .5) * CH * .8,
                d = i == 1 and 0 or rnd() * .4, ph = rnd() * 6}
        else
            st.foci[i] = st.foci[n]    -- con 2 focos, el tercero repite al segundo
        end
    end
    -- alcance: el punto de la carta más lejos de cualquier foco, con margen para el ruido (x1.25 x1.25)
    local far = 1
    for ix = 0, 12 do
        for iy = 0, 16 do
            local x, y = ix / 12 * CW, iy / 16 * CH
            local near = math.huge
            for _, f in ipairs(st.foci) do
                near = math.min(near, math.sqrt((x - f.x) ^ 2 + (y - f.y) ^ 2))
            end
            far = math.max(far, near)
        end
    end
    st.reach = far * 1.6
    return st
end

-- Pavesas, ceniza y humo pegados al frente. fx es el sistema de partículas del combate.
local function rnd2(a, b) return a + love.math.random() * (b - a) end

local function sparks(st, o, dt)
    local fx = o.fx
    if not fx or not fx.app.data.options.particles then return end
    local CW, CH = V.CW, V.CH
    local s = o.w / CW
    local cr, sr = math.cos(o.rot or 0), math.sin(o.rot or 0)
    local want = 70 * dt     -- intentos por fotograma
    local tries = floor(want) + (love.math.random() < want - floor(want) and 1 or 0)
    for _ = 1, tries do
        local i = love.math.random(1, 3)
        local f = st.foci[i]
        local R = frontR(f, o.k)
        if R then
            local an = love.math.random() * math.pi * 2
            local ca, sa = math.cos(an), math.sin(an)
            local lo, hi = 0, st.reach * 1.2
            for _ = 1, 9 do
                local mid = (lo + hi) / 2
                if distN(st, f, f.x + ca * mid, f.y + sa * mid) < R then lo = mid else hi = mid end
            end
            local x, y = f.x + ca * lo, f.y + sa * lo
            -- solo si está sobre la carta y no dentro de otro agujero ya quemado
            local ok = x > 4 and x < CW - 4 and y > 4 and y < CH - 4
            if ok then
                for _, h in ipairs(st.foci) do
                    local Rh = frontR(h, o.k)
                    if Rh and distN(st, h, x, y) < Rh - .02 then ok = false; break end
                end
            end
            if ok then
                local lx, ly = (x - CW / 2) * s, (y - CH / 2) * s
                local px = o.x + lx * cr - ly * sr
                local py = o.y + lx * sr + ly * cr
                local r = love.math.random()
                local parts = fx.parts
                if r < .45 then        -- pavesa que sube
                    parts[#parts+1] = {x=px, y=py, vx=rnd2(-25, 25), vy=-rnd2(40, 110), life=rnd2(.6, 1.2), t=0,
                        size=rnd2(2, 4), c=({{1,.85,.4}, {1,.55,.15}, {1,.35,.1}})[love.math.random(3)], drag=.6, grav=-30}
                elseif r < .75 then    -- ceniza que cae despacio
                    parts[#parts+1] = {x=px, y=py, vx=rnd2(-18, 18), vy=-rnd2(5, 30), life=rnd2(.7, 1.3), t=0,
                        size=rnd2(2, 4), c={.35,.32,.3}, drag=1.2, grav=40}
                else                   -- humo
                    parts[#parts+1] = {x=px, y=py, vx=rnd2(-10, 10), vy=-rnd2(15, 40), life=rnd2(1, 1.6), t=0,
                        size=rnd2(6, 11), c={.2,.18,.17}, drag=1, grav=-12}
                end
            end
        end
    end
end

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

-- Pinta el quemado de una carta. o: {id, up, x, y, w, rot, k (0..1), t (reloj), fx, cos (acabados del dueño si no eres tú)}
-- Devuelve true si lo ha pintado con shader; false si hay que usar la animación antigua.
function B.draw(st, o)
    local sh = getShader()
    if not sh then return false end
    local CW, CH, pad = V.CW, V.CH, B.PAD
    local s = o.w / CW
    local dpi = g.getDPIScale and g.getDPIScale() or 1
    local ppu = T.screenScale * s * dpi
    local k = clamp(2 ^ (math.ceil(math.log(math.max(ppu, .05)) / math.log(2) * 3 - .02) / 3), .4, 3)
    local Wp, Hp = CW + 2 * pad, CH + 2 * pad
    local cw, ch = math.ceil(Wp * k), math.ceil(Hp * k)
    local cv = getCanvas(cw, ch)
    if not cv then return false end

    -- 1) la carta entera, sin alfa ni atenuación globales, al lienzo
    local oa, od, ol = T.gAlpha, T.gDim, T.localScale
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
        V.card(o.id, o.up, CW / 2, CH / 2, CW, {shadow = false, nopop = true, noTilt = true, cos = o.cos})
    end)
    g.pop()
    T.refreshScissor()   -- de vuelta del lienzo: el recorte de quien llama, bien orientado (ver ui/theme.lua)
    T.gAlpha, T.gDim, T.localScale = oa, od, ol
    if not ok then error(err, 0) end

    -- 2) el lienzo con el shader encima, con la posición, el giro y la escala de la carta
    local function send(name, ...) pcall(sh.send, sh, name, ...) end
    local F = st.foci
    send("uSize", {CW, CH}); send("uPad", pad); send("uP", P)
    send("uK", clamp(o.k, 0, 1)); send("uReach", st.reach); send("uSeed", st.seed)
    send("uTime", (o.t or 0) % 50)
    send("uF0", {F[1].x, F[1].y, F[1].d}); send("uF1", {F[2].x, F[2].y, F[2].d}); send("uF2", {F[3].x, F[3].y, F[3].d})
    send("uPh", {F[1].ph, F[2].ph, F[3].ph})
    g.push("all")
    local ok2, err2 = pcall(function()
        g.translate(o.x, o.y)
        g.rotate(o.rot or 0)
        g.scale(s, s)
        g.setShader(sh)
        g.setBlendMode("alpha", "premultiplied")
        g.setColor(od * oa, od * oa, od * oa, oa)
        g.draw(cv, -CW / 2 - pad, -CH / 2 - pad, 0, Wp / cw, Hp / ch)
    end)
    g.pop()
    if not ok2 then error(err2, 0) end

    -- 3) pavesas y humo, a ritmo constante aunque cambie la tasa de fotogramas
    local now = o.t or 0
    local dt = st.last and clamp(now - st.last, 0, .1) or 0
    st.last = now
    if dt > 0 then sparks(st, o, dt) end
    return true
end

-- Ayudas para las vistas en línea (cooperativo, todos contra todos): una lista de quemados en curso.
function B.add(list, inst, t0, dur, cos)
    list[#list + 1] = {inst = inst, t0 = t0, dur = dur or 1.0, cos = cos}   -- cos: acabados del dueño de la carta (si no eres tú)
end

-- Dibuja y avanza la lista; si el shader falla, la carta se desvanece sin más.
function B.drawList(list, t, fx, cx, cy, w)
    for i = #list, 1, -1 do
        local b = list[i]
        local k = (t - b.t0) / b.dur
        if k < 0 then
            -- aún no toca
        elseif k >= 1.05 then table.remove(list, i)
        else
            local done = false
            if not b.old then
                local ok, res = pcall(function()
                    b.st = b.st or B.new()
                    return B.draw(b.st, {id = b.inst.id, up = b.inst.up, x = cx, y = cy, w = w, rot = 0, k = k, t = t, fx = fx, cos = b.cos})
                end)
                done = ok and res == true
                if not done then b.old = true; b.st = nil end
            end
            if not done then V.card(b.inst.id, b.inst.up, cx, cy, w, {alpha = math.max(0, 1 - k), nopop = true, noTilt = true, cos = b.cos}) end
        end
    end
    if #list == 0 then B.release() end
end

return B
