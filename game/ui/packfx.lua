-- Luz de la apertura de sobres: haz por la línea de corte, estelas de las cartas, rayos tras la carta
-- y brillo que recorre una carta. Todo son shaders sobre un rectángulo blanco de 1x1 (no hay imágenes
-- nuevas), cuantizados a bloques de 3 px para que casen con el pixel art del juego.
-- Todas las funciones devuelven false si el shader no compila (quien llama puede seguir sin el efecto).
local T = require("ui.theme")
local g = love.graphics
local Pf = {}
local atan2 = math.atan2 or math.atan

local COMMON = [[
float hash(float n) { return fract(sin(n * 127.1 + 311.7) * 43758.5453); }
vec3 iridc(float h) { return 0.58 + 0.42 * cos(6.2832 * (h + vec3(0.0, 0.33, 0.67))); }
]]

-- Haz de luz que sale por una línea de corte. El quad va girado a lo largo del corte (x) y su y
-- local apunta hacia dentro o hacia fuera según dir. prog 0..1: destello y caída; prog < 0: brillo fijo.
local BEAM = COMMON .. [[
uniform vec2 hs;        // media caja (px)
uniform float len;      // longitud del corte (px)
uniform float up;       // alcance máximo de los haces (px)
uniform float dir;      // +1: el haz sale hacia +y local; -1: hacia -y
uniform float prog;
uniform float time;
uniform float seed;
uniform float shafts;   // 0: solo línea y resplandor; 1: también haces en abanico
uniform float irid;     // 0..1 tono iridiscente
uniform vec3 tint;
uniform float power;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec2 q = (uv - 0.5) * 2.0 * hs;
    q = floor(q / 3.0) * 3.0;
    float h = q.y * dir;
    float hl = len * 0.5;
    float edge = 1.0 - smoothstep(hl * 0.8, hl * 1.04, abs(q.x));
    if (edge <= 0.0) { return vec4(0.0); }
    float p = max(prog, 0.0);
    float st = step(prog, -0.5);
    float attack = mix(smoothstep(0.0, 0.05, p), 1.0, st);
    float decay = mix(pow(1.0 - p, 1.5), 1.0, st);
    float flash = mix(pow(1.0 - smoothstep(0.0, 0.3, p), 2.0), 0.0, st);
    float grow = mix(1.0 - pow(1.0 - clamp(p * 3.5, 0.0, 1.0), 3.0), 1.0, st);
    float core = exp(-abs(h) / (2.5 + 5.0 * flash));
    float hp = max(h, 0.0);
    float spread = 1.0 / (1.0 + hp * 0.0028);
    float cx = q.x * spread / 8.0;
    float colId = floor(cx);
    float n = hash(colId + seed + floor(time * 9.0) * 0.173);
    float n0 = hash(colId + seed);
    float Ls = up * grow * (0.28 + 0.72 * n0);
    float fall = clamp(1.0 - hp / max(Ls, 1.0), 0.0, 1.0);
    float bar = smoothstep(0.0, 0.22, fract(cx)) * (1.0 - smoothstep(0.62, 0.92, fract(cx)));
    float beam = step(0.0, h) * pow(fall, 1.5) * bar * (0.6 + 0.4 * n) * shafts;
    float spill = exp(-hp / (12.0 + 46.0 * grow)) * step(0.0, h) + exp(-max(-h, 0.0) / 6.0) * step(h, 0.0) * 0.7;
    float I = (core * (0.55 + 1.2 * flash) + beam * 1.25 + spill * (0.3 + 0.8 * flash)) * edge * attack * decay;
    vec3 base = tint;
    if (irid > 0.0) { base = mix(tint, iridc(q.x / max(len, 1.0) + hp * 0.004 + time * 0.25), 0.7 * irid); }
    float hot = clamp(core * 0.6 + flash * 0.9 + beam * 0.25, 0.0, 1.0);
    vec3 c = mix(base, vec3(1.0), hot * 0.85);
    return vec4(c * I * power, 1.0);
}
]]

