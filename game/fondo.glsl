#ifdef GL_ES
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;   // en móvil LÖVE usa mediump por defecto: el remolino se rompía (casi todo negro)
#endif
#define LP mediump       // la cabecera de LÖVE declara effect() en mediump: su firma tiene que coincidir
#else
#define LP
#endif
// Fondo de pintura en remolino: adaptado del shader de Toorband Casino (luckicla/toorbandcasino).
uniform vec2 uRes; uniform float uTime, uSpinT, uFlowT, uPix;
uniform vec3 uC0, uC1, uC2, uGold, uPulseC;
uniform float uGoldAmt, uContrast, uIntensity, uZoom, uSigil, uStars, uCenter, uSwirl, uPulse, uPulseR, uCrt;
uniform vec2 uFocus;

float hash12(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * .1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
vec2 hash22(vec2 p) { vec3 p3 = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.xx + p3.yz) * p3.zy); }
float vnoise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  return mix(mix(hash12(i), hash12(i + vec2(1., 0.)), f.x), mix(hash12(i + vec2(0., 1.)), hash12(i + vec2(1., 1.)), f.x), f.y);
}
float fbm(vec2 p) {
  float a = .5, s = 0.;
  for (int i = 0; i < 3; i++) { s += a * vnoise(p); p = p * 2.03 + vec2(17.1, 9.2); a *= .5; }
  return s * 1.143;
}
float seg(vec2 p, vec2 a, vec2 b) { vec2 pa = p - a, ba = b - a; return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0., 1.)); }
float ln(float d, float w) { return smoothstep(w, 0., d); }

