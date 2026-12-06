-- Proyección 3D sencilla para cajas y sobres con grosor (2.5D).
local T = require("ui.theme")
local g = love.graphics
local D = {}

local FOCAL = 900

function D.project(px, py, pz, rx, ry, cx, cy)
    local cr, sr = math.cos(ry), math.sin(ry)
    local x = px * cr + pz * sr
    local z = -px * sr + pz * cr
    local cxr, sxr = math.cos(rx), math.sin(rx)
    local y = py * cxr - z * sxr
    z = py * sxr + z * cxr
    local p = FOCAL / (FOCAL + z)
    return cx + x * p, cy + y * p, z
end

-- Aplica la transformación afín que lleva el rectángulo local (0..w, 0..h)
-- a los puntos proyectados TL, TR, BL.
function D.applyQuad(tlx, tly, trx, try, blx, bly, w, h)
    local ax, ay = (trx - tlx) / w, (try - tly) / w
    local bx, by = (blx - tlx) / h, (bly - tly) / h
    local th = math.atan2(ay, ax)
    local sx = math.sqrt(ax * ax + ay * ay)
    local c, s = math.cos(-th), math.sin(-th)
    local bpx, bpy = bx * c - by * s, bx * s + by * c
    local sy = bpy
    if math.abs(sy) < 1e-4 then sy = 1e-4 end
    g.translate(tlx, tly)
    g.rotate(th)
    g.shear(bpx / sy, 0)
    g.scale(sx, sy)
    return math.sqrt(math.abs(sx * sy))
end

local function area(p)
    local a = 0
    for i = 1, #p, 2 do
        local j = (i + 2 - 1) % #p + 1
        a = a + p[i] * p[j + 1] - p[j] * p[i + 1]
    end
    return a / 2
end

-- Caja centrada en (cx,cy): ancho w, alto h, grosor d, giros rx/ry (radianes).
-- front(w,h) dibuja la cara frontal en coordenadas locales. side/top: colores.
-- extra: {back=fn(w,h) para la cara trasera, spine=fn(d,h) para los laterales}