-- Estela de energía: del punto de cola (x negativo) al de cabeza (x positivo), con líneas de distinto largo.
local STREAK = COMMON .. [[
uniform vec2 hs;
uniform float len;
uniform float wid;      // ancho en la cabeza (px)
uniform float seed;
uniform vec3 tint;
uniform float power;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec2 q = (uv - 0.5) * 2.0 * hs;
    q = floor(q / 3.0) * 3.0;
    float u = clamp((q.x + len * 0.5) / max(len, 1.0), 0.0, 1.0);
    float headCut = 1.0 - smoothstep(len * 0.5, len * 0.5 + 12.0, q.x);
    float w = max(wid * (0.10 + 0.90 * u), 2.0);
    float v = q.y / w;
    float body = 1.0 - smoothstep(0.35, 1.0, abs(v));
    float ln = 0.3 + 0.7 * hash(floor(q.y / 6.0) + seed);
    float vis = smoothstep(1.0 - ln, 1.25 - ln, u);
    float core = exp(-abs(q.y) / (3.0 + 0.08 * w)) * u * u;
    float I = (pow(u, 1.3) * body * vis * 0.75 + core * 0.9) * headCut;
    vec3 c = mix(tint, vec3(1.0), u * u * 0.6);
    return vec4(c * I * power, 1.0);
}
]]

-- Rayos que salen tras una carta (centrados en ella). prog >= 0: destello que se abre; prog < 0: reposo.
local RAYS = COMMON .. [[
uniform float R;        // radio (px)
uniform float prog;
uniform float power;
uniform float time;
uniform float seed;
uniform float cnt;      // número de rayos (entero)
uniform float irid;
uniform vec3 tint;
uniform float mob;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec2 q = (uv - 0.5) * 2.0 * R;
    q = floor(q / 3.0) * 3.0;
    float r = length(q);
    if (r >= R) { return vec4(0.0); }
    float a = atan(q.y, q.x) / 6.2832 + 0.5;
    float f = (a + time * 0.03) * cnt;
    float id = mod(floor(f), cnt);
    float fr = fract(f) - 0.5;
    float n = hash(id + seed);
    float wd = 0.12 + 0.26 * n;
    float ray = 1.0 - smoothstep(wd * 0.35, wd, abs(fr));
    float e = clamp(prog, 0.0, 1.0);
    float burst = step(0.0, prog);
    float L = mix(0.62 + 0.07 * sin(time * 1.7 + id * 2.1), 0.3 + 0.7 * (1.0 - pow(1.0 - clamp(e * 2.2, 0.0, 1.0), 3.0)), burst);
    float li = R * L * (0.45 + 0.55 * n);
    float fall = pow(clamp(1.0 - r / max(li, 1.0), 0.0, 1.0), 1.4);
    float boost = 1.0 + burst * 1.4 * pow(1.0 - e, 2.0);
    float I = ray * fall * (0.5 + 0.5 * n) * boost;
    I += exp(-r / (R * 0.22)) * 0.22 * boost;
    vec3 base = tint;
    if (irid > 0.0) { base = mix(tint, iridc(a + time * 0.08 + r / R * 0.5), 0.7 * irid); }
    vec3 c = mix(base, vec3(1.0), clamp(boost - 1.0, 0.0, 1.0) * 0.5);
    return vec4(c * I * power, 1.0);
}
]]

