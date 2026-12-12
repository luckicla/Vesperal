-- Sketch (BlackCard, Impresión): la carta entera es de papel dibujado a lápiz, con «líneas que hierven» (cada 1/8 s el trazo
-- tiembla un poco), letra a mano (fonts/mano.ttf, Comic Relief), líneas de libreta detrás del texto y parallax con el ratón.
--   * En blanco (s4_sketch): coste 3, ataque «-», vida 1, hueco del señor del monóculo (arte pendiente de ChatGPT).
--   * Copiada (opts.sketch = true, id = la carta copiada): su nombre, coste, palabras clave y texto escritos a mano, y su
--     ilustración (o su Full Art) pasada a lápiz con un shader. Ataque y vida reales (V.liveStats en la mesa).
--   * opts.sketchAnim = 0..1: animación de copiar (la ilustración se va dibujando de arriba abajo; con Full Art, la carta se
--     arruga en una bola y se vuelve a abrir). La lanza scenes/combat.lua con el aviso «sketch_copy» de logic/fight.lua.
-- Arte (art/blackcard/s4_sketch/, de ChatGPT): carta/ (papel, marco_1..3, gemas, escudos, sello), personaje/ (el stickman:
-- neutro, mira, lanza, dibuja, orgulloso, sorprendido; 3 fotogramas), ilustracion/ (capas con parallax), lupa/ (lupa, orbe,
-- estela, chispas) y efectos/ (bola_1..5 para arrugarse, arrugas_full, rayado_lapiz). Lo que falte se dibuja con trazos.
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
    -- parece DIBUJADA a lápiz: grafito (algo más claro que la tinta), doble trazo desplazado, y cada letra con su tamaño,
    -- su giro y su temblor, que cambian con el boil
    local c0 = col or INK
    local gc = {c0[1] * .75 + .3 * .25, c0[2] * .75 + .3 * .25, c0[3] * .75 + .32 * .25}
    local bf = boilFrame()
    local fh = f0:getHeight()
    local i = 0
    for ch in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        i = i + 1
        local cw = f0:getWidth(ch)
        if ch ~= " " then
            local sc = (1 + hash(seed + i * 5, bf) * .07) / k
            local rot = hash(seed + i * 7, bf) * .07
            local px, py = x + cw / 2 + hash(seed + i, bf) * .4, y + fh / 2 + hash(seed + i * 3, bf) * .7
            T.color(gc, (a or 1) * .45)
            g.print(ch, px + hash(seed + i * 11, bf) * .7, py + hash(seed + i * 13, bf) * .7, rot - .02, sc, sc, cw * k / 2, fh * k / 2)
            T.color(gc, (a or 1) * .95)
            g.print(ch, px, py, rot, sc, sc, cw * k / 2, fh * k / 2)
        end
        x = x + cw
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
        if x1 and y1 and x2 and y2 then
            g.intersectScissor(math.min(x1, x2), math.min(y1, y2), math.abs(x2 - x1) + 1, math.abs(y2 - y1) + 1)
        end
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
    -- rayado de lápiz encima (efectos/rayado_lapiz.png, en mosaico)
    local ray = S.img and S.img("efectos/rayado_lapiz")
    if ray then
        ray:setWrap("repeat", "repeat")
        S.rq = S.rq or {}
        local qk = math.floor(rw) .. "x" .. math.floor(rh)
        local rq = S.rq[qk]
        if not rq then rq = g.newQuad(0, 0, rw * 2.5, rh * 2.5, ray:getWidth(), ray:getHeight()); S.rq[qk] = rq end
        T.color({1, 1, 1}, a * .55)
        g.draw(ray, rq, rx, ry, 0, .4, .4)
    end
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

-- imagen de las piezas de ChatGPT (art/blackcard/s4_sketch/<carpeta>/<nombre>.png), suavizada al reducir
local imgs = {}
local function im(name)
    local v = imgs[name]
    if v == nil then
        v = T.image(DIR .. name .. ".png") or false
        if v then require("ui.cardview").smooth(v) end
        imgs[name] = v
    end
    return v or nil
