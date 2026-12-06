-- Hoguera: descansar o mejorar una carta.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local C = require("data.cards")
local R = require("logic.run")
local g = love.graphics
local S = {}

function S.enter(app) S.fx = X.new(app); S.result = app.data.run and app.data.run.stopResult end
function S.update(app, dt)
    X.update(S.fx, dt)
    if app.data.options.particles and love.math.random() < dt * 30 then
        X.embers(S.fx, 640, 360, 160, 20, {1,.55,.25}, 1)
    end
end

-- Fuego en pixel art con shader: ruido fractal que sube, forma de llama y paleta de 4 tonos.
local FIRE_SRC = [[
extern number time;
extern vec2 size;
extern number pix;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
    float v = 0.0; float a = 0.5;
    for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
    return v;
}
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
    vec2 uv = floor(tc * size / pix) * pix / size;   // rejilla de píxeles
    float x = (uv.x - 0.5) * 2.0;
    float y = 1.0 - uv.y;                            // 0 abajo, 1 arriba
    float n = fbm(vec2(x * 3.0, y * 3.6 - time * 2.6));
    float n2 = fbm(vec2(x * 6.0 + 3.0, y * 6.0 - time * 4.0));
    float d = abs(x + (n - 0.5) * 0.35 * y);          // la llama se mece
    float shape = 1.0 - d * (1.9 + y * 1.2) - y * 1.25 + n * 0.9 + n2 * 0.3 - 0.45;
    float f = clamp(shape * 1.9, 0.0, 1.0);
    vec3 c; float a = 1.0;
    if (f < 0.12) { a = 0.0; c = vec3(0.0); }
    else if (f < 0.32) { c = vec3(0.50, 0.07, 0.06); }
    else if (f < 0.60) { c = vec3(0.92, 0.28, 0.06); }
    else if (f < 0.88) { c = vec3(1.00, 0.62, 0.14); }
    else { c = vec3(1.00, 0.92, 0.58); }
    return vec4(c, a) * color;
}
]]
local fireShader, white
function S.drawFire(app, cx, by, w, h)
    if fireShader == nil then
        local ok, sh = pcall(g.newShader, FIRE_SRC)
        fireShader = ok and sh or false
        local id = love.image.newImageData(1, 1); id:setPixel(0, 0, 1, 1, 1, 1)
        white = g.newImage(id)
    end
    if not fireShader then return end
    fireShader:send("time", app.t)
    fireShader:send("size", {w, h})
    fireShader:send("pix", 3)
    local prev = g.getShader()
    g.setShader(fireShader)
    T.color({1,1,1})
    g.draw(white, cx - w / 2, by - h, 0, w, h)
    g.setShader(prev)
end
-- Troncos en pixel art (mientras no haya imagen art/eventos/troncos.png).
function S.drawLogs(cx, cy)
    local P = 3
    local function log(x0, y0, len, dir)
        for i = 0, len - 1 do
            local x = x0 + i * P * dir
            local y = y0 - math.floor(i / 3) * P
            T.color({.16,.08,.04}); g.rectangle("fill", x, y, P, 4 * P)
            T.color({.42,.24,.12}); g.rectangle("fill", x, y + P, P, 2 * P)
            T.color({.58,.36,.18}); g.rectangle("fill", x, y + P, P, P)
        end
        -- corte del tronco
        local ex = x0 + (len - 1) * P * dir
        T.color({.16,.08,.04}); g.rectangle("fill", ex - P, y0 - math.floor((len - 1) / 3) * P - P, 3 * P, 5 * P)
        T.color({.80,.62,.36}); g.rectangle("fill", ex, y0 - math.floor((len - 1) / 3) * P, P, 3 * P)
    end
    cx, cy = math.floor(cx / P) * P, math.floor(cy / P) * P
    log(cx - 16 * P, cy, 14, 1)
    log(cx + 15 * P, cy, 14, -1)
    T.color({.16,.08,.04}); g.rectangle("fill", cx - 10 * P, cy + 2 * P, 20 * P, 4 * P)
    T.color({.48,.28,.14}); g.rectangle("fill", cx - 9 * P, cy + 3 * P, 18 * P, 2 * P)
    -- piedras alrededor
    for i = -3, 3 do
        local sx = cx + i * 7 * P
        local sy = cy + 6 * P - math.floor(math.abs(i) * .5) * P
        T.color({.10,.09,.12}); g.rectangle("fill", sx - 3 * P, sy - P, 6 * P, 4 * P)
        T.color({.36,.34,.40}); g.rectangle("fill", sx - 2 * P, sy, 4 * P, 2 * P)
        T.color({.55,.53,.60}); g.rectangle("fill", sx - 2 * P, sy, 2 * P, P)
    end
end

local function leave(app)
    local run = app.data.run
    run.stopResult = nil
    run.screen = "map"; app:save(); app:go("map")
end

