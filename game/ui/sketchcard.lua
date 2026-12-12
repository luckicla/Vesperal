-- Sketch (BlackCard, Impresión): la carta entera es de papel dibujado a lápiz, con «líneas que hierven» (cada 1/8 s el trazo
-- tiembla un poco), letra a mano (fonts/mano.ttf, Comic Relief), líneas de libreta detrás del texto y parallax con el ratón.
--   * En blanco (s4_sketch): coste 3, ataque «-», vida 1, hueco del señor del monóculo (arte pendiente de ChatGPT).
--   * Copiada (opts.sketch = true, id = la carta copiada): su nombre, coste, palabras clave y texto escritos a mano, y su
--     ilustración (o su Full Art) pasada a lápiz con un shader. Ataque y vida reales (V.liveStats en la mesa).
--   * opts.sketchAnim = 0..1: animación de copiar (la ilustración se va dibujando de arriba abajo; con Full Art, la carta se
--     arruga en una bola y se vuelve a abrir). La lanza scenes/combat.lua con el aviso «sketch_copy» de logic/fight.lua.
-- Arte opcional (art/blackcard/s4_sketch/): papel.png (fondo de papel). Cuando lleguen las piezas de ChatGPT (personaje,
-- marco, gemas...) se enganchan aquí; mientras, lo que falta se dibuja con trazos de lápiz.
local T = require("ui.theme")
local C = require("data.cards")
local g = love.graphics

local S = {}
local CW, CH = 300, 420
local DIR = "art/blackcard/s4_sketch/"
local GRAPH = {.22, .22, .25}
local INK = {.13, .13, .16}

-- ruido determinista: mismo valor para (i, fotograma de boil)
local function hash(i, k)
    local x = math.sin(i * 12.9898 + k * 78.233) * 43758.5453
    return (x - math.floor(x)) * 2 - 1
end
local function boilFrame() return math.floor(love.timer.getTime() * 8) % 3 end

local pencilSh
local function pencilShader()
    if pencilSh == nil then
        local ok, sh = pcall(g.newShader, [[
            extern number boil;
            float lum(vec4 p) { return dot(p.rgb, vec3(.3, .59, .11)); }
            vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
                vec2 j = vec2(sin(boil * 7.1), cos(boil * 5.3)) * .0012;
                vec2 u = uv + j;
                float o = .0016;
                vec4 p = Texel(tex, u);
                float l = lum(p);
                float gx = lum(Texel(tex, u + vec2(o, 0.))) - lum(Texel(tex, u - vec2(o, 0.)));
                float gy = lum(Texel(tex, u + vec2(0., o))) - lum(Texel(tex, u - vec2(0., o)));
                float e = clamp(length(vec2(gx, gy)) * 4.0, 0., 1.);
                float v = .55 + .45 * pow(l, .6);
                // rayado diagonal en las zonas oscuras (en píxeles de pantalla: no se pixela)
                float h1 = step(.72, fract((sc.x + sc.y) / 5.0));
                float h2 = step(.80, fract((sc.x - sc.y) / 6.0));
                v -= h1 * clamp((.6 - l) * 1.2, 0., .35) + h2 * clamp((.35 - l) * 1.4, 0., .3);
                v *= 1. - e * .8;
                return vec4(vec3(v) * vec3(.97, .96, .94), p.a * .92) * color;
            }]])
        pencilSh = ok and sh or false
    end
    return pencilSh
end
S.shader = pencilShader

-- línea a lápiz que tiembla: puntos {x1,y1,x2,y2,...}
local function wline(pts, seed, amp, width, col, a)
    local q, k = {}, boilFrame()
    for i = 1, #pts, 2 do
        q[i] = pts[i] + hash(seed + i, k) * amp
        q[i + 1] = pts[i + 1] + hash(seed + i + 1, k + 3) * amp
    end
    T.color(col or GRAPH, a)
    g.setLineWidth(width or 1.6)
    g.setLineJoin("bevel")
    g.line(q)
