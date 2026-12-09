-- Efectos: partículas, números flotantes, proyectiles, estandartes y temblor.
local T = require("ui.theme")
local g = love.graphics
local X = {}

function X.new(app)
    return {app=app, parts={}, floats={}, bolts={}, banners={}, rings={}, shake=0, flash=0, flashColor={1,1,1}}
end

local function rnd(a, b) return a + love.math.random() * (b - a) end

function X.burst(fx, x, y, color, n, speed, life, size)
    if not fx.app.data.options.particles then n = math.floor(n / 3) end
    for _ = 1, n do
        local an = rnd(0, math.pi * 2)
        local sp = rnd(.25, 1) * (speed or 180)
        fx.parts[#fx.parts+1] = {x=x, y=y, vx=math.cos(an) * sp, vy=math.sin(an) * sp - 40,
            life=rnd(.6, 1) * (life or .7), t=0, size=rnd(.6, 1.2) * (size or 5), c=color, drag=2.2, grav=120}
    end
end

function X.embers(fx, x, y, w, h, color, n)
    if not fx.app.data.options.particles then return end
    for _ = 1, n do
        fx.parts[#fx.parts+1] = {x=x + rnd(0, w), y=y + rnd(0, h), vx=rnd(-20, 20), vy=rnd(-90, -30),
            life=rnd(.6, 1.3), t=0, size=rnd(2, 5), c=color, drag=.5, grav=-20}
    end
end

-- Partículas que convergen hacia un punto (carga de energía).
function X.inward(fx, cx, cy, r, color, n)
    if not fx.app.data.options.particles then return end
    for _ = 1, n do
        local an = rnd(0, math.pi * 2)
        local d = r * rnd(.7, 1.2)
        local life = rnd(.35, .6)
        fx.parts[#fx.parts+1] = {x=cx + math.cos(an) * d, y=cy + math.sin(an) * d,
            vx=-math.cos(an) * d / life, vy=-math.sin(an) * d / life, life=life, t=0, size=rnd(3, 6), c=color, drag=0, grav=0}
    end
end

-- Onda expansiva de ruido a pantalla completa (la aplica main.lua al pintar).
-- opts (opcional): {tint={r,g,b}, inward=true}: misma onda con otro tono y cerrándose hacia el centro (derrota).
function X.shockwave(app, x, y, dur, opts)
    if not app.data.options.motion then return end
    app.shock = {t0=app.t, x=x or 640, y=y or 360, dur=dur or 1.5, seed=love.math.random() * 100,
        tint=opts and opts.tint, inward=opts and opts.inward}
end