end
S.img = im
-- dibuja una imagen ocupando el rectángulo (x, y, w, h)
local function put(i, x, y, w, h, a, c)
    if not i then return false end
    T.color(c or {1, 1, 1}, a)
    g.draw(i, x, y, 0, w / i:getWidth(), h / i:getHeight())
    return true
end
-- dibuja una imagen centrada en (cx, cy) con lado mayor = size
local function putC(i, cx, cy, size, a, rot)
    if not i then return false end
    local iw, ih = i:getDimensions()
    local sc = size / math.max(iw, ih)
    T.color({1, 1, 1}, a)
    g.draw(i, cx, cy, rot or 0, sc, sc, iw / 2, ih / 2)
    return true
end
-- malla con forma de carta (rectángulo de esquinas redondeadas) para pintar el papel sin stencil
function S.roundMesh(w, h, r)
    local v = {{w / 2, h / 2, .5, .5}}
    local function add(x, y) v[#v + 1] = {x, y, x / w, y / h} end
    local corners = {{w - r, r, -math.pi / 2}, {w - r, h - r, 0}, {r, h - r, math.pi / 2}, {r, r, math.pi}}
    for _, c in ipairs(corners) do
        for i = 0, 6 do
            local an = c[3] + i / 6 * math.pi / 2
            add(c[1] + math.cos(an) * r, c[2] + math.sin(an) * r)
        end
    end
    v[#v + 1] = {v[2][1], v[2][2], v[2][3], v[2][4]}
    return g.newMesh(v, "fan", "static")
end
-- zonas del marco (marco_N.png, 1200x1680 = carta x4)
local ART = {x = 10, y = 48, w = 278, h = 211}

-- pose del señor (stickman): neutro / mira / lanza / dibuja / orgulloso / sorprendido; 3 fotogramas de boil
local function stickman(state, x, y, w, h, a)
    local bf = boilFrame() + 1
    return put(im("personaje/sketch_" .. state .. "_" .. bf) or im("personaje/sketch_neutro_" .. bf), x, y, w, h, a)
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
    -- animación de copiar: con Full Art la hoja se arruga (bola_1..5) y se reabre; si no, se va dibujando la copia
    local crumple, reveal = 0, 1
    if anim and anim < 1 then
        if full then crumple = anim < .5 and (anim / .5) or (1 - (anim - .5) / .5)
        else reveal = math.max(0, math.min(1, (anim - .45) / .55)) end
    end
    -- parallax con el ratón
    local app = rawget(_G, "VESPERAL")
    local px, py = 0, 0
    if app and app.mx then
        local kx, ky = o.board and 600 or w * 1.5, o.board and 400 or w * 2
        px = math.max(-1, math.min(1, (app.mx - x) / kx)) * (o.board and .6 or 1)
        py = math.max(-1, math.min(1, (app.my - y) / ky)) * (o.board and .6 or 1)
    end
    local function ox(d) return -px * d, -py * d end
    local function still() return 0, 0 end   -- marco, texto, gemas y libreta: quietos (solo tiemblan)
    local fac = dim
    local tint = {fac, fac, fac}
    g.push()
    g.translate(x, y)
    g.rotate(o.rot or 0)
    g.scale(s, s)
    g.translate(-CW / 2, -CH / 2)
    -- arrugándose: la hoja hecha bola (5 fotogramas) en lugar de la carta
    if crumple > .12 then
        local fr = math.max(1, math.min(5, math.ceil((crumple - .12) / .88 * 5)))
        if not put(im("efectos/bola_" .. fr), 0, 0, CW, CH, a, tint) then
            T.color(tint, a); g.ellipse("fill", CW / 2, CH / 2, CW * (1 - crumple * .7) * .5, CH * (1 - crumple * .7) * .42, 24)
        end
        g.pop(); T.color({1, 1, 1})
        return
    end
    -- sombra y marco exterior igual que el de las demás cartas (BlackCard: negro, como Milo); el papel va dentro
    T.rrect(6, 10, CW, CH, 20, {0, 0, 0}, .35 * a)
    T.rrect(0, 0, CW, CH, 20, {.03, .02, .04}, a)
    T.rrect(3, 3, CW - 6, CH - 6, 18, {.02, .015, .03}, a)
    g.push()
    local IN = 8
    g.translate(IN, IN)
    g.scale((CW - 2 * IN) / CW, (CH - 2 * IN) / CH)
    local paper = im("carta/papel_carta")
    if paper then
        S.mesh = S.mesh or S.roundMesh(CW, CH, 14)
        S.mesh:setTexture(paper)
        T.color(tint, a)
        g.draw(S.mesh, 0, 0)
    else
        T.rrect(0, 0, CW, CH, 14, {.9 * fac, .9 * fac, .92 * fac}, a)
    end
    local seed = (o.sparkSeed or 0) * 100 + #id * 7
    local bf = boilFrame() + 1
    if full then
        -- Full Art a lápiz en toda la carta, con las arrugas de haberse arrugado
        local fx1, fy1 = still()
        -- a sangre en toda la carta, como las Full Art de verdad (sin marco ni nombre: solo las gemas encima)
        pencilArt(id, 3 + fx1, 3 + fy1, CW - 6, CH - 6, a * fac, 1, true)
        put(im("efectos/arrugas_full"), 0, 0, CW, CH, a * .8)
    else
        -- capa 1: líneas de libreta (caja de texto)
        local lx, ly = still()
        for i = 0, 5 do
            local yy = 300 + i * 18 + ly
            wline({16 + lx, yy, 100 + lx, yy + .6, 190 + lx, yy - .5, CW - 16 + lx, yy + .3}, seed + 40 + i * 9, .9, 1, {.55, .64, .8}, a * .8)
        end
        wline({42 + lx, 292 + ly, 43 + lx, 350 + ly, 42 + lx, 406 + ly}, seed + 120, .7, 1, {.85, .45, .45}, a * .8)
        -- capa 2: ilustración en capas con parallax (fondo, garabatos, señor, mesa, delante)
        local G = 1.05   -- un poco más grandes que la ventana: el parallax no deja huecos
        local gw, gh = ART.w * G, ART.h * G
        local gx0, gy0 = ART.x - (gw - ART.w) / 2, ART.y - (gh - ART.h) / 2
        local function layer(name, d, al)
            local dx, dy = ox(d)
            return put(im("ilustracion/" .. name), gx0 + dx, gy0 + dy, gw, gh, (al or 1) * a, tint)
        end
        -- recorte a la ventana (caja de pantalla de sus 4 esquinas: con la carta girada asoma un pelín, nada grave)
        local osx, osy, osw, osh = g.getScissor()
        do
            local minx, miny, maxx, maxy
            for _, pt in ipairs({{ART.x, ART.y}, {ART.x + ART.w, ART.y}, {ART.x, ART.y + ART.h}, {ART.x + ART.w, ART.y + ART.h}}) do
                local qx, qy = g.transformPoint(pt[1], pt[2])
                if qx and qy then
                    minx = math.min(minx or qx, qx); maxx = math.max(maxx or qx, qx)
                    miny = math.min(miny or qy, qy); maxy = math.max(maxy or qy, qy)
                end
            end
            if minx then g.intersectScissor(minx, miny, maxx - minx + 1, maxy - miny + 1) end
        end
        layer("capa_fondo", .6)
        layer("capa_garabatos", 1.6)
        local sx, sy = ox(2.8)
        if blank then
            local pose = o.sketchPose or (o.hover and "mira") or "neutro"
            stickman(pose, gx0 + sx, gy0 + sy, gw, gh, a)
        else
            -- la copia, dibujada a lápiz en el marco del boceto
            pencilArt(id, ART.x + 26 + sx, ART.y + 20 + sy, ART.w - 52, ART.h - 40, a * fac, reveal, false)
            if reveal < 1 then
                -- mientras dibuja: el señor, pequeño, dibujando en una esquina
                stickman("dibuja", gx0 + gw * .52 + sx, gy0 + gh * .42 + sy, gw * .5, gh * .5, a)
            end
        end
        layer("capa_mesa", 3.8)
        layer("capa_delante", 5.2)
        if osx then g.setScissor(osx, osy, osw, osh) else g.setScissor() end
        -- capa 3: marco a lápiz (3 fotogramas), nombre, tipo y texto
        local fx, fy = still()
        if not put(im("carta/marco_" .. bf), fx, fy, CW, CH, a) then wrect(6 + fx, 6 + fy, CW - 6 + fx, CH - 6 + fy, seed + 3, 1.3, 2, GRAPH, a, true) end
        local nm = blank and "Sketch" or cd.name
        local nsize = #nm > 16 and 17 or 21
        htext(nm, 56 + fx, 16 + fy + (21 - nsize) * .5, "handB", nsize, INK, a, s, CW - 70, "center", seed + 6)
        htext(blank and "Criatura de papel" or "Copia de papel", 16 + fx, 262 + fy, "hand", 13, {.35, .35, .4}, a, s, nil, nil, seed + 8)
        local kws = blank and "Impresión" or kwLine(id)
        local body = blank and "Copia la criatura de enfrente con todo, con 1 de vida y Prisa, y ataca al momento." or (cd.text or "")
        local yy = 293 + fy
        if blank then putC(im("carta/sello_impresion"), 70 + fx, yy + 10, 26, a) end
        if kws ~= "" then
            for _, ln in ipairs(wrapLines(kws, "handB", 15, 210)) do htext(ln, 50 + fx, yy, "handB", 15, {.55, .12, .12}, a, s, 210, "center", seed + 20); yy = yy + 18 end
        end
        for _, ln in ipairs(wrapLines(body, "hand", 13.5, 208)) do
            if yy > 372 then break end
            htext(ln, 52 + fx, yy, "hand", 13.5, INK, a, s, 208, "center", seed + 30 + yy)
            yy = yy + 18
        end
    end
    -- capa 4: gemas (coste, ataque, vida) con los números escritos a mano encima
    local gx, gy = still()
    local live = require("ui.cardview").liveStats
    local cost = blank and 3 or (C.cost(id, up) or cd.cost)
    local atk = blank and "-" or tostring(live and live.atk or (C.stats(id, up)))
    local hp = tostring(live and live.hp or 1)
    local function badge(name, cx, cy, size, num, col, fallbackCol)
        if putC(im(name), cx, cy, size, a) then
            if num then
                local f0 = T.font("handB", 24)
                local nx, ny = cx - f0:getWidth(num) / 2, cy - f0:getHeight() / 2 - 1
                for _, d in ipairs({{-1.6, 0}, {1.6, 0}, {0, -1.6}, {0, 1.6}}) do   -- borde de papel: se lee encima del dibujo
                    htext(num, nx + d[1], ny + d[2], "handB", 24, {.96, .96, .95}, a, s, nil, nil, seed + cx)
                end
                htext(num, nx, ny, "handB", 24, col or INK, a, s, nil, nil, seed + cx)
            end
        else
            gem(cx, cy, size * .42, fallbackCol, num or "-", s, seed + cx, a)
        end
    end
    badge("carta/gema_mana_" .. bf, 30 + gx, 30 + gy, 50, tostring(cost), INK, {.3, .45, .9})
    if blank then badge("carta/ataque_vacio", 34 + gx, CH - 36 + gy, 54, nil, nil, {.85, .3, .3})
    else badge("carta/ataque_" .. bf, 34 + gx, CH - 36 + gy, 54, atk, INK, {.85, .3, .3}) end
    badge("carta/vida_" .. bf, CW - 34 + gx, CH - 36 + gy, 54, hp, INK, {.3, .7, .4})
    g.pop()   -- (fin del papel, dentro del marco)
    -- filetes del marco, como en las demás cartas BlackCard
    g.setLineWidth(3); T.rrect(4.5, 4.5, CW - 9, CH - 9, 17, {.05, .04, .07}, .95 * a, "line")
    g.setLineWidth(1); T.rrect(8.5, 8.5, CW - 17, CH - 17, 14, {.20, .18, .25}, .7 * a, "line")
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