end
local function wrect(x0, y0, x1, y1, seed, amp, width, col, a, double)
    for pass = 0, (double and 1 or 0) do
        local pts, n = {}, 6
        for i = 0, n do pts[#pts + 1] = x0 + (x1 - x0) * i / n; pts[#pts + 1] = y0 end
        for i = 1, n do pts[#pts + 1] = x1; pts[#pts + 1] = y0 + (y1 - y0) * i / n end
        for i = 1, n do pts[#pts + 1] = x1 - (x1 - x0) * i / n; pts[#pts + 1] = y1 end
        for i = 1, n do pts[#pts + 1] = x0; pts[#pts + 1] = y1 - (y1 - y0) * i / n end
        wline(pts, seed + pass * 97, amp + pass * .8, width, col, a)
    end
end

-- texto a mano: letra a letra, cada una con un pequeño temblor de boil. kind = "hand" | "handB"; s = escala de la carta.
local function htext(str, x, y, kind, size, col, a, s, maxw, align, seed)
    str = require("idioma").tr(str)
    local f0 = T.font(kind, size)
    local k = math.max(.2, s * (T.screenScale or 1))
    local fk = T.font(kind, size * k)
    local w = f0:getWidth(str)
    if maxw and align == "center" then x = x + (maxw - w) / 2 end
    g.setFont(fk)
    T.color(col or INK, a)
    local bf = boilFrame()
    local i = 0
    for ch in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        i = i + 1
        if ch ~= " " then
            g.print(ch, x + hash(seed + i, bf) * .35, y + hash(seed + i * 3, bf) * .55, hash(seed + i * 7, bf) * .025, 1 / k, 1 / k)
        end
        x = x + f0:getWidth(ch)
    end
end
local function wrapLines(str, kind, size, maxw)
    local f0 = T.font(kind, size)
    local lines, cur = {}, ""
    for word in str:gmatch("%S+") do
        local t = cur == "" and word or (cur .. " " .. word)
        if f0:getWidth(t) > maxw and cur ~= "" then lines[#lines + 1] = cur; cur = word else cur = t end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    return lines
end

-- gema / insignia a lápiz con rayado de color y número
local function gem(cx, cy, r, col, num, s, seed, a)
    local bf = boilFrame()
    T.color({.93, .93, .94}, .9 * a)
    g.circle("fill", cx, cy, r * .98, 20)
    g.setLineWidth(1.4)
    T.color(col, .55 * a)
    for i = -6, 6 do
        local yy = cy + i * r / 6.5
        local half = math.sqrt(math.max(0, r * r - (yy - cy) ^ 2)) * .85
        if half > 1 then g.line(cx - half + hash(seed + i, bf) * 1.2, yy + hash(seed - i, bf), cx + half + hash(seed + i * 2, bf) * 1.2, yy + hash(seed + i * 5, bf)) end
    end
    local pts = {}
    for i = 0, 9 do
        local an = i / 9 * math.pi * 2
        local rr = r * (1 + hash(seed + i * 11, bf) * .06)
        pts[#pts + 1] = cx + math.cos(an) * rr; pts[#pts + 1] = cy + math.sin(an) * rr
    end
    wline(pts, seed + 500, .6, 2.4, GRAPH, a)
    local f0 = T.font("handB", 26)
    htext(num, cx - f0:getWidth(num) / 2, cy - f0:getHeight() / 2 - 1, "handB", 26, INK, a, s, nil, nil, seed + 900)
end

-- ilustración pasada a lápiz, recortada a la ventana (rx, ry, rw, rh); reveal 0..1 = cuánto está dibujado (de arriba abajo)
local function pencilArt(id, rx, ry, rw, rh, a, reveal, full)
    local V = require("ui.cardview")
    local sh = pencilShader()
    local sx, sy, sw, shh = g.getScissor()
    if reveal < 1 then
        -- recorte en coordenadas de pantalla: se calcula con la transformación actual
        local x1, y1 = g.transformPoint(rx, ry)
        local x2, y2 = g.transformPoint(rx + rw, ry + rh * reveal)
        g.intersectScissor(math.min(x1, x2), math.min(y1, y2), math.abs(x2 - x1) + 1, math.abs(y2 - y1) + 1)
    end
    if sh then g.setShader(sh); sh:send("boil", boilFrame()) end
    if full and T.image("art/fullart/" .. id .. ".png") then
        local img = T.image("art/fullart/" .. id .. ".png")
        V.smooth(img)
        local iw, ih = img:getDimensions()
        local sc = math.max(rw / iw, rh / ih)
        local qk = id .. ":" .. math.floor(rw) .. "x" .. math.floor(rh)
        S.quads = S.quads or {}
        local q = S.quads[qk]
        if not q then q = g.newQuad((iw - rw / sc) / 2, (ih - rh / sc) / 2, rw / sc, rh / sc, iw, ih); S.quads[qk] = q end
        T.color({1, 1, 1}, a)
        g.draw(img, q, rx, ry, 0, sc, sc)
    else
        V.art(id, rx, ry, rw, rh, .45, a)
    end
    if sh then g.setShader() end
    if sx then g.setScissor(sx, sy, sw, shh) else g.setScissor() end
    if reveal < 1 then   -- el lápiz que va dibujando
        local yy = ry + rh * reveal
        wline({rx, yy, rx + rw * .25, yy + 2, rx + rw * .5, yy - 1, rx + rw * .75, yy + 2, rx + rw, yy}, 77, 1.4, 2.6, INK, a)
    end
end

local function kwLine(id)
    local cd = C.byId[id]
    local names = {}
    for _, k in ipairs(C.keywordOrder or {}) do
        if cd.kw and cd.kw[k] and C.keywords[k] then names[#names + 1] = C.keywords[k].name end
    end
    return table.concat(names, " · ")
end

-- Dibuja la carta de papel centrada en (x, y) con ancho w (mismo contrato que V.card).
function S.card(id, up, x, y, w, o)
    o = o or {}
    local cd = C.byId[id]
    if not cd then return end
    local blank = id == "s4_sketch" and not o.sketch
    local s = w / CW
    local a = (o.alpha or 1) * (T.gAlpha or 1)
    local dim = o.dimK or (o.dim and .55 or 1)
    if o.gray then dim = dim * .8 end
    local anim = o.sketchAnim
    local full = (not blank) and C.isFull and C.isFull[id] and o.sketchFull ~= false and T.image("art/fullart/" .. id .. ".png") and true or false
    -- arrugarse (Full Art): 0..1 de la animación -> escala y giro
    local crumple, reveal = 0, 1
    if anim and anim < 1 then
        if full then crumple = anim < .5 and (anim / .5) or (1 - (anim - .5) / .5)
        else reveal = math.max(0, math.min(1, (anim - .45) / .55)) end
    end
    local cs = 1 - crumple * .8
    -- parallax con el ratón (en unidades de carta)
    local app = rawget(_G, "VESPERAL")
    local px, py = 0, 0
    if app and app.mx and not o.board then
        px = math.max(-1, math.min(1, (app.mx - x) / (w * 1.5)))
        py = math.max(-1, math.min(1, (app.my - y) / (w * 2)))
    elseif app and app.mx then
        px = math.max(-1, math.min(1, (app.mx - x) / 600)) * .6
        py = math.max(-1, math.min(1, (app.my - y) / 400)) * .6
    end
    local ox = function(d) return -px * d, -py * d end
    g.push()
    g.translate(x, y)
    g.rotate((o.rot or 0) + crumple * 4.2)
    g.scale(s * cs, s * cs)
    g.translate(-CW / 2, -CH / 2)
    local fac = dim
    local col = function(c) return {c[1] * fac, c[2] * fac, c[3] * fac} end
    -- sombra
    T.rrect(6, 10, CW, CH, 16, {0, 0, 0}, .35 * a)
    -- papel (con bola: elipse)
    local paper = T.image(DIR .. "papel.png")
    if crumple > .55 then
        T.color(col({.88, .88, .9}), a)
        g.ellipse("fill", CW / 2, CH / 2, CW * .5, CH * .42, 24)
        for i = 1, 9 do wline({CW / 2 + hash(i, 1) * 90, CH / 2 + hash(i, 2) * 110, CW / 2 + hash(i, 3) * 120, CH / 2 + hash(i, 4) * 120}, i * 13, 2, 2, GRAPH, a * .7) end
        g.pop()
        return
    end
    if paper then
        require("ui.cardview").smooth(paper)
        T.color(col({1, 1, 1}), a)
        g.draw(paper, 0, 0, 0, CW / paper:getWidth(), CH / paper:getHeight())
    else
        T.rrect(0, 0, CW, CH, 14, col({.9, .9, .92}), a)
    end
    -- arrugas al volver a abrirse
    if crumple > 0 then
        for i = 1, 14 do wline({hash(i, 5) * CW * .5 + CW / 2, hash(i, 6) * CH * .5 + CH / 2, hash(i, 7) * CW * .5 + CW / 2, hash(i, 8) * CH * .5 + CH / 2}, i * 7, 1, 1.2, {.5, .5, .55}, a * crumple) end
    end
    local seed = (o.sparkSeed or 0) * 100 + #id * 7
    if full then
        -- Full Art a lápiz: ocupa toda la carta
        local fx1, fy1 = ox(3)
        pencilArt(id, 8 + fx1, 8 + fy1, CW - 16, CH - 16, a * fac, 1, true)
        wrect(8, 8, CW - 8, CH - 8, seed + 1, 1.2, 2, GRAPH, a, true)
        local nx, ny = ox(6)
        T.rrect(56 + nx, 14 + ny, CW - 70, 32, 8, {.95, .95, .95}, .78 * a)
        htext(cd.name, 60 + nx, 17 + ny, "handB", 20, INK, a, s * cs, CW - 78, "center", seed + 11)
    else
        -- capa 1: líneas de libreta (caja de texto)
        local lx, ly = ox(1.2)
        for i = 0, 5 do
            local yy = 296 + i * 19 + ly
            wline({18 + lx, yy, 100 + lx, yy + .6, 190 + lx, yy - .5, CW - 18 + lx, yy + .3}, seed + 40 + i * 9, .9, 1, {.55, .64, .8}, a * .8)
        end
        wline({44 + lx, 288 + ly, 45 + lx, 350 + ly, 44 + lx, 410 + ly}, seed + 120, .7, 1, {.85, .45, .45}, a * .8)
        -- capa 2: ventana de la ilustración
        local ax, ay = ox(2.4)
        if blank then
            -- hueco del señor del monóculo (arte pendiente): óvalo discontinuo
            local ill = T.image("art/ilustraciones/s4_sketch.png")
            if ill then
                pencilArt("s4_sketch", 16 + ax, 52 + ay, 268, 201, a * fac, 1, false)
            else
                local bf = boilFrame()
                g.setLineWidth(1.6)
                T.color(GRAPH, a * .6)
                for i = 0, 13 do
                    local a0 = i / 14 * math.pi * 2 + hash(i, bf) * .03
                    g.arc("line", "open", 150 + ax, 150 + ay, 74, a0, a0 + .24, 4)
                end
                htext("?", 141 + ax, 120 + ay, "handB", 46, GRAPH, a * .7, s * cs, nil, nil, seed + 5)
            end
        else
            pencilArt(id, 16 + ax, 52 + ay, 268, 201, a * fac, reveal, false)
        end
        wrect(16 + ax, 52 + ay, 284 + ax, 253 + ay, seed + 2, 1.1, 1.8, GRAPH, a, false)
        -- capa 3: marco, nombre, tipo y texto
        local fx, fy = ox(3.6)
        wrect(6 + fx, 6 + fy, CW - 6 + fx, CH - 6 + fy, seed + 3, 1.3, 2, GRAPH, a, true)
        wrect(58 + fx, 14 + fy, CW - 14 + fx, 46 + fy, seed + 4, .9, 1.4, GRAPH, a, false)
        local nm = blank and "Sketch" or cd.name
        local nsize = #nm > 16 and 17 or 22
        htext(nm, 60 + fx, 17 + fy + (22 - nsize) * .5, "handB", nsize, INK, a, s * cs, CW - 76, "center", seed + 6)
        wrect(16 + fx, 258 + fy, CW - 16 + fx, 280 + fy, seed + 7, .7, 1.2, GRAPH, a, false)
        htext(blank and "Criatura de papel" or "Copia de papel", 24 + fx, 260 + fy, "hand", 13, {.35, .35, .4}, a, s * cs, nil, nil, seed + 8)
        local kws = blank and "Impresión" or kwLine(id)
        local body = blank and "Copia la criatura de enfrente con todo, con 1 de vida y Prisa, y ataca al momento." or (cd.text or "")
        local yy = 289 + fy
        if kws ~= "" then
            for _, ln in ipairs(wrapLines(kws, "handB", 15, 220)) do htext(ln, 52 + fx, yy, "handB", 15, {.55, .12, .12}, a, s * cs, 220, "center", seed + 20); yy = yy + 19 end
        end
        for _, ln in ipairs(wrapLines(body, "hand", 13.5, 214)) do
            if yy > 372 then break end
            htext(ln, 55 + fx, yy, "hand", 13.5, INK, a, s * cs, 214, "center", seed + 30 + yy)
            yy = yy + 19
        end
    end
    -- capa 4: gemas (coste, ataque, vida)
    local gx, gy = ox(5)
    local live = require("ui.cardview").liveStats
    local cost = blank and 3 or (C.cost and C.cost(id, up) or cd.cost)
    local atk, hp
    if blank then atk = "-" else atk = tostring(live and live.atk or (C.stats(id, up))) end
    hp = tostring(live and live.hp or 1)
    gem(30 + gx, 30 + gy, 21, {.3, .45, .9}, tostring(cost), s * cs, seed + 300, a)
    gem(34 + gx, CH - 34 + gy, 23, {.85, .3, .3}, atk, s * cs, seed + 400, a)
    gem(CW - 34 + gx, CH - 34 + gy, 23, {.3, .7, .4}, hp, s * cs, seed + 600, a)
    -- selección / halo (objetivos)
    if o.outline then
        wrect(-4, -4, CW + 4, CH + 4, seed + 7, 1.5, 4, o.outline, (o.outlineAlpha or 1) * a, false)
    elseif o.glow then
        wrect(-3, -3, CW + 3, CH + 3, seed + 8, 1.5, 3, o.glow, (o.glowPulse or 1) * .8 * a, false)
    end
    g.pop()
    T.color({1, 1, 1})
    g.setLineWidth(1)
end

-- ¿La pinta este módulo? (Sketch en blanco, o una copia de papel)
function S.handles(id, o)
    if not id or (o and (o.back or (o.flip or 1) < 0)) then return false end
    return id == "s4_sketch" or (o and o.sketch) or false
end

return S