-- Confeti de colores que cae.
function X.confetti(fx, n, x0, x1, y)
    if not fx.app.data.options.particles then n = math.floor(n / 4) end
    local cols = {{1,.85,.4}, {1,.45,.35}, {.45,.8,1}, {.55,.95,.5}, {.8,.6,1}, {1,1,1}}
    for _ = 1, n do
        fx.parts[#fx.parts+1] = {x=rnd(x0 or T.X0, x1 or T.X1), y=(y or (T.Y0 - 20)) - rnd(0, 120), vx=rnd(-60, 60), vy=rnd(40, 160),
            life=rnd(1.8, 3), t=0, size=rnd(4, 8), c=cols[love.math.random(#cols)], drag=.3, grav=220}
    end
end

function X.float(fx, x, y, text, color, size, opts)
    opts = opts or {}
    fx.floats[#fx.floats+1] = {x=x, y=y, text=text, c=color, size=size or 30, t=0, life=opts.life or 1.1,
        rise=opts.rise or 60, font=opts.font or "bold"}
end

function X.ring(fx, x, y, r, color, life)
    fx.rings[#fx.rings+1] = {x=x, y=y, r=r, c=color, t=0, life=life or .5}
end

-- Proyectil de (x1,y1) a (x2,y2).
function X.bolt(fx, x1, y1, x2, y2, color, dur, big)
    fx.bolts[#fx.bolts+1] = {x1=x1, y1=y1, x2=x2, y2=y2, c=color, t=0, dur=dur or .3, big=big,
        bend=rnd(-90, 90)}
end

function X.banner(fx, text, sub, color, dur)
    fx.banners[#fx.banners+1] = {text=text, sub=sub, c=color or T.gold, t=0, dur=dur or 1.1}
end

function X.shake(fx, amount)
    if not fx.app.data.options.motion then return end
    fx.shake = math.min(18, math.max(fx.shake, amount))
end

-- Derrota (o rendirse): onda roja hacia dentro (main.lua: shockBegin/shockEnd) con sonido, tiembla, el fondo se vuelve rojo
-- (ui/backdrop.lua, paleta «derrota»),
-- caen cenizas rojas y empieza la música de muerte (main.lua mira app.defeatAt). fx puede ser nil.
function X.defeat(app, fx)
    if app.defeatAt and app.t - app.defeatAt < 3 then return end   -- ya en curso (varios avisos del mismo final)
    app.defeatAt = app.t
    -- la misma onda de la victoria, en rojo, más lenta y cerrándose hacia dentro; con su sonido de derrota
    X.shockwave(app, 640, 360, 2.3, {tint={1, .12, .1}, inward=true})
    app:play("lose")
    app:play("thud", .8)
    if fx then
        X.shake(fx, 12)
        X.flashScreen(fx, {.85, .06, .08}, .55)
        if fx.app.data.options.particles then
            for _ = 1, 90 do
                fx.parts[#fx.parts+1] = {x=rnd(T.X0, T.X1), y=rnd(T.Y0 - 40, 300), vx=rnd(-25, 25), vy=rnd(40, 140),
                    life=rnd(1.2, 2.4), t=0, size=rnd(2, 6), c={.75, .12, .10}, drag=.3, grav=40}
            end
        end
    end
end

-- Capa roja de la derrota encima de la escena: sube en 0,15 s, aguanta y se va en ~2 s; viñeta oscura que late.
function X.drawDefeat(app)
    local at = app.defeatAt
    if not at then return end
    local t = app.t - at
    if t > 2.6 then return end
    local k = t < .15 and t / .15 or math.max(0, 1 - (t - .15) / 2.45)
    k = k * k
    T.fill({.55, .02, .04}, .22 * k)
    -- viñeta: bandas cada vez más oscuras hacia los bordes
    for i = 0, 5 do
        local m = 30 + i * 22
        local a = .07 * k * (1 + .3 * math.sin(t * 9))
        T.color({.25, 0, .02}, a)
        local x0, y0, x1, y1 = T.X0, T.Y0, T.X1, T.Y1
        g.rectangle("fill", x0, y0, x1 - x0, m); g.rectangle("fill", x0, y1 - m, x1 - x0, m)
        g.rectangle("fill", x0, y0 + m, m, y1 - y0 - 2 * m); g.rectangle("fill", x1 - m, y0 + m, m, y1 - y0 - 2 * m)
    end
    T.color({1, 1, 1}, 1)
end

function X.flashScreen(fx, color, a)
    fx.flash = a or .35
    fx.flashColor = color or {1,1,1}
end

function X.update(fx, dt)
    for i = #fx.parts, 1, -1 do
        local p = fx.parts[i]
        p.t = p.t + dt
        if p.t >= p.life then table.remove(fx.parts, i)
        else
            p.vx = p.vx * math.max(0, 1 - p.drag * dt)
            p.vy = p.vy * math.max(0, 1 - p.drag * dt) + p.grav * dt
            p.x = p.x + p.vx * dt
            p.y = p.y + p.vy * dt
        end
    end
    for i = #fx.floats, 1, -1 do
        local f = fx.floats[i]
        f.t = f.t + dt
        if f.t >= f.life then table.remove(fx.floats, i) end
    end
    for i = #fx.rings, 1, -1 do
        local r = fx.rings[i]
        r.t = r.t + dt
        if r.t >= r.life then table.remove(fx.rings, i) end
    end
    for i = #fx.bolts, 1, -1 do
        local b = fx.bolts[i]
        b.t = b.t + dt
        local k = math.min(1, b.t / b.dur)
        local x, y = X.boltPos(b, k)
        if fx.app.data.options.particles then
            for _ = 1, b.big and 4 or 2 do
                fx.parts[#fx.parts+1] = {x=x + rnd(-4, 4), y=y + rnd(-4, 4), vx=rnd(-30, 30), vy=rnd(-30, 30),
                    life=rnd(.25, .5), t=0, size=rnd(3, b.big and 9 or 6), c=b.c, drag=3, grav=0}
            end
        end
        if b.t >= b.dur then
            X.burst(fx, b.x2, b.y2, b.c, b.big and 34 or 18, b.big and 300 or 200, .6, b.big and 7 or 5)
            X.ring(fx, b.x2, b.y2, b.big and 90 or 55, b.c, .4)
            table.remove(fx.bolts, i)
        end
    end
    for i = #fx.banners, 1, -1 do
        local b = fx.banners[i]
        b.t = b.t + dt
        if b.t >= b.dur then table.remove(fx.banners, i) end
    end
    fx.shake = math.max(0, fx.shake - dt * 40)
    fx.flash = math.max(0, fx.flash - dt * 1.6)
end

function X.boltPos(b, k)
    local e = k * k * (3 - 2 * k)
    local mx, my = (b.x1 + b.x2) / 2, (b.y1 + b.y2) / 2
    local dx, dy = b.x2 - b.x1, b.y2 - b.y1
    local len = math.sqrt(dx*dx + dy*dy) + .001
    local nx, ny = -dy / len, dx / len
    local cx, cy = mx + nx * b.bend, my + ny * b.bend
    local u = 1 - e
    return u*u*b.x1 + 2*u*e*cx + e*e*b.x2, u*u*b.y1 + 2*u*e*cy + e*e*b.y2
end

function X.offset(fx)
    if fx.shake <= 0 then return 0, 0 end
    local t = fx.app.t
    return math.sin(t * 91) * fx.shake * .6, math.cos(t * 77) * fx.shake * .6
end

-- Anillo hecho de píxeles cuadrados (nada de círculos lisos).
local function pixelRing(cx, cy, r, th, P)
    P = P or 3
    cx, cy = math.floor(cx / P) * P, math.floor(cy / P) * P
    local steps = math.max(16, math.floor(2 * math.pi * r / P))
    for st = 0, steps - 1 do
        local an = st / steps * math.pi * 2
        local c, s2 = math.cos(an), math.sin(an)
        for tt = 0, th - 1, P do
            g.rectangle("fill", math.floor((cx + c * (r - tt)) / P) * P, math.floor((cy + s2 * (r - tt)) / P) * P, P, P)
        end
    end
end
X.pixelRing = pixelRing

function X.draw(fx)
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    for _, p in ipairs(fx.parts) do
        local k = 1 - p.t / p.life
        T.color(p.c, k)
        -- partículas cuadradas en la rejilla de píxeles
        local sz = math.max(2, math.floor(p.size * (.4 + k * .6) / 2) * 2)
        g.rectangle("fill", math.floor(p.x / 2) * 2 - sz / 2, math.floor(p.y / 2) * 2 - sz / 2, sz, sz)
    end
    for _, b in ipairs(fx.bolts) do
        local k = math.min(1, b.t / b.dur)
        local x, y = X.boltPos(b, k)
        T.glow(x, y, b.big and 70 or 44, b.c, .9)
        T.glow(x, y, b.big and 26 or 16, {1,1,1}, .9)
    end
    for _, r in ipairs(fx.rings) do
        local k = r.t / r.life
        T.color(r.c, (1 - k) * .9)
        pixelRing(r.x, r.y, r.r * (.3 + k * .9), math.max(3, math.floor((4 * (1 - k) + 2) / 3) * 3), 3)
    end
    g.setLineWidth(1)
    g.setBlendMode(mode)
    for _, f in ipairs(fx.floats) do
        local k = f.t / f.life
        local pop = k < .15 and (k / .15) * 1.25 or (k < .25 and 1.25 - (k - .15) / .1 * .25 or 1)
        local a = k > .7 and (1 - k) / .3 or 1
        local size = f.size * pop
        local y = f.y - f.rise * (1 - (1 - k) ^ 2)
        local font = T.font(f.font, size)
        local w = font:getWidth(f.text)
        T.text(f.text, f.x - w/2 + 2, y - size/2 + 3, f.font, size, {0,0,0}, nil, nil, a * .7)
        T.text(f.text, f.x - w/2, y - size/2, f.font, size, f.c, nil, nil, a)
    end
end

function X.drawBanners(fx)
    for _, b in ipairs(fx.banners) do
        local k = b.t / b.dur
        local inK = math.min(1, b.t / .18)
        local outK = k > .78 and (1 - k) / .22 or 1
        local a = math.min(inK, outK)
        local y = 300
        local h = 92 * (0.6 + .4 * inK)
        T.rrect(T.X0, y - h/2, T.X1 - T.X0, h, 0, {.03,.02,.05}, .78 * a)
        T.color(b.c, .9 * a)
        g.rectangle("fill", T.X0, y - h/2, T.X1 - T.X0, 2)
        g.rectangle("fill", T.X0, y + h/2 - 2, T.X1 - T.X0, 2)
        T.glow(T.W/2, y, 260, b.c, .25 * a)
        local slide = (1 - inK) * 120
        T.shadowText(b.text, slide, y - (b.sub and 38 or 28), "display", 50, b.c, T.W, "center", a)
        if b.sub then T.text(b.sub, -slide, y + 16, "ui", 19, T.paper, T.W, "center", a) end
    end
    if fx.flash > 0 then
        T.fill(fx.flashColor, fx.flash)
    end
end

return X