-- Cara con imagen en perspectiva real y algo abombada (sobre de lámina).
-- Usa una malla subdividida: cada vértice se proyecta, así no se ve "estirada en 2D".
local meshes = {}
local GX, GY = 10, 14
function D.imageMesh(img, cx, cy, w, h, z0, rx, ry, bulge, alpha, uv)
    uv = uv or {0, 0, 1, 1}
    local m = meshes[img]
    if not m then
        local verts, map = {}, {}
        for j = 0, GY do for i = 0, GX do verts[#verts+1] = {0, 0, i / GX, j / GY, 1, 1, 1, 1} end end
        for j = 0, GY - 1 do
            for i = 0, GX - 1 do
                local a = j * (GX + 1) + i + 1
                local b, c, d = a + 1, a + GX + 1, a + GX + 2
                for _, v in ipairs({a, b, c, b, d, c}) do map[#map+1] = v end
            end
        end
        m = g.newMesh(verts, "triangles", "stream")
        m:setVertexMap(map)
        m:setTexture(img)
        meshes[img] = m
    end
    local lx, ly, lz = -.35, -.55, -.76
    local cr, sr, cxr, sxr = math.cos(ry), math.sin(ry), math.cos(rx), math.sin(rx)
    local verts = {}
    for j = 0, GY do
        local v = j / GY
        -- los extremos dentados (sellos) quedan planos
        local fv = math.max(0, math.min(1, (math.min(v, 1 - v) - .04) / .12))
        local sv = math.sin(math.pi * v)
        for i = 0, GX do
            local u = i / GX
            local su = math.sin(math.pi * u)
            local b = bulge * (su ^ .7) * (sv ^ .5) * fv
            local px, py, pz = (u - .5) * w, (v - .5) * h, z0 - b
            local sx, sy = D.project(px, py, pz, rx, ry, cx, cy)
            -- normal aproximada a partir de la pendiente del abombado
            local dzdx = -bulge * .7 * math.pi / w * math.cos(math.pi * u) * (sv ^ .5) * fv * (su > 0 and su ^ -.3 or 0)
            local dzdy = -bulge * .5 * math.pi / h * math.cos(math.pi * v) * (su ^ .7) * fv * (sv > 0 and sv ^ -.5 or 0)
            local nx, ny, nz = -dzdx * 40, -dzdy * 40, -1
            -- girar la normal como el sobre
            local x1 = nx * cr + nz * sr
            local z1 = -nx * sr + nz * cr
            local y1 = ny * cxr - z1 * sxr
            z1 = ny * sxr + z1 * cxr
            local len = math.sqrt(x1 * x1 + y1 * y1 + z1 * z1)
            local dot = (x1 * lx + y1 * ly + z1 * lz) / len
            local shade = .62 + .42 * math.max(0, dot)
            local spec = math.max(0, dot) ^ 18 * .35
            local c = math.min(1.15, shade + spec)
            verts[#verts+1] = {sx, sy, uv[1] + u * (uv[3] - uv[1]), uv[2] + v * (uv[4] - uv[2]), c, c, c * .98, alpha}
        end
    end
    m:setVertices(verts)
    g.setColor(1, 1, 1, alpha * T.gAlpha)
    g.draw(m)
end

function D.box(cx, cy, w, h, d, rx, ry, front, side, top, alpha, extra)
    alpha = alpha or 1
    extra = extra or {}
    local hw, hh, hd = w / 2, h / 2, d / 2
    local P = {}
    local corners = {
        {-hw, -hh, -hd}, {hw, -hh, -hd}, {hw, hh, -hd}, {-hw, hh, -hd},  -- frente 1..4
        {-hw, -hh, hd}, {hw, -hh, hd}, {hw, hh, hd}, {-hw, hh, hd},      -- fondo 5..8
    }
    for i, c in ipairs(corners) do
        local x, y = D.project(c[1], c[2], c[3], rx, ry, cx, cy)
        P[i] = {x, y}
    end
    local function poly(ids)
        local t = {}
        for _, i in ipairs(ids) do t[#t+1] = P[i][1]; t[#t+1] = P[i][2] end
        return t
    end
    local tex = D.textures or {}
    local faces = {
        {ids={2, 6, 7, 3}, col=side, shade=.85, img=tex.side, w=d, h=h},   -- derecha
        {ids={5, 1, 4, 8}, col=side, shade=.7, img=tex.side, w=d, h=h},    -- izquierda
        {ids={5, 6, 2, 1}, col=top, shade=1.05, img=tex.top, w=w, h=d},    -- arriba
        {ids={4, 3, 7, 8}, col=side, shade=.55, img=tex.top, w=w, h=d},    -- abajo
    }
    -- con imagen propia (sobres) no se pintan cantos ni fondo: la malla abombada ya da el volumen
    -- y así no asoma un rectángulo por detrás de los bordes dentados
    if extra.noSides then faces = {} end
    for _, f in ipairs(faces) do
        local pts = poly(f.ids)
        if area(pts) > 0 then
            local c = f.col
            T.color({c[1] * f.shade, c[2] * f.shade, c[3] * f.shade}, alpha)
            g.polygon("fill", pts)
            local fn = (f.w == d and f.h == h) and extra.spine or nil
            if f.img or fn then
                local a1, b1, c1 = P[f.ids[1]], P[f.ids[2]], P[f.ids[4]]
                g.push()
                local k = D.applyQuad(a1[1], a1[2], b1[1], b1[2], c1[1], c1[2], f.w, f.h)
                if f.img then
                    local iw, ih = f.img:getDimensions()
                    T.color({f.shade, f.shade, f.shade}, alpha)
                    g.draw(f.img, 0, 0, 0, f.w / iw, f.h / ih)
                end
                if fn then
                    local ol, oa = T.localScale, T.gAlpha
                    T.localScale, T.gAlpha = ol * k, oa * alpha
                    fn(f.w, f.h)
                    T.localScale, T.gAlpha = ol, oa
                end
                g.pop()
            end
            -- canto: líneas finas para dar textura de papel / cartón
            T.color({1, 1, 1}, .10 * alpha)
            g.setLineWidth(1)
            g.polygon("line", pts)
        end
    end
    local bpts = poly({6, 5, 8, 7})
    if area(bpts) > 0 and not extra.noSides then
        local c = side
        T.color({c[1] * .8, c[2] * .8, c[3] * .8}, alpha)
        g.polygon("fill", bpts)
        if extra.back then
            g.push()
            local k = D.applyQuad(P[6][1], P[6][2], P[5][1], P[5][2], P[7][1], P[7][2], w, h)
            local ol, oa = T.localScale, T.gAlpha
            T.localScale, T.gAlpha = ol * k, oa * alpha
            extra.back(w, h)
            T.localScale, T.gAlpha = ol, oa
            g.pop()
        end
    end
    local fpts = poly({1, 2, 3, 4})
    if area(fpts) > 0 and front then
        if extra.frontImg then D.imageMesh(extra.frontImg, cx, cy, w, h, -hd, rx, ry, extra.bulge or 16, alpha, extra.uv) end
        g.push()
        local k
        if extra.overlayZ then
            -- plano de los rótulos adelantado para que vayan pegados a la superficie abombada
            local z = -hd - extra.overlayZ
            local ax, ay = D.project(-hw, -hh, z, rx, ry, cx, cy)
            local bx, by = D.project(hw, -hh, z, rx, ry, cx, cy)
            local qx, qy = D.project(-hw, hh, z, rx, ry, cx, cy)
            k = D.applyQuad(ax, ay, bx, by, qx, qy, w, h)
        else
            k = D.applyQuad(P[1][1], P[1][2], P[2][1], P[2][2], P[4][1], P[4][2], w, h)
        end
        local ol, oa = T.localScale, T.gAlpha
        T.localScale = ol * k
        T.gAlpha = oa * alpha
        front(w, h)
        T.localScale, T.gAlpha = ol, oa
        g.pop()
    end
    return P
end

return D
