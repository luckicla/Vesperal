-- Efectos de shader para las cartas: foil (cuatro efectos distintos: Foil = reflejo especular que
-- sigue al ratón, Holográfico = destello en bandas finas con chispas, Polícromo = refracción con
-- borde de luz y Eclipse = halo de contorno con polvo dorado), barrido de luz del full art y contorno
-- de energía del Arcano. Ningún foil tiñe la carta: conserva sus colores y la luz va encima. La carta se dibuja entera en un lienzo (con un margen para el contorno)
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
-- calm3: fila del tipo/emblema (o el nombre en las fichas); art: hueco de la ilustración (polvo);
-- bd: círculos de los números (coste y ataque/vida), donde la luz se atenúa y no se distorsiona.
local KINDS = {
    face  = {pad = 14, P = 3, Pa = 3, rad = 20, calm = {16, 291, 268, 115}, calm2 = {16, 14, 268, 34},  calm3 = {16, 253, 268, 38}, art = {16, 52, 268, 201},
             bd = {{36, 32, 27}, {38, 384, 27}, {262, 384, 27}}, low = {.40, .60}},
    full  = {pad = 14, P = 3, Pa = 3, rad = 20, calm = {16, 268, 268, 138}, calm2 = {16, 14, 268, 34},  calm3 = {0, 0, 0, 0}, art = {10, 52, 280, 216},
             bd = {{36, 32, 27}, {38, 384, 27}, {262, 384, 27}}, low = {.42, .60}},
    token = {pad = 26, P = 3, Pa = 6, rad = 18, calm = {16, 258, 240, 82},  calm2 = {0, 0, 0, 0},       calm3 = {12, 212, 248, 46}, art = {16, 16, 240, 242},
             bd = {{-200, -200, 1}, {-200, -200, 1}, {-200, -200, 1}}, low = {.42, 1}},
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
uniform vec4 uCalm2;     // placa del nombre
uniform vec4 uCalm3;     // fila del tipo / nombre de la ficha
uniform vec4 uArt;       // hueco de la ilustracion
uniform vec3 uBd0;       // numeros (x, y, radio)
uniform vec3 uBd1;
uniform vec3 uBd2;
uniform vec2 uLow;       // intensidad que queda dentro de cada zona tranquila
uniform vec2 uTilt;      // inclinacion (-1..1), solo para el barrido del full art
uniform vec2 uLight;     // posicion de la luz sobre la carta (0..1), sigue al raton
uniform float uHov;      // 1 = el raton esta encima, 0 = la luz deriva sola
uniform float uT;        // tiempo en segundos
uniform vec4 uPh;        // fases (0..1): bandas, ventanas, destellos, barrido
uniform vec2 uPh2;       // (sin uso), paso de parpadeo
uniform vec4 uAmt;       // foil, barrido, contorno, particulas
uniform vec3 uAuraCol;   // color del contorno
uniform float uSeed;     // semilla de la carta (0..1)
uniform float uDith;     // 1 = tramado, 0 = sin tramado (cartas muy pequenas)
uniform float uStatic;   // 1 = sin parpadeo
uniform float uStyle;    // efecto del foil: 0 Foil, 1 Holografico, 2 Policromo (refraccion), 3 Eclipse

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

// Peso de una zona tranquila con borde difuminado y tramado (0 fuera, 1 dentro del todo).
float calmIn(vec2 p, vec4 r, vec2 cell) {
    vec2 h = r.zw * 0.5;
    vec2 dv = abs(p - r.xy - h) - h;
    float dd = max(dv.x, dv.y);
    return qz(0.35 - dd / 12.0, 3.0, cell) * step(0.5, r.z);
}

// Lo mismo sin tramado y con margen: para el desplazamiento (1 dentro y 2 unidades de margen, 0 a 8).
float calmSoft(vec2 p, vec4 r) {
    vec2 h = r.zw * 0.5;
    vec2 dv = abs(p - r.xy - h) - h;
    float dd = max(dv.x, dv.y);
    return (1.0 - clamp((dd - 2.0) / 6.0, 0.0, 1.0)) * step(0.5, r.z);
}

float badgeOne(vec2 p, vec3 b) {
    return 1.0 - smoothstep(b.z - 1.0, b.z + 6.0, length(p - b.xy));
}

float badgeIn(vec2 p) {
    return max(badgeOne(p, uBd0), max(badgeOne(p, uBd1), badgeOne(p, uBd2)));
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

// Polvo que flota: una particula por celda, sube a saltos de pixel y titila. Devuelve (nivel 0..1, cruz 0/1).
vec2 dustLayer(vec2 sp, float cs, float spd, float sd, float armP) {
    float scroll = floor(uT * spd / uP) * uP;
    vec2 p = vec2(sp.x, sp.y + scroll);
    vec2 id = floor(p / cs);
    vec2 fr = p - id * cs;
    float r1 = hash21(id + vec2(sd, sd * 0.37));
    float r2 = hash21(id * 1.7 + vec2(5.3 + sd));
    float r3 = hash21(id * 2.3 + vec2(9.1 - sd));
    float r4 = hash21(id * 3.1 + vec2(1.7 + sd * 2.0));
    vec2 ctr = vec2(0.12 + 0.76 * r1, 0.12 + 0.76 * r2) * cs;
    ctr.x += floor(sin(uT * (0.35 + r3 * 0.4) + r4 * TAU) * 1.6 + 0.5) * uP;
    ctr = (floor(ctr / uP) + vec2(0.5)) * uP;
    vec2 dd = abs(fr - ctr) / uP;
    float life = 0.5 + 0.5 * sin(uT * (0.9 + r3 * 1.6) * mix(1.0, 0.0, uStatic) + r1 * TAU);
    float lvl = step(0.22, life) * 0.45 + step(0.55, life) * 0.30 + step(0.85, life) * 0.25;
    float big = step(armP, r4);
    float core = step(dd.x, 0.5) * step(dd.y, 0.5);
    float arms = (step(dd.x, 0.5) * step(dd.y, 1.5) + step(dd.y, 0.5) * step(dd.x, 1.5)) * big * step(0.55, life);
    float hit = max(core, arms) * step(0.25, fract(r1 * 7.31 + r2 * 3.17));
    return vec2(hit * lvl, big);
}

// Desplazamiento de la refraccion en unidades de carta (enteras): ondas lentas que se mueven con la luz.
vec2 refrOff(vec2 p, float dm) {
    float wx = sin(p.y * 0.045 + uT * 0.9 + uLight.x * 2.5 + sin(p.x * 0.021 + uT * 0.4) * 1.7);
    float wy = sin(p.x * 0.05 - uT * 0.75 + uLight.y * 2.5 + sin(p.y * 0.026 - uT * 0.3) * 1.5);
    return floor(vec2(wx * 2.2, wy * 1.7) * dm + vec2(0.5));
}

vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
    vec4 t = Texel(tex, tc);
    float a = t.a;
    vec3 c = t.rgb / max(a, 0.0001);
    vec2 pc = tc * (uSize + vec2(2.0 * uPad)) - vec2(uPad);

    // rejilla de la ilustracion (los bloques de 3 empiezan en 1) y rejilla del contorno
    vec2 cell = floor((pc - vec2(1.0)) / uP);
    vec2 q = (cell + vec2(0.5)) * uP + vec2(1.0);
    vec2 pu = q;
    vec2 cellA = floor(pc / uPa);
    vec2 qa = (cellA + vec2(0.5)) * uPa;
    float d = sdRound(qa - uSize * 0.5, uSize * 0.5, uRad);
    float inside = step(d, 0.0);
    vec2 pnA = (qa - uSize * 0.5) / (uSize * 0.5);
    float uPer = atan(pnA.y, pnA.x) / TAU + 0.5;    // posicion alrededor del perimetro (0..1)
    vec2 L = uLight * uSize;
    float lightAng = atan((uLight.y - 0.5) * 1.2, uLight.x - 0.5) / TAU + 0.5;

    // zonas donde la luz se atenua (texto, numeros)
    float wgt = 1.0;
    wgt = mix(wgt, uLow.x, calmIn(q, uCalm, cell));
    wgt = mix(wgt, uLow.y, calmIn(q, uCalm2, cell));
    wgt = mix(wgt, 0.62, calmIn(q, uCalm3, cell));
    wgt = mix(wgt, 0.45, badgeIn(q));

    float holoVis = 0.0;

    if (uAmt.x > 0.001) {
        float k = uAmt.x * wgt * (0.72 + 0.28 * uHov);

        if (uStyle < 0.5) {
            // FOIL: lamina metalica. Un brillo calido que sigue al raton (o deriva solo) con un filo
            // irisado muy fino en su borde (como la pelicula de un foil de verdad), dos bandas de reflejo
            // diagonales que cruzan la carta segun donde este la luz, destellos de pixel sueltos dentro del
            // brillo y un filo de luz en el canto que mira a la luz. Todo con escalones de pixel y tramado.
            vec2 dv = pu - L;
            vec2 r = vec2(dv.x * 0.8192 + dv.y * 0.5736, -dv.x * 0.5736 + dv.y * 0.8192);
            float e = (r.x * r.x) / (110.0 * 110.0) + (r.y * r.y) / (56.0 * 56.0);
            float blob = exp(-e * 1.5);
            float core = exp(-dot(dv, dv) / (28.0 * 28.0) * 1.7);
            vec2 dv2 = pu - (uSize - L);
            float ref2 = exp(-dot(dv2, dv2) / (70.0 * 70.0) * 1.6);
            // veta de la lamina: el brillo "cuaja" mas en unos pixeles que en otros
            float grain = 0.82 + 0.36 * hash21(cell + vec2(3.0, 7.0));
            float lvB = qz(blob * grain, 6.0, cell);
            float lvC = qz(core, 4.0, cell);
            float lvR = qz(ref2 * grain, 4.0, cell);
            vec3 warm = vec3(1.0, 0.93, 0.78);
            c = scr(c, warm * (lvB * 0.34 + lvR * 0.12) * k);
            // filo irisado: solo en el anillo del brillo (ni en el centro ni fuera), tono segun el angulo
            float ring = clamp(1.0 - abs(blob - 0.36) / 0.30, 0.0, 1.0);
            float hue = fract(atan(dv.y, dv.x) / TAU + length(dv) * 0.006 + uLight.x * 0.35 + uLight.y * 0.25);
            hue = floor(hue * 12.0) / 12.0;
            vec3 film = mix(rainbow(hue), vec3(1.0), 0.45);
            c = scr(c, film * (qz(ring * grain, 4.0, cell) * 0.55 * k));
            // bandas de reflejo: dos franjas paralelas a 35 grados que se desplazan con la luz
            float proj = (pu.x * 0.8192 + pu.y * 0.5736) / (uSize.x * 0.8192 + uSize.y * 0.5736);
            float bp = 0.15 + 0.7 * (uLight.x * 0.6 + uLight.y * 0.4);
            float z1 = (proj - bp) / 0.045;
            float z2 = (proj - bp - 0.11) / 0.018;
            float bnd1 = exp(-z1 * z1);
            float bnd2 = exp(-z2 * z2);
            float bandV = 0.45 + 0.55 * blob;
            vec3 bandCol = mix(vec3(1.0, 0.97, 0.90), rainbow(floor(fract(proj * 2.5 + uLight.x * 0.5) * 8.0) / 8.0), 0.30);
            c = scr(c, bandCol * (qz((bnd1 * 0.85 + bnd2 * 0.7) * bandV, 4.0, cell) * 0.48 * k));
            // destellos: algun pixel suelto dentro del brillo se enciende un instante (cruz si es grande)
            vec2 gid = floor(cell / 2.0);
            float gr = hash21(gid + vec2(uSeed * 31.0, 11.0));
            float tw = 0.5 + 0.5 * sin(uT * (2.2 + gr * 3.0) * (1.0 - uStatic) + gr * TAU);
            float glint = step(0.93, gr) * step(0.72, tw) * step(0.30, blob + bnd1 * 0.35) * step(0.8, wgt);
            vec2 gc = mod(cell, 2.0);
            float gpix = glint * step(gc.x, 0.5) * step(gc.y, 0.5);
            c = scr(c, vec3(1.0, 0.98, 0.92) * (gpix * (0.55 + 0.45 * blob) * k));
            // nucleo blanco
            c = scr(c, vec3(1.0, 0.97, 0.90) * (lvC * 0.40 * k));
            // filo de luz en el canto que mira a la luz
            float face = 0.5 + 0.5 * cos(TAU * (uPer - lightAng));
            face = face * face * face;
            float edge = (1.0 - clamp(-d / (uPa * 1.4), 0.0, 1.0)) * inside;
            c = scr(c, warm * (qz(edge * face, 3.0, cellA) * 0.50 * uAmt.x * (0.6 + 0.4 * uHov)));
        } else if (uStyle < 1.5) {
            // HOLOGRAFICO: lineas finas diagonales de color muy tenue que solo se ven donde da la luz
            // (ligadas al angulo del raton) y que cambian de tono segun el angulo. Chispas aparte.
            float per = 18.0;
            float sdg = (pu.x + pu.y * 0.92) / per;
            float bi = floor(sdg);
            float fb = sdg - bi;
            float line = step(fb, 0.40);
            vec2 dl = pu - L;
            float vis = exp(-(dl.x * dl.x + dl.y * dl.y) / (105.0 * 105.0) * 1.3);
            float amp = 0.45 + 0.55 * hash21(vec2(bi, 3.7 + floor(uT * 0.3 * (1.0 - uStatic) + hash21(vec2(bi, 1.0)) * 4.0)));
            float hue = fract(bi * 0.071 + (uLight.x * 0.9 + uLight.y * 0.6) * 1.25);
            hue = floor(hue * 10.0) / 10.0;
            vec3 hc = mix(rainbow(hue), vec3(1.0), 0.30);
            float lv = qz(vis * amp, 4.0, cell);
            c = scr(c, hc * (line * lv * 0.42 * k));
            // un velo de luz blanca muy suave en el mismo sitio, para que se lea como reflejo
            c = scr(c, vec3(1.0, 0.97, 0.92) * (qz(vis * 0.5, 3.0, cell) * 0.07 * k));
            holoVis = vis;
        } else if (uStyle < 2.5) {
            // POLICROMO: refraccion. La imagen se desplaza 1-2 unidades con ondas lentas (solo
            // en la ilustracion y el marco, nunca en el texto ni en los numeros) y un borde de
            // luz recorre el contorno. Sin tinte.
            float calmAny = max(max(calmSoft(q, uCalm), calmSoft(q, uCalm2)), max(calmSoft(q, uCalm3), badgeIn(q)));
            float dm = (1.0 - calmAny) * clamp((-d - 3.0) / 6.0, 0.0, 1.0) * uAmt.x;
            vec2 off = refrOff(q, dm);
            if (dot(off, off) > 0.5) {
                vec4 t1 = Texel(tex, tc + off / (uSize + vec2(2.0 * uPad)));
                if (t1.a > 0.95) c = t1.rgb / t1.a;
            }
            // borde de luz: un cometa que recorre el contorno, con estela
            float hp = fract(uT * 0.075 + uSeed);
            float behind = fract(hp - uPer);
            float comet = exp(-behind * 5.0);
            float rw = max(uPa * 1.5, 6.0);
            float rim1 = step(-rw, d) * inside;
            float rim2 = step(-rw * 2.0, d) * step(d, -rw);
            float rl = qz(rim1 * (0.18 + 0.82 * comet) + rim2 * comet * 0.45, 4.0, cellA);
            c = scr(c, vec3(1.0, 0.96, 0.88) * (rl * 1.0 * uAmt.x));
        } else {
            // ECLIPSE: halo de luz calida que recorre el perimetro (con un lobulo que mira al raton) y
            // polvo dorado encima de la ilustracion. No oscurece nada.
            float w1 = 0.5 + 0.5 * cos(TAU * (uPer - lightAng));
            w1 = w1 * w1;
            float w2 = 0.5 + 0.5 * cos(TAU * (uPer * 2.0 - uT * 0.05 - uSeed));
            w2 = w2 * w2;
            float lobes = 0.22 + 0.78 * max(w1 * (0.30 + 0.70 * uHov), w2 * 0.75);
            float rg = (1.0 - clamp(-d / 22.0, 0.0, 1.0)) * inside;
            rg = rg * rg;
            float lvr = qz(rg * lobes, 5.0, cellA);
            c = scr(c, vec3(1.0, 0.86, 0.58) * (lvr * 0.80 * uAmt.x));
            float ln = (1.0 - clamp(-d / (uPa * 1.6), 0.0, 1.0)) * inside;
            c = scr(c, vec3(1.0, 0.95, 0.80) * (qz(ln * lobes, 3.0, cellA) * 0.65 * uAmt.x));
        }
    }

    // CHISPAS (holografico): pixeles sueltos que titilan donde da la luz y alguna estrellita en cruz
    if (uAmt.w > 0.5 && uAmt.x > 0.001 && uStyle > 0.5 && uStyle < 1.5) {
        float vis = holoVis;
        float tw = floor(uT * 5.0 * (1.0 - uStatic) + 4.0);
        float rr = hash21(cell * 1.31 + vec2(tw * 0.61, uSeed * 17.0));
        float rr2 = hash21(cell * 0.77 + vec2(11.0 + tw * 0.13, 3.0));
        float px = step(1.0 - 0.010 * vis, rr) * step(0.95, wgt);
        vec3 pcol = mix(rainbow(rr2), vec3(1.0), 0.55);
        c = mix(c, pcol, px * 0.92);
        // estrellitas en cruz, escasas
        float cs = uP * 9.0;
        vec2 sc2 = floor(pc / cs);
        float r1 = hash21(sc2 + vec2(uSeed * 31.0));
        float r2 = hash21(sc2 * 1.7 + vec2(5.3));
        float r3 = hash21(sc2 * 2.3 + vec2(9.1));
        float r4 = hash21(sc2 * 3.1 + vec2(1.7));
        vec2 ctr = (sc2 + vec2(0.32) + vec2(0.36) * vec2(r2, r3)) * cs;
        vec2 cq = (floor(ctr / uP) + vec2(0.5)) * uP;
        vec2 dd = abs(q - cq) / uP;
        float life = fract(uT * 0.22 + r1);
        float tri = clamp(1.0 - abs(life / 0.16 - 1.0), 0.0, 1.0) * step(life, 0.32);
        float armL = step(0.6, tri);
        float sh = step(dd.y, 0.5) * step(dd.x, armL + 0.5);
        float sv = step(dd.x, 0.5) * step(dd.y, armL + 0.5);
        float star = max(sh, sv) * step(0.25, tri) * step(0.60, r4) * step(0.95, wgt) * step(0.25, vis);
        c = mix(c, vec3(1.0, 0.98, 0.92), star * 0.92);
    }

    // POLVO DE ESTRELLAS (eclipse): particulas doradas que flotan sobre la ilustracion
    if (uAmt.w > 0.5 && uAmt.x > 0.001 && uStyle > 2.5) {
        vec2 sp = q - vec2(1.0);
        vec2 dA = dustLayer(sp, 33.0, 7.0, 0.0, 0.80);
        vec2 dB = dustLayer(sp + vec2(17.0, 31.0), 48.0, 4.0, 7.0, 0.55);
        float lv = max(dA.x, dB.x);
        float artW = calmIn(q, uArt, cell) * step(0.95, wgt);
        vec3 g1 = vec3(0.86, 0.60, 0.22);
        vec3 g2 = vec3(1.0, 0.82, 0.38);
        vec3 g3 = vec3(1.0, 0.96, 0.78);
        vec3 dcol = lv > 0.85 ? g3 : (lv > 0.5 ? g2 : g1);
        c = mix(c, dcol, step(0.05, lv) * artW * (0.55 + 0.45 * lv));
    }

    // FULL ART: barrido de luz lento y suave
    if (uAmt.y > 0.001) {
        float s = (pu.x / uSize.x) * 0.55 + (pu.y / uSize.y) * 0.85 + uTilt.x * 0.10;
        float pos = -0.4 + uPh.w * 3.0;
        float core = 1.0 - clamp(abs(s - pos) / 0.20, 0.0, 1.0);
        float lv = qz(core, 3.0, cell);
        float wsw = mix(1.0, 0.35, calmIn(q, uCalm, cell));
        c += vec3(1.0, 0.92, 0.78) * (lv * 0.26 * uAmt.y * wsw * (1.0 - 0.25 * uAmt.x));
    }

    c = clamp(c, 0.0, 1.0);
    vec4 res = vec4(c * a, a);

    // ECLIPSE: el halo tambien asoma por fuera de la carta
    if (uAmt.x > 0.001 && uStyle > 2.5 && d > 0.0 && d < uPa * 4.0) {
        float w1 = 0.5 + 0.5 * cos(TAU * (uPer - lightAng));
        w1 = w1 * w1;
        float w2 = 0.5 + 0.5 * cos(TAU * (uPer * 2.0 - uT * 0.05 - uSeed));
        w2 = w2 * w2;
        float lobes = 0.22 + 0.78 * max(w1 * (0.30 + 0.70 * uHov), w2 * 0.75);
        float gl = clamp(1.0 - d / (uPa * 3.6), 0.0, 1.0);
        float lvo = qz(gl * gl * lobes, 4.0, cellA);
        float ao = lvo * 0.62 * uAmt.x;
        res.rgb = res.rgb + vec3(1.0, 0.84, 0.52) * ao * (1.0 - a);
        res.a = a + ao * (1.0 - a);
    }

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
        res.rgb = res.rgb + acol * aa * (1.0 - res.a);
        res.a = res.a + aa * (1.0 - res.a);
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

-- o: {kind, W, H, fn, prio (ignora el tope FX.MAX), foil, foilStyle (nombre o 0..3), sweep, aura (color), seed, x, y, w (ancho en pantalla), motion, particles, mx, my, tilt}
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
    -- pasado el tope por fotograma el resto se pinta sin efecto, salvo la carta con prioridad (la que tiene el ratón encima)
    if hooked and used >= FX.MAX and not o.prio then return false end

    local styleIdx = FX.styleIndex(o.id, o.foilStyle)
    local pad = (o.aura or (o.foil and styleIdx == 3)) and K.pad or 0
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

    -- luz del foil: sigue al ratón si está encima de la carta; si no, deriva despacio. Se suaviza por carta.
    local lx, ly, lh = .38, .30, .5
    if motion and o.foil then
        local tgx, tgy, tgh
        if o.tilt then
            tgx, tgy, tgh = .5 + clamp(o.tilt[1] or 0, -1, 1) * .5, .5 + clamp(o.tilt[2] or 0, -1, 1) * .5, 1
        else
            tgx = .5 + .34 * math.sin(t * .23 + seed * 6.3)
            tgy = .46 + .30 * math.sin(t * .17 + 1.3 + seed * 4.1)
            tgh = 0
            if o.mx and o.my and o.w > 0 then
                local u = .5 + (o.mx - o.x) / o.w
                local v = .5 + (o.my - o.y) / (o.w * H / W)
                if u > -.04 and u < 1.04 and v > -.04 and v < 1.04 then
                    tgx, tgy, tgh = clamp(u, 0, 1), clamp(v, .08, .62), 1
                end
            end
        end
        local key = "l:" .. tostring(o.id or seed)
        local pv = FX.parState[key]
        if not pv then pv = {x = tgx, y = tgy, h = tgh, t = t - 1}; FX.parState[key] = pv end
        if pv.t ~= t then
            local dt = math.min(.1, math.max(0, t - pv.t))
            local kk = 1 - math.exp(-dt * (pv.th == 1 and 9 or 2.5))
            if pv.tx then
                pv.x = pv.x + (pv.tx - pv.x) * kk
                pv.y = pv.y + (pv.ty - pv.y) * kk
                pv.h = pv.h + (pv.th - pv.h) * (1 - math.exp(-dt * 6))
            end
            pv.t, pv.tx, pv.ty, pv.th = t, nil, nil, nil
        end
        -- si hay varias copias de la misma carta, manda la que tiene el ratón encima
        if pv.th == nil or tgh > pv.th then pv.tx, pv.ty, pv.th = tgx, tgy, tgh end
        lx, ly, lh = pv.x, pv.y, pv.h
    end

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
    T.refreshScissor()   -- de vuelta del lienzo: el recorte de quien llama, bien orientado (ver ui/theme.lua)
    T.gAlpha, T.gDim, T.localScale = oa, od, ol
    FX.par = nil
    if not ok then error(err, 0) end

    -- 2) el lienzo con el shader encima de la carta (mezcla premultiplicada)
    local function send(name, ...) pcall(sh.send, sh, name, ...) end
    send("uSize", {W, H}); send("uPad", pad); send("uP", K.P); send("uPa", K.Pa); send("uRad", K.rad)
    send("uCalm", K.calm); send("uCalm2", K.calm2); send("uCalm3", K.calm3); send("uArt", K.art); send("uLow", K.low)
    send("uBd0", K.bd[1]); send("uBd1", K.bd[2]); send("uBd2", K.bd[3])
    send("uLight", {lx, ly}); send("uHov", lh); send("uT", t % 1000)
    send("uTilt", {tx, ty})
    send("uPh", {ph(.16, seed * .7), ph(.06, seed * .3), ph(.22, seed * .5), motion and ph(1 / 7, seed * .9) or .22})
    send("uPh2", {0, motion and sparks and (math.floor(t * 6) % 64) or 0})
    send("uStyle", styleIdx)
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
