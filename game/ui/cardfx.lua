-- Efectos de shader para las cartas: foil (cuatro efectos al estilo de Balatro: Foil = lámina plateada y
-- azul con bandas de reflejo que barren la carta, Holográfico = película rojo-violeta con rejilla de rombos
-- y chispas, Polícromo = arcoíris saturado que fluye por toda la carta y Eclipse = negativo en tonos de
-- noche con corona dorada, halo de contorno y polvo), barrido de luz del full art y contorno de energía
-- del Arcano. El foil no sigue al ratón: reacciona al movimiento de la propia carta (inercia al moverse,
-- giro, volteo, crecer al entrar en la mano) y, quieta, deriva despacio (ver motionOf).
-- La carta se dibuja entera en un lienzo (con un margen para el contorno)
-- y el shader trabaja sobre lo ya dibujado: solo toca los píxeles que tienen alfa, así que
-- respeta siempre la silueta real (esquinas, marcos de mods con transparencias). No usa ninguna
-- imagen nueva: todo sale del propio dibujo de la carta.
-- Todo se cuantiza a la rejilla de píxeles de la ilustración (3 unidades) y los degradados se
-- hacen con tramado ordenado, para que case con el pixel art. Las zonas de texto y números se atenúan.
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
uniform vec2 uAng;       // orientacion aparente de la carta (inercia del movimiento + giro + deriva), ~-1.5..1.5
uniform float uFlow;     // fase que avanza despacio sola y deprisa cuando la carta se mueve
uniform float uEn;       // energia del movimiento (0 quieta .. 1 moviendose rapido)
uniform float uT;        // tiempo en segundos
uniform vec4 uPh;        // fases (0..1): bandas, ventanas, destellos, barrido
uniform vec2 uPh2;       // (sin uso), paso de parpadeo
uniform vec4 uAmt;       // foil, barrido, contorno, particulas
uniform vec3 uAuraCol;   // color del contorno
uniform float uSeed;     // semilla de la carta (0..1)
uniform float uDith;     // 1 = tramado, 0 = sin tramado (cartas muy pequenas)
uniform float uStatic;   // 1 = sin parpadeo
uniform float uStyle;    // efecto del foil: 0 Foil, 1 Holografico, 2 Policromo, 3 Eclipse (negativo)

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

// Brillo especular del foil: bandas diagonales que barren la carta segun su orientacion.
// Devuelve el valor de la banda (0..1) en la coordenada diagonal s.
float sheen(float s, float w) {
    float b = 0.5 + 0.5 * cos(TAU * s);
    b = b * b;
    b = b * b;
    return w > 0.5 ? b * b : b;
}

// Color "holografico": de azul (h 0) a violeta, magenta y rojo (h 1).
vec3 holoRamp(float h) {
    return rainbow(0.37 - 0.42 * h);
}