-- Destello diagonal que recorre una carta (recortado a su rectángulo redondeado).
local SHEEN = COMMON .. [[
uniform vec2 hs;        // mitad del ancho y del alto de la carta
uniform float rad;
uniform float prog;     // 0..1
uniform float wdt;      // ancho de la banda
uniform float power;
uniform vec3 tint;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec2 q = (uv - 0.5) * 2.0 * hs;
    vec2 b = abs(q) - hs + rad;
    float d = length(max(b, 0.0)) + min(max(b.x, b.y), 0.0) - rad;
    if (d > 0.0) { return vec4(0.0); }
    vec2 s = floor(q / 3.0) * 3.0;
    float diag = (s.x * 0.62 + s.y * 0.78) / (hs.x * 0.62 + hs.y * 0.78);
    float pos = mix(-1.35, 1.35, prog);
    float x = (diag - pos) / wdt;
    float band = exp(-x * x);
    float rim = exp(d / 10.0);
    float I = band * (0.45 + 0.55 * rim) * sin(3.14159 * clamp(prog, 0.0, 1.0));
    vec3 c = mix(tint, vec3(1.0), 0.6);
    // mob = 1 solo en móvil: el quad es un círculo cuyo borde llega con alfa 0 (ver circleMesh)
    return vec4(c * I * power * mix(1.0, color.a, mob), 1.0);
}
]]

local sh, white
local function init()
    if sh ~= nil then return end
    sh = {}
    local ok = true
    for name, src in pairs({beam=BEAM, streak=STREAK, rays=RAYS, sheen=SHEEN}) do
        local okc, s = pcall(g.newShader, src)
        if okc and s then sh[name] = s else ok = false end
    end
    if not ok then sh = false; return end
    local id = love.image.newImageData(1, 1)
    id:setPixel(0, 0, 1, 1, 1, 1)
    white = g.newImage(id)
end

local function send(s, name, v)
    if s:hasUniform(name) then s:send(name, v) end
end

-- Pinta el shader en un rectángulo w×h centrado en (cx, cy) girado rot, en aditivo.
local function run(s, cx, cy, rot, w, h)
    local prev = g.getShader()
    local mode, amode = g.getBlendMode()
    local cr, cg, cb, ca = g.getColor()
    g.setShader(s)
    g.setBlendMode("add")
    g.setColor(1, 1, 1, 1)
    g.push()
    g.translate(cx, cy)
    g.rotate(rot or 0)
    g.draw(white, -w / 2, -h / 2, 0, w, h)
    g.pop()
    g.setShader(prev)
    g.setBlendMode(mode, amode)
    g.setColor(cr, cg, cb, ca)
end

