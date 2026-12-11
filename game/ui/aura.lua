-- Aureola y explosión de luz alrededor de una carta, hechas con un único shader (sin imágenes nuevas).
-- Se dibuja ANTES que la carta y solo fuera de su rectángulo, así que no toca la carta.
local T = require("ui.theme")
local g = love.graphics
local Au = {}

local SRC = [[
#ifdef GL_ES
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#endif
#endif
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
uniform float quad;     // 1: el área es un rectángulo de pantalla (org, box) y la carta, un cuadrilátero (Au.drawQuad)
uniform vec2 org;       // esquina del área en pantalla (modo quad)
uniform vec3 hm0;       // homografía pantalla -> carta (filas), modo quad
uniform vec3 hm1;
uniform vec3 hm2;

float sdBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
    vec2 p = (uv - 0.5) * box;
    if (quad > 0.5) {
        // punto de pantalla -> sistema de la carta (centrado, en px): la aureola sigue la forma real, también inclinada en 3D
        // (el punto va relativo a la esquina del área: números pequeños, que en móvil no pierden precisión)
        vec3 s = vec3(uv * box, 1.0);
        vec3 h = vec3(dot(hm0, s), dot(hm1, s), dot(hm2, s));
        if (h.z <= 0.0) { return vec4(0.0); }
        vec2 cu = h.xy / h.z;
        p = (cu - 0.5) * 2.0 * hsize;
    }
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
local function core(w, h, rad, color, o, place)
    init()
    if not shader then return false end
    local power = (o.power or 1) * (o.alpha or 1) * T.gAlpha
    local burst = o.burst
    if power <= .003 and not burst then return true end
    local reach = o.reach or math.max(w, h) * .9
    local punch = o.punch or 1
    local pad = math.max(70, burst and (punch > 1.2 and reach * 1.4 or reach) + 40 or 0)
    local bx, by, bw, bh = place(pad)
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
    if o.quadT then g.draw(white, bx, by, 0, bw, bh)
    else
        g.translate(o.cx, o.cy)
        g.rotate(o.rot or 0)
        g.draw(white, -bw / 2, -bh / 2, 0, bw, bh)
    end
    g.pop()
    g.setShader(prevShader)
    g.setBlendMode(mode, amode)
    g.setColor(cr, cg, cb, ca)
    return true
end

function Au.draw(x, y, w, h, rot, color, o)
    o.cx, o.cy, o.rot, o.quadT = x, y, rot, nil
    if shader then send("quad", 0) end
    return core(w, h, math.min(w, h) * .09, color, o, function(pad) return 0, 0, w + pad * 2, h + pad * 2 end)
end

-- Homografía del cuadrado unidad (0..1) al cuadrilátero p0..p3 (sup. izq., sup. der., inf. der., inf. izq.), invertida:
-- devuelve las 3 filas de la matriz pantalla -> (u, v) de la carta. nil si el cuadrilátero está degenerado.
local function invHomography(q)
    local x0, y0, x1, y1, x2, y2, x3, y3 = q[1], q[2], q[3], q[4], q[5], q[6], q[7], q[8]
    local sx, sy = x0 - x1 + x2 - x3, y0 - y1 + y2 - y3
    local a, b, c, d, e, f, gg, hh
    if math.abs(sx) < 1e-6 and math.abs(sy) < 1e-6 then
        a, b, c, d, e, f, gg, hh = x1 - x0, x3 - x0, x0, y1 - y0, y3 - y0, y0, 0, 0
    else
        local dx1, dx2, dy1, dy2 = x1 - x2, x3 - x2, y1 - y2, y3 - y2
        local den = dx1 * dy2 - dx2 * dy1
        if math.abs(den) < 1e-9 then return nil end
        gg = (sx * dy2 - dx2 * sy) / den
        hh = (dx1 * sy - sx * dy1) / den
        a, b, c = x1 - x0 + gg * x1, x3 - x0 + hh * x3, x0
        d, e, f = y1 - y0 + gg * y1, y3 - y0 + hh * y3, y0
    end
    -- inversa de [[a b c] [d e f] [gg hh 1]] (adjunta; el factor común no importa porque se divide por z)
    local A, B, Cc = e - f * hh, c * hh - b, b * f - c * e
    local D, E, F = f * gg - d, a - c * gg, c * d - a * f
    local G, H, I = d * hh - e * gg, b * gg - a * hh, a * e - b * d
    if math.abs(a * A + b * D + c * G) < 1e-9 then return nil end
    -- la matriz vale igual multiplicada por cualquier número (se divide por z): se normaliza para que G..I sean pequeños y
    -- positivos (z > 0 dentro de la carta) y los números no se disparen en la GPU del móvil
    local m = math.max(math.abs(A), math.abs(B), math.abs(Cc), math.abs(D), math.abs(E), math.abs(F), math.abs(G), math.abs(H), math.abs(I))
    if m < 1e-12 then return nil end
    local k = (I < 0 and -1 or 1) / m
    return {A * k, B * k, Cc * k}, {D * k, E * k, F * k}, {G * k, H * k, I * k}
end

-- Aureola con la forma real de la carta: q = {x1,y1, x2,y2, x3,y3, x4,y4 (esquinas en pantalla, en orden), hw, hh (media
-- anchura/altura de la carta en px), rad (radio de las esquinas)}. Sale de V.card (o.under), así que es la del mismo fotograma.
function Au.drawQuad(q, color, o)
    init()
    if not shader then return false end
    local minx, maxx, miny, maxy = math.huge, -math.huge, math.huge, -math.huge
    for i = 1, 7, 2 do
        minx, maxx = math.min(minx, q[i]), math.max(maxx, q[i])
        miny, maxy = math.min(miny, q[i + 1]), math.max(maxy, q[i + 1])
    end
    if maxx - minx < 1 or maxy - miny < 1 then return true end
    o.quadT = true
    local okq = true
    local res = core(q.hw * 2, q.hh * 2, q.rad, color, o, function(pad)
        local bx, by, bw, bh = minx - pad, miny - pad, maxx - minx + pad * 2, maxy - miny + pad * 2
        -- homografía con las esquinas relativas a la esquina del área (en móvil los shaders pierden precisión con números grandes)
        local lq = {}
        for i = 1, 7, 2 do lq[i], lq[i + 1] = q[i] - bx, q[i + 1] - by end
        local r0, r1, r2 = invHomography(lq)
        if not r0 then okq = false; return bx, by, 0, 0 end
        send("quad", 1); send("org", {0, 0})
        send("hm0", r0); send("hm1", r1); send("hm2", r2)
        return bx, by, bw, bh
    end)
    return okq and res or true
end

function Au.available() init(); return shader and true or false end

-- Progreso (0..1) de una explosión que empezó en t0, o nil si ya acabó / no empezó.
function Au.burstAt(now, t0, dur)
    if not t0 then return nil end
    local k = (now - t0) / (dur or Au.BURST_DUR)
    if k < 0 or k >= 1 then return nil end
    return k
end

return Au