// Mapa de color del negativo (luminancia invertida -> noche, anil, violeta, turquesa).
vec3 negRamp(float v) {
    vec3 c0 = vec3(0.04, 0.03, 0.12);
    vec3 c1 = vec3(0.22, 0.12, 0.50);
    vec3 c2 = vec3(0.66, 0.26, 0.78);
    vec3 c3 = vec3(0.50, 0.96, 1.00);
    if (v < 0.36) return mix(c0, c1, v / 0.36);
    if (v < 0.72) return mix(c1, c2, (v - 0.36) / 0.36);
    return mix(c2, c3, (v - 0.72) / 0.28);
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
    vec2 uv = q / uSize;
    vec2 A = uAng;
    float F = uFlow;
    // canto que "mira a la luz" y lobulo del halo: giran con la orientacion y el flujo
    float lightAng = fract(0.62 + A.x * 0.16 - A.y * 0.12 + F * 0.045 + uSeed);

    // zonas donde la luz se atenua (texto, numeros)
    float wgt = 1.0;
    wgt = mix(wgt, uLow.x, calmIn(q, uCalm, cell));
    wgt = mix(wgt, uLow.y, calmIn(q, uCalm2, cell));
    wgt = mix(wgt, 0.62, calmIn(q, uCalm3, cell));
    wgt = mix(wgt, 0.45, badgeIn(q));

    float holoVis = 0.0;

    if (uAmt.x > 0.001) {
        float lumC = dot(c, vec3(0.299, 0.587, 0.114));
        float k = uAmt.x * wgt * (0.78 + 0.32 * uEn);
        // coordenada diagonal comun (unos 50 grados) y una ondulacion lenta para que no sea rigido
        float sd = uv.x * 0.64 + uv.y * 0.77;
        float warp = 0.06 * sin(uv.y * 6.5 - uv.x * 3.0 + F * 0.7);

        if (uStyle < 0.5) {
            // FOIL: lamina plateada y azul. Bandas de reflejo que barren la carta al inclinarse o moverse,
            // con un granulado de anillos (metal cepillado) y el canto encendido del lado de la luz.
            float sw = sd * 1.9 - A.x * 0.80 - A.y * 0.50 - F * 0.17 + warp;
            float bMain = sheen(sw, 1.0);
            float bFine = sheen(sw * 2.7 + 0.37, 0.0);
            vec2 rc = (uv - vec2(0.5) - A * vec2(0.28, 0.20)) * vec2(1.0, 1.4);
            float ring = 0.5 + 0.5 * cos(length(rc) * 46.0 - F * 1.6 - A.x * 2.0);
            float lvl = clamp(bMain * (0.70 + 0.30 * ring) + bFine * 0.45 * ring + 0.10 * ring, 0.0, 1.0);
            // la lamina enfria y aclara un poco la carta (plata), sin perder sus colores
            c = mix(c, vec3(lumC) * vec3(0.78, 0.92, 1.18) + vec3(0.02, 0.05, 0.14), 0.30 * k);
            float lq = qz(lvl * (0.65 + 0.55 * lumC), 5.0, cell);
            vec3 col = mix(vec3(0.12, 0.30, 1.00), vec3(0.40, 0.82, 1.00), clamp((lq - 0.15) / 0.40, 0.0, 1.0));
            col = mix(col, vec3(0.96, 0.99, 1.00), clamp((lq - 0.65) / 0.30, 0.0, 1.0));
            // un filo lavanda a los lados de la banda principal (pelicula del foil)
            float film = clamp(1.0 - abs(bMain - 0.30) / 0.22, 0.0, 1.0);
            c = scr(c, col * (lq * 0.90 * k));
            c = scr(c, vec3(0.75, 0.62, 1.0) * (qz(film, 3.0, cell) * 0.22 * k));
            // destellos: pixeles sueltos encendidos dentro de la banda
            vec2 gid = floor(cell / 2.0);
            float gr = hash21(gid + vec2(uSeed * 31.0, 11.0));
            float tw = 0.5 + 0.5 * sin(uT * (2.2 + gr * 3.0) * (1.0 - uStatic) + gr * TAU + F * 2.0);
            vec2 gc = mod(cell, 2.0);
            float glint = step(0.93, gr) * step(0.70, tw) * step(0.45, bMain) * step(0.8, wgt) * step(gc.x, 0.5) * step(gc.y, 0.5);
            c = scr(c, vec3(0.92, 0.97, 1.0) * (glint * 0.85 * k));
            // filo de luz en el canto que mira a la luz
            float face = 0.5 + 0.5 * cos(TAU * (uPer - lightAng));
            face = face * face * face;
            float edge = (1.0 - clamp(-d / (uPa * 1.4), 0.0, 1.0)) * inside;
            c = scr(c, vec3(0.80, 0.92, 1.0) * (qz(edge * (0.25 + 0.75 * face), 3.0, cellA) * 0.55 * uAmt.x));
        } else if (uStyle < 1.5) {
            // HOLOGRAFICO: pelicula rojo-violeta con una rejilla de rombos. El tono recorre azul, violeta,
            // magenta y rojo segun el angulo, y unas franjas anchas de brillo cruzan la carta al moverla.
            float gu = mod(cell.x + cell.y, 4.0);
            float gv = mod(cell.x - cell.y, 4.0);
            float grid = max(step(gu, 0.5), step(gv, 0.5));
            float knot = step(gu, 0.5) * step(gv, 0.5);
            float hh = 0.5 + 0.5 * sin(TAU * (uv.x * 0.85 - uv.y * 0.55) + A.x * 2.4 - A.y * 1.2 + F * 0.55);
            float hue = fract(hh * 0.85 + uv.y * 0.30 + A.y * 0.25 + F * 0.05);
            hue = abs(hue * 2.0 - 1.0);             // ida y vuelta: sin saltos de color
            hue = floor(hue * 8.0 + 0.5) / 8.0;
            vec3 hc = holoRamp(hue);
            float vs = 0.5 + 0.5 * cos(TAU * (uv.x * 0.75 + uv.y * 1.05 - A.x * 0.75 + A.y * 0.45 - F * 0.14 + warp));
            float vis = 0.22 + 0.78 * vs * vs;
            float lv = qz(vis, 4.0, cell);
            // velo de color en toda la carta (muy suave) y la rejilla encima, mas viva en las franjas
            c = mix(c, scr(c * mix(vec3(1.0), hc, 0.35), hc * 0.60), 0.50 * k * lv);
            c = scr(c, mix(hc, vec3(1.0), 0.25 + 0.45 * knot) * (grid * lv * (0.42 + 0.30 * knot) * k));
            c = scr(c, vec3(1.0, 0.92, 0.96) * (qz(vs * vs * vs, 3.0, cell) * 0.14 * k));
            holoVis = vs;
        } else if (uStyle < 2.5) {
            // POLICROMO: arcoiris saturado que fluye por toda la carta. Cambia el color de la carta conservando
            // su luz (se sigue leyendo el dibujo) y avanza con el giro y el desplazamiento; un reflejo blanco
            // con pelicula irisada barre por encima.
            float hf = uv.x * 0.55 + uv.y * 0.80 + 0.10 * sin(uv.y * 5.5 + uv.x * 4.0 + F * 0.8)
                     + A.x * 0.45 - A.y * 0.30 + F * 0.21;
            float hx = fract(hf) * 12.0;
            float hfl = floor(hx);
            float hq = (hfl + step(bayer(cell), hx - hfl) * uDith) / 12.0;
            vec3 rb = rainbow(hq);
            float lr = dot(rb, vec3(0.299, 0.587, 0.114));
            vec3 cc = clamp(vec3(lumC) + (rb - vec3(lr)) * (0.55 + 0.45 * lumC), 0.0, 1.0);
            c = mix(c, cc, 0.58 * k);
            float sw = sd * 1.5 - A.x * 0.70 - A.y * 0.40 - F * 0.12 + warp;
            float bMain = sheen(sw, 1.0);
            c = scr(c, mix(rainbow(fract(hq + 0.5)), vec3(1.0), 0.55) * (qz(bMain, 4.0, cell) * 0.45 * k));
        } else {
            // ECLIPSE (negativo): los colores se invierten hacia una paleta de noche, violeta y turquesa
            // (como el Negativo de Balatro), nunca en el texto ni en los numeros. Una franja de "corona"
            // dorada cruza la carta con el movimiento y un halo calido recorre el contorno.
            float wn = clamp((wgt - 0.62) / 0.33, 0.0, 1.0) * uAmt.x;
            vec3 inv = vec3(1.0) - c;
            float li = 1.0 - lumC;
            vec3 nm = negRamp(li * (0.55 + 0.45 * li));
            vec3 ng = mix(inv * 0.85, nm, 0.70);
            float sw = sd * 1.4 - A.x * 0.65 - A.y * 0.40 - F * 0.10 + warp;
            float bMain = sheen(sw, 1.0);
            c = mix(c, ng, wn * 0.92);
            c = scr(c, vec3(1.0, 0.82, 0.50) * (qz(bMain, 4.0, cell) * 0.60 * k));
            c = scr(c, vec3(0.45, 0.95, 1.0) * (qz(clamp(1.0 - abs(bMain - 0.25) / 0.18, 0.0, 1.0), 3.0, cell) * 0.22 * k));
            float w1 = 0.5 + 0.5 * cos(TAU * (uPer - lightAng));
            w1 = w1 * w1;
            float w2 = 0.5 + 0.5 * cos(TAU * (uPer * 2.0 - uT * 0.05 - uSeed - F * 0.06));
            w2 = w2 * w2;
            float lobes = 0.22 + 0.78 * max(w1 * (0.55 + 0.45 * uEn), w2 * 0.75);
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
        float w2 = 0.5 + 0.5 * cos(TAU * (uPer * 2.0 - uT * 0.05 - uSeed - F * 0.06));
        w2 = w2 * w2;
        float lobes = 0.22 + 0.78 * max(w1 * (0.55 + 0.45 * uEn), w2 * 0.75);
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

local used, hooked, frameNo = 0, false, 0
function FX.beginFrame() used = 0; hooked = true; frameNo = frameNo + 1 end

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

-- Movimiento de cada carta para el foil (como en Balatro: el brillo cambia cuando la carta se mueve,
-- se inclina, gira o crece, no al pasar el ratón). Se guarda un estado por carta pintada; si hay
-- varias copias de la misma carta en pantalla, cada una se empareja con la copia más cercana del
-- fotograma anterior. De ahí salen:
--   ang  orientación aparente: inercia del movimiento (la carta "se inclina" hacia donde va), giro,
--        volteo y una deriva lenta, para que quieta también respire;
--   flow fase que avanza despacio sola y deprisa mientras la carta se mueve o gira;
--   en   energía (0..1): sube enseguida al moverse y baja despacio al parar.
FX.motState = {}
local lastSweep = 0
local function motionOf(o, t, seed, x, y, w, rot, flip)
    local fk = hooked and frameNo or t      -- fotograma actual (sin beginFrame, el reloj)
    local id = tostring(o.id or seed)
    local list = FX.motState[id]
    if not list then list = {}; FX.motState[id] = list end
    w = math.max(1, w)
    -- la copia más cercana que aún no se haya usado en este fotograma
    local best, bd = nil, math.max(w * 1.5, 160) ^ 2
    for i = 1, #list do
        local m = list[i]
        if m.f ~= fk then
            local dd = (m.x - x) ^ 2 + (m.y - y) ^ 2
            if dd < bd then best, bd = m, dd end
        end
    end
    if not best then
        best = {x = x, y = y, w = w, rot = rot, flip = flip, t = t, vx = 0, vy = 0, lx = 0, ly = 0, en = 0, flow = seed * 3, sp = 0}
        list[#list + 1] = best
    end
    local m = best
    local dt = t - m.t
    if dt > 0 then
        dt = math.min(dt, .1)
        local rvx, rvy = (x - m.x) / w / dt, (y - m.y) / w / dt
        local drot = (rot - m.rot + math.pi) % (2 * math.pi) - math.pi
        local vr = drot / dt
        local vs = (w - m.w) / m.w / dt
        local vf = (flip - m.flip) / dt
        -- un salto enorme (la carta reaparece en otro sitio) no cuenta como movimiento
        if math.abs(rvx) > 40 or math.abs(rvy) > 40 then rvx, rvy = 0, 0 end
        local k = 1 - math.exp(-dt * 12)
        m.vx = m.vx + (rvx - m.vx) * k
        m.vy = m.vy + (rvy - m.vy) * k
        local k2 = 1 - math.exp(-dt * 6)
        m.lx = m.lx + (clamp(m.vx * .30, -1.2, 1.2) - m.lx) * k2
        m.ly = m.ly + (clamp(m.vy * .30, -1.2, 1.2) - m.ly) * k2
        local sp = math.min(6, math.sqrt(m.vx * m.vx + m.vy * m.vy))
        local spin = math.min(8, math.abs(vr))
        local gr = math.min(4, math.abs(vs))
        local fv = math.min(8, math.abs(vf))
        local act = math.min(1, sp * .35 + spin * .6 + gr * 1.5 + fv * .5)
        m.en = m.en + (act - m.en) * (1 - math.exp(-dt * (act > m.en and 10 or 2.5)))
        m.flow = (m.flow + dt * (.14 + sp * .55 + spin * .8 + gr * 1.2 + fv * .6)) % 1000
    end
    m.x, m.y, m.w, m.rot, m.flip, m.t, m.f, m.seen = x, y, w, rot, flip, t, fk, t
    -- de vez en cuando se olvidan las cartas que ya no se pintan
    if t - lastSweep > 2 then
        lastSweep = t
        for key, l in pairs(FX.motState) do
            for i = #l, 1, -1 do if t - (l[i].seen or 0) > 1.5 then table.remove(l, i) end end
            if #l == 0 then FX.motState[key] = nil end
        end
    end
    local tl = o.tilt or {}
    local ax = .30 * math.sin(t * .31 + seed * 6.3) + m.lx + math.sin(rot) * 1.2 + (1 - flip) * .6 + (tl[1] or 0) * .9
    local ay = .22 * math.sin(t * .23 + 1.7 + seed * 4.1) + m.ly - math.sin(rot) * .4 + (tl[2] or 0) * .9
    return {ax, ay}, m.flow, m.en
end

-- o: {kind, W, H, fn, prio (ignora el tope FX.MAX), foil, foilStyle (nombre o 0..3), sweep, aura (color), seed, x, y, w (ancho en pantalla),
--     rot, flip (−1..1), motion, particles, mx, my (solo para la profundidad del full art), tilt}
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

    -- orientación y movimiento del foil: no sigue al ratón, sino a la propia carta (ver motionOf)
    local ang, flow, en
    if o.foil then
        if motion then
            -- posición, tamaño, giro y volteo reales en pantalla: se leen de la transformación con la que
            -- se pinta la carta (así cuenta cualquier movimiento: mano, arrastre, sobres, listas que se desplazan)
            local x, y, w, rot, flip = o.x or 0, o.y or 0, o.w or 1, o.rot or 0, o.flip or 1
            if g.transformPoint then
                local cx, cy = g.transformPoint(W / 2, H / 2)
                local ex, ey = g.transformPoint(W, H / 2)
                local bx, by = g.transformPoint(W / 2, H)
                if type(cx) ~= "number" or type(cy) ~= "number" or type(by) ~= "number" or type(ey) ~= "number" then cx = nil end
                local ux, uy, vx, vy = 0, 0, 0, 0
                if cx then ux, uy, vx, vy = ex - cx, ey - cy, bx - cx, by - cy end
                local lu, lv = math.sqrt(ux * ux + uy * uy), math.sqrt(vx * vx + vy * vy)
                if lv > 1e-4 then
                    x, y, rot = cx, cy, math.atan2(-vx, vy)
                    w = lv * 2 * W / H
                    flip = clamp(lu / (lv * W / H), 0, 1)
                end
            end
            ang, flow, en = motionOf(o, t, seed, x, y, w, rot, flip)
        else ang, flow, en = {.25 + (seed - .5) * .4, -.12}, seed * 3, 0 end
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
    send("uAng", ang or {0, 0}); send("uFlow", flow or 0); send("uEn", en or 0); send("uT", t % 1000)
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