LP vec4 effect(LP vec4 tint, Image tex, LP vec2 st, LP vec2 screen) {
  vec2 fc = screen;                                       // sin pixelar: resolución real (uPix solo escala grosores y tamaños)
  vec2 center = vec2(uFocus.x, 1. - uFocus.y) * uRes;
  float L = length(uRes);
  vec2 p = (fc - center) / L * 2.;
  float r = length(p);

  // remolino polar: el interior gira más (vórtice), con torsión espiral
  float ang = atan(p.y, p.x) + uSpinT + uSwirl * (1.35 * r + 1.7 * exp(-2.4 * r));
  vec2 uv = r * vec2(cos(ang), sin(ang)) * (15. * uZoom);

  // domain warping de pintura (iteración tipo Balatro)
  float t = uFlowT * 2.;
  vec2 uv2 = vec2(uv.x + uv.y);
  for (int i = 0; i < 5; i++) {
    uv2 += sin(max(uv.x, uv.y)) + uv;
    uv += .5 * vec2(cos(5.1123314 + .353 * uv2.y + t * .131121), sin(uv2.x - .113 * t));
    uv -= cos(uv.x + uv.y) - sin(uv.x * .711 - uv.y);
  }
  float d = length(uv) * .035;                                           // campo de pintura (0..~2)

  // tinta en agua / humo de incienso: fbm sobre las coordenadas ya retorcidas
  vec2 wq = uv * .048 + vec2(uFlowT * .055, -uFlowT * .04);
  float n1 = fbm(wq);
  float n2 = fbm(wq * 1.65 - n1 * 2.1 + vec2(4.3, 1.7));
  float n3 = fbm(wq * 3.1 + n2 * 2.6 + vec2(-2.7, 8.1));

  float tt = smoothstep(-.15, 1.15, d * uContrast * .5 + (n1 - .5) * .85);
  float c1p = smoothstep(0., .5, tt);
  float c2p = smoothstep(.38, .98, tt);
  float paint = clamp(d, 0., 1.);
  vec3 col = mix(uC0, uC1, c1p);
  col = mix(col, uC2, c2p * .9);

  // hilos de humo (crestas finas del fbm) y bruma
  float wisp = pow(clamp(1. - abs(n3 * 2. - 1.) * 1.15, 0., 1.), 4.5);
  float haze = smoothstep(.3, .8, n2) * .5;
  col += (uC1 * 1.0 + uC2 * .7) * (wisp * .95 + haze * .35) * (.4 + .5 * c1p);
  col *= .74 + .5 * n1;

  // vetas de oro viejo: isolíneas finas del campo (marmoleado) en parches
  float x = fract(d * 2.7 + n1 * .8 + n2 * .35);
  float vein = (1. - smoothstep(0., .04 + .04 * n2, abs(x - .5))) * smoothstep(.36, .7, n2);
  float vein2 = (1. - smoothstep(0., .032, abs(fract(d * 6.1 - n3 * .9) - .5))) * smoothstep(.48, .78, n3) * .65;
  col += uGold * (vein + vein2) * uGoldAmt * (.75 + .5 * c1p);

  // luz central (apertura de sobre, destellos suaves)
  float cl = exp(-r * r * 5.2);
  col += mix(uC2, uGold, .55) * uCenter * cl * (.45 + .55 * wisp);

  // sigilo ocultista sumergido en el humo
  if (uSigil > .004) {
    float mn = min(uRes.x, uRes.y);
    vec2 s = (fc - center) / mn + (vec2(n1, n2) - .5) * .028;
    float sr = length(s);
    if (sr < .56) {
      float a0 = -uSpinT * .33;
      float ca = cos(a0), sa = sin(a0);
      vec2 q = vec2(ca * s.x - sa * s.y, sa * s.x + ca * s.y);
      float w = uPix * 1.05 / mn;
      float sg = 0.;
      sg += ln(abs(sr - .46), w) + .6 * ln(abs(sr - .445), w) + .8 * ln(abs(sr - .305), w) + .5 * ln(abs(sr - .12), w);
      float qa = atan(q.y, q.x);
      // marcas de anillo (56) y arco discontinuo exterior (7 huecos)
      float tick = step(.72, abs(fract(qa * 8.9127 + .5) - .5) * 2.) * step(.445, sr) * step(sr, .46) * .9;
      float dash = ln(abs(sr - .515), w) * step(.18, fract(qa * 1.1141 + .5));
      sg += tick + dash * .7;
      // heptagrama {7/3}
      float star = 1e3;
      for (int i = 0; i < 7; i++) {
        float a = float(i) * .8975979, b = float(i + 3) * .8975979;
        star = min(star, seg(q, .44 * vec2(cos(a), sin(a)), .44 * vec2(cos(b), sin(b))));
      }
      sg += ln(star, w) * .95;
      // nodos en los vértices y ojo central
      for (int i = 0; i < 7; i++) {
        float a = float(i) * .8975979;
        sg += ln(abs(length(q - .44 * vec2(cos(a), sin(a))) - .016), w) * .8;
      }
      sg += ln(abs(sr - .028), w) + step(sr, .008);
      float breathe = .62 + .38 * sin(uTime * .45);
      vec3 sc = mix(uGold, uC2, .25);
      col += sc * clamp(sg, 0., 1.) * uSigil * breathe * (.55 + .8 * wisp) * smoothstep(.56, .4, sr);
    }
  }

  // estrellas muy tenues que respiran (celdas con hash)
  if (uStars > .004) {
    float cell = 34. * uPix;
    vec2 g = floor(fc / cell);
    float h = hash12(g);
    if (h > .86) {
      vec2 sp = (g + .15 + .7 * hash22(g + 7.)) * cell;
      float d = length(fc - sp);
      float tw = .5 + .5 * sin(uTime * (.35 + h * .9) + h * 61.);
      float s = smoothstep(uPix * 1.1, 0., d) * (.25 + .75 * tw * tw);
      col += vec3(.95, .88, .7) * s * uStars * .5 * (1. - clamp(paint, 0., 1.) * .6);
    }
  }

  // destello (rarezas): lavado de color + onda que se expande
  if (uPulse > .002) {
    float rr = (r - uPulseR) * 7.;
    float ring = exp(-rr * rr);   // sin pow() de base negativa: en móvil da NaN (negro)
    col += uPulseC * uPulse * (.22 * exp(-r * r * 2.2) + .12 + .7 * ring * (1. - uPulseR * .6));
  }

  col *= uIntensity;

  // acabado: viñeta, scanlines CRT sutiles, grano en vivo y dither
  vec2 sc2 = screen / uRes - .5;
  float vg = 1. - smoothstep(.28, .98, length(sc2 * vec2(1.05, 1.18)) * 1.35);
  col *= mix(.18, 1., vg);
  col *= 1. - uCrt * .07 * (.5 + .5 * sin(screen.y * 3.14159 / max(uPix, 1.)));
  float gn = hash12(fc + floor(uTime * 14.) * 17.31) - .5;
  col += gn * uCrt * .035 * (.4 + col.r + col.g + col.b);
  col += (hash12(screen + 3.7) - .5) / 255.;
  return vec4(max(col, 0.), 1.);
}