function S.draw(app)
    local run = app.data.run
    B.draw(app, "rest", .3)
    U.runBar(app)
    T.shadowText("La hoguera", 0, 84, "display", 44, T.gold, T.W, "center")
    T.text("Un fuego tranquilo en mitad del camino. Puedes hacer una sola cosa.", 0, 140, "ui", 17, T.muted, T.W, "center")
    -- la hoguera: fondo de campamento (imagen), troncos (imagen) y fuego hecho con un shader en pixel art
    local px, py, pw, ph = 440, 176, 400, 210
    local bg = T.image("art/eventos/campamento.png")
    T.rrect(px - 6, py - 6, pw + 12, ph + 12, 10, {.03,.02,.04})
    if bg then T.drawCover(bg, px, py, pw, ph, .9)
    else
        -- noche sencilla mientras no haya imagen de campamento sin fuego
        T.color({.04,.03,.09}); g.rectangle("fill", px, py, pw, ph)
        T.vgrad(px, py, pw, ph * .8, {.14,.10,.26}, .9)
        for i = 1, 40 do
            local sx = px + (i * 97) % pw
            local sy = py + (i * 53) % math.floor(ph * .6)
            T.color({1,1,.9}, .35 + .35 * math.sin(app.t * 2 + i)); g.rectangle("fill", math.floor(sx / 3) * 3, math.floor(sy / 3) * 3, 3, 3)
        end
        T.color({.06,.05,.08}); g.rectangle("fill", px, py + ph - 40, pw, 40)
        T.color({.10,.08,.12}); g.rectangle("fill", px, py + ph - 40, pw, 3)
    end
    -- oscurece un poco para que el fuego ilumine
    T.color({.02,.01,.04}, .35); g.rectangle("fill", px, py, pw, ph)
    local fx0, fy0 = px + pw / 2, py + ph - 34
    T.glow(fx0, fy0 - 20, 230, {1,.55,.22}, .30 + .08 * math.sin(app.t * 7) + .05 * math.sin(app.t * 13))
    S.drawFire(app, fx0, fy0 + 6, 120, 150)
    local logs = T.image("art/eventos/troncos.png")
    if logs then
        T.drawFit(logs, fx0, fy0 + 10, 70)
    else
        S.drawLogs(fx0, fy0 + 14)
    end
    g.setLineWidth(2); T.rrect(px - 3, py - 3, pw + 6, ph + 6, 8, T.gold, .8, "line"); g.setLineWidth(1)
    if S.result then
        T.text(S.result, 0, 440, "ui", 20, T.paper, T.W, "center")
        T.button(app, "rs_go", "Seguir camino", T.W/2 - 120, 500, 240, 52, function() leave(app) end, {style="gold", size=19})
        X.draw(S.fx)
        return
    end
    local heal = math.floor(run.max * .35 + .5)
    local missing = run.max - run.hp
    -- opciones: dos paneles que se ajustan al texto
    local PW2, x1, x2, y = 360, 240, 680, 414
    local function option(x, id, icon, title, text, enabled, fn)
        local tw = PW2 - 48
        local n, lh = T.lines(text, "body", 16, tw)
        local h = 86 + n * lh + 18
        local over = enabled and T.inside(x, y, PW2, h, app.mx, app.my)
        T.panel(x, y, PW2, h, {fill=over and {.20,.12,.10} or {.10,.07,.10}, border=over and T.gold or T.goldDk})
        icon(x + 42, y + 44)
        T.text(title, x + 76, y + 26, "display", 26, enabled and T.paper or T.faint)
        T.text(text, x + 24, y + 78, "body", 16, T.muted, tw)
        if enabled then T.hit(app, x, y, PW2, h, fn) end
    end
    option(x1, "rest", function(ix, iy) T.icon("heart", ix, iy, 18, T.red) end, "Descansar",
        "Recuperas " .. math.min(heal, missing) .. " de vida (pasas de " .. run.hp .. " a " .. math.min(run.max, run.hp + heal) .. ").", true,
        function()
            local v = R.restHeal(run)
            S.result = "Duermes junto al fuego. Recuperas " .. v .. " de vida."
            app.data.run.stopResult = S.result
            X.burst(S.fx, 640, 300, T.green, 40, 200, 1, 6)
            app:play("heal"); app:save()
        end)
    local list = R.upgradeable(run)
    option(x2, "up", function(ix, iy)
            if T.image("art/iconos/yunque.png") then T.icon("yunque", ix, iy, 20) else T.icon("star", ix, iy, 18, T.gold) end
        end, "Templar",
        #list > 0 and "Mejora una carta: las criaturas ganan +1/+1; los hechizos, más efecto o menos coste." or "Todas tus cartas ya están mejoradas.",
        #list > 0, function()
            U.openDeck(app, {title="Templar una carta", subtitle="Elige la carta que quieres mejorar.", forced=true, cancel=function() end,
                filter=function(c) return not c.up end, pickLabel="Las cartas mejoradas llevan «+» en el nombre.",
                onPick=function(i)
                    run.cards[i].up = true
                    S.result = C.byId[run.cards[i].id].name .. " ahora es " .. C.byId[run.cards[i].id].name .. "+."
                    app.data.run.stopResult = S.result
                    X.burst(S.fx, 640, 300, T.gold, 40, 220, 1, 6)
                    app:play("rare"); app:save()
                end})
        end)
    X.draw(S.fx)
end

return S