-- Solo en móvil: en algunas GPU de móvil la luz de los rayos no se apagaba en el borde de su quad
-- cuadrado y se veía un recuadro más claro detrás de la carta. Allí se pinta sobre un círculo cuyo
-- anillo exterior va de alfa 1 a 0 (el shader multiplica por ese alfa con mob = 1), así el borde
-- nunca se nota. En PC no se usa: sigue el quad de siempre.
local MOBILE = love.system.getOS() == "Android" or love.system.getOS() == "iOS"
local circle
local function circleMesh()
    if circle then return circle end
    local N, IN, v = 48, .72, {}
    local function pt(r, k, a)
        local an = k / N * math.pi * 2
        local x, y = math.cos(an) * r, math.sin(an) * r
        return {x, y, .5 + .5 * x, .5 + .5 * y, 1, 1, 1, a}
    end
    for k = 0, N - 1 do
        local c = {0, 0, .5, .5, 1, 1, 1, 1}
        local a1, a2 = pt(IN, k, 1), pt(IN, k + 1, 1)
        local b1, b2 = pt(1, k, 0), pt(1, k + 1, 0)
        v[#v + 1] = c; v[#v + 1] = a1; v[#v + 1] = a2
        v[#v + 1] = a1; v[#v + 1] = b1; v[#v + 1] = b2
        v[#v + 1] = a1; v[#v + 1] = b2; v[#v + 1] = a2
    end
    circle = g.newMesh(v, "triangles", "static")
    return circle
end
local function runCircle(s, cx, cy, R)
    local prev = g.getShader()
    local mode, amode = g.getBlendMode()
    local cr, cg, cb, ca = g.getColor()
    g.setShader(s)
    g.setBlendMode("add")
    g.setColor(1, 1, 1, 1)
    g.draw(circleMesh(), cx, cy, 0, R, R)
    g.setShader(prev)
    g.setBlendMode(mode, amode)
    g.setColor(cr, cg, cb, ca)
end

local function timeOf(o) return o.still and 0 or (o.t or 0) end
local function powerOf(o) return (o.power or 1) * (o.alpha or 1) * T.gAlpha end

-- Haz por la línea (ax,ay)-(bx,by); (nx,ny) es hacia dónde sale la luz.
-- o: {prog, power, color, irid, up, seed, t, still, shafts, alpha}
function Pf.beam(ax, ay, bx, by, nx, ny, o)
    init()
    if not sh then return false end
    local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local pw = powerOf(o)
    if len < 6 or pw <= .004 then return true end
    local rot = atan2(by - ay, bx - ax)
    local dir = (nx * -math.sin(rot) + ny * math.cos(rot)) >= 0 and 1 or -1
    local up = o.up or 160
    local hx, hy = len * .5 + 70, up + 40
    local s = sh.beam
    local c = o.color or {1, 1, 1}
    send(s, "hs", {hx, hy})
    send(s, "len", len)
    send(s, "up", up)
    send(s, "dir", dir)
    send(s, "prog", o.prog or 0)
    send(s, "time", timeOf(o))
    send(s, "seed", o.seed or 0)
    send(s, "shafts", o.shafts or 1)
    send(s, "irid", o.irid or 0)
    send(s, "tint", {c[1], c[2], c[3]})
    send(s, "power", pw)
    run(s, (ax + bx) / 2, (ay + by) / 2, rot, hx * 2, hy * 2)
    return true
end

-- Estela de (x0,y0) (cola) a (x1,y1) (cabeza). o: {wid, color, power, seed, alpha}
function Pf.streak(x0, y0, x1, y1, o)
    init()
    if not sh then return false end
    local len = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
    local pw = powerOf(o)
    if len < 6 or pw <= .004 then return true end
    local wid = o.wid or 80
    local hx, hy = len * .5 + 12, wid + 8
    local s = sh.streak
    local c = o.color or {1, 1, 1}
    send(s, "hs", {hx, hy})
    send(s, "len", len)
    send(s, "wid", wid)
    send(s, "seed", o.seed or 0)
    send(s, "tint", {c[1], c[2], c[3]})
    send(s, "power", pw)
    run(s, (x0 + x1) / 2, (y0 + y1) / 2, atan2(y1 - y0, x1 - x0), hx * 2, hy * 2)
    return true
end

-- Rayos tras una carta centrada en (x,y). o: {prog (nil = reposo), power, color, irid, t, still, seed, cnt, alpha}
function Pf.rays(x, y, R, o)
    init()
    if not sh then return false end
    local pw = powerOf(o)
    if pw <= .004 or R < 8 then return true end
    local s = sh.rays
    local c = o.color or {1, 1, 1}
    send(s, "R", R)
    send(s, "prog", o.prog or -1)
    send(s, "power", pw)
    send(s, "time", timeOf(o))
    send(s, "seed", o.seed or 0)
    send(s, "cnt", o.cnt or 12)
    send(s, "irid", o.irid or 0)
    send(s, "tint", {c[1], c[2], c[3]})
    send(s, "mob", MOBILE and 1 or 0)
    if MOBILE then runCircle(s, x, y, R) else run(s, x, y, 0, R * 2, R * 2) end
    return true
end

-- Brillo diagonal sobre una carta w×h centrada en (x,y) girada rot. prog 0..1. o: {color, power, alpha, rad, wdt}
function Pf.sheen(x, y, w, h, rot, prog, o)
    init()
    if not sh then return false end
    local pw = powerOf(o)
    if pw <= .004 or prog <= 0 or prog >= 1 then return true end
    local s = sh.sheen
    local c = o.color or {1, 1, 1}
    send(s, "hs", {w / 2, h / 2})
    send(s, "rad", o.rad or math.min(w, h) * .09)
    send(s, "prog", prog)
    send(s, "wdt", o.wdt or .16)
    send(s, "power", pw)
    send(s, "tint", {c[1], c[2], c[3]})
    run(s, x, y, rot or 0, w, h)
    return true
end

return Pf
