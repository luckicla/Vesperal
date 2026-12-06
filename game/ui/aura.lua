-- Aureola y explosión de luz alrededor de una carta, hechas con un único shader (sin imágenes nuevas).
-- Se dibuja ANTES que la carta y solo fuera de su rectángulo, así que no toca la carta.
local T = require("ui.theme")
local g = love.graphics
local Au = {}

local SRC = [[
uniform vec2 hsize;     // mitad del ancho y del alto de la carta
uniform vec2 box;       // tamaño total del área que se pinta
uniform float rad;      // radio de las esquinas
uniform float time;
uniform vec3 tint;      // color de la rareza
uniform float power;    // fuerza del aura (0..1.5)
uniform float foil;     // 0..1: tono iridiscente
uniform float burst;    // -1: sin explosión; 0..1: progreso de la explosión
uniform float reach;    // alcance de la explosión (px)
uniform float punch;    // 1: normal; >1: explosión más intensa (arcano, foil)

float sdBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec2 p = (uv - 0.5) * box;
    float d = sdBox(p, hsize, rad);
    if (d <= 0.0) { return vec4(0.0); }
    float ang = atan(p.y, p.x);
    float lim = min(box.x * 0.5 - hsize.x, box.y * 0.5 - hsize.y);
    float edge = 1.0 - smoothstep(lim * 0.45, lim, d);
    vec3 col = tint;
    if (foil > 0.0) {
        float h = ang / 6.2832 + time * 0.10 + d * 0.003;
        vec3 ir = 0.58 + 0.42 * cos(6.2832 * (h + vec3(0.0, 0.33, 0.67)));
        col = mix(tint, ir, 0.75 * foil);
    }
    // resplandor que respira, con un brillo que recorre el borde
    float breath = 0.78 + 0.22 * sin(time * 2.3) + 0.10 * sin(ang * 3.0 - time * 1.7);
    float a = 0.85 * exp(-d / 9.0) + 0.55 * exp(-d / 30.0) + 0.22 * exp(-d / 85.0);
    float I = a * breath * power * edge;
    vec3 outc = col * I;
    if (burst >= 0.0) {
        float e = clamp(burst, 0.0, 1.0);
        float fade = (1.0 - e) * (1.0 - e);
        float pk = max(punch - 1.0, 0.0);
        float flash = exp(-d / (22.0 + 90.0 * e)) * fade * 1.7 * punch;
        float R = reach * (1.0 - pow(1.0 - e, 3.0));
        float w = 10.0 + 26.0 * e;
        float rr = (d - R) / w;
        float ring = exp(-rr * rr) * (1.0 - e) * 1.3 * punch;
        // segunda onda, más ancha y rezagada, solo en las más especiales
        float R2 = reach * 1.35 * (1.0 - pow(1.0 - e, 2.0));
        float rr2 = (d - R2) / (w * 1.4);
        ring += exp(-rr2 * rr2) * pow(1.0 - e, 1.6) * 0.9 * min(pk * 2.0, 1.0);
        float rays = pow(abs(sin(ang * 9.0 + 1.3)), 10.0) * exp(-d / (reach * 0.45)) * pow(1.0 - e, 1.4) * 1.1 * punch;
        float B = (flash + ring + rays) * edge;
        outc += mix(col, vec3(1.0), clamp(flash * 0.5, 0.0, 0.85)) * B;
    }
    return vec4(outc, 1.0);
}
]]

local shader, white
local function init()
    if shader ~= nil then return end
    local ok, s = pcall(g.newShader, SRC)
    shader = ok and s or false
    if shader then
        local id = love.image.newImageData(1, 1)
        id:setPixel(0, 0, 1, 1, 1, 1)
        white = g.newImage(id)
    end
end

local function send(name, v)
    if shader:hasUniform(name) then shader:send(name, v) end
end

Au.BURST_DUR = .85

-- Dibuja la aureola de una carta centrada en (x,y) de tamaño w×h girada rot.
-- color: color de la rareza. o: {power=0..1.5, t=tiempo, foil=bool o 0..1 (iridiscencia), burst=0..1 o nil, reach=px, punch=1.., alpha=0..1, still=bool}
-- Devuelve false si no hay shader (quien llama puede usar T.glow).
function Au.draw(x, y, w, h, rot, color, o)
    init()
    if not shader then return false end
    local power = (o.power or 1) * (o.alpha or 1) * T.gAlpha
    local burst = o.burst
    if power <= .003 and not burst then return true end
    local reach = o.reach or math.max(w, h) * .9
    local punch = o.punch or 1
    local pad = math.max(70, burst and (punch > 1.2 and reach * 1.4 or reach) + 40 or 0)
    local bw, bh = w + pad * 2, h + pad * 2
    local rad = math.min(w, h) * .09
    send("hsize", {w / 2, h / 2})
    send("box", {bw, bh})
    send("rad", rad)
    send("time", o.still and 0 or (o.t or 0))
    send("tint", {color[1], color[2], color[3]})
    send("power", power)
    send("foil", type(o.foil) == "number" and o.foil or (o.foil and 1 or 0))
    send("burst", burst or -1)
    send("reach", reach)
    send("punch", punch)
    local prevShader = g.getShader()
    local mode, amode = g.getBlendMode()
    local cr, cg, cb, ca = g.getColor()
    g.setShader(shader)
    g.setBlendMode("add")
    g.setColor(1, 1, 1, 1)
    g.push()
    g.translate(x, y)
    g.rotate(rot or 0)
    g.draw(white, -bw / 2, -bh / 2, 0, bw, bh)
    g.pop()
    g.setShader(prevShader)
    g.setBlendMode(mode, amode)
    g.setColor(cr, cg, cb, ca)
    return true
end

-- Progreso (0..1) de una explosión que empezó en t0, o nil si ya acabó / no empezó.
function Au.burstAt(now, t0, dur)
    if not t0 then return nil end
    local k = (now - t0) / (dur or Au.BURST_DUR)
    if k < 0 or k >= 1 then return nil end
    return k
end

return Au
