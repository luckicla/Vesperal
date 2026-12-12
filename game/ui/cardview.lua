-- Dibujo de cartas: cara completa, ficha en el tablero, reverso y cartas de póker.
local T = require("ui.theme")
local C = require("data.cards")
local Lang = require("idioma")
local PK = require("data.poker")
local FX = require("ui.cardfx")
local IDLE = require("ui.idle")
local g = love.graphics
local V = {}

V.CW, V.CH = 300, 420     -- cara completa (resolución interna)
V.TW, V.TH = 272, 356     -- ficha del tablero
V.PW, V.PH = 140, 200     -- carta de póker

-- Ilustraciones -----------------------------------------------------------
local atlases = {}
local variant = {s1_2=0, s1_5=1, s2_3=2, s2_5=3, s3_2=4, s3_5=5, s4_3=6, s4_5=7}
local baseColumns = {{0,0,1,2,2,3},{0,1,1,2,2,3},{0,1,1,2,2,3},{0,1,1,2,2,3}}

local function atlas(file)
    if atlases[file] == nil then
        local path = "art/" .. file .. ".png"
        local ok, img = pcall(g.newImage, path, {mipmaps = true})
        if not ok or not img then ok, img = pcall(g.newImage, path) end
        atlases[file] = ok and img or false
        if ok and img then V.smooth(img) end
    end
    return atlases[file]
end

-- Devuelve imagen y rectángulo (en píxeles del atlas) de la ilustración.
function V.artRect(id)
    local suit, index = id:match("^s(%d)_(%d+)$")
    suit, index = tonumber(suit), tonumber(index)
    if not suit then return nil end   -- ids de mods («mod:carta») no están en el atlas
    local file, row, column, rows = "cards", suit - 1, 0, 4
    if index >= 7 then file, column = "tarot", index - 7
    elseif variant[id] then file, row, column, rows = "extra", math.floor(variant[id] / 4), variant[id] % 4, 2
    else column = baseColumns[suit][index] end
    local img = atlas(file)
    if not img then return nil end
    local aw, ah = img:getDimensions()
    local tw, th = aw / 4, ah / rows
    local inset = 4
    return img, column * tw + inset, row * th + inset, tw - inset*2, th - inset*2
end

-- Ilustraciones de las cartas: SIN pixelar. Se ven con su resolución real, suavizadas (filtro lineal + mipmaps, así al reducirlas
-- no hay dientes de sierra ni parpadeo). Todo es perezoso y por id:
--   * la ilustración propia (art/ilustraciones/<id>.png, o la de un mod) se carga al verla por primera vez; las cartas pequeñas
--     (mano, mesa, álbum...) usan una copia suave a 512 px de ancho (lienzo con mipmaps) y la imagen completa solo se carga cuando
--     la carta se ve grande (y se descarga sola, con un tope de 12 a la vez);
--   * las cartas sin ilustración propia usan su trozo del atlas (art/cards|tarot|extra.png), cargado con mipmaps.
local A = {recs = {}, views = {}, res = {}, own = {}, fulls = {}, focus = {}, atlasData = {}, sm = setmetatable({}, {__mode = "k"})}
local SMALL_W, FULL_NEED, MAX_FULL = 512, 400, 12

-- Filtro lineal con mipmaps (para ilustraciones y capas; las imágenes de T.image traen «nearest» al ampliar).
function A.smooth(img)
    if img and not A.sm[img] then
        A.sm[img] = true
        pcall(function() img:setFilter("linear", "linear") end)
        pcall(function() img:setMipmapFilter("linear", 0) end)
    end
    return img
end
V.smooth = A.smooth

function A.fileOf(id)
    local suit, index = id:match("^s(%d)_(%d+)$")
    index = tonumber(index)
    if not index then return "cards" end
    if index >= 7 then return "tarot" elseif variant[id] then return "extra" end
    return "cards"
end

-- Ruta de la ilustración propia de ESTE id (art/ilustraciones/<id>.png o la del mod), o false.
function A.ownPath(id)
    local p = A.own[id]
    if p == nil then
        local card = C.byId[id]
        -- las cartas de mods traen su ilustración en la ruta de su mod (los ':' del id no valen en rutas)
        p = card and card.mod and card.artPath or ("art/ilustraciones/" .. id .. ".png")
        if card and card.mod and not card.artPath then p = nil end
        if not (p and love.filesystem.getInfo(p)) then p = false end
        A.own[id] = p
    end
    return p
end

-- Copia suave reducida (SMALL_W de ancho) de una imagen grande, dibujada con mipmaps en un lienzo.
function A.shrink(im, w, h)
    local sw, sh = SMALL_W, math.max(1, math.floor(h * SMALL_W / w + .5))
    local ok, cv = pcall(function()
        local okc, c = pcall(g.newCanvas, sw, sh, {dpiscale = 1, mipmaps = "auto"})
        if not okc or not c then c = g.newCanvas(sw, sh, {dpiscale = 1}) end
        g.push("all")
        g.setCanvas(c); g.origin(); g.setScissor(); g.setShader(); g.clear(0, 0, 0, 0)
        g.setBlendMode("replace")
        g.setColor(1, 1, 1, 1)
        g.draw(im, 0, 0, 0, sw / w, sh / h)
        g.pop()
        T.refreshScissor()
        return c
    end)
    if ok and cv then A.smooth(cv); return cv end
    return nil
end

-- Registro de una ilustración propia: tamaño real y sus copias (small siempre; full solo si se ve grande).
function A.rec(path, wantFull)
    local r = A.recs[path]
    local now = love.timer.getTime()
    local function load()
        local ok, im = pcall(g.newImage, path, {mipmaps = true})
        if not ok or not im then ok, im = pcall(g.newImage, path) end
        if ok and im then return A.smooth(im) end
    end
    if r == nil then
        r = false
        if love.filesystem.getInfo(path) then
            local im = load()
            if im then
                local w, h = im:getDimensions()
                r = {path = path, w = w, h = h, t = now}
                if w <= SMALL_W then r.small, r.full = im, im
                else
                    r.small = A.shrink(im, w, h)
                    if wantFull or not r.small then r.full = im else pcall(im.release, im) end
                    if not r.small then r.small = im end
                    if r.full and r.full ~= r.small then A.fulls[#A.fulls + 1] = r end
                end
            end
        end
        A.recs[path] = r
    end
    if r then
        r.t = now
        if wantFull and not r.full then
            r.full = load()
            if r.full then A.fulls[#A.fulls + 1] = r end
        end
        -- tope de imágenes completas en memoria: se sueltan las más antiguas que no se hayan usado en el último medio segundo
        if #A.fulls > MAX_FULL then
            local worst, wi
            for i, o in ipairs(A.fulls) do
                if o ~= r and o.full and o.full ~= o.small and now - o.t > .5 and (not worst or o.t < worst.t) then worst, wi = o, i end
            end
            if worst then pcall(worst.full.release, worst.full); worst.full = nil; table.remove(A.fulls, wi) end
        end
    end
    return r
end

-- Datos de píxeles (solo para calcular el centro de interés): el atlas se guarda; las ilustraciones propias se leen y se sueltan.
function A.pixels(info)
    if info.kind == "atlas" then
        local d = A.atlasData[info.file]
        if d == nil then
            local ok, r = pcall(love.image.newImageData, "art/" .. info.file .. ".png")
            d = ok and r or false
            A.atlasData[info.file] = d
        end
        return d
    end
    local ok, r = pcall(love.image.newImageData, info.path)
    return ok and r or false
end

-- Dónde está la ilustración de un id: {kind = "own"|"atlas", rid, path|file, ax, ay, aw, ah (en píxeles de la fuente), iw, ih}.
function A.info(id)
    local v = A.res[id]
    if v ~= nil then return v end
    A.res[id] = false
    local rid = id
    for _ = 1, 4 do
        if A.ownPath(rid) then break end
        local card = C.byId[rid]
        if card and card.artOf and card.artOf ~= rid then rid = card.artOf else break end
    end
    local path = A.ownPath(rid)
    if path then
        local r = A.rec(path, false)
        if r then v = {kind = "own", rid = rid, path = path, ax = 0, ay = 0, aw = r.w, ah = r.h, iw = r.w, ih = r.h} end
    elseif rid:match("^s%d_%d+$") then
        local img, ax, ay, aw, ah = V.artRect(rid)
        if img then v = {kind = "atlas", rid = rid, file = A.fileOf(rid), ax = ax, ay = ay, aw = aw, ah = ah, iw = img:getWidth(), ih = img:getHeight()} end
    end
    A.res[id] = v or false
    return A.res[id]
end

-- Centro de interés de una ilustración (para recortarla en las fichas de la mesa sin perder el motivo): el centroide de
-- los bordes/contraste de la imagen, en una rejilla de 48x36, con más peso al centro. Devuelve fx, fy en 0..1 de la
-- ventana de recorte (0,5 = centrado). Se calcula una vez por ilustración.
function A.artFocus(id, info)
    local f = A.focus[id]
    if f ~= nil then return f[1], f[2] end
    f = {.5, .45}
    local src = A.pixels(info)
    if src then
        local GW, GH = 48, 36
        local lum = {}
        local W, H = src:getWidth(), src:getHeight()
        local ax, ay, aw, ah = info.ax, info.ay, info.aw, info.ah
        for j = 0, GH - 1 do
            for i = 0, GW - 1 do
                local px = math.min(W - 1, math.floor(ax + (i + .5) * aw / GW))
                local py = math.min(H - 1, math.floor(ay + (j + .5) * ah / GH))
                local r, g2, b = src:getPixel(px, py)
                lum[j * GW + i] = r * .3 + g2 * .59 + b * .11
            end
        end
        local sx, sy, sw0 = 0, 0, 0
        for j = 1, GH - 2 do
            for i = 1, GW - 2 do
                local gx = lum[j * GW + i + 1] - lum[j * GW + i - 1]
                local gy = lum[(j + 1) * GW + i] - lum[(j - 1) * GW + i]
                local e = math.sqrt(gx * gx + gy * gy) + lum[j * GW + i] * .15   -- bordes y algo de luz
                local cx, cy = (i / (GW - 1)) - .5, (j / (GH - 1)) - .5
                e = e * (1 - .9 * (cx * cx + cy * cy))                            -- algo de preferencia por el centro
                sx, sy, sw0 = sx + e * i / (GW - 1), sy + e * j / (GH - 1), sw0 + e
            end
        end
        if sw0 > 0 then f = {sx / sw0, sy / sw0} end
    end
    A.focus[id] = f
    return f[1], f[2]
end

-- Ventana de recorte (en píxeles de la fuente) para cubrir un recuadro de proporción w/h.
function A.crop(id, info, w, h, fy, square)
    local cd = C.byId[id]
    -- algunas ilustraciones tienen el motivo arriba o abajo: artY fija el encuadre vertical
    if cd and cd.artY and not square then fy = cd.artY end
    -- encuadre propio de una carta de mod (style.artFit): solo para el recuadro rectangular
    local fit = (not square) and cd and cd.mod and cd.style and cd.style.artFit or nil
    if fit then fy = fit.y end
    local ax, ay, aw, ah = info.ax, info.ay, info.aw, info.ah
    local qx, qy, qw, qh
    if square then
        local side = math.min(aw, ah) * .82
        return ax + (aw - side) / 2, ay + ah * .42 - side / 2, side, side
    end
    local scale = math.max(w / aw, h / ah)
    qw, qh = math.min(aw, w / scale), math.min(ah, h / scale)
    if fit then qw, qh = qw / fit.zoom, qh / fit.zoom end
    local fx = fit and fit.x or cd and cd.artX
    -- sin encuadre fijado: si hay que recortar mucho (fichas de la mesa), se centra en el motivo de la ilustración
    -- (centro de interés) en vez de en el centro geométrico; las caras de carta (4:3 exacto) no se recortan
    if (qw < aw * .92 or qh < ah * .92) and not fit then
        local ffx, ffy = A.artFocus(id, info)
        -- se pasa del centro de interés a la posición de la ventana (0 = izquierda, 1 = derecha)
        local function toWin(c, full, win) if full - win < 1 then return .5 end return (c * full - win / 2) / (full - win) end
        if not fx then fx = toWin(ffx, aw, qw) end
        if not (cd and cd.artY) and qh < ah * .92 then fy = toWin(ffy, ah, qh) end
    end
    fx = math.max(0, math.min(1, fx or .5))
    qx = ax + (aw - qw) * fx
    qy = ay + (ah - qh) * math.max(0, math.min(1, fy or .5))
    return qx, qy, qw, qh
end

-- Imagen (con su escala respecto a la fuente) con la que se dibuja una ilustración: completa si se ve grande, si no la copia suave.
function A.tex(info, big)
    if info.kind == "atlas" then
        local img = atlas(info.file)
        return img, 1
    end
    local r = A.rec(info.path, big)
    if not r then return nil end
    local img = (big and r.full) or r.small
    if not img then return nil end
    return img, img:getWidth() / info.iw
end

-- Vista lista para dibujar: {img, q, qw, qh (en píxeles de la imagen), x0, y0, crop = {qx, qy, qw, qh en píxeles de la fuente}} o false.
function A.view(id, w, h, fy, square, need)
    local info = A.info(id)
    if not info then return false end
    local big = (not square) and need > FULL_NEED
    local ratio = square and 1 or (w / math.max(.01, h))
    local key = string.format("%s/%.3f/%s/%s", id, ratio, tostring(fy or .5), square and "q" or "r")
    local v = A.views[key]
    if not v then
        local qx, qy, qw, qh = A.crop(id, info, w, h, fy, square)
        v = {crop = {qx, qy, qw, qh}}
        A.views[key] = v
    end
    local img, k = A.tex(info, big)
    if not img then return false end
    if v.img ~= img then
        local iw, ih = img:getDimensions()
        local c = v.crop
        v.img, v.x0, v.y0, v.qw, v.qh = img, c[1] * k, c[2] * k, c[3] * k, c[4] * k
        v.q = g.newQuad(v.x0, v.y0, v.qw, v.qh, iw, ih)
    end
    return v
end

-- Variante en tonos grises (Espejo ciego): mezcla con la luminancia en un shader sencillo.
function A.grayShader()
    if A.gsh == nil then
        local ok, sh = pcall(g.newShader, [[
            extern number gray;
            vec4 effect(vec4 color, Image tex, vec2 uv, vec2 sc) {
                vec4 p = Texel(tex, uv);
                float l = dot(p.rgb, vec3(.3, .59, .11));
                return vec4(mix(p.rgb, vec3(l), gray), p.a) * color;
            }]])
        A.gsh = ok and sh or false
    end
    return A.gsh
end

-- Estilo propio de una carta de mod (solo las cartas de mods lo tienen; las del juego base nunca).
local function styleOf(card) return card and card.mod and card.style or nil end
V.styleOf = styleOf

-- Dibuja la ilustración recortada para cubrir (x,y,w,h), sin pixelar. a = opacidad.
function A.draw(v, id, x, y, w, h, a)
    T.color({1,1,1}, a)
    local gr = C.byId[id] and C.byId[id].gray
    local sh = gr and A.grayShader()
    if sh then
        local prev = g.getShader()
        g.setShader(sh); sh:send("gray", gr)
        g.draw(v.img, v.q, x, y, 0, w / v.qw, h / v.qh)
        g.setShader(prev)
    else
        g.draw(v.img, v.q, x, y, 0, w / v.qw, h / v.qh)
    end
end

function V.art(id, x, y, w, h, fy, a)
    -- píxeles reales que ocupa en pantalla (decide si basta la copia suave o hace falta la imagen completa)
    local need = A.need or (w * (T.localScale or 1) * (T.screenScale or 1) * ((g.getDPIScale and g.getDPIScale()) or 1))
    local v = A.view(id, w, h, fy, false, need)
    if not v then
        local cd = C.byId[id]
        T.rrect(x, y, w, h, 0, cd and cd.suit and C.suits[cd.suit] and C.suits[cd.suit].dark or T.panel2, a)
        return
    end
    A.draw(v, id, x, y, w, h, a)
end

-- Para cajitas del HUD (artefactos...): misma ilustración, mismo recorte.
function V.artFull(id, x, y, w, h, fy, a) return V.art(id, x, y, w, h, fy, a) end

-- Retrato circular a partir de una imagen propia (art/retratos/...).
local imgMeshes = {}
-- Versión pixelada de una imagen de retrato: se reduce a n x n, se posteriza y se
-- pinta con píxeles grandes para que case con el pixel art del juego.
local pixelPortraits = {}
local function pixelPortrait(path, n)
    local key = path .. "#" .. n
    local hit = pixelPortraits[key]
    if hit ~= nil then return hit end
    local img = T.image(path)
    if not img then pixelPortraits[key] = false; return false end
    local ok, out = pcall(function()
        local cv = g.newCanvas(n, n, {dpiscale = 1})
        g.push("all")
        g.setCanvas(cv); g.origin(); g.setScissor(); g.setShader(); g.clear(0, 0, 0, 0)
        g.setColor(1, 1, 1, 1)
        local iw, ih = img:getDimensions()
        g.draw(img, 0, 0, 0, n / iw, n / ih)
        g.pop()
        T.refreshScissor()
        local data = cv:newImageData()
        local L = 9 -- niveles por canal
        data:mapPixel(function(_, _, r, gg, b, al)
            return math.floor(r * L + .5) / L, math.floor(gg * L + .5) / L, math.floor(b * L + .5) / L, al > .5 and 1 or 0
        end)
        local pi = g.newImage(data)
        pi:setFilter("nearest", "nearest")
        return pi
    end)
    pixelPortraits[key] = ok and out or false
    return pixelPortraits[key]
end

function V.portraitImage(path, cx, cy, r, a)
    local img = pixelPortrait(path, math.max(16, math.floor(r * .7))) or T.image(path)
    if not img then return false end
    local key = path .. "/" .. r .. tostring(img)
    local mesh = imgMeshes[key]
    if not mesh then
        local verts = {{0, 0, .5, .5, 1, 1, 1, 1}}
        for i = 0, 40 do
            local an = i / 40 * math.pi * 2
            local c, s2 = math.cos(an), math.sin(an)
            verts[#verts+1] = {c * r, s2 * r, .5 + c * .5, .5 + s2 * .5, 1, 1, 1, 1}
        end
        mesh = g.newMesh(verts, "fan", "static")
        mesh:setTexture(img)
        imgMeshes[key] = mesh
    end
    T.color({1,1,1}, a)
    g.draw(mesh, cx, cy)
    return true
end

-- Retrato circular (malla con la ilustración, suavizada). Siempre la copia suave: el retrato es pequeño.
local circleMeshes = {}
function V.portrait(id, cx, cy, r, a, override)
    if override and V.portraitImage(override, cx, cy, r, a) then return end
    local key = id .. "/" .. r
    local mesh = circleMeshes[key]
    if mesh == nil then
        mesh = false
        local v = A.view(id, 1, 1, .5, true, 0)
        if v then
            local iw, ih = v.img:getDimensions()
            local verts = {{0, 0, (v.x0 + v.qw * .5) / iw, (v.y0 + v.qh * .5) / ih, 1, 1, 1, 1}}
            local seg = 40
            for i = 0, seg do
                local an = i / seg * math.pi * 2
                local c, s2 = math.cos(an), math.sin(an)
                verts[#verts+1] = {c * r, s2 * r, (v.x0 + v.qw * (.5 + c * .5)) / iw, (v.y0 + v.qh * (.5 + s2 * .5)) / ih, 1, 1, 1, 1}
            end
            mesh = g.newMesh(verts, "fan", "static")
            mesh:setTexture(v.img)
        end
        circleMeshes[key] = mesh
    end
    if not mesh then
        T.color(T.panel2, a); g.circle("fill", cx, cy, r, 40)
        return
    end
    T.color({1,1,1}, a)
    g.draw(mesh, cx, cy)
end

-- ===== Retratos en pixel art =====
-- Rectángulo con las esquinas recortadas en escalera (k escalones de P píxeles).
local function chamfer(x, y, w, h, k, P)
    g.rectangle("fill", x + k * P, y, w - 2 * k * P, h)
    for i = 1, k do
        g.rectangle("fill", x + (k - i) * P, y + i * P, w - 2 * (k - i) * P, h - 2 * i * P)
    end
end
V.chamfer = chamfer
-- contorno en pixel art: lados rectos y esquinas en escalón (nada de curvas suaves)
local function pixelOutline(x, y, w, h, P)
    x, y, w, h = math.floor(x / P) * P, math.floor(y / P) * P, math.floor(w / P) * P, math.floor(h / P) * P
    g.rectangle("fill", x + 2 * P, y, w - 4 * P, P)
    g.rectangle("fill", x + 2 * P, y + h - P, w - 4 * P, P)
    g.rectangle("fill", x, y + 2 * P, P, h - 4 * P)
    g.rectangle("fill", x + w - P, y + 2 * P, P, h - 4 * P)
    g.rectangle("fill", x + P, y + P, P, P); g.rectangle("fill", x + w - 2 * P, y + P, P, P)
    g.rectangle("fill", x + P, y + h - 2 * P, P, P); g.rectangle("fill", x + w - 2 * P, y + h - 2 * P, P, P)
end
V.pixelOutline = pixelOutline

-- Halos de selección del combate en pixel art (offline, duelo y coop): contorno escalonado de píxeles de tamaño P,
-- sin brillos difuminados; «respira» por pasos (alterna uno y dos grosores). Los combates lo activan con
-- V.pixelHalo = true mientras dibujan; el resto de pantallas siguen con el halo suave de siempre.
V.pixelHalo = false
local function pixStep()
    local t = (love.timer and love.timer.getTime and love.timer.getTime()) or 0
    return math.floor(t * 3) % 2
end
-- coordenadas locales (el centro en 0,0), w x h es el rectángulo de la carta
local function pixelSel(w, h, P, col, a)
    local two = pixStep() == 1
    T.color({.03,.02,.04}, .85 * a); pixelOutline(-w / 2 - P, -h / 2 - P, w + 2 * P, h + 2 * P, P)
    T.color(col, a); pixelOutline(-w / 2 - (two and 2 or 1) * P + (two and 0 or 0), -h / 2 - (two and 2 or 1) * P, w + (two and 4 or 2) * P, h + (two and 4 or 2) * P, P)
end
-- rectángulo suelto (esquina x,y): casillas y objetivos
function V.pixelRect(x, y, w, h, col, a, P)
    P = P or 3
    local two = pixStep() == 1
    T.color(col, a or 1); pixelOutline(x, y, w, h, P)
    if two then pixelOutline(x + P, y + P, w - 2 * P, h - 2 * P, P) end
end
-- Luz alrededor de la carta: un halo suave y borroso, igual de intenso por los cuatro lados, con mezcla aditiva
-- y un latido lento. Sustituye a los antiguos brillitos de píxeles (jugable, elegida, objetivo, hueco válido, devolver...).
-- Una sola textura 64x64 (rectángulo borroso) que se pinta en 9 trozos escalados: bordes estirados, esquinas fijas.
-- cx,cy centro, w,h tamaño, rot giro; col = color con el significado del halo anterior. under = la luz se dibuja ANTES que la
-- carta (se conserva por compatibilidad; el halo ya es simétrico y no depende de él).
local sparkMobile = love.system.getOS() == "Android" or love.system.getOS() == "iOS"
local LIGHT_B = 24
local lightImg, lightQuads
local function lightTex()
    if lightImg ~= nil then return lightImg, lightQuads end
    lightImg = false
    local ok = pcall(function()
        local N, B = 64, LIGHT_B
        local d = love.image.newImageData(N, N)
        d:mapPixel(function(x, y)
            local dx = math.max(B - x - .5, x + .5 - (N - B), 0)
            local dy = math.max(B - y - .5, y + .5 - (N - B), 0)
            local k = 1 - math.sqrt(dx * dx + dy * dy) / B
            if k < 0 then k = 0 end
            k = k * k * (3 - 2 * k)
            return 1, 1, 1, k * k * .9 + k * .1 * k
        end)
        local im = g.newImage(d)
        im:setFilter("linear", "linear")
        im:setWrap("clamp", "clamp")
        local q = {}
        local xs, ws = {0, B, N - B}, {B, N - 2 * B, B}
        for j = 1, 3 do for i = 1, 3 do
            q[#q + 1] = {g.newQuad(xs[i], xs[j], ws[i], ws[j], N, N), i, j}
        end end
        lightImg, lightQuads = im, q
    end)
    return lightImg, lightQuads
end
-- una pasada del halo alrededor del rectángulo (-w/2,-h/2,w,h) con margen m; el centro no se pinta (la carta lo tapa)
local function lightPass(w, h, m, ox, oy)
    local img, qs = lightTex()
    if not img then return end
    local xs = {-w / 2 - m, -w / 2, w / 2}
    local ws = {m, w, m}
    local ys = {-h / 2 - m, -h / 2, h / 2}
    local hs = {m, h, m}
    for _, e in ipairs(qs) do
        local i, j = e[2], e[3]
        if not (i == 2 and j == 2) then g.draw(img, e[1], xs[i] + ox, ys[j] + oy, 0, ws[i] / (i == 2 and (64 - 2 * LIGHT_B) or LIGHT_B), hs[j] / (j == 2 and (64 - 2 * LIGHT_B) or LIGHT_B)) end
    end
end
-- ms (opcional) = escala del margen del resplandor (por defecto 1); con ms pequeño solo asoma un poco por detrás de los bordes
function V.cardLight(cx, cy, w, h, rot, col, a, seed, under, ms)
    a = a or 1
    if a <= .02 or not lightTex() then return end
    local t = V.animTime()
    local k = t and (.82 + .18 * math.sin(t * 1.7 + (seed or 0) * 7.1)) or .9   -- respira despacio (quieta con movimiento apagado)
    local m = math.max(5, math.min(38, math.min(w, h) * .2)) * (ms or 1)
    local oa = T.gAlpha
    local pb, pa = g.getBlendMode()
    g.push(); g.translate(cx, cy); g.rotate(rot or 0)
    g.setBlendMode("add", "alphamultiply")
    -- halo uniforme por los cuatro lados (sin desplazamientos): una pasada ancha y suave + otra estrecha y más viva pegada al borde
    -- el halo nace un poco por dentro del borde (tapado por la carta) para que sus esquinas salgan redondeadas, no cuadradas
    local rc = math.min(w, h) * .07
    T.color(col, a * k * .5)
    lightPass(w - 2 * rc, h - 2 * rc, m + rc, 0, 0)
    if not sparkMobile then
        T.color(col, a * k * .55)
        lightPass(w - 2 * rc, h - 2 * rc, m * .45 + rc, 0, 0)
    end
    g.pop()
    g.setBlendMode(pb, pa)
    T.gAlpha = oa
end
-- La misma luz, pero con la forma de la carta inclinada en 3D: map(X, Y) lleva un punto del sistema de la carta plana (centrado,
-- en px, tamaño w x h) a la pantalla con su perspectiva. Antes se pintaba el rectángulo de la caja que envuelve la carta y, al
-- inclinarse, sus dos pasadas asomaban por los lados como bordes sueltos que no seguían la carta.
local LSEG = 6      -- tramos de cada lado largo (la textura se interpola por triángulos: con tramos cortos no se nota)
local lightMeshes = {}
local function lightMesh(i)
    local m = lightMeshes[i]
    if m == nil then
        local ok, mm = pcall(function()
            local n = LSEG + 3
            local verts, map = {}, {}
            for _ = 1, n * n do verts[#verts + 1] = {0, 0, 0, 0, 1, 1, 1, 1} end
            for j = 0, n - 2 do for ii = 0, n - 2 do
                if not (ii >= 1 and ii <= n - 3 and j >= 1 and j <= n - 3) then   -- el centro no se pinta (la carta lo tapa)
                    local a = j * n + ii + 1
                    local b, c, d = a + 1, a + n, a + n + 1
                    map[#map + 1] = a; map[#map + 1] = b; map[#map + 1] = c
                    map[#map + 1] = b; map[#map + 1] = d; map[#map + 1] = c
                end
            end end
            local me = g.newMesh(verts, "triangles", "stream")
            me:setVertexMap(map)
            return {mesh = me, verts = verts}
        end)
        m = ok and mm or false
        lightMeshes[i] = m
    end
    return m
end
local function lightPassMapped(i, w, h, m, map)
    local img = lightTex()
    local lm = img and lightMesh(i)
    if not lm then return end
    local n = LSEG + 3
    local N, B = 64, LIGHT_B
    local function axis(L, k)   -- k = 0..n-1 -> posición (px) y coordenada de textura
        if k == 0 then return -L / 2 - m, 0 end
        if k == n - 1 then return L / 2 + m, 1 end
        local f = (k - 1) / LSEG
        return -L / 2 + L * f, (B + (N - 2 * B) * f) / N
    end
    local v = lm.verts
    for j = 0, n - 1 do
        local Y, tv = axis(h, j)
        for ii = 0, n - 1 do
            local X, tu = axis(w, ii)
            local px, py = map(X, Y)
            local vt = v[j * n + ii + 1]
            vt[1], vt[2], vt[3], vt[4] = px, py, tu, tv
        end
    end
    lm.mesh:setVertices(v)
    lm.mesh:setTexture(img)
    g.draw(lm.mesh)
end
function V.cardLightMapped(map, w, h, col, a, seed, ms)
    a = a or 1
    if a <= .02 or not lightTex() then return end
    local t = V.animTime()
    local k = t and (.82 + .18 * math.sin(t * 1.7 + (seed or 0) * 7.1)) or .9
    local m = math.max(5, math.min(38, math.min(w, h) * .2)) * (ms or 1)
    local oa = T.gAlpha
    local pb, pa = g.getBlendMode()
    g.setBlendMode("add", "alphamultiply")
    local rc = math.min(w, h) * .07
    T.color(col, a * k * .5)
    lightPassMapped(1, w - 2 * rc, h - 2 * rc, m + rc, map)
    if not sparkMobile then
        T.color(col, a * k * .55)
        lightPassMapped(2, w - 2 * rc, h - 2 * rc, m * .45 + rc, map)
    end
    g.setBlendMode(pb, pa)
    T.gAlpha = oa
end
-- Criatura Enamorada (frente al Jester): capa rosa que late sobre la carta y corazones pixelados (el icono de la vida) que suben
-- alrededor. k = 0..1 (fundido de entrada y salida), seed distingue cartas. Con el movimiento apagado: capa fija y 3 corazones quietos.
local LOVE_PINK, LOVE_HOT = {1, .55, .78}, {1, .32, .62}
function V.enamoredFx(cx, cy, w, h, rot, k, seed)
    if (k or 0) <= .01 then return end
    seed = seed or 0
    local t = V.animTime()
    local pb, pa = g.getBlendMode()
    g.push(); g.translate(cx, cy); g.rotate(rot or 0)
    -- capa rosa encima de la carta (aditiva y suave, latiendo como un corazón)
    local beat = t and (.5 + .5 * math.max(0, math.sin(t * 5.2 + seed)) ^ 6) or .5
    g.setBlendMode("add", "alphamultiply")
    T.rrect(-w / 2, -h / 2, w, h, w * .07, LOVE_PINK, (.16 + .10 * beat) * k)
    g.setBlendMode(pb, pa)
    T.rrect(-w / 2, -h / 2, w, h, w * .07, LOVE_HOT, (.07 + .05 * beat) * k)
    -- corazones: suben desde el borde inferior hasta por encima de la carta, se balancean y se desvanecen
    local n = t and 7 or 3
    for i = 1, n do
        local ph = t and ((t * .32 + i / n + seed * .13) % 1) or (i / (n + 1))
        local side = (i % 2 == 0) and 1 or -1
        local x = side * (w * .5 + 4 - (i % 3) * 3) + (t and math.sin(t * 2.3 + i * 1.7) * 4 or 0)
        local y = h * .45 - ph * (h * 1.05)
        local a = k * math.min(1, ph * 5) * math.min(1, (1 - ph) * 3)
        local r = (w * .055 + (i % 3) * 1.5) * (t and (1 + .15 * math.sin(t * 6 + i)) or 1)
        T.icon("heart", math.floor(x + .5), math.floor(y + .5), r, i % 3 == 0 and LOVE_HOT or LOVE_PINK, a)
    end
    -- corazón grande encima de la carta, latiendo
    local br = w * .09 * (1 + .18 * beat)
    T.icon("heart", 0, math.floor(-h / 2 - br * 1.2 + (t and math.sin(t * 2) * 2 or 0) + .5), br, LOVE_HOT, k)
    g.pop()
end

-- compatibilidad: los sitios que llamaban a los brillitos reciben la luz suave (aro alrededor, sin lavar la carta)
function V.sparkles(cx, cy, w, h, rot, col, a, seed)
    V.cardLight(cx, cy, w, h, rot, col, a, seed, false)
end
-- anillo de píxeles alrededor de un punto (héroes como objetivo)
function V.pixelRing(cx, cy, r, col, a, P)
    P = P or 4
    local two = pixStep() == 1
    local r2, r1 = (r + P * (two and 1.2 or .2)) ^ 2, (r - P * .9) ^ 2
    T.color(col, a or 1)
    local n = math.ceil((r + 2 * P) / P)
    local fx, fy = math.floor(cx / P) * P, math.floor(cy / P) * P
    for i = -n, n do for j = -n, n do
        local d = (i * P) ^ 2 + (j * P) ^ 2
        if d <= r2 and d >= r1 then g.rectangle("fill", fx + i * P, fy + j * P, P, P) end
    end end
end
-- Gema de rombo en píxeles (5x5) con contorno oscuro, brillo y engaste dorado.
local function pixelGem(cx, cy, P, col)
    local x, y = math.floor(cx / P) * P - 3 * P, math.floor(cy / P) * P - 3 * P
    local rows = {
        "...O...",
        "..OGO..",
        ".OGHCO.",
        "OGHCCSO",
        ".OCCSO.",
        "..OSO..",
        "...O...",
    }
    local cols = {O={.04,.02,.05}, G=T.gold, H=T.mix(col, {1,1,1}, .55), C=col, S=T.mix(col, {0,0,0}, .35)}
    for j, row in ipairs(rows) do
        for i = 1, #row do
            local ch = row:sub(i, i)
            if ch ~= "." then T.color(cols[ch]); g.rectangle("fill", x + (i - 1) * P, y + (j - 1) * P, P, P) end
        end
    end
end
V.pixelGem = pixelGem

-- Adorno de encima del retrato: "eye" (ojo que sigue al ratón), "dot" (gema), "crown",
-- "crown_elite" o "none". ax = centro, ay = borde superior del marco.
function V.ornament(kind, ax, ay, P, border)
    P = P or 3
    local O = {.04,.02,.05}
    local gold = T.gold
    if kind == "none" then return end
    if kind == "dot" then V.pixelGem(ax, ay + P, P, T.mix(border or gold, {1,1,1}, .15)); return end
    if kind == "crown" or kind == "crown_elite" then
        local rows = {
            "O.....O.....O",
            "OGO..OGO..OGO",
            "OGGOOGHGOOGGO",
            "OGGGGGHGGGGGO",
            "OGRGGGGGGGRGO",
            "OGGGGGRGGGGGO",
            "OHHHHHHHHHHHO",
            "OOOOOOOOOOOOO",
        }
        local cols = {O=O, G=gold, H={1,.95,.7}, R=kind == "crown_elite" and {.55,.75,1} or {.95,.2,.25}}
        local x0, y0 = math.floor(ax / P) * P - 6 * P, ay - 6 * P
        for j, row in ipairs(rows) do
            for i = 1, #row do
                local ch = row:sub(i, i)
                if ch ~= "." then T.color(cols[ch]); g.rectangle("fill", x0 + (i - 1) * P, y0 + (j - 1) * P, P, P) end
            end
        end
        return
    end
    -- ojo
    local mx = math.floor(ax / P) * P
    local y = ay
    -- cresta superior: un ojo dorado que mira hacia el ratón (se puede apagar en Opciones > Perfil)
    local crest = {
        "....OOOOO....",
        "..OOGGGGGOO..",
        ".OGGWWWWWGGO.",
        "OGGWWWWWWWGGO",
        ".OGGWWWWWGGO.",
        "..OOGGGGGOO..",
        "....OOOOO....",
    }
    local cc = {O=O, G=gold, W={.95,.92,.84}}
    local cx0, cy0 = mx - 6 * P, y - 3 * P
    for j, row in ipairs(crest) do
        for i = 1, #row do
            local ch = row:sub(i, i)
            if ch ~= "." then T.color(cc[ch]); g.rectangle("fill", cx0 + (i - 1) * P, cy0 + (j - 1) * P, P, P) end
        end
    end
    -- pupila: 2x2 píxeles que se desplazan hacia el puntero
    local dx, dy = 0, 0
    if V.eyeFollow ~= false and V.mx then
        local ex, ey = cx0 + 6.5 * P, cy0 + 3.5 * P
        local vx, vy = V.mx - ex, V.my - ey
        local d = math.sqrt(vx * vx + vy * vy)
        if d > 1 then
            dx = math.max(-2, math.min(2, math.floor(vx / d * 2.4 + .5)))
            dy = math.max(-1, math.min(0, math.floor(vy / d * 1.2 + .5)))
            if vy > d * .5 then dy = 0 end
        end
    end
    local px0, py0 = cx0 + (5 + dx) * P, cy0 + (3 + dy) * P
    T.color({.30,.12,.45}); g.rectangle("fill", px0, py0, 2 * P, 2 * P)
    T.color({.06,.03,.08}); g.rectangle("fill", px0 + P, py0 + P, P, P)
    T.color({1,1,1}, .9); g.rectangle("fill", px0, py0, P, P)
end

-- Marco de retrato: octógono escalonado con doble borde (color y oro), gemas en las cuatro
-- esquinas, una cresta con luna arriba y una placa abajo. drawInner(ix, iy, is) pinta la
-- imagen recortada a la forma del hueco.
function V.pixelFrame(cx, cy, size, border, P, fill, drawInner, top)
    P = P or 3
    local n = math.floor(size / P + .5)
    size = n * P
    local x, y = math.floor((cx - size / 2) / P + .5) * P, math.floor((cy - size / 2) / P + .5) * P
    local O = {.04,.02,.05}
    local light, shade = T.mix(border, {1,1,1}, .4), T.mix(border, {0,0,0}, .45)
    local gold, goldDk = T.gold, T.mix(T.gold, {0,0,0}, .45)
    -- sombra
    T.color({0,0,0}, .45); chamfer(x + P, y + 2 * P, size, size, 4, P)
    -- contorno
    T.color(O); chamfer(x, y, size, size, 4, P)
    -- borde de color con relieve (luz arriba-izquierda, sombra abajo-derecha)
    T.color(shade); chamfer(x + P, y + P, size - 2 * P, size - 2 * P, 4, P)
    T.color(light); chamfer(x + P, y + P, size - 3 * P, size - 3 * P, 4, P)
    T.color(border); chamfer(x + 2 * P, y + 2 * P, size - 4 * P, size - 4 * P, 3, P)
    -- filete dorado
    T.color(O); chamfer(x + 4 * P, y + 4 * P, size - 8 * P, size - 8 * P, 3, P)
    T.color(goldDk); chamfer(x + 5 * P, y + 5 * P, size - 10 * P, size - 10 * P, 3, P)
    T.color(gold); chamfer(x + 5 * P, y + 5 * P, size - 11 * P, size - 11 * P, 3, P)
    T.color(O); chamfer(x + 6 * P, y + 6 * P, size - 12 * P, size - 12 * P, 2, P)
    local ix, iy, is = x + 7 * P, y + 7 * P, size - 14 * P
    T.color(fill or {.06,.04,.09}); chamfer(ix, iy, is, is, 2, P)
    if drawInner then
        drawInner(ix, iy, is)
        -- recorta las esquinas en escalón pintándolas encima (sin stencil: va en cualquier gráfica)
        T.color(O)
        for _, c in ipairs({{ix, iy, 1, 1}, {ix + is - P, iy, -1, 1}, {ix, iy + is - P, 1, -1}, {ix + is - P, iy + is - P, -1, -1}}) do
            g.rectangle("fill", c[1], c[2], P, P)
            g.rectangle("fill", c[1] + c[3] * P, c[2], P, P)
            g.rectangle("fill", c[1], c[2] + c[4] * P, P, P)
        end
        -- viñeta interior en píxeles: oscurece un poco el borde de la imagen
        T.color({0,0,0}, .28)
        g.rectangle("fill", ix + 2 * P, iy, is - 4 * P, P)
        g.rectangle("fill", ix, iy + 2 * P, P, is - 4 * P)
        T.color({0,0,0}, .18)
        g.rectangle("fill", ix + 2 * P, iy + is - P, is - 4 * P, P)
        g.rectangle("fill", ix + is - P, iy + 2 * P, P, is - 4 * P)
    end
    -- gemas en las esquinas recortadas
    local gc = T.mix(border, {1,1,1}, .15)
    local d = 3 * P
    pixelGem(x + d, y + d, P, gc); pixelGem(x + size - d, y + d, P, gc)
    pixelGem(x + d, y + size - d, P, gc); pixelGem(x + size - d, y + size - d, P, gc)
    V.ornament(top or "eye", x + size / 2, y, P, border)
    local mx = math.floor((x + size / 2) / P) * P
    -- placa inferior con gema
    local px0, py0 = mx - 5 * P, y + size - 3 * P
    T.color(O); g.rectangle("fill", px0, py0, 11 * P, 5 * P); g.rectangle("fill", px0 - P, py0 + P, 13 * P, 3 * P)
    T.color(goldDk); g.rectangle("fill", px0 + P, py0 + P, 9 * P, 3 * P)
    T.color(gold); g.rectangle("fill", px0 + P, py0 + P, 9 * P, P)
    pixelGem(mx + P / 2, py0 + 2.5 * P, P, gc)
    return ix, iy, is
end

-- Retrato redondo pequeño en pixel art (anillo hecho con píxeles de P).
local pixCache = {}
local pixelated   -- se define más abajo
local function pixelDisc(cx, cy, r, P)
    local n = math.ceil(r / P)
    for j = -n, n - 1 do
        local yy = (j + .5) * P
        local half = math.sqrt(math.max(0, r * r - yy * yy))
        local k = math.floor(half / P + .5)
        if k > 0 then g.rectangle("fill", cx - k * P, cy + j * P, 2 * k * P, P) end
    end
end
V.pixelDisc = pixelDisc
-- Anillo de píxeles (grosor th) para auras como el escudo.
function V.pixelRingTh(cx, cy, r, th, P)
    P = P or 3
    local n = math.ceil(r / P)
    for j = -n, n - 1 do
        for i = -n, n - 1 do
            local d = math.sqrt(((i + .5) * P) ^ 2 + ((j + .5) * P) ^ 2)
            if d <= r and d > r - th then g.rectangle("fill", cx + i * P, cy + j * P, P, P) end
        end
    end
end
-- Jefes: SIEMPRE el marco pintado art/mapa/marco_jefe.png (aro dorado con corona, velas y paño morado, centro transparente).
-- El retrato va a resolución completa (filtro lineal) recortado en círculo para encajar en el hueco del marco, y el marco encima.
-- crown == "boss" / "frame" activan este estilo; los élites conservan el suyo. Si falta el PNG se usa el aro en píxeles de siempre.
local BOSS_FRAME = "art/mapa/marco_jefe.png"
local BOSS_HOLE_R, BOSS_CX, BOSS_CY = 147.5, 255.5, 254   -- hueco transparente del PNG de 512 px (radio y centro, en píxeles de la imagen)
V.BOSS_K = .86            -- radio del hueco = r * BOSS_K (r = el radio que se pasa a roundPortrait): el aro queda al tamaño del retrato de siempre
local function bossFrameImg()
    if not love.filesystem.getInfo(BOSS_FRAME) then return nil end
    local img = T.image(BOSS_FRAME)
    if img then img:setFilter("linear", "linear") end
    return img
end
-- Solo el marco, centrado en el hueco (hr = radio del hueco). Devuelve false si falta el PNG.
function V.bossFrame(cx, cy, hr, a, tint)
    local img = bossFrameImg()
    if not img then return false end
    local s = hr / BOSS_HOLE_R
    T.color(tint or {1,1,1}, a)
    g.draw(img, cx, cy, 0, s, s, BOSS_CX, BOSS_CY)
    return true
end
function V.roundPortrait(cx, cy, r, border, path, artId, a, crown, hires)
    local P = 3
    cx, cy = math.floor(cx / P + .5) * P, math.floor(cy / P + .5) * P
    local O = {.04,.02,.05}
    -- los élites (minijefes) usan el mismo marco pintado, algo más pequeño y en tono cobrizo
    local elite = crown == "elite"
    if (crown == "boss" or crown == "frame" or elite) and bossFrameImg() then
        local ao = a or 1
        local hr = r * V.BOSS_K * (elite and .82 or 1)
        T.softShadow(cx, cy, r + 2 * P, .5 * ao)
        T.color(O, ao); g.circle("fill", cx, cy, hr + 2)
        local path2 = path
        local img
        if path2 and path2:sub(1, 5) == "#pix:" then img = V.hasProfile() and pixelated(V.PROFILE, tonumber(path2:sub(6)) or 48) or nil
        elseif path2 and love.filesystem.getInfo(path2) then img = T.image(path2) end
        if img then
            img:setFilter("linear", "linear")
            local ir = math.floor(hr + 3.5)
            local key = tostring(path2) .. "#boss" .. ir .. "/" .. img:getWidth()
            local mesh = pixCache[key]
            if not mesh then
                local iw, ih = img:getDimensions()
                local zoom = .78
                local ur = zoom * .5 * math.min(iw, ih) / iw
                local vr = zoom * .5 * math.min(iw, ih) / ih
                local uc, vc = .5, .44
                local verts = {{0, 0, uc, vc, 1, 1, 1, 1}}
                for i = 0, 64 do
                    local an = i / 64 * math.pi * 2
                    local c, s2 = math.cos(an), math.sin(an)
                    verts[#verts+1] = {c * ir, s2 * ir, uc + c * ur, vc + s2 * vr, 1, 1, 1, 1}
                end
                mesh = g.newMesh(verts, "fan", "static")
                mesh:setTexture(img)
                pixCache[key] = mesh
            end
            T.color({1,1,1}, ao); g.draw(mesh, cx, cy)
        elseif artId then
            V.portrait(artId, cx, cy, hr + 3, a)
        end
        V.bossFrame(cx, cy, hr, ao, elite and {1, .66, .6} or nil)
        return
    end
    if crown == "frame" then crown, hires = "boss", true end
    if hires then
        local ao = a or 1
        T.softShadow(cx, cy, r + 3 * P, .5 * ao)
    else
        T.color({0,0,0}, .45); pixelDisc(cx + P, cy + 2 * P, r + 3 * P, P)
    end
    T.color(O, hires and a or nil); pixelDisc(cx, cy, r + 3 * P, P)
    T.color(T.mix(border, {0,0,0}, .4), hires and a or nil); pixelDisc(cx, cy + P, r + 2 * P, P)
    T.color(T.mix(border, {1,1,1}, .35), hires and a or nil); pixelDisc(cx, cy - P, r + 2 * P, P)
    T.color(border, hires and a or nil); pixelDisc(cx, cy, r + P, P)
    T.color(O, hires and a or nil); pixelDisc(cx, cy, r, P)
    local ir = r - 2 * P
    local img
    if path and path:sub(1, 5) == "#pix:" then img = V.hasProfile() and pixelated(V.PROFILE, tonumber(path:sub(6)) or 48) or nil
    elseif path and hires and love.filesystem.getInfo(path) then img = T.image(path)   -- resolución completa, sin pixelar
    elseif path and love.filesystem.getInfo(path) then img = pixelated(path, 40) or T.image(path)   -- retratos en pixel art
    end
    if img then
        -- disco con la imagen ampliada y centrada en la cara (malla, sin stencil)
        local key = tostring(path) .. "#disc" .. ir .. "/" .. img:getWidth()
        local mesh = pixCache[key]
        if not mesh then
            local iw, ih = img:getDimensions()
            local zoom = .78                         -- se ve el 78% central: más grande
            local ur = zoom * .5 * math.min(iw, ih) / iw
            local vr = zoom * .5 * math.min(iw, ih) / ih
            local uc, vc = .5, .44                   -- algo por encima del centro (la cara)
            local verts = {{0, 0, uc, vc, 1, 1, 1, 1}}
            for i = 0, 48 do
                local an = i / 48 * math.pi * 2
                local c, s2 = math.cos(an), math.sin(an)
                verts[#verts+1] = {c * (ir + 1), s2 * (ir + 1), uc + c * ur, vc + s2 * vr, 1, 1, 1, 1}
            end
            mesh = g.newMesh(verts, "fan", "static")
            mesh:setTexture(img)
            pixCache[key] = mesh
        end
        if hires then img:setFilter("linear", "linear") end
        T.color({1,1,1}, a); g.draw(mesh, cx, cy)
    elseif artId then
        V.portrait(artId, cx, cy, ir + 1, a)
    end
    -- filete dorado en píxeles encima del borde de la imagen (esconde el borde liso)
    T.color(O, hires and a or nil); V.pixelRingTh(cx, cy, ir + 2 * P, 2 * P, P)
    T.color(T.gold, hires and a or nil); V.pixelRingTh(cx, cy, ir + 2 * P, P, P)
    -- adorno de arriba (los jefes llevan corona)
    local kind = crown == "boss" and "crown" or crown == "elite" and "crown_elite" or crown or "dot"
    V.ornament(kind, cx, cy - r - 3 * P, P, border)
    V.pixelGem(cx, cy + r + 2 * P, P, T.mix(border, {1,1,1}, .15))
end

-- Imagen de perfil propia (se guarda en la carpeta de guardado como perfil.png).
V.PROFILE = "perfil.png"
local hasProfileCache
function V.hasProfile()
    if hasProfileCache == nil then hasProfileCache = love.filesystem.getInfo(V.PROFILE) ~= nil end
    return hasProfileCache
end
function V.forgetProfile()
    hasProfileCache = nil
    for k in pairs(pixCache) do
        if k:find(V.PROFILE, 1, true) == 1 or k:sub(1, 5) == "#pix:" then pixCache[k] = nil end
    end
    if T.forgetImage then T.forgetImage(V.PROFILE) end
end
-- Reduce una imagen a res x res píxeles (recorte centrado) para el aspecto pixel art.
function pixelated(path, res)
    local key = path .. "#" .. res
    local img = pixCache[key]
    if img == nil then
        img = false
        local ok, src = pcall(love.image.newImageData, path)
        if ok and src then
            local sw, sh = src:getDimensions()
            local side = math.min(sw, sh)
            local ox, oy = (sw - side) / 2, (sh - side) / 2
            local out = love.image.newImageData(res, res)
            local step = side / res
            for j = 0, res - 1 do
                for i = 0, res - 1 do
                    -- media de 4 muestras para que no salga ruido
                    local r, gg, b, a = 0, 0, 0, 0
                    for _, d in ipairs({{.25,.25}, {.75,.25}, {.25,.75}, {.75,.75}}) do
                        local sx = math.min(sw - 1, math.floor(ox + (i + d[1]) * step))
                        local sy = math.min(sh - 1, math.floor(oy + (j + d[2]) * step))
                        local r2, g2, b2, a2 = src:getPixel(sx, sy)
                        r, gg, b, a = r + r2, gg + g2, b + b2, a + a2
                    end
                    -- un poco más de contraste y menos colores (posterizado suave)
                    local function q(v) v = v / 4; v = math.max(0, math.min(1, (v - .5) * 1.12 + .5)); return math.floor(v * 15 + .5) / 15 end
                    out:setPixel(i, j, q(r), q(gg), q(b), 1)
                end
            end
            local ok2, im = pcall(g.newImage, out)
            if ok2 then im:setFilter("nearest", "nearest"); img = im end
        end
        pixCache[key] = img
    end
    return img
end
V.pixelated = pixelated

-- Dibuja un retrato cuadrado con marco pixel. src: ruta de imagen (o nil) y id de arte de respaldo.
function V.squarePortrait(cx, cy, r, border, path, artId, a, res, top)
    local img
    if path and path == V.PROFILE then
        img = V.hasProfile() and pixelated(path, res or 48) or nil
    elseif path then
        img = T.image(path)
    end
    return V.pixelFrame(cx, cy, r * 2 + 42, border or T.gold, 3, nil, function(ix, iy, is)
        if img then
            local iw, ih = img:getDimensions()
            local side = math.min(iw, ih)
            local key = tostring(path) .. "/q" .. iw
            local q = pixCache[key]
            if not q then q = g.newQuad((iw - side) / 2, (ih - side) / 2, side, side, iw, ih); pixCache[key] = q end
            T.color({1,1,1}, a); g.draw(img, q, ix, iy, 0, is / side, is / side)
        elseif artId then
            V.art(artId, ix, iy, is, is, .3, a)
        end
    end, top)
end

-- Retrato del jugador con el estilo elegido en Opciones > Perfil (forma, color y adorno).
V.FRAME_COLORS = {
    {"Turquesa", {.30,.58,.66}}, {"Oro", {.80,.62,.22}}, {"Rubí", {.72,.20,.26}},
    {"Esmeralda", {.24,.58,.34}}, {"Violeta", {.50,.30,.70}}, {"Plata", {.62,.64,.72}},
    {"Negro", {.13,.11,.15}},
}
V.profileStyle = {shape="Cuadrado", color=1, top="Ojo"}
local TOPS = {Ojo="eye", Punto="dot", Corona="crown", Nada="none"}
-- Retrato con un marco de perfil cosmético (PNG cuadrado con el hueco transparente: el hueco ocupa V.FRAME_INNER del
-- lado). La imagen va en un cuadrado de lado 2r centrado en (cx, cy), como el hueco del marco del juego. Devuelve ix, iy, is.
V.FRAME_INNER = .76
-- Hueco real de un marco: los PNG generados no tienen todos el 76 % exacto (van del 77 % al 80 %) y con el valor fijo
-- quedaba un filo oscuro entre el retrato y el marco. Se mide una vez por imagen (cuadrado transparente central).
local holeCache = setmetatable({}, {__mode = "k"})
function V.frameInner(img)
    if not img then return V.FRAME_INNER end
    local v = holeCache[img]
    if v then return v end
    v = V.FRAME_INNER
    local path = T.imagePath and T.imagePath[img]
    local ok, d = false, nil
    if path then ok, d = pcall(love.image.newImageData, path) end
    if ok and d then
        local w, h = d:getDimensions()
        local cx, cy = math.floor(w / 2), math.floor(h / 2)
        local function run(dx, dy)
            local x, y, n = cx, cy, 0
            while x >= 0 and y >= 0 and x < w and y < h do
                local _, _, _, a = d:getPixel(x, y)
                if a > .4 then break end
                x, y, n = x + dx, y + dy, n + 1
            end
            return n
        end
        local half = math.min(run(1, 0), run(-1, 0), run(0, 1), run(0, -1), run(1, 1), run(-1, 1), run(1, -1), run(-1, -1))
        local r = 2 * half / w
        if r > .5 and r < .95 then v = r end
    end
    holeCache[img] = v
    return v
end
function V.framedPortrait(cx, cy, r, frameImg, path, artId, a, res)
    a = a or 1
    local is = math.floor(r * 2 + .5)
    local ix, iy = math.floor(cx - is / 2 + .5), math.floor(cy - is / 2 + .5)
    local img
    if type(path) == "userdata" then img = path   -- una imagen ya cargada (la foto descargada de otro jugador)
    elseif path and path:sub(1, 5) == "#pix:" then img = V.hasProfile() and pixelated(V.PROFILE, tonumber(path:sub(6)) or 48) or nil
    elseif path == V.PROFILE then img = V.hasProfile() and pixelated(path, res or 48) or nil
    elseif path and love.filesystem.getInfo(path) then img = pixelated(path, 48) or T.image(path) end
    T.color({0,0,0}, .45 * a); g.rectangle("fill", ix + 3, iy + 6, is, is)
    T.color({.06,.04,.09}, a); g.rectangle("fill", ix, iy, is, is)
    if img then
        local iw, ih = img:getDimensions()
        local side = math.min(iw, ih)
        local key = tostring(img) .. "/fq"
        local q = pixCache[key]
        if not q then q = g.newQuad((iw - side) / 2, (ih - side) / 2, side, side, iw, ih); pixCache[key] = q end
        T.color({1,1,1}, a); g.draw(img, q, ix, iy, 0, is / side, is / side)
    elseif artId then
        V.art(artId, ix, iy, is, is, .3, a)
    end
    if frameImg then
        local full = is / V.frameInner(frameImg)
        local fw, fh = frameImg:getDimensions()
        local sc = full / math.max(fw, fh)
        T.color({1,1,1}, a)
        g.draw(frameImg, ix + is / 2, iy + is / 2, 0, sc, sc, fw / 2, fh / 2)
    end
    return ix, iy, is
end

-- owner (opcional): de quién es el marco de perfil cosmético (nil = tú, false = ninguno; ver V.cosId).
function V.playerPortrait(cx, cy, r, artId, a, res, owner)
    local frameImg = V.cosImage("frame", owner)
    if frameImg then
        local path = V.hasProfile() and V.PROFILE or "art/retratos/jugador.png"
        return V.framedPortrait(cx, cy, r, frameImg, path, artId, a, res)
    end
    local st = V.profileStyle
    local col = (V.FRAME_COLORS[st.color or 1] or V.FRAME_COLORS[1])[2]
    local path = V.hasProfile() and V.PROFILE or "art/retratos/jugador.png"
    local top = TOPS[st.top or "Ojo"] or "eye"
    if st.shape == "Redondo" then
        V.roundPortrait(cx, cy, r, col, path == V.PROFILE and ("#pix:" .. (res or 48)) or path, artId, a, top)
        return cx - r, cy - r, r * 2
    end
    return V.squarePortrait(cx, cy, r, col, path, artId, a, res, top)
end

-- BlackCard: marco negro (el del palo y el de la rareza se oscurecen con tinte; no hace falta ninguna imagen)
local BLACK_TINT, BLACK_DARK, BLACK_EDGE = {.20, .18, .25}, {.01, .01, .02}, {.05, .04, .07}
local function frameColors(card)
    local suit = C.suits[card.suit]
    local rar = C.rarities[card.rarity]
    if card.black then return BLACK_TINT, BLACK_DARK, BLACK_EDGE end
    return suit.color, suit.dark, rar.color
end

-- Nombre de la rareza de una carta para enseñar (las BlackCard no enseñan nunca su rareza: devuelve "").
function V.rarName(id)
    local cd = C.byId[id]
    if not cd or cd.black then return "" end
    return C.rarities[cd.rarity].name
end
function V.isBlack(id) local cd = C.byId[id]; return cd ~= nil and cd.black == true end

-- Gema de coste.
-- Piezas opcionales hechas con ChatGPT en art/cartas/ (ver PROMPTS-ChatGPT.txt).
-- Estilo de las piezas según la rareza: bronce (común), plata (rara), oro (mítica y arcano).
local STYLES = {"bronce", "plata", "oro", "oro"}
V.pieceStyle = nil
local function piece(name)
    if V.pieceStyle then
        local img = T.image("art/cartas/" .. name .. "_" .. V.pieceStyle .. ".png")
        if img then return img end
    end
    return T.image("art/cartas/" .. name .. ".png")
end
function V.setPieceStyle(card) V.pieceStyle = card and STYLES[card.rarity or 1] or nil end
local function fitPiece(img, x, y, w, h, a)
    local iw, ih = img:getDimensions()
    T.color({1,1,1}, a); g.draw(img, x, y, 0, w / iw, h / ih)
end
-- Centro real del hueco interior de cada pieza (medido sobre las imágenes de ChatGPT),
-- para que el número quede centrado en el hueco y no en el lienzo.
local CENTER = {   -- centro del hueco oscuro de cada pieza (medido rellenando desde el centro)
    ataque_bronce = {.482, .405}, ataque_plata = {.498, .405}, ataque_oro = {.551, .40},
    vida_bronce = {.455, .465}, vida_plata = {.498, .465}, vida_oro = {.533, .480},
    gema_coste_bronce = {.459, .451}, gema_coste_plata = {.496, .455}, gema_coste_oro = {.547, .451},
}
local function pieceCenter(name)
    local c = V.pieceStyle and CENTER[name .. "_" .. V.pieceStyle]
    return c and c[1] or .5, c and c[2] or .5
end

-- Número de las gemas y escudos: cifras dibujadas píxel a píxel (5x7), con contorno oscuro.
-- Se leen siempre bien (el 5 no se confunde con una S) y van exactamente centradas.
local DIGITS = {
    ["0"]={".###.","#...#","#..##","#.#.#","##..#","#...#",".###."},
    ["1"]={"..#..",".##..","..#..","..#..","..#..","..#..",".###."},
    ["2"]={".###.","#...#","....#","...#.","..#..",".#...","#####"},
    ["3"]={"####.","....#","....#",".###.","....#","....#","####."},
    ["4"]={"...#.","..##.",".#.#.","#..#.","#####","...#.","...#."},
    ["5"]={"#####","#....","####.","....#","....#","#...#",".###."},
    ["6"]={"..##.",".#...","#....","####.","#...#","#...#",".###."},
    ["7"]={"#####","....#","...#.","..#..",".#...",".#...",".#..."},
    ["8"]={".###.","#...#","#...#",".###.","#...#","#...#",".###."},
    ["9"]={".###.","#...#","#...#",".####","....#","...#.",".##.."},
    ["-"]={".....",".....",".....","#####",".....",".....","....."},
}
local function bigNumber(value, cx, cy, size, col, plain)
    local s = tostring(value)
    local P = math.max(1, math.floor(size / 12 + .5))   -- cifras pequeñas pero nítidas
    local n = #s
    local w = n * 5 * P + (n - 1) * P
    local h = 7 * P
    local x0 = math.floor(cx - w / 2 + .5)
    local y0 = math.floor(cy - h / 2 + .5)
    local o = math.max(1, math.floor(P * .7 + .5))
    col = col or {1,.97,.9}
    for pass = 1, 3 do
        if pass == 1 then T.color({.05,.02,.05})
        elseif pass == 2 then T.color(T.mix(col, {0,0,0}, .35))
        else T.color(col) end
        for k = 1, n do
            local glyph = DIGITS[s:sub(k, k)]
            if glyph then
                local gx = x0 + (k - 1) * 6 * P
                for j, row in ipairs(glyph) do
                    for i = 1, 5 do
                        if row:sub(i, i) == "#" then
                            local px, py = gx + (i - 1) * P, y0 + (j - 1) * P
                            if pass == 1 then g.rectangle("fill", px - o, py - o, P + 2 * o, P + 2 * o + (plain and 0 or math.max(1, math.floor(P / 2))))
                            elseif pass == 2 then g.rectangle("fill", px, py + math.max(1, math.floor(P / 2)), P, P)
                            else g.rectangle("fill", px, py, P, P) end
                        end
                    end
                end
            end
        end
    end
end
V.bigNumber = bigNumber

-- Gema del coste en morado: solo se giran los tonos azules/turquesa (el marco dorado queda como está).
local purpleCache = {}
local function purpleGem(img)
    local hit = purpleCache[img]
    if hit ~= nil then return hit end
    purpleCache[img] = false
    local path = T.imagePath and T.imagePath[img]
    if not path then return false end
    local ok, res = pcall(function()
        local data = love.image.newImageData(path)
        local floor, max, min = math.floor, math.max, math.min
        data:mapPixel(function(_, _, r, gg, b, a)
            if a <= 0 then return r, gg, b, a end
            local mx, mn = max(r, gg, b), min(r, gg, b)
            local d = mx - mn
            if d < .12 or mx < .05 then return r, gg, b, a end
            local h
            if mx == r then h = ((gg - b) / d) % 6
            elseif mx == gg then h = (b - r) / d + 2
            else h = (r - gg) / d + 4 end
            h = h / 6
            if h < .45 or h > .93 then return r, gg, b, a end
            local nh = (.78 + (h - .7) * .3) * 6
            local s, v = d / mx, mx
            local i = floor(nh); local f = nh - i
            local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
            i = i % 6
            if i == 0 then return v, t, p, a elseif i == 1 then return q, v, p, a
            elseif i == 2 then return p, v, t, a elseif i == 3 then return p, q, v, a
            elseif i == 4 then return t, p, v, a else return v, p, q, a end
        end)
        local im = g.newImage(data, {mipmaps = true})
        im:setFilter("linear", "nearest")
        pcall(function() im:setMipmapFilter("linear", 0) end)
        return im
    end)
    purpleCache[img] = ok and res or false
    return purpleCache[img]
end

local function costGem(x, y, r, cost, accent, custom, numCol)
    if custom then
        -- gema propia del mod (style.costGem): cuadrada, con el número centrado
        fitPiece(custom, x - r * 1.25, y - r * 1.25, r * 2.5, r * 2.5)
        bigNumber(cost, x, y, r * 1.15, numCol)
        return
    end
    local img = piece("gema_coste")
    if img then
        local fx, fy = pieceCenter("gema_coste")
        -- gema morada: se recolorea una vez a ImageData (sin shader, vale igual dentro de lienzos/cachés)
        local pimg = purpleGem(img)
        if pimg then
            fitPiece(pimg, x - r * 1.25, y - r * 1.25, r * 2.5, r * 2.5)
        else
            local tok = T.manaBegin()
            fitPiece(img, x - r * 1.25, y - r * 1.25, r * 2.5, r * 2.5)
            T.manaEnd(tok)
        end
        bigNumber(cost, x - r * 1.25 + fx * r * 2.5, y - r * 1.25 + fy * r * 2.5, r * 1.15, numCol)
        return
    else
        -- gema facetada de ocho lados
        local function oct(rr, cx, cy)
            local pts = {}
            for k = 0, 7 do local an = k * math.pi / 4 + math.pi / 8; pts[#pts+1] = cx + math.cos(an) * rr; pts[#pts+1] = cy + math.sin(an) * rr end
            return pts
        end
        if r >= 16 then T.color({.04,.03,.08}); g.polygon("fill", oct(r + 4, x, y + 2)) end
        T.color(accent or T.gold); g.polygon("fill", oct(r + 2, x, y))
        T.color({.28,.14,.52}); g.polygon("fill", oct(r - 1, x, y))
        T.color({.55,.34,.92}); g.polygon("fill", oct(r * .68, x, y - r * .05))
        T.color({.80,.65,1}, .9); g.polygon("fill", x - r * .62, y - r * .26, x - r * .26, y - r * .62, x, y - r * .3, x - r * .3, y)
        T.color({1,1,1}, .35); g.polygon("fill", x - r * .5, y - r * .2, x - r * .2, y - r * .5, x - r * .1, y - r * .35)
    end
    bigNumber(cost, x, y + r * .02, r * 1.3, numCol)
end
V.costGem = costGem

-- Escudo heráldico (ataque) o corazón engarzado (vida).
local function badgeShape(kind, x, y, r)
    if kind == "atk" then
        return {x - r, y - r * .82, x + r, y - r * .82, x + r, y + r * .1, x + r * .55, y + r * .7, x, y + r * 1.02,
            x - r * .55, y + r * .7, x - r, y + r * .1}
    end
    local pts = {}
    for k = 0, 11 do local an = k * math.pi / 6; pts[#pts+1] = x + math.cos(an) * r; pts[#pts+1] = y + math.sin(an) * r end
    return pts
end

local function statBadge(kind, x, y, r, value, col, txtCol, custom)
    if custom then
        -- insignia propia del mod (style.atkBadge / style.hpBadge)
        fitPiece(custom, x - r * 1.3, y - r * 1.3, r * 2.6, r * 2.6)
        bigNumber(value, x, y, r * 1.15, txtCol)
        return
    end
    local img = piece(kind == "atk" and "ataque" or "vida")
    if img then
        local name = kind == "atk" and "ataque" or "vida"
        local fx, fy = pieceCenter(name)
        fitPiece(img, x - r * 1.3, y - r * 1.3, r * 2.6, r * 2.6)
        bigNumber(value, x - r * 1.3 + fx * r * 2.6, y - r * 1.3 + fy * r * 2.6, r * 1.15, txtCol)
        return
    else
        local function shift(pts, dx, dy, k)
            local o = {}
            for i2 = 1, #pts, 2 do o[i2] = x + (pts[i2] - x) * k + dx; o[i2 + 1] = y + (pts[i2 + 1] - y) * k + dy end
            return o
        end
        local base = badgeShape(kind, x, y, r)
        T.color({.04,.02,.04}); g.polygon("fill", shift(base, 0, 3, 1.18))
        T.color({.85,.68,.32}); g.polygon("fill", shift(base, 0, 0, 1.1))
        T.color(T.mix(col, {0,0,0}, .35)); g.polygon("fill", base)
        T.color(col); g.polygon("fill", shift(base, 0, -r * .08, .82))
        T.color({1,1,1}, .18); g.polygon("fill", x - r * .7, y - r * .7, x + r * .2, y - r * .7, x - r * .7, y + r * .1)
        if kind == "atk" then T.icon("sword", x + r * .66, y - r * .66, r * .3, {1,.9,.75}, .7)
        else T.icon("heart", x + r * .66, y - r * .66, r * .28, {1,.95,.85}, .7) end
    end
    bigNumber(value, x, y + (kind == "atk" and r * .04 or 0), r * 1.25, txtCol)
end
V.statBadge = statBadge
V.atkColor = {.82,.14,.16}   -- ataque en rojo
V.hpColor = {.22,.62,.30}    -- vida en verde

-- Caja de texto de pergamino (estilo carta de Magic).
local PARCH = {{.95,.90,.78}, {.86,.78,.62}}
local parchQuads = {}
local function parchQuad(img, key, qx, qy, qw, qh)
    local e = parchQuads[key]
    if not e then
        local iw, ih = img:getDimensions()
        local w, h = qw * iw / 1072, qh * ih / 600
        e = {g.newQuad(qx * iw / 1072, qy * ih / 600, w, h, iw, ih), w, h}
        parchQuads[key] = e
    end
    return e[1], e[2], e[3]
end
-- ===== Negrita de las palabras clave y los términos =====
-- T.rich pinta en negrita (falsa) los trozos que le dice esta función: cada nombre de C.keywords y C.terms (ya traducido) que
-- aparece en el texto, con su número si lo lleva («Fila 3», «Adivina 2»), tanto en la línea de palabras clave («Prisa · Seducir»)
-- como dentro del texto de reglas. Solo cuenta el nombre exacto (mayúscula inicial) como palabra entera.
local boldNames, boldLang, boldCache, boldN = nil, nil, {}, 0
local function wordByteBefore(s, i)   -- ¿el carácter anterior a i es una letra o un número?
    local b = s:byte(i - 1)
    if not b then return false end
    if b < 128 then return (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) end
    if b >= 192 then return false end                       -- inicio de carácter multibyte: se mira abajo
    local lead = s:byte(i - 2)
    return lead == 195 and b ~= 151 and b ~= 183            -- letras latinas con tilde (no × ni ÷)
end
local function isLetterAt(s, i)       -- ¿el carácter que empieza en i es una letra o un número?
    local b = s:byte(i)
    if not b then return false end
    if b < 128 then return (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) end
    return b == 195 and s:byte(i + 1) ~= 151 and s:byte(i + 1) ~= 183
end
local function buildBoldNames()
    local list, seen = {}, {}
    local function add(n, need)
        local key = n .. "\0" .. (need or "")
        if not seen[key] then seen[key] = true; list[#list + 1] = {name = n, need = need} end
    end
    for _, tbl in ipairs({C.keywords, C.terms or {}}) do
        for _, it in pairs(tbl) do
            local n = it.name and Lang.tr(it.name)
            if n and n ~= "" then
                add(n, it.boldNext)    -- boldNext = ":" -> solo en negrita si va seguido de «:» (Pareja, Detrás)
                -- «Al matar» / «Al salir del sigilo» (On kill / On reveal) también a mitad de frase: «Al entrar y al salir del sigilo»
                local first, rest = n:match("^(%u%l)(.*)$")
                if (n:find("^Al ") or n:find("^On ")) and first then add(n:sub(1, 1):lower() .. n:sub(2), it.boldNext) end
            end
        end
    end
    table.sort(list, function(a, b) if #a.name ~= #b.name then return #a.name > #b.name end return a.name < b.name end)
    boldNames, boldLang, boldCache, boldN = list, Lang.lang, {}, 0
end
function V.boldSpans(s)
    if type(s) ~= "string" or s == "" then return nil end
    if not boldNames or boldLang ~= Lang.lang then buildBoldNames() end
    local hit = boldCache[s]
    if hit ~= nil then return hit or nil end
    local spans = {}
    local function free(i, j)
        for _, sp in ipairs(spans) do if i <= sp[2] and j >= sp[1] then return false end end
        return true
    end
    for _, nm in ipairs(boldNames) do
        local name, from = nm.name, 1
        while true do
            local i, j = s:find(name, from, true)
            if not i then break end
            from = i + 1
            if not wordByteBefore(s, i) then
                local e = j
                -- plural sencillo («Refuerzos») y número («Fila 3», «Adivina N»)
                if s:byte(e + 1) == 115 and not isLetterAt(s, e + 2) then e = e + 1 end
                local num = s:match("^ %d+", e + 1) or s:match("^ N", e + 1)
                if num and not isLetterAt(s, e + 1 + #num) then e = e + #num end
                if not isLetterAt(s, e + 1) and (not nm.need or s:sub(e + 1, e + #nm.need) == nm.need) and free(i, e) then
                    spans[#spans + 1] = {i, e}
                end
            end
        end
    end
    table.sort(spans, function(a, b) return a[1] < b[1] end)
    if boldN > 3000 then boldCache, boldN = {}, 0 end
    boldCache[s] = #spans > 0 and spans or false
    boldN = boldN + 1
    return #spans > 0 and spans or nil
end
T.boldSpans = V.boldSpans

-- Como T.shadowText, con las palabras clave en negrita (kind "display" no la lleva: va con T.text).
function V.richShadow(str, x, y, kind, size, c, w, align, a)
    if kind == "display" then return T.shadowText(str, x, y, kind, size, c, w, align, a) end
    local o = math.max(1, math.floor(size / 12))
    T.rich(str, x + o, y + o, kind, size, {.05,.02,.08}, w, align, .85 * (a or 1))
    T.rich(str, x, y, kind, size, c, w, align, a)
end

local function textBox(card, x, y, w, h)
    local key = C.suits[card.suit].key
    x, y, w, h = math.floor(x), math.floor(y), math.floor(w), math.floor(h)
    -- caja de texto propia del mod: la imagen se estira a la caja (sin marco ni emblema del juego)
    local st = styleOf(card)
    local custom = st and st.textBox and T.image(st.textBox)
    if custom then
        local iw, ih = custom:getDimensions()
        T.color({1,1,1}); g.draw(custom, x, y, 0, w / iw, h / ih)
        return
    end
    local img = piece("pergamino_" .. key) or piece("pergamino")
    -- marco pixel: contorno oscuro y filete dorado con esquinas cuadradas
    T.color({.08,.05,.04}); g.rectangle("fill", x - 3, y - 3, w + 6, h + 6)
    T.color({.80,.62,.28}); g.rectangle("fill", x - 1, y - 1, w + 2, h + 2)
    if img then
        -- sólo la zona limpia del pergamino: los adornos de la imagen tapaban el texto
        local q, qw, qh = parchQuad(img, "centro", 300, 130, 470, 340)
        T.color({1,1,1}); g.draw(img, q, x + 1, y + 1, 0, (w - 2) / qw, (h - 2) / qh)
    else
        T.color(PARCH[2]); g.rectangle("fill", x + 1, y + 1, w - 2, h - 2)
        T.vgrad(x + 1, y + 1, w - 2, h * .7, PARCH[1], .9)
    end
    -- sombra interior suave y esquinas de pixel
    T.color({.35,.22,.10}, .25); g.rectangle("fill", x + 1, y + 1, w - 2, 2); g.rectangle("fill", x + 1, y + 1, 2, h - 2)
    T.color({.80,.62,.28})
    for _, c in ipairs({{x - 3, y - 3}, {x + w - 3, y - 3}, {x - 3, y + h - 3}, {x + w - 3, y + h - 3}}) do
        g.rectangle("fill", c[1], c[2], 6, 6)
    end
    T.color({.08,.05,.04})
    for _, c in ipairs({{x - 1, y - 1}, {x + w - 1, y - 1}, {x - 1, y + h - 1}, {x + w - 1, y + h - 1}}) do
        g.rectangle("fill", c[1], c[2], 2, 2)
    end
    -- emblema de la luna arriba, recortado de la imagen
    if img then
        local q, qw, qh = parchQuad(img, "luna", 438, 6, 196, 90)
        local ew = 56; local sc = ew / qw
        T.color({1,1,1}); g.draw(img, q, math.floor(x + w / 2 - ew / 2), y - math.floor(qh * sc * .45), 0, sc, sc)
    end
end

-- Imágenes de estilo de una carta de mod (false si no hay o no se pudo leer: se usa el aspecto normal).
local function styleImages(card)
    local st = styleOf(card)
    if not st then return nil, {} end
    local im = {}
    for _, k in ipairs({"frame", "textBox", "costGem", "atkBadge", "hpBadge"}) do
        im[k] = st[k] and T.image(st[k]) or nil
    end
    return st, im
end

-- ===== Estilo «Joana» (las 12 cartas con ilustraciones pintadas por Joana Margareta) =====
-- Mismo diseño que el resto de cartas. Las cuadradas llevan un marco de color nacarado (más rico que el
-- del palo) y las verticales son full art. Los adornos pequeños se cargan de art/deco/<nombre>.png
-- (128x128, fondo transparente); si el archivo no existe, no se dibuja nada en su lugar.
--   deco_esquina (filigrana de esquina, se gira para las 4), deco_flor, deco_estrella, deco_luna,
--   deco_hoja, deco_gema, deco_cinta (lazo).
-- Huecos (unidades de carta, 300x420), todos libres de textos, números e iconos:
--   esquinas: 28x28 sobre las esquinas del hueco de la ilustración (arriba a la derecha, abajo a la izquierda
--     y abajo a la derecha; arriba a la izquierda está la gema del coste). En el full art, sobre la cristalera.
--   nombre: 18x18 al final de la placa del nombre (el texto del nombre se acorta para dejarle sitio).
--   remaches: 18x18 en los extremos de la cinta del tipo (sobre el marco), solo en la cara normal.
--   lazo: 18x18 centrado en el borde superior de la carta.
local JOANA = {
    -- tinte nacarado del marco por palo: {color base, color oscuro, brillo nacarado arriba, reflejo abajo, filete}
    {key="ascuas",  tint={1.00,.58,.47}, dark={.40,.11,.12}, hi={1.00,.86,.80}, lo={.95,.50,.62}, line={1.00,.80,.66}, name="estrella", stud="gema"},
    {key="marea",   tint={.50,.84,.97},  dark={.06,.21,.37}, hi={.86,.97,1.00}, lo={.62,.55,.95}, line={.80,.95,1.00}, name="luna",     stud="gema"},
    {key="zarza",   tint={.52,.90,.68},  dark={.08,.25,.19}, hi={.88,1.00,.88}, lo={.40,.80,.78}, line={.82,.98,.78}, name="flor",     stud="hoja"},
    {key="eclipse", tint={.80,.62,1.00}, dark={.21,.09,.36}, hi={.96,.88,1.00}, lo={.95,.58,.85}, line={.92,.80,1.00}, name="luna",     stud="estrella"},
}
V.JOANA_SLOTS = {   -- también lo usa la vista previa para comprobar que nada se solapa
    nameEnd = {264, 22, 18, 18},
    nameTextX = 60, nameTextW = 202,
    stud = {{1, 263, 18, 18}, {281, 263, 18, 18}},
    bow = {141, 0, 18, 18},
    cornerFace = {{259, 49, 28, 28, "tr"}, {13, 228, 28, 28, "bl"}, {259, 228, 28, 28, "br"}},
    cornerFull = {{259, 49, 28, 28, "tr"}, {13, 240, 28, 28, "bl"}, {259, 240, 28, 28, "br"}},
}
local function deco(name, x, y, w, h, rot, a)
    local img = T.image("art/deco/" .. name .. ".png")
    if not img then return false end
    local iw, ih = img:getDimensions()
    T.color({1,1,1}, a)
    g.draw(img, x + w / 2, y + h / 2, rot or 0, w / iw, h / ih, iw / 2, ih / 2)
    return true
end
local CORNER_ROT = {tl = 0, tr = math.pi / 2, br = math.pi, bl = math.pi * 1.5}
local function joanaDecor(card, full, up)
    local sl, js = V.JOANA_SLOTS, JOANA[card.suit]
    local list = full and sl.cornerFull or sl.cornerFace
    for _, c in ipairs(list) do
        -- la estrella de «mejorada» ocupa la esquina de arriba a la derecha de la cara normal
        if not (up and not full and c[5] == "tr") then deco("deco_esquina", c[1], c[2], c[3], c[4], CORNER_ROT[c[5]]) end
    end
    local ne = sl.nameEnd
    deco("deco_" .. js.name, ne[1], ne[2], ne[3], ne[4])
    if not full then
        for _, r in ipairs(sl.stud) do deco("deco_" .. js.stud, r[1], r[2], r[3], r[4]) end
    end
    local b = sl.bow
    deco("deco_cinta", b[1], b[2], b[3], b[4])
end
-- Firma discreta de la autora, al pie de la caja de texto (entre las insignias de ataque y vida).
local function joanaSign(y, col)
    T.text("Ilus. Joana Margareta", 70, y, "ui", 8, col, V.CW - 140, "center", .85)
end

-- Valores ACTUALES de una criatura en la mesa (V.liveStats = {atk, hp, max} mientras se pinta con V.unitCard):
-- devuelve ataque, vida y los colores de bufo/daño que ya usaba la ficha.
local function liveValues(ba, bh, lv, numCol)
    numCol = numCol or {1,1,1}
    local atk, hp = lv.atk or ba, math.max(0, lv.hp or bh)
    local max = lv.max or bh
    local ac = atk > ba and {1,.9,.5} or atk < ba and {1,.6,.6} or numCol
    local hc = hp < max and {1,.7,.7} or max > bh and {.75,1,.7} or numCol
    return atk, hp, ac, hc
end

-- Las gemas de coste y las insignias de ataque/vida ya no van en el cuerpo de la carta (que se cachea, pasa por el foil y lo tapa la
-- capa pop): V.card las pinta aparte, encima de todo, con sombra y paralaje (badgeLayer, más abajo). skipBadges lo pone V.card.
local skipBadges = false

local function drawFace(id, up)
    local card = C.byId[id]
    V.setPieceStyle(card)
    local W, H = V.CW, V.CH
    local tint, dark, rar = frameColors(card)
    local js = card.joana and JOANA[card.suit] or nil
    if js then tint, dark = js.tint, js.dark end   -- marco nacarado (mismo diseño, color más rico)
    local st, im = styleImages(card)
    st = st or {}
    local frameImg = im.frame
    -- marco
    if frameImg then
        T.rrect(0, 0, W, H, 20, {.03,.02,.04})
    else
        T.rrect(0, 0, W, H, 20, {.03,.02,.04})
        T.rrect(3, 3, W - 6, H - 6, 18, T.mix(dark, {.02,.01,.03}, .35))
        T.vgrad(3, 3, W - 6, H * .5, tint, .18)
        g.setLineWidth(3); T.rrect(4.5, 4.5, W - 9, H - 9, 17, rar, .95, "line")
        g.setLineWidth(1); T.rrect(10.5, 10.5, W - 21, H - 21, 13, tint, .55, "line")
        if js then
            -- nácar: brillo claro arriba, reflejo de otro matiz abajo y un filete fino
            T.vgrad(3, 3, W - 6, H * .5, js.hi, .24)
            T.vgrad(3, H * .5, W - 6, H * .5 - 3, js.lo, .30, true)
            T.rrect(7.5, 7.5, W - 15, H - 15, 15, js.line, .38, "line")
        end
    end
    -- ilustración
    local ax, ay, aw, ah = 16, 52, W - 32, 201   -- 4:3 exacto: la ilustración no se recorta
    if not V.layeredArt(id, ax, ay, aw, ah, false) then V.art(id, ax, ay, aw, ah, .45) end
    if not frameImg then
        T.vgrad(ax, ay + ah - 50, aw, 50, {0,0,0}, .55, true)
        g.setLineWidth(2); T.rrect(ax - 1, ay - 1, aw + 2, ah + 2, 3, tint, .8, "line"); g.setLineWidth(1)
    end
    local ty = ay + ah + 6
    local bx, by, bw = 16, ty + 32, W - 32
    local bh = H - by - 14
    -- marco propio del mod: la caja de texto va debajo y el marco encima de ella y de la ilustración
    -- (el marco la deja al descubierto); los textos se pintan después de todo
    if frameImg then
        textBox(card, bx, by, bw, bh)
        local fw, fh = frameImg:getDimensions()
        T.color({1,1,1}); g.draw(frameImg, 0, 0, 0, W / fw, H / fh)
    end
    -- nombre
    local nameCol = st.nameColor or (up and T.gold or T.paper)
    if not frameImg then
        T.rrect(16, 14, W - 32, 34, 8, {.05,.035,.07}, .95)
        T.rrect(16.5, 14.5, W - 33, 33, 8, tint, .45, "line")
    end
    local name = card.name .. (up and "+" or "")
    local size = 22
    local nx, nw = 60, W - 84
    if js then nx, nw = V.JOANA_SLOTS.nameTextX, V.JOANA_SLOTS.nameTextW end   -- deja sitio al adorno del final
    while T.width(name, "display", size) > nw - 12 and size > 14 do size = size - 1 end
    local ny = 14 + (34 - T.font("display", size):getHeight()) / 2 + 1
    if frameImg then T.shadowText(name, nx, ny, "display", size, nameCol, nw, "center")
    else T.text(name, nx, ny, "display", size, nameCol, nw, "center") end
    -- coste
    if not skipBadges then costGem(36, 32, 25, C.cost(id, up), rar, im.costGem, st.numberColor) end
    -- línea de tipo
    if frameImg then
        T.suitIcon(card.suit, 32, ty + 13, 9, tint)
        T.shadowText(C.typeName(id), 46, ty + 4, "ui", 15, T.paper)
    else
        T.rrect(16, ty, W - 32, 26, 6, tint, .22)
        T.suitIcon(card.suit, 32, ty + 13, 9, tint)
        T.text(C.typeName(id), 46, ty + 4, "ui", 15, T.paper)
    end
    if not card.black then   -- las BlackCard no enseñan su rareza
        T.color(rar); g.polygon("fill", W - 32, ty + 5, W - 25, ty + 13, W - 32, ty + 21, W - 39, ty + 13)
        if frameImg then T.shadowText(C.rarities[card.rarity].name, W - 160, ty + 4, "ui", 14, rar, 114, "right")
        else T.text(C.rarities[card.rarity].name, W - 160, ty + 4, "ui", 14, rar, 114, "right") end
    end
    -- texto
    if not frameImg then textBox(card, bx, by, bw, bh) end
    local INK, KW, FL = st.textColor or {.17,.10,.07}, {.55,.12,.08}, {.38,.27,.18}
    if st.textColor then FL = T.mix(st.textColor, {1,1,1}, .25) end
    local unit = (card.type == "unit" or card.type == "reinforce")
    local kwLine = V.tt(C.keywordLine(id))
    local text = V.tt(C.describe(id, up))
    local top = by + 14                       -- debajo del emblema
    -- en criaturas el texto va en una columna central que no pisa los escudos de abajo
    local tw = unit and bw - 104 or bw - 28
    local tx = bx + (bw - tw) / 2
    local mainBottom = card.joana and H - 28 or H - 20   -- las «Joana» dejan sitio a la firma bajo el texto
    local size, kwSize, blockH
    for sz = 18, 12, -1 do
        size, kwSize = sz, sz + 1
        blockH = 0
        if kwLine ~= "" then
            local n, lh = T.lines(kwLine, "bold", kwSize, tw)
            blockH = blockH + n * lh + 4
        end
        if text ~= "" then
            local n, lh = T.lines(text, "body", size, tw)
            blockH = blockH + n * lh
        end
        if top + blockH <= mainBottom then break end
    end
    -- texto de ambientación: sólo si cabe entero debajo sin pisar nada
    local flavorN, flavorLH, flavorY
    if card.flavor then
        local n, lh = T.lines(card.flavor, "italic", 14, tw)
        local fy = top + blockH + 10
        if fy + n * lh <= mainBottom then flavorN, flavorLH, flavorY = n, lh, fy end
    end
    local used = blockH + (flavorY and (10 + flavorN * flavorLH) or 0)
    local cy = math.floor(top + math.max(0, mainBottom - top - used) * .4)
    if kwLine ~= "" then
        T.rich(kwLine, tx, cy, "bold", kwSize, KW, tw, "center")
        local n, lh = T.lines(kwLine, "bold", kwSize, tw)
        cy = cy + n * lh + 4
    end
    if text ~= "" then
        T.rich(text, tx, cy, "body", size, INK, tw, "center")
        local n, lh = T.lines(text, "body", size, tw)
        cy = cy + n * lh
    end
    if flavorY then
        local fy = cy + 10
        T.color(FL, .45); g.rectangle("fill", math.floor(bx + bw / 2 - 24), fy - 5, 48, 1)
        T.text(card.flavor, tx, fy, "italic", 14, FL, tw, "center")
    end
    if not skipBadges and (card.type == "unit" or card.type == "reinforce") then
        local a, h = C.stats(id, up)
        local ac, hc = st.numberColor, st.numberColor
        local lv = V.liveStats
        if lv then a, h, ac, hc = liveValues(a, h, lv, st.numberColor) end
        statBadge("atk", 38, H - 36, 24, a, V.atkColor, ac, im.atkBadge)
        statBadge("hp", W - 38, H - 36, 24, h, V.hpColor, hc, im.hpBadge)
    end
    if up then T.star(W - 30, 66, 8, T.gold) end
    if js then joanaDecor(card, false, up); joanaSign(H - 25, {.40,.28,.18}) end
end

-- Versión full art: la ilustración ocupa toda la carta y el texto va sobre un cristal oscuro.
local fullQuads, parQuads = {}, {}
local blackFullCall   -- {id, fn}: figura de la BlackCard que se pinta dentro de drawFull (la pone V.card)
local function drawFull(id, up, board)
    local card = C.byId[id]
    V.setPieceStyle(card)
    local W, H = V.CW, V.CH
    local tint, dark, rar = frameColors(card)
    local st, im = styleImages(card)
    st = st or {}
    T.rrect(0, 0, W, H, 20, {.03,.02,.04})
    local fpath = card.mod and card.fullartPath or (not card.mod and ("art/fullart/" .. id .. ".png")) or nil
    local layeredDone = V.layeredArt(id, 5, 5, W - 10, H - 10, true)
    local img = (not layeredDone) and fpath and T.image(fpath)
    if img then
        V.smooth(img)   -- ampliada también con filtro lineal (T.image la trae «nearest» al ampliar)
        local iw, ih = img:getDimensions()
        local aw, ah = W - 10, H - 10
        local sc = math.max(aw / iw, ah / ih)
        local key = id
        if not fullQuads[key] then fullQuads[key] = g.newQuad((iw - aw / sc) / 2, (ih - ah / sc) / 2, aw / sc, ah / sc, iw, ih) end
        local par = FX.par
        -- capas de profundidad (fondo + figura) si existen: la figura se mueve más que el fondo
        local lf = par and not card.mod and T.image("art/fullart/capas/" .. id .. "_fondo.png")
        local lg = lf and T.image("art/fullart/capas/" .. id .. "_figura.png")
        if lf and lg then
            V.smooth(lf); V.smooth(lg)
            local z = 1.04
            local ww, wh = aw / sc / z, ah / sc / z
            local mx, my = (iw - ww) / 2, (ih - wh) / 2
            local function layer(img2, amt)
                local q = parQuads[key .. amt]
                if not q then q = g.newQuad(0, 0, ww, wh, iw, ih); parQuads[key .. amt] = q end
                -- desplazamiento continuo (sin saltos de píxel): con filtro lineal se mueve suave
                local ox = mx - par.x * mx * amt
                local oy = my - par.y * my * amt
                q:setViewport(ox, oy, ww, wh)
                T.color({1,1,1}); g.draw(img2, q, 5, 5, 0, sc * z, sc * z)
            end
            layer(lf, .2)
            layer(lg, .75)
        elseif false and par then   -- sin capas, desplazar la imagen entera queda raro: quieta
            -- profundidad sutil: la ilustración se acerca un 4 % y se desliza poco, a saltos de píxel
            -- de la propia imagen para que no tiemble ni rompa el pixel art
            local z = 1.04
            local ww, wh = aw / sc / z, ah / sc / z
            local pq = parQuads[key]
            if not pq then pq = g.newQuad(0, 0, ww, wh, iw, ih); parQuads[key] = pq end
            local mx, my = (iw - ww) / 2, (ih - wh) / 2
            local step = math.max(1, math.floor(3 / (sc * z) + .5))
            local ox = math.floor((mx - par.x * mx * .55) / step + .5) * step
            local oy = math.floor((my - par.y * my * .55) / step + .5) * step
            pq:setViewport(ox, oy, ww, wh)
            T.color({1,1,1}); g.draw(img, pq, 5, 5, 0, sc * z, sc * z)
        else
            T.color({1,1,1}); g.draw(img, fullQuads[key], 5, 5, 0, sc, sc)
        end
    elseif not layeredDone then
        V.art(id, 5, 5, W - 10, H - 10, .3)
    end
    -- BlackCard en carta completa o tablero: la figura (Jester) va aquí, sobre la ilustración y DEBAJO del oscurecido, el texto y
    -- las insignias (si se pintaba al final tapaba el texto). La deja preparada V.card en blackFullCall.
    if blackFullCall and blackFullCall[1] == id then blackFullCall[2]() end
    -- las cartas «Joana» oscurecen menos la ilustración (es pintura, no se quiere perder)
    local gl = card.joana and .72 or 1
    T.vgrad(5, 5, W - 10, 90, {0,0,0}, .55 * gl)
    T.vgrad(5, H * .45, W - 10, H * .55, {0,0,0}, .75 * gl, true)
    g.setLineWidth(3); T.rrect(4.5, 4.5, W - 9, H - 9, 17, rar, .95, "line"); g.setLineWidth(1)
    -- marco propio del mod: encima de la ilustración
    if board then
        -- diseño SIMPLE de las criaturas en el tablero (todos los modos): arte completo, nombre en una cinta al pie del arte,
        -- la palabra clave (o su etiqueta) con el icono del palo debajo, ataque abajo a la izquierda y vida abajo a la derecha
        T.vgrad(5, H * .55, W - 10, H * .45, {0,0,0}, .55, true)
        local bname = card.name .. (up and "+" or "")
        local bsize = 34
        while T.width(bname, "display", bsize) > W - 40 and bsize > 18 do bsize = bsize - 1 end
        local sy = H - 150
        T.rrect(14, sy, W - 28, 46, 8, {0,0,0}, .62)
        T.text(bname, 14, sy + (46 - T.font("display", bsize):getHeight()) / 2 + 1, "display", bsize, st.nameColor or (up and T.gold or T.paper), W - 28, "center")
        local kw = V.tt(C.keywordLine(id))
        local line, kind, col = kw, "bold", T.gold
        if kw == "" then
            line = card.death and "Al morir" or card.turn and "Cada turno" or card.aura and "Aura" or card.combo and "Combo" or ""
            kind, col = "ui", T.paper
        end
        if line ~= "" then
            local ks = 30
            while T.width(line, kind, ks) > W - 150 and ks > 16 do ks = ks - 1 end
            V.richShadow(line, 75, sy + 54, kind, ks, col, W - 150, "center")
        end
        T.suitIcon(card.suit, W / 2, H - 38, 15, tint, .95)
        if not skipBadges and (card.type == "unit" or card.type == "reinforce") then
            local a, h = C.stats(id, up)
            local ac, hc = st.numberColor, st.numberColor
            local lv = V.liveStats
            if lv then a, h, ac, hc = liveValues(a, h, lv, st.numberColor) end
            statBadge("atk", 40, H - 40, 30, a, V.atkColor, ac, im.atkBadge)
            statBadge("hp", W - 40, H - 40, 30, h, V.hpColor, hc, im.hpBadge)
        end
        return
    end
    if im.frame then
        local fw, fh = im.frame:getDimensions()
        T.color({1,1,1}); g.draw(im.frame, 0, 0, 0, W / fw, H / fh)
    end
    -- nombre
    local name = card.name .. (up and "+" or "")
    local size = 22
    local nx, nw = 60, W - 84
    if card.joana then nx, nw = V.JOANA_SLOTS.nameTextX, V.JOANA_SLOTS.nameTextW end
    while T.width(name, "display", size) > nw - 12 and size > 14 do size = size - 1 end
    if not im.frame then T.rrect(16, 14, W - 32, 34, 8, {0,0,0}, .45) end
    T.text(name, nx, 14 + (34 - T.font("display", size):getHeight()) / 2 + 1, "display", size, st.nameColor or (up and T.gold or T.paper), nw, "center")
    if card.token ~= true and not skipBadges then costGem(36, 32, 25, C.cost(id, up), rar, im.costGem, st.numberColor) end
    -- texto sobre cristal (o sobre la caja de texto propia del mod)
    local by = H - 152
    local inkCol, kwCol = T.paper, T.gold
    if im.textBox then
        local iw, ih = im.textBox:getDimensions()
        T.color({1,1,1}); g.draw(im.textBox, 16, by, 0, (W - 32) / iw, 138 / ih)
        inkCol = st.textColor or {.17,.10,.07}
        kwCol = {.55,.12,.08}
    else
        T.rrect(16, by, W - 32, 138, 10, {.02,.01,.04}, .55)
        T.rrect(16.5, by + .5, W - 33, 137, 10, tint, .5, "line")
        inkCol = st.textColor or inkCol
    end
    T.suitIcon(card.suit, 34, by + 16, 8, tint)
    T.text(C.typeName(id), 48, by + 7, "ui", 14, inkCol, W - 100)
    local cy = by + 32
    local kwLine = V.tt(C.keywordLine(id))
    if kwLine ~= "" then T.rich(kwLine, 26, cy, "bold", 18, kwCol, W - 52, "center"); cy = cy + 24 end
    local text = V.tt(C.describe(id, up))
    -- las cartas «Joana» con insignias dejan libres las esquinas de abajo: el texto va en una columna más estrecha
    local tcol = (card.joana and (card.type == "unit" or card.type == "reinforce")) and W - 140 or W - 56
    if text ~= "" then T.rich(text, (W - tcol) / 2, cy, "body", 16, inkCol, tcol, "center") end
    if card.flavor and text == "" and kwLine ~= "" then T.text(card.flavor, 40, cy + 4, "italic", 15, im.textBox and inkCol or T.muted, W - 80, "center") end
    if not skipBadges and (card.type == "unit" or card.type == "reinforce") then
        local a, h = C.stats(id, up)
        local ac, hc = st.numberColor, st.numberColor
        local lv = V.liveStats
        if lv then a, h, ac, hc = liveValues(a, h, lv, st.numberColor) end
        statBadge("atk", 38, H - 36, 24, a, V.atkColor, ac, im.atkBadge)
        statBadge("hp", W - 38, H - 36, 24, h, V.hpColor, hc, im.hpBadge)
    end
    if card.token == true then T.text("FICHA", 0, H - 30, "ui", 13, T.muted, W, "center") end
    if card.joana then joanaDecor(card, true, up); joanaSign(H - 28, {.86,.78,.60}) end
end

-- El brillo foil, el barrido del full art y el contorno del Arcano son shaders (ui/cardfx.lua):
-- se aplican sobre la carta ya dibujada, así que respetan su silueta.
local function fxOptions()
    local op = V.profile and V.profile.options or nil
    return not op or op.motion ~= false, not op or op.particles ~= false
end


local FStyles = require("data.foilstyles")
-- Qué versiones especiales tiene el jugador de una carta (se ven en todas sus copias).
-- cos (opcional): acabados de OTRO jugador, {card_id = {foil = "estilo", full = true}} (los manda el servidor en las partidas
-- online: view.players[..].cos). Con cos se dibuja lo que tiene ESE jugador y no lo del perfil local. Devuelve foil, full y el estilo.
function V.variant(id, cos)
    if type(cos) == "table" then
        local e = cos[id]
        if type(e) ~= "table" then return false, false, nil end
        local f = e.foil ~= nil and e.foil ~= false
        return f, e.full == true, f and (FStyles.valid(e.foil) and e.foil or "foil") or nil
    end
    local pr = V.profile
    if not pr then return false, false end
    return (pr.foils and (pr.foils[id] or 0) > 0) or false, (pr.fullarts and (pr.fullarts[id] or 0) > 0) or false
end

-- Estilo de foil de una carta: el que pida la vista (o.foilStyle: la copia concreta, p. ej. la que sale de un sobre o
-- la que miras en el álbum) y si no, el de tus copias foil (data/foilstyles.lua: el que elegiste en el álbum o el más
-- raro que tengas). Sin copias con estilo (cartas de otros, vistas de ejemplo), uno estable por hash del id.
-- Devuelve el nombre ("foil", "gold", "holo", "frost", "poly", "aurora", "glass" o "eclipse").
function V.foilStyle(id, forced)
    return FX.styleOf(id, forced or FStyles.shown(V.profile, id) or nil)
end

-- Ficha con marco propio de un mod: la misma composición que la carta completa (ilustración en el
-- hueco del marco, nombre arriba, caja de texto abajo) a tamaño de ficha.
local function drawStyledToken(id, up, card, st, im, tint, rar)
    local W, H = V.TW, V.TH
    local fx, fy = W / V.CW, H / V.CH
    T.rrect(0, 0, W, H, 16, {.03,.02,.04})
    V.art(id, 16 * fx, 52 * fy, (V.CW - 32) * fx, 201 * fy, .42)
    textBox(card, 16 * fx, 291 * fy, (V.CW - 32) * fx, 115 * fy)
    local fw, fh = im.frame:getDimensions()
    T.color({1,1,1}); g.draw(im.frame, 0, 0, 0, W / fw, H / fh)
    local name = card.name .. (up and "+" or "")
    local size = 17
    while T.width(name, "display", size) > W - 60 and size > 11 do size = size - 1 end
    T.shadowText(name, 30, 12 * fy + (34 * fy - T.font("display", size):getHeight()) / 2 + 1, "display", size,
        st.nameColor or (up and T.gold or T.paper), W - 60, "center")
    local kw = C.keywordLine(id)
    local ink = st.textColor
    local line, kind, size2, col = kw, "bold", 20, ink or T.gold
    if kw == "" then
        line = card.death and "Al morir" or card.turn and "Cada turno" or card.aura and "Aura" or card.combo and "Combo" or ""
        kind, size2, col = "ui", 19, ink or T.muted
    end
    if line ~= "" then
        if ink then T.rich(line, 70, 262 * fy, kind, size2, col, W - 140, "center")
        else V.richShadow(line, 70, 262 * fy, kind, size2, col, W - 140, "center") end
    end
    T.suitIcon(card.suit, W / 2, 312 * fy, 12, tint, .8)
end

local function drawToken(id, up)
    local card = C.byId[id]
    local W, H = V.TW, V.TH
    local tint, dark, rar = frameColors(card)
    local st, im = styleImages(card)
    st = st or {}
    if im.frame then return drawStyledToken(id, up, card, st, im, tint, rar) end
    -- marco en pixel art: esquinas en escalón con píxeles gruesos (6 unidades = ~3 px en pantalla)
    local Q = 6
    local O = {.03,.02,.04}
    T.color(O); V.chamfer(0, 0, W, H, 3, Q)
    T.color(T.mix(rar, {0,0,0}, .35)); V.chamfer(Q, Q, W - 2 * Q, H - 2 * Q, 2, Q)
    T.color(rar); V.chamfer(Q, Q, W - 2 * Q, H - 3 * Q, 2, Q)
    T.color(O); V.chamfer(2 * Q, 2 * Q, W - 4 * Q, H - 4 * Q, 2, Q)
    T.color(T.mix(dark, {.02,.01,.03}, .3)); V.chamfer(2 * Q + 2, 2 * Q + 2, W - 4 * Q - 4, H - 4 * Q - 4, 1, Q)
    -- ilustración grande: el personaje ocupa casi todo; el nombre va pequeño encima, abajo
    V.art(id, 16, 16, W - 32, 242, .42)
    -- esquinas de la ilustración recortadas en escalón
    T.color(O)
    for _, c in ipairs({{16, 16, 1, 1}, {W - 16 - Q, 16, -1, 1}}) do
        g.rectangle("fill", c[1], c[2], Q, Q)
    end
    -- filete oscuro alrededor de la ilustración: el arte nunca asoma sobre el marco
    g.setLineWidth(2); T.color(O); g.rectangle("line", 15, 15, W - 30, 244); g.setLineWidth(1)
    T.vgrad(16, 196, W - 32, 62, {0,0,0}, .8, true)
    T.color({.04,.03,.06}, .96); V.chamfer(16, 258, W - 32, 82, 1, Q)
    T.color(T.mix(tint, {0,0,0}, .2), .7)
    g.rectangle("fill", 16 + Q, 258, W - 32 - 2 * Q, 2)
    local name = card.name .. (up and "+" or "")
    local size = 18
    while T.width(name, "display", size) > W - 40 and size > 12 do size = size - 1 end
    T.shadowText(name, 12, 252 - T.font("display", size):getHeight() - 4, "display", size, st.nameColor or (up and T.gold or T.paper), W - 24, "center")
    local kw = C.keywordLine(id)
    if kw ~= "" then T.rich(kw, 70, 268, "bold", 20, T.gold, W - 140, "center")
    else
        local tag = card.death and "Al morir" or card.turn and "Cada turno" or card.aura and "Aura" or card.combo and "Combo"
        if tag then T.text(tag, 70, 268, "ui", 19, T.muted, W - 140, "center") end
    end
    T.suitIcon(card.suit, W / 2, 316, 12, tint, .8)
end

-- Cosméticos equipados (dorsos, marcos...): los conecta Vesperal Online (online/cosmetics.lua) sin que la vista dependa de
-- él. V.cos.mine(kind) -> id equipado por ti; V.cos.of(who, kind) -> id de otro jugador (who = su ficha de partida);
-- V.cos.image(id) -> imagen del cosmético o nil. Sin la capa online todo queda con el dibujo del juego.
V.cos = nil
-- Id del cosmético de `kind` para un dueño: owner nil = tú; false = nadie (dibujo del juego); tabla = otro jugador;
-- cadena = el id del cosmético ya resuelto.
function V.cosId(kind, owner)
    if owner == false then return nil end
    if type(owner) == "string" then return owner end
    local c = V.cos
    if not c then return nil end
    local ok, id
    if owner == nil then ok, id = pcall(c.mine, kind) else ok, id = pcall(c.of, owner, kind) end
    return ok and id or nil
end
function V.cosImage(kind, owner)
    local id = V.cosId(kind, owner)
    local c = V.cos
    if not (id and c and c.image) then return nil end
    local ok, img = pcall(c.image, id)
    return ok and img or nil
end

local function drawBack(owner)
    local W, H = V.CW, V.CH
    local own = V.cosImage("card_back", owner)
    if own then
        -- dorso equipado (cosmético 5:7): el mismo marco que el dorso del juego
        T.rrect(0, 0, W, H, 20, {.03,.02,.04})
        T.drawCover(own, 9, 9, W - 18, H - 18)
        g.setLineWidth(10); T.rrect(4, 4, W - 8, H - 8, 18, {.03,.02,.04}, 1, "line")
        g.setLineWidth(3); T.rrect(4.5, 4.5, W - 9, H - 9, 17, T.gold, .9, "line")
        g.setLineWidth(1)
        return
    end
    local custom = T.image("art/ui/reverso.png")
    if custom then
        -- mismo marco que la cara: borde oscuro redondeado, la imagen dentro y filete dorado
        T.rrect(0, 0, W, H, 20, {.03,.02,.04})
        T.drawCover(custom, 9, 9, W - 18, H - 18)
        g.setLineWidth(10); T.rrect(4, 4, W - 8, H - 8, 18, {.03,.02,.04}, 1, "line")
        g.setLineWidth(3); T.rrect(4.5, 4.5, W - 9, H - 9, 17, T.gold, .9, "line")
        g.setLineWidth(1); T.rrect(10.5, 10.5, W - 21, H - 21, 13, T.gold, .45, "line")
        return
    end
    T.rrect(0, 0, W, H, 20, {.03,.02,.04})
    T.rrect(3, 3, W - 6, H - 6, 18, {.12,.07,.20})
    T.vgrad(3, 3, W - 6, H - 6, {.45,.22,.55}, .35)
    g.setLineWidth(3); T.rrect(4.5, 4.5, W - 9, H - 9, 17, T.gold, .8, "line")
    g.setLineWidth(1.5); T.rrect(16.5, 16.5, W - 33, H - 33, 11, T.gold, .45, "line")
    for i = 0, 11 do
        local an = i * math.pi / 6
        T.star(W/2 + math.cos(an) * 92, H/2 + math.sin(an) * 92, 6, T.gold, .7)
    end
    g.setLineWidth(2)
    T.color(T.gold, .7); g.circle("line", W/2, H/2, 72, 48)
    T.color(T.gold, .35); g.circle("line", W/2, H/2, 112, 48)
    g.setLineWidth(1)
    T.suitIcon(4, W/2, H/2, 46, T.gold, .9)
    T.star(W/2, 46, 10, T.gold); T.star(W/2, H - 46, 10, T.gold)
end

V.pokerInk = {{.78,.20,.12},{.10,.42,.72},{.15,.52,.20},{.45,.24,.70}}
-- Arte opcional de ChatGPT en art/poker/ (ver PROMPTS-ChatGPT.txt):
--   <baraja>_cara.png       cara en blanco de esa baraja (marco, sin números)
--   <baraja>_J/Q/K/A.png    ilustración de figura de esa baraja (o figura_J.png... genéricas)
--   especial_dorada/cristal/acero.png   cara de las cartas especiales
--   comodin.png             carta comodín completa
local MODIMG = {gold="dorada", glass="cristal", steel="acero", ruby="rubi", hex="hechizo"}
local function pokerImg(name) return T.image("art/poker/" .. name .. ".png") end
local function fitImg(img, x, y, w, h)
    T.drawCover(img, x, y, w, h)   -- sin estirar
end

local function drawPokerArt(card, W, H)
    local r, s, mod = card.r, card.s, card.mod
    local st = card.st or V.pokerStyle or "clasica"
    if mod == "curse" then
        local img = pokerImg("maldita")
        if img then fitImg(img, 0, 0, W, H); return true end
        return false
    end
    if mod == "wild" then
        local img = pokerImg(st .. "_comodin") or pokerImg("comodin")   -- cada baraja con su comodín
        if img then fitImg(img, 0, 0, W, H); return true end
        return false
    end
    local bg
    if mod then bg = MODIMG[mod] and pokerImg("especial_" .. MODIMG[mod]) else bg = pokerImg(st .. "_cara") end
    if not bg then return false end
    fitImg(bg, 0, 0, W, H)
    local ink = V.pokerInk[s]
    if mod == "ruby" then ink = {1,.9,.82} end   -- la cara de rubí es oscura: números claros
    local name = PK.rankName[r]
    if r >= 11 then
        local fig = pokerImg(st .. "_" .. name) or pokerImg("figura_" .. name)
        if fig then fitImg(fig, W * .2, H * .2, W * .6, H * .6) end
        T.suitIcon(s, W / 2, H * .82, 14, ink)
    else
        T.suitIcon(s, W / 2 + 6, H / 2 + 22, 34, ink)
    end
    T.text(name, 10, 6, "num", 30, ink, 50, "center")
    T.suitIcon(s, 35, 62, 12, ink)
    g.push(); g.translate(W, H); g.rotate(math.pi)
    T.text(name, 10, 6, "num", 30, ink, 50, "center")
    g.pop()
    return true
end

local function drawPoker(card)
    local r, s, mod = card.r, card.s, card.mod
    local W, H = V.PW, V.PH
    if drawPokerArt(card, W, H) then return end
    local face = {.97,.93,.84}
    if mod == "gold" then face = {1,.88,.55}
    elseif mod == "glass" then face = {.80,.93,1}
    elseif mod == "steel" then face = {.78,.81,.86}
    elseif mod == "wild" then face = {.30,.16,.42}
    elseif mod == "ruby" then face = {1,.78,.80}
    elseif mod == "hex" then face = {.82,.95,.74}
    elseif mod == "curse" then face = {.16,.08,.20} end
    T.rrect(0, 0, W, H, 12, {.10,.07,.06})
    T.rrect(2, 2, W - 4, H - 4, 11, face, mod == "glass" and .85 or 1)
    T.vgrad(2, 2, W - 4, H * .4, {1,1,1}, mod == "wild" and .15 or .5)
    local ink = V.pokerInk[s]
    if mod == "wild" then
        g.setLineWidth(3); T.rrect(7, 7, W - 14, H - 14, 8, T.gold, .8, "line"); g.setLineWidth(1)
        T.relicIcon(16, W / 2, H / 2 - 8, 34)
        T.text("COMODÍN", 0, H - 52, "display", 18, T.gold, W, "center")
        T.star(22, 24, 10, T.gold); T.star(W - 22, H - 24, 10, T.gold)
        return
    end
    if mod == "curse" then
        g.setLineWidth(3); T.rrect(7, 7, W - 14, H - 14, 8, {.55,.3,.65}, .9, "line"); g.setLineWidth(1)
        local cx, cy = W / 2, H / 2 - 10
        T.color({.75,.45,.9}, .9); g.ellipse("line", cx, cy, 30, 16, 24)
        T.color({.9,.6,1}); g.circle("fill", cx, cy, 8, 16)
        T.color({.05,.02,.08}); g.circle("fill", cx, cy, 4, 12)
        for k = -2, 2 do T.color({.6,.35,.75}, .8); g.line(cx + k * 10, cy + 18, cx + k * 12, cy + 34) end
        T.text("MALDITA", 0, H - 50, "display", 17, {.85,.6,1}, W, "center")
        return
    end
    local frame = mod == "gold" and {.80,.55,.12} or mod == "steel" and {.35,.38,.44} or mod == "glass" and {.35,.65,.9}
        or mod == "ruby" and {.8,.12,.25} or mod == "hex" and {.35,.65,.25} or ink
    g.setLineWidth(mod and 4 or 2); T.rrect(7, 7, W - 14, H - 14, 8, frame, mod and .9 or .35, "line"); g.setLineWidth(1)
    local name = PK.rankName[r]
    T.text(name, 10, 6, "num", 30, ink, 50, "center")
    T.suitIcon(s, 35, 62, 12, ink)
    T.suitIcon(s, W / 2 + 6, H / 2 + 22, 34, ink)
    g.push(); g.translate(W, H); g.rotate(math.pi)
    T.text(name, 10, 6, "num", 30, ink, 50, "center")
    g.pop()
    if mod == "glass" then
        T.color({1,1,1}, .7); g.setLineWidth(2)
        g.line(W * .62, 8, W * .55, H * .35, W * .7, H * .5, W * .6, H * .8)
        g.line(W * .55, H * .35, W * .4, H * .42)
        g.setLineWidth(1)
    elseif mod == "steel" then
        for _, p in ipairs({{14, 14}, {W - 14, 14}, {14, H - 14}, {W - 14, H - 14}}) do
            T.color({.25,.27,.3}); g.circle("fill", p[1], p[2], 4, 10)
        end
    elseif mod == "gold" then
        T.star(W - 20, 22, 8, {1,1,1}); T.star(20, H - 22, 6, {1,1,1})
    elseif mod == "ruby" then
        local function gem(x, y, r)
            T.color({.85,.1,.25}); g.polygon("fill", x, y - r, x + r, y, x, y + r, x - r, y)
            T.color({1,.6,.7}); g.polygon("fill", x, y - r, x + r * .5, y - r * .3, x, y)
        end
        gem(W - 20, 24, 9); gem(20, H - 24, 7)
        T.text("x1,5", W - 52, H - 34, "display", 14, {.8,.1,.25}, 40, "right")
    elseif mod == "hex" then
        T.color({.3,.6,.2}, .8); g.setLineWidth(2)
        g.circle("line", W - 22, 24, 9, 16); g.line(W - 22, 15, W - 22, 33); g.line(W - 31, 24, W - 13, 24)
        g.setLineWidth(1)
    end
end

-- Dibujo en pantalla (directo, sin lienzos) ---------------------------------
-- Cartas «en gris» (no es tu turno): sombreador que desatura y oscurece todo lo que se pinte mientras está puesto.
local GRAY_SRC = [[
extern number amt;
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
    vec4 t = Texel(tex, tc) * col;
    float l = dot(t.rgb, vec3(0.299, 0.587, 0.114));
    return vec4(mix(t.rgb, vec3(l), amt) * (1.0 - 0.34 * amt), t.a);
}
]]
local grayShader
function V.grayShader()
    if grayShader == nil then
        local ok, sh = pcall(g.newShader, GRAY_SRC)
        grayShader = ok and sh or false
        if grayShader then pcall(grayShader.send, grayShader, "amt", .88) end
    end
    return grayShader or nil
end
-- Ejecuta fn con el gris puesto (si el sombreador no compila, se atenúa con T.gDim como antes).
local function inGray(fn)
    local sh = V.grayShader()
    if not sh then
        local od = T.gDim; T.gDim = od * .55; fn(); T.gDim = od
        return
    end
    local prev, pg = g.getShader(), T.gGray
    g.setShader(sh); T.gGray = true
    local ok, err = pcall(fn)
    g.setShader(prev); T.gGray = pg
    if not ok then error(err, 0) end
end
V.inGray = inGray
-- Carta en negativo (cartas «invertidas»): toda la carta, no solo la ilustración; las insignias van aparte y no se invierten.
local INV_SRC = [[
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
    vec4 t = Texel(tex, tc) * col;
    // solo lo opaco de la carta: la sombra suave del marco (semitransparente) no se aclara al invertir
    float k = smoothstep(0.55, 0.92, t.a);
    return vec4(mix(t.rgb, vec3(1.0) - t.rgb, k), t.a);
}
]]
local invShader
local function inInvert(fn)
    if invShader == nil then
        local ok, sh = pcall(g.newShader, INV_SRC)
        invShader = ok and sh or false
    end
    if not invShader then fn(); return end
    local prev = g.getShader()
    g.setShader(invShader)
    local ok, err = pcall(fn)
    g.setShader(prev)
    if not ok then error(err, 0) end
end

-- ===== Criatura aturdida: cinta de peligro animada alrededor de la carta =====
-- La cinta es una malla que da la vuelta a la carta; cada vértice lleva su distancia recorrida por el perímetro (u) y la
-- distancia hacia fuera (v): el sombreador pinta franjas diagonales amarillas y negras que avanzan por todo el contorno.
local HAZ_SRC = [[
extern number shift;
extern number period;
extern number band;
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
    float k = fract((tc.x + tc.y - shift) / period);
    float a = smoothstep(0.0, 0.06, k) * (1.0 - smoothstep(0.5, 0.56, k));
    vec3 c = mix(vec3(0.08, 0.06, 0.05), vec3(1.0, 0.80, 0.12), a);
    float e = band - tc.y;
    if (e < 1.2) c = vec3(0.05, 0.035, 0.03);
    return vec4(c, 1.0) * col;
}
]]
local hazShader
local function getHaz()
    if hazShader == nil then
        local ok, sh = pcall(g.newShader, HAZ_SRC)
        hazShader = ok and sh or false
    end
    return hazShader or nil
end
local hazMeshes = setmetatable({}, {__mode = "v"})
-- Malla del anillo entre el rectángulo redondeado interior (x0,y0,w0,h0, radio r0) y el exterior (crecido `out`).
local function hazMesh(x0, y0, w0, h0, r0, out, period)
    local key = string.format("%.1f/%.1f/%.1f/%.1f/%.1f/%.1f/%.2f", x0, y0, w0, h0, r0, out, period)
    local m = hazMeshes[key]
    if m then return m end
    local N = 8
    local cs = {{x0 + w0 - r0, y0 + r0, -math.pi / 2}, {x0 + w0 - r0, y0 + h0 - r0, 0},
        {x0 + r0, y0 + h0 - r0, math.pi / 2}, {x0 + r0, y0 + r0, math.pi}}
    local pts = {}
    for _, c in ipairs(cs) do
        for i = 0, N do
            local an = c[3] + i / N * math.pi / 2
            pts[#pts + 1] = {c[1], c[2], math.cos(an), math.sin(an)}
        end
    end
    -- longitud por la línea media; el periodo se ajusta para que las franjas cierren sin costura
    local mid = r0 + out / 2
    local total, us = 0, {0}
    for i = 2, #pts + 1 do
        local a, b = pts[i - 1], pts[(i - 1) % #pts + 1]
        local ax, ay = a[1] + a[3] * mid, a[2] + a[4] * mid
        local bx, by = b[1] + b[3] * mid, b[2] + b[4] * mid
        total = total + math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
        us[i] = total
    end
    local n = math.max(4, math.floor(total / period + .5))
    local verts = {}
    for i = 1, #pts + 1 do
        local p = pts[(i - 1) % #pts + 1]
        local u = us[i] * (n * period) / total
        verts[#verts + 1] = {p[1] + p[3] * r0, p[2] + p[4] * r0, u, 0, 1, 1, 1, 1}
        verts[#verts + 1] = {p[1] + p[3] * (r0 + out), p[2] + p[4] * (r0 + out), u, out, 1, 1, 1, 1}
    end
    m = g.newMesh(verts, "strip", "static")
    hazMeshes[key] = m
    return m
end
-- Cinta de peligro alrededor de una carta de (x, y, w, h) en las coordenadas actuales. shape(x, y, w, h) pinta su silueta
-- exacta (esquinas en escalón): con stencil la cinta va pegada al borde, sin huecos ni solapes. cr = radio aproximado de
-- las esquinas, bw = ancho de la cinta. t = tiempo (nil: quieta).
function V.hazardTape(x, y, w, h, cr, bw, shape, t, a)
    local sh = getHaz()
    local period = bw * 2.2
    local ins = shape and cr or 0     -- con silueta, la malla empieza por dentro y el stencil la recorta
    local r0 = shape and math.max(1, cr * .5) or cr
    local mesh = hazMesh(x + ins, y + ins, w - 2 * ins, h - 2 * ins, r0, bw + ins + (shape and 0 or 0), period)
    local band = bw + ins
    local prevSh = g.getShader()
    local stencilOn = false
    if shape then
        stencilOn = pcall(function()
            g.stencil(function()
                g.setShader()
                -- contorno exterior en escalón (la silueta crecida) = 1, la carta = 0
                shape(x - bw, y - bw, w + 2 * bw, h + 2 * bw, true)
            end, "replace", 1)
            g.stencil(function() g.setShader(); shape(x, y, w, h) end, "replace", 0, true)
            g.setStencilTest("equal", 1)
        end)
        if not stencilOn then
            pcall(g.setStencilTest)
            mesh = hazMesh(x, y, w, h, cr, bw, period); band = bw
        end
    end
    local r, gg, b, al = g.getColor()
    if sh then
        pcall(sh.send, sh, "shift", t and (t * bw * 2.4) % (period * 1000) or 0)
        pcall(sh.send, sh, "period", period)
        pcall(sh.send, sh, "band", band)
        g.setShader(sh)
        g.setColor(1, 1, 1, (a or 1) * T.gAlpha)
        g.draw(mesh)
    else
        T.color({1,.80,.12}, a); g.draw(mesh)
    end
    g.setShader(prevSh)
    if stencilOn then g.setStencilTest() end
    g.setColor(r, gg, b, al)
end

-- Icono de aturdida: art/iconos/aturdido.png (128x128, fondo transparente) o, mientras no exista, un triángulo de peligro
-- dibujado (amarillo con borde oscuro y un signo de prohibido). Centrado en (cx, cy) con tamaño `size`.
function V.stunIcon(cx, cy, size, t, a)
    local sc, rot = 1, 0
    if t then sc = 1 + .07 * math.sin(t * 4.2); rot = .07 * math.sin(t * 2.1) end
    g.push(); g.translate(cx, cy); g.rotate(rot); g.scale(sc)
    local img = T.image("art/iconos/aturdido.png")
    if img then
        local iw, ih = img:getDimensions()
        T.color({1,1,1}, a)
        g.draw(img, 0, 0, 0, size / iw, size / ih, iw / 2, ih / 2)
    else
        local s = size / 2
        local function tri(k, dy) return {0, -s * k + dy, s * k * 1.08, s * .78 * k + dy, -s * k * 1.08, s * .78 * k + dy} end
        T.color({0,0,0}, .35 * (a or 1)); g.polygon("fill", tri(1, s * .1))
        T.color({.10,.06,.04}, a); g.polygon("fill", tri(1, 0))
        T.color({1,.80,.12}, a); g.polygon("fill", tri(.74, s * .06))
        T.color({1,.95,.6}, a); g.polygon("fill", 0, -s * .56, s * .2, -s * .25, -s * .2, -s * .25)
        -- signo de prohibido: aro y barra en diagonal
        local cy0, rr = s * .2, s * .34
        g.setLineWidth(math.max(1.5, s * .13))
        T.color({.10,.06,.04}, a); g.circle("line", 0, cy0, rr, 24)
        g.line(-rr * .7, cy0 + rr * .7, rr * .7, cy0 - rr * .7)
        g.setLineWidth(1)
    end
    g.pop()
end
-- Tiempo para las animaciones de la cinta (nil si el jugador quitó las animaciones).
function V.animTime()
    local op = V.profile and V.profile.options or nil
    if op and op.motion == false then return nil end
    return love.timer.getTime()
end

-- ===== Capa «pop-out» (profundidad) =====
-- art/pop/<id>_pop.png (misma medida y alineación que art/ilustraciones/<id>.png) y art/pop/<id>_fullart_pop.png (que art/fullart/<id>.png)
-- llevan solo el motivo recortado. Se dibuja ENCIMA de toda la carta (marco, texto, insignias) con el mismo mapeo que la ilustración,
-- sin el recorte de la ventana (solo se deja salir hacia arriba y a los lados), con un poco de paralaje y una sombra suave.
-- Se hornea una vez por carta (se recorta la ventana ampliada de la capa) y se cachea; sin fichero no cuesta nada.
V.POP_MIN_W = 60            -- las cartas más pequeñas no llevan capa
V.POP_PARALLAX = 3.5        -- unidades de carta (a ancho 300 = 3,5 px)
V.popLoader = nil           -- solo para pruebas: function(id, full) -> ImageData | nil (en vez de leer art/pop/)
local popData, popDataF, popBaked = {}, {}, {}
local function popLoad(id, full)
    local tb = full and popDataF or popData
    local d = tb[id]
    if d ~= nil then return d end
    d = false
    if V.popLoader then d = V.popLoader(id, full) or false
    else
        local path = "art/pop/" .. id .. (full and "_fullart" or "") .. "_pop.png"
        if love.filesystem.getInfo(path) then
            local ok, r = pcall(love.image.newImageData, path)
            if ok and r then d = r end
        end
    end
    tb[id] = d
    return d
end

-- Capa pop de una ilustración: misma ventana que V.art, ampliada hacia arriba y los lados. Se dibuja con un quad de la imagen de
-- la capa (sin hornear nada píxel a píxel): suave y sin coste de carga.
local function bakeFace(id, ax, ay, aw, ah, fy)
    local d = popLoad(id, false)
    if not d then return false end
    local info = A.info(id)
    if not info or info.kind ~= "own" or info.rid ~= id then return false end   -- solo ilustraciones propias (la capa casa con ellas)
    local v = A.view(id, aw, ah, fy, false, 0)
    if not v then return false end
    local c = v.crop
    local kx, ky = c[3] / aw, c[4] / ah                     -- píxeles de la ilustración por unidad de carta
    local el = 10
    local et = math.min(.18 * V.CH, ay + 10)
    local pw, ph = d:getWidth(), d:getHeight()
    local rx, ry = pw / info.iw, ph / info.ih
    local x0 = math.max(0, math.floor((c[1] - el * kx) * rx))
    local y0 = math.max(0, math.floor((c[2] - et * ky) * ry))
    local x1 = math.min(pw, math.ceil((c[1] + c[3] + el * kx) * rx))
    local y1 = math.min(ph, math.ceil((c[2] + c[4]) * ry))
    if x1 <= x0 or y1 <= y0 then return false end
    local ok, im = pcall(g.newImage, d, {mipmaps = true})
    if not ok or not im then ok, im = pcall(g.newImage, d) end
    if not ok or not im then return false end
    V.smooth(im)
    return {img = im, q = g.newQuad(x0, y0, x1 - x0, y1 - y0, pw, ph), x = ax + (x0 / rx - c[1]) / kx, y = ay + (y0 / ry - c[2]) / ky,
        s = 1 / (rx * kx), sy = 1 / (ry * ky)}
end

-- Capa pop de un full art (imagen sin pixelar, recortada para cubrir la carta menos 5 px de marco).
local function bakeFull(id, fimg)
    local d = popLoad(id, true)
    if not d then return false end
    local iw, ih = fimg:getDimensions()
    local W, H = V.CW, V.CH
    local aw, ah = W - 10, H - 10
    local sc = math.max(aw / iw, ah / ih)
    local pw, ph = d:getWidth(), d:getHeight()
    local rx, ry = pw / iw, ph / ih
    local cx0, cy0 = (iw - aw / sc) / 2, (ih - ah / sc) / 2     -- ventana en píxeles de la ilustración
    local el, et = 8 / sc, .08 * H / sc
    local x0 = math.max(0, math.floor((cx0 - el) * rx))
    local y0 = math.max(0, math.floor((cy0 - et) * ry))
    local x1 = math.min(pw, math.ceil((cx0 + aw / sc + el) * rx))
    local y1 = math.min(ph, math.ceil((cy0 + ah / sc) * ry))
    if x1 <= x0 or y1 <= y0 then return false end
    local out = love.image.newImageData(x1 - x0, y1 - y0)
    out:paste(d, 0, 0, x0, y0, x1 - x0, y1 - y0)
    local ok2, im = pcall(g.newImage, out, {mipmaps = true})
    if not ok2 or not im then im = g.newImage(out) end
    V.smooth(im)
    return {img = im, x = 5 + (x0 / rx - cx0) * sc, y = 5 + (y0 / ry - cy0) * sc, s = sc / rx, sy = sc / ry}
end

-- Capa pop de una carta (o false). kind: «full» (full art / ficha del tablero) o «face» (cara normal).
local function popFor(id, asFull)
    local key = asFull and ("f/" .. id) or id
    local sp = popBaked[key]
    if sp ~= nil then return sp end
    sp = false
    local cd = C.byId[id]
    if cd and not cd.mod then
        local ok, r = pcall(function()
            if asFull then
                local fimg = T.image("art/fullart/" .. id .. ".png")
                if fimg then return bakeFull(id, fimg) end
                return bakeFace(id, 5, 5, V.CW - 10, V.CH - 10, .3)
            end
            return bakeFace(id, 16, 52, V.CW - 32, 201, .45)
        end)
        if ok and r then sp = r elseif not ok then print("pop: " .. tostring(r)) end
    end
    popBaked[key] = sp
    return sp
end
-- Ya sabe de antemano si una carta tiene capa pop (barato: una búsqueda en tabla tras la primera vez).
local function hasPop(id, asFull)
    if popData[id] == false and popDataF[id] == false then return false end
    return popFor(id, asFull)
end

-- Inclinación (-1..1) con la que se desplazan las capas de profundidad: la 3D de la carta si la lleva, si no la del ratón cerca.
local function popTilt(o, x, y, w, ft)
    local tx, ty = 0, 0
    if V.animTime() then
        ft = ft or o.tilt
        if ft then tx, ty = ft[1] or 0, ft[2] or 0
        elseif not o.board and V.mx and V.my then
            local H = V.CH
            local dx, dy = (V.mx - x) / (w * 1.3), (V.my - y) / (w * 1.3 * H / V.CW)
            local kk = math.max(0, math.min(1, 1.6 - math.sqrt(dx * dx + dy * dy) * 1.1))
            tx, ty = math.max(-1, math.min(1, dx)) * kk, math.max(-1, math.min(1, dy)) * kk
        end
    end
    return tx, ty
end

-- ===== Capas con parallax =====
-- (a) BlackCard (Jester), art/blackcard/<id>/, todo opcional, 1024x768 alineado (pecho para arriba), de atrás a delante:
--     fondo_lejano.png (opaco; o fondo.png), fondo_medio.png, fondo_cerca.png, cuerpo.png / cuerpo_brazos_cruzados.png,
--     cara_<estado>.png (neutra, mona, euforica, feliz, triste, coqueta, tsundere, asco, enfado, impaciente, sorprendida),
--     pupilas.png (solo iris, centradas) y adornos.png.
--     Los fondos y los adornos se recortan a la ventana de la ilustración; SOLO la figura (cuerpo, cara, pupilas) puede asomar un poco
--     por arriba y por el lado hacia el que se inclina la carta, con su sombra sobre el marco.
-- (b) Cartas nuevas Míticas y Arcanas (ids s1_101+, s2_101+, s3_101+, s4_201+): art/capas/<id>/fondo.png (opaco), figura.png y
--     delante.png (transparentes). Todo recortado a la ventana, con parallax ligado a la inclinación 3D.
-- Sin ficheros se usa la ilustración normal. El recorte se hace moviendo la ventana de origen de la imagen (quad), sin lienzos ni
-- stencil. Solo se piden las imágenes de cartas visibles y grandes (V.LAYER_MIN_W / V.BLACK_MIN_W).
V.BLACK_FACES = {"neutra", "mona", "euforica", "feliz", "triste", "coqueta", "tsundere", "asco", "enfado", "impaciente", "sorprendida"}
-- Expresiones OPCIONALES (solo si existe figura_<estado>.png / cara_<estado>.png; si no, se usa la más parecida de la lista):
V.BLACK_FACES_EXTRA = {"risa", "picara", "beso", "enamorada", "sonrojada", "orgullosa", "pensativa", "celosa", "avergonzada", "asustada", "aburrida", "dormida", "gatito", "flipada"}
V.LAYER_MIN_W, V.BLACK_MIN_W = 140, 100
local LC = {on = false}        -- contexto del V.card que se está pintando (lo fija V.card antes de dibujar el cuerpo)
V.LC = LC
LC.fallback = {risa = {"euforica", "feliz"}, picara = {"coqueta"}, beso = {"coqueta"}, enamorada = {"coqueta"},
    sonrojada = {"tsundere", "coqueta"}, orgullosa = {"feliz", "euforica"}, pensativa = {"impaciente"}, celosa = {"enfado", "asco"},
    avergonzada = {"tsundere", "triste"}, asustada = {"sorprendida"}, aburrida = {"impaciente"}, dormida = {"aburrida", "impaciente"}, gatito = {"picara", "coqueta", "feliz"}, flipada = {"sorprendida", "risa"}}
local layerSets, blackSets, blackSt, qcache = {}, {}, {}, {}
local blackSweep = 0
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function smoothstep(k) k = clamp(k, 0, 1); return k * k * (3 - 2 * k) end

-- Dibuja img cubriendo (x, y, w, h) con la imagen desplazada (ox, oy) unidades de carta, recortada a ese rectángulo.
-- m = margen (unidades) que se reserva alrededor para poder desplazarla sin enseñar el borde de la imagen.
local function layer(img, x, y, w, h, ox, oy, m)
    local iw, ih = img:getDimensions()
    local sc = math.max((w + 2 * m) / iw, (h + 2 * m) / ih)
    local vw, vh = w / sc, h / sc
    local cx = clamp((iw - vw) / 2 - ox / sc, 0, iw - vw)
    local cy = clamp((ih - vh) / 2 - oy / sc, 0, ih - vh)
    local q = qcache[img]
    if not q then q = g.newQuad(cx, cy, vw, vh, iw, ih); qcache[img] = q else q:setViewport(cx, cy, vw, vh) end
    g.draw(img, q, x, y, 0, sc, sc)
end

local function triSet(id)
    local s = layerSets[id]
    if s == nil then
        s = false
        local cd = C.byId[id]
        local suit, n = id:match("^s(%d)_(%d+)$")
        suit, n = tonumber(suit), tonumber(n)
        if cd and not cd.mod and suit and (cd.rarity or 1) >= 3 and n >= (suit == 4 and 201 or 101) then
            local base = "art/capas/" .. id .. "/"
            local fo = T.image(base .. "fondo.png")
            if fo then s = {fondo = V.smooth(fo), figura = V.smooth(T.image(base .. "figura.png")) or false, delante = V.smooth(T.image(base .. "delante.png")) or false} end
        end
        layerSets[id] = s
    end
    return s
end

local function blackSet(id)
    local s = blackSets[id]
    if s == nil then
        local base = "art/blackcard/" .. id .. "/"
        local function im(n) return V.smooth(T.image(base .. n .. ".png")) or false end
        s = {base = base, caras = {}, lejano = im("fondo_lejano") or im("fondo"), medio = im("fondo_medio"), cerca = im("fondo_cerca"),
            cuerpo = im("cuerpo"), brazos = im("cuerpo_brazos_cruzados"), pupilas = im("pupilas"), adornos = im("adornos")}
        -- figuras completas (figura_<estado>.png: el personaje entero de pecho para arriba, una imagen por expresión): si existen,
        -- se usan en lugar de cuerpo + cara (quedan mejor que una cara pegada sobre un cuerpo con la cara vacía)
        s.fig = im("figura_neutra") and true or false
        s.any = (s.lejano or s.medio or s.cerca or s.cuerpo or s.adornos or s.fig or im("cara_neutra") or im("cara_mona")) and true or false
        blackSets[id] = s
    end
    return s
end
local function blackFace(s, state)
    local im = s.caras[state]
    if im == nil then
        local pre = s.fig and "figura_" or "cara_"
        im = V.smooth(T.image(s.base .. pre .. tostring(state) .. ".png")) or false
        if not im then
            for _, alt in ipairs(LC.fallback[state] or {}) do
                im = V.smooth(T.image(s.base .. pre .. alt .. ".png"))
                if im then break end
            end
        end
        if not im and state ~= "neutra" then im = V.smooth(T.image(s.base .. pre .. "neutra.png")) or false end
        s.caras[state] = im or false
        im = s.caras[state]
    end
    return im
end
-- ¿Existe de verdad el archivo de esta expresión (no un sustituto)? Las reacciones nuevas solo se usan si existe.
function LC.hasFace(s, state)
    s.exact = s.exact or {}
    local v = s.exact[state]
    if v == nil then
        v = T.image(s.base .. (s.fig and "figura_" or "cara_") .. state .. ".png") and true or false
        s.exact[state] = v
    end
    return v
end

-- Cartas pintadas en el fotograma anterior (para que el Jester mire a las de alrededor): lista plana x, y, ancho.
local seenA, seenB, cntA, cntB, seenFr = {}, {}, 0, 0, -1
local function noteCard(x, y, w)
    if w < 70 then return end
    local fr = math.floor(love.timer.getTime() * 60)
    if fr ~= seenFr then seenFr = fr; seenA, seenB, cntB, cntA = seenB, seenA, cntA, 0 end
    seenA[cntA * 3 + 1], seenA[cntA * 3 + 2], seenA[cntA * 3 + 3] = x, y, w
    cntA = cntA + 1
end
local function nearestCard(x, y)
    local best, bx, by = 1e9, nil, nil
    for i = 0, cntB - 1 do
        local cx, cy = seenB[i * 3 + 1], seenB[i * 3 + 2]
        local d = (cx - x) ^ 2 + (cy - y) ^ 2
        if d > 900 and d < best then best, bx, by = d, cx, cy end
    end
    if bx then return bx - x, by - y end
end

-- Texto troleado: durante 1-2 s cambia palabras (o baila letras) de la descripción del Jester. Solo visual.
local PICANTE = {{"Seducir", "Seducirte"}, {"Prisa", "Prisa por verte"}, {"Rebote", "Rebote (contigo no)"}, {"Al entrar", "Al verte"},
    {"daño", "besos"}, {"enemiga", "guapa"}, {"criatura", "cita"}, {"carta", "cartita"}}
local function isAlpha(b) return b and ((b >= 97 and b <= 122) or (b >= 65 and b <= 90)) end
local function dance(s, bucket, seed)
    local t, i, n = {}, 1, #s
    while i <= n do
        local a, b = s:byte(i), s:byte(i + 1)
        if isAlpha(a) and isAlpha(b) and (i * 7 + bucket * 13 + seed) % 5 == 0 then
            t[#t + 1] = s:sub(i + 1, i + 1); t[#t + 1] = s:sub(i, i); i = i + 2
        else t[#t + 1] = s:sub(i, i); i = i + 1 end
    end
    return table.concat(t)
end
function V.tt(s)
    local tr = LC.on and LC.troll
    if not tr or s == "" then return s end
    local el = love.timer.getTime() - tr.t0
    if el < 0 or el > tr.dur then return s end
    local bucket = math.floor(el * 9)
    if el < .3 or el > tr.dur - .3 then return dance(s, bucket, tr.seed) end
    local out, n = s, 0
    for _, r in ipairs(PICANTE) do
        local c
        out, c = out:gsub(r[1], r[2]); n = n + c
    end
    return n > 0 and out or dance(s, bucket, tr.seed)
end

-- Estados de animación del Jester (uno por carta pintada, por hkey): caras, cuerpo, pupilas, respiración, parpadeo, eventos...
local EVENTS = {{"look", 3}, {"read", 2}, {"jingle", 3}, {"hop", 2}, {"wink", 2}, {"peek", 1}, {"picara", 2}, {"orgullosa", 1.5}, {"beso", 1.2}}
LC.needs = {picara = true, orgullosa = true, beso = true}   -- solo si existe su archivo
LC.BORED_T, LC.SLEEP_T = 30, 90          -- segundos sin tocarla: aburrida, y luego dormida
local SOFT = {neutra = true, feliz = true, triste = true, impaciente = true, sorprendida = true}
local function pickEvent(last, usable)
    for _ = 1, 3 do
        local tot, r = 0, nil
        for _, e in ipairs(EVENTS) do if usable(e[1]) then tot = tot + e[2] end end
        local x = love.math.random() * tot
        for _, e in ipairs(EVENTS) do
            if usable(e[1]) then x = x - e[2]; if x <= 0 then r = e[1]; break end end
        end
        r = r or "look"
        if r ~= last then return r end
    end
    return "jingle"
end
local EV_DUR = {look = 1.5, read = 2.3, jingle = 1.2, hop = .7, wink = .9, peek = 1.4, picara = 1.6, orgullosa = 1.8, beso = 1.3}
-- ¿Está el ratón encima de OTRA carta (no esta)? Usa las cartas del fotograma anterior (noteCard).
function LC.mouseOnOther(x, y)
    local mx, my = V.mx, V.my
    if not mx then return false end
    for i = 0, cntB - 1 do
        local cx, cy, cw = seenB[i * 3 + 1], seenB[i * 3 + 2], seenB[i * 3 + 3]
        if (cx - x) ^ 2 + (cy - y) ^ 2 > 100 and math.abs(mx - cx) < cw / 2 and math.abs(my - cy) < cw * .7 then return true end
    end
    return false
end
local rnd = function(a, b) return a + love.math.random() * (b - a) end

local function blackUpdate(id, s, o, x, y, w, key)
    local t = love.timer.getTime()
    local st = blackSt[key]
    local motion = V.animTime() ~= nil
    if not st then
        st = {phi = love.math.random() * 6.28, t = t, nextEv = t + rnd(1.5, 4), nextBlink = t + rnd(1.5, 4), nextSac = t,
            px = 0, py = 0, monaK = 0, fk = 1, bk = 1, dx = 0, dy = 0, rot = 0, sxk = 0, syk = 0, blink = 0, base = o.face or "neutra", lastTouch = t, jealCd = t + 4}
        blackSt[key] = st
    end
    local fr = math.floor(t * 120)
    if st.fr == fr then return st end
    st.fr = fr
    local dt = clamp(t - st.t, 0, .05); st.t = t; st.seen = t
    if t - blackSweep > 4 then
        blackSweep = t
        for k2, v2 in pairs(blackSt) do if t - (v2.seen or 0) > 20 then blackSt[k2] = nil end end
    end
    local base = o.face or "neutra"
    local want, wantBody = base, "cuerpo"
    local tgx, tgy = 0, 0
    local hov = false
    if motion then
        -- ratón encima
        local mx, my = V.mx, V.my
        local over = o.hover
        if over == nil then over = mx ~= nil and not V.blockHover and math.abs(mx - x) < w / 2 and math.abs(my - y) < w * .7 end
        local idleT = t - st.lastTouch
        local asleep = idleT > LC.SLEEP_T and LC.hasFace(s, "dormida")
        local bored = (asleep or idleT > LC.BORED_T) and (LC.hasFace(s, "aburrida") or LC.hasFace(s, "dormida"))
        if over and mx then
            if not st.over then
                st.tsun = (love.math.random() < .28) and t + rnd(2.2, 3) or nil
                st.sonro = (not st.tsun and love.math.random() < .3 and LC.hasFace(s, "sonrojada")) and t + rnd(1.8, 2.6) or nil
                -- despierta de golpe si dormía (o se aburría tanto): un instante sorprendida
                st.wake = (idleT > LC.BORED_T and bored) and t + .9 or nil
                if love.math.random() < .4 then V.blackHovered = {id = id, x = x, y = y, t = t} end
            end
            st.lastTouch = t
            if SOFT[base] then
                hov = true
                if st.wake and t < st.wake then want = "sorprendida"
                elseif st.tsun and t < st.tsun then want, wantBody = "tsundere", "brazos"
                elseif st.sonro and t < st.sonro then want = "sonrojada"
                else want = "mona" end
                tgx, tgy = clamp((mx - x) / (w * .5), -1, 1), clamp((my - y) / (w * .7), -1, 1)
            end
        end
        st.over = over and true or false
        -- celos: el ratón se queda un momento en otra carta
        if mx and not over and LC.mouseOnOther(x, y) then st.otherT = st.otherT or t else st.otherT = nil end
        if st.otherT and t - st.otherT > .5 and t > st.jealCd and SOFT[base] and not st.ev and LC.hasFace(s, "celosa") then
            st.jeal = t + rnd(1.3, 2); st.jealCd = t + rnd(8, 14); st.otherT = nil
        end
        if st.jeal and t >= st.jeal then st.jeal = nil end
        st.bored, st.asleep = bored and SOFT[base] and not over, asleep and SOFT[base] and not over
        -- reacciones al cambiar la cara de fondo (feliz, triste, enfado...)
        if st.base ~= base then st.base = base; st.react = {k = base, t0 = t}; st.lastTouch = t end
        -- eventos de reposo, encadenados con pausas de duración variable
        local ev = st.ev
        if ev and t > ev.t0 + ev.dur then st.ev, ev = nil, nil; st.nextEv = t + rnd(2, 6.5) end
        if not ev and not hov and SOFT[base] and not st.bored and not st.jeal and t >= st.nextEv then
            local k = pickEvent(st.lastEv, function(n)
                if LC.needs[n] and not LC.hasFace(s, n) then return false end
                if n == "beso" and not V.mx then return false end
                return true
            end)
            st.lastEv = k
            ev = {k = k, t0 = t, dur = EV_DUR[k] * rnd(.85, 1.2)}
            st.ev = ev
            if k == "look" then
                local dx, dy = nearestCard(x, y)
                if dx then local d = math.max(1, math.sqrt(dx * dx + dy * dy)); ev.tx, ev.ty = dx / d, dy / d
                else ev.tx, ev.ty = rnd(-1, 1), rnd(-.5, .5) end
            elseif k == "read" then
                ev.tx, ev.ty = 0, .9
                st.troll = {t0 = t + .35, dur = ev.dur - .4, seed = love.math.random(1, 97)}
            end
        end
        if ev and not hov then
            local u = clamp((t - ev.t0) / ev.dur, 0, 1)
            local e = math.sin(u * math.pi)
            if ev.k == "read" and LC.hasFace(s, "pensativa") then want = "pensativa"; tgx, tgy = ev.tx, ev.ty   -- «lee» su descripción pensativa
            elseif ev.k == "look" or ev.k == "read" then want = "mona"; tgx, tgy = ev.tx, ev.ty
            elseif ev.k == "peek" then
                want = "mona"
                if V.mx then tgx, tgy = clamp((V.mx - x) / (w * .5), -1, 1), clamp((V.my - y) / (w * .7), -1, 1) end
            elseif ev.k == "wink" then want = "coqueta"
            elseif ev.k == "picara" or ev.k == "orgullosa" then want = ev.k
            elseif ev.k == "beso" then
                want = "beso"
                if V.mx then tgx = clamp((V.mx - x) / (w * .5), -1, 1) end
            end
            st.evE, st.evK = e, ev.k
        else st.evE = 0 end
        -- sin nada mejor que hacer: celosa, dormida o aburrida (nunca encima del ratón ni de una reacción forzada)
        if not hov and not st.ev and SOFT[base] then
            if st.jeal then want = "celosa"; tgx = clamp(((V.mx or x) - x) / (w * .5), -1, 1)
            elseif st.asleep then want = "dormida"
            elseif st.bored then want = "aburrida" end
        end
        if st.troll and t > st.troll.t0 + st.troll.dur + .1 then st.troll = nil end
    else
        st.ev, st.troll, st.react, st.evE = nil, nil, nil, 0
        st.jeal, st.bored, st.asleep = nil, nil, nil
    end
    -- imágenes de cara y cuerpo con fundido (por identidad de imagen, nunca cambio directo)
    local fimg = blackFace(s, want)
    if want == "mona" and not fimg then fimg = blackFace(s, "neutra") end
    if fimg ~= st.faceImg then st.prevFace, st.faceImg, st.fadeF = st.faceImg, fimg, t end
    local bimg = (not s.fig) and ((wantBody == "brazos" and s.brazos) or s.cuerpo) or nil   -- con figuras completas no hay cuerpo aparte
    if bimg ~= st.bodyImg then st.prevBody, st.bodyImg, st.fadeB = st.bodyImg, bimg, t end
    st.fk = motion and smoothstep((t - (st.fadeF or -9)) / .26) or 1
    st.bk = motion and smoothstep((t - (st.fadeB or -9)) / .3) or 1
    -- pupilas: visibles con la cara mona (se funden), siguen el objetivo con suavizado y pequeños sacádicos
    st.monaK = st.monaK + ((want == "mona" and 1 or 0) - st.monaK) * math.min(1, dt * 9)
    if motion then
        if t >= st.nextSac then st.sacx, st.sacy = rnd(-.25, .25), rnd(-.15, .15); st.nextSac = t + rnd(.9, 2.8) end
        local k = math.min(1, dt * 9)
        st.px = st.px + (clamp(tgx + (st.sacx or 0), -1, 1) - st.px) * k
        st.py = st.py + (clamp(tgy + (st.sacy or 0), -1, 1) - st.py) * k
    else st.px, st.py = 0, 0 end
    -- movimiento del cuerpo: respiración y balanceo siempre; encima, reacciones y eventos (todos con envolvente: sin saltos)
    local dx, dy, rot, sxk, syk, blink = 0, 0, 0, 0, 0, 0
    if motion then
        local ph = st.phi
        dy = -(.5 + .5 * math.sin(t * 1.4 + ph)) * 1.1
        syk = .003 * math.sin(t * 1.4 + ph)
        rot = .010 * math.sin(t * .85 + ph) + .004 * math.sin(t * 3.1 + ph * 2)      -- balanceo del gorro y los cascabeles
        local r = st.react
        if r then
            local u = t - r.t0
            if r.k == "feliz" and u < 1.1 then dy = dy - 4.2 * math.abs(math.sin(u * math.pi / .55)) * (1 - u / 1.1)
            elseif r.k == "triste" and u < 1.8 then local e = math.sin(u / 1.8 * math.pi); dy = dy + 2.4 * e; syk = syk - .014 * e
            elseif r.k == "enfado" and u < 1.3 then local d = 1 - u / 1.3; dx = dx + math.sin(u * 72) * 1.3 * d; rot = rot + math.sin(u * 58) * .01 * d
            elseif r.k == "coqueta" and u < 1.3 then rot = rot - .035 * math.sin(u / 1.3 * math.pi)
            elseif r.k == "asco" and u < 1.2 then dx = dx - 2.2 * math.sin(u / 1.2 * math.pi); rot = rot - .02 * math.sin(u / 1.2 * math.pi)
            elseif r.k == "sorprendida" and u < .8 then dy = dy - 2.5 * math.sin(u / .8 * math.pi); syk = syk + .012 * math.sin(u / .8 * math.pi)
            elseif r.k == "risa" and u < 1.5 then local d = 1 - u / 1.5; dy = dy - 2 * math.abs(math.sin(u * 20)) * d; rot = rot + math.sin(u * 24) * .012 * d
            elseif r.k == "asustada" and u < 1.6 then local d = 1 - u / 1.6; dx = dx + math.sin(u * 80) * .9 * d; syk = syk - .006 * d
            elseif (r.k == "avergonzada" or r.k == "sonrojada") and u < 1.4 then local e = math.sin(u / 1.4 * math.pi); dy = dy + 1.6 * e; rot = rot + .02 * e; syk = syk - .01 * e
            elseif r.k == "orgullosa" and u < 1.3 then local e = math.sin(u / 1.3 * math.pi); dy = dy - 2.2 * e; syk = syk + .01 * e
            elseif (r.k == "enamorada" or r.k == "beso") and u < 1.6 then local e = math.sin(u / 1.6 * math.pi); rot = rot + .03 * math.sin(u * 5) * e; dy = dy - 1.2 * e
            elseif r.k == "celosa" and u < 1.2 then local e = math.sin(u / 1.2 * math.pi); dx = dx + 1.5 * e; rot = rot - .02 * e end
        end
        if base == "euforica" then dy = dy - 1.6 * math.abs(math.sin(t * 5.5)); rot = rot + .02 * math.sin(t * 5.5) end
        if st.ev and st.evE then
            local e = st.evE
            if st.evK == "jingle" then rot = rot + math.sin(t * 14) * .035 * e; dx = dx + math.sin(t * 9) * .5 * e
            elseif st.evK == "hop" then dy = dy - 4.5 * e; syk = syk - .012 * e
            elseif st.evK == "wink" then rot = rot - .025 * e
            elseif st.evK == "picara" then rot = rot - .02 * e; dx = dx + .8 * e
            elseif st.evK == "orgullosa" then dy = dy - 2 * e; syk = syk + .008 * e
            elseif st.evK == "beso" then
                local mx2 = V.mx and clamp((V.mx - x) / w, -1, 1) or 0
                rot = rot + .03 * mx2 * e; dy = dy - 1 * e
            end
        end
        if st.jeal then rot = rot + .015 * math.sin(t * 6) end
        if st.asleep then dy = dy + 1.2; syk = syk + .008 * math.sin(t * .8 + ph) end
        -- parpadeo: rápido y a intervalos irregulares
        if t >= st.nextBlink and not st.asleep then
            st.blinkT = t
            st.nextBlink = t + (love.math.random() < .2 and rnd(.2, .5) or rnd(2.2, 6))   -- a veces parpadea dos veces
        end
        if st.blinkT then
            local u = (t - st.blinkT) / .16
            if u < 1 then blink = math.sin(u * math.pi) else st.blinkT = nil end
        end
    end
    st.dx, st.dy, st.rot, st.sxk, st.syk, st.blink = dx, math.min(dy, .4), rot, sxk, syk, blink
    return st
end

-- Figura del Jester (cuerpo, cara y pupilas) y adornos. Va en la etapa de encima de todo (como la capa pop), así que la figura puede
-- salirse un poco del marco hacia donde se inclina la carta; los adornos se recortan a la ventana (+3 unidades).
local function blackPost(id, asFull, o, x, y, w, ft)
    local s = blackSet(id)
    if not s.any then return end
    local key = tostring(o.hkey or o.fkey or id)
    local st = blackUpdate(id, s, o, x, y, w, key)
    local tx, ty = popTilt(o, x, y, w, ft)
    local W, H = V.CW, V.CH
    local wx, wy, ww, wh = 16, 52, W - 32, 201
    if asFull then wx, wy, ww, wh = 5, 5, W - 10, H - 10 end
    local mag = math.min(1, math.sqrt(tx * tx + ty * ty))
    local zoom = 1 + (asFull and .004 or .012) + (asFull and .012 or .028) * mag
    local px, py = wx + ww / 2 + st.dx + tx * 3, wy + wh + st.dy
    local sx, sy = zoom * (1 + st.sxk), zoom * (1 + st.syk)
    local function plain(img, a, ox, oy)
        local iw, ih = img:getDimensions()
        local sc = math.max(ww / iw, wh / ih)
        T.color({1, 1, 1}, a)
        g.draw(img, ox or 0, oy or 0, 0, sc, sc, iw / 2, ih)
    end
    local function clipped(img, a)
        T.color({1, 1, 1}, a)
        layer(img, -ww / 2, -wh, ww, wh, tx * 2, ty * 2, 4)
    end
    local draw = asFull and clipped or plain
    local function xfade(prev, cur, k, fn)
        local fading = prev and prev ~= cur and k < 1
        if fading then fn(prev, 1 - k * k) end
        if cur then fn(cur, fading and k or 1) end
    end
    g.push()
    g.translate(px, py); g.rotate(st.rot); g.scale(sx, sy)
    local shImg = st.bodyImg or (s.fig and st.faceImg) or nil
    if not asFull and shImg then   -- sombra de la figura sobre el marco
        local iw, ih = shImg:getDimensions()
        local sc = math.max(ww / iw, wh / ih)
        T.color({0, 0, 0}, .30)
        g.draw(shImg, 2.5, 3.5, 0, sc, sc, iw / 2, ih)
    end
    xfade(st.prevBody, st.bodyImg, st.bk, draw)
    -- cara: el parpadeo la aplasta en Y alrededor de la línea de los ojos y esconde las pupilas
    g.push()
    local eye = -wh * .56
    g.translate(0, eye); g.scale(1, 1 - .6 * st.blink * (s.fig and 0 or 1)); g.translate(0, -eye)   -- (figura completa: sin aplastar)
    xfade(st.prevFace, st.faceImg, st.fk, draw)
    if s.pupilas and st.monaK > .02 then
        local a = st.monaK * (1 - st.blink)
        if asFull then
            T.color({1, 1, 1}, a); layer(s.pupilas, -ww / 2, -wh, ww, wh, tx * 2 + st.px * 2, ty * 2 + st.py * 1.2, 9)
        else plain(s.pupilas, a, st.px * 2, st.py * 1.2) end   -- recorrido corto: las pupilas no se salen del ojo
    end
    g.pop()
    g.pop()
    if s.adornos then
        T.color({1, 1, 1})
        layer(s.adornos, wx - 3, wy - 3, ww + 6, wh + 6, tx * 4, ty * 4, 5)
    end
end

-- Fondos (y la cara normal de las cartas con tres capas) en el hueco de la ilustración, recortados a él. Devuelve true si pintó.
function V.layeredArt(id, wx, wy, ww, wh, asFull)
    if not LC.on then return false end
    local cd = C.byId[id]
    if not cd then return false end
    if cd.black then
        if LC.w < V.BLACK_MIN_W then return false end
        local s = blackSet(id)
        if not s.any then return false end
        local tx, ty = popTilt(LC.o, LC.x, LC.y, LC.w, LC.ft)
        if not s.lejano then V.art(id, wx, wy, ww, wh, asFull and .3 or .45) end
        T.color({1, 1, 1})
        if s.lejano then layer(s.lejano, wx, wy, ww, wh, tx * .6, ty * .6, 1.4) end
        if s.medio then layer(s.medio, wx, wy, ww, wh, tx * 1.5, ty * 1.5, 2.2) end
        if s.cerca then layer(s.cerca, wx, wy, ww, wh, tx * 2.5, ty * 2.5, 3.2) end
        return true
    end
    if LC.w < V.LAYER_MIN_W then return false end
    local s = triSet(id)
    if not s then return false end
    local tx, ty = popTilt(LC.o, LC.x, LC.y, LC.w, LC.ft)
    T.color({1, 1, 1})
    layer(s.fondo, wx, wy, ww, wh, tx * .6, ty * .6, 1.4)
    if s.figura then layer(s.figura, wx, wy, ww, wh, tx * 2, ty * 2, 2.6) end
    if s.delante then layer(s.delante, wx, wy, ww, wh, tx * 4, ty * 4, 4.6) end
    return true
end

-- Se dibuja en el sistema de la carta (después de todo lo demás), dentro del withCard de V.card.
local function drawPop(sp, o, x, y, w, ft)
    local tx, ty = popTilt(o, x, y, w, ft)
    local P = V.POP_PARALLAX
    local sx, sy = sp.s, sp.sy or sp.s
    T.color({0, 0, 0}, .35)
    if sp.q then
        g.draw(sp.img, sp.q, sp.x + 2.5, sp.y + 2.5, 0, sx, sy)
        T.color({1, 1, 1}, 1)
        g.draw(sp.img, sp.q, sp.x + tx * P, sp.y + ty * P, 0, sx, sy)
        return
    end
    g.draw(sp.img, sp.x + 2.5, sp.y + 2.5, 0, sx, sy)
    T.color({1, 1, 1}, 1)
    g.draw(sp.img, sp.x + tx * P, sp.y + ty * P, 0, sx, sy)
end

local function withCard(x, y, rot, sx, sy, W, H, alpha, dim, fn)
    local oa, od, ol, onw = T.gAlpha, T.gDim, T.localScale, T.noWave
    T.noWave = true     -- dentro de las cartas el texto no ondula
    g.push()
    g.translate(x, y)
    g.rotate(rot or 0)
    g.scale(sx, sy)
    g.translate(-W / 2, -H / 2)
    T.gAlpha = oa * (alpha or 1)
    T.gDim = od * (dim or 1)
    T.localScale = ol * math.max(.05, math.abs(sy))
    local ok, err = pcall(fn)
    T.gAlpha, T.gDim, T.localScale, T.noWave = oa, od, ol, onw
    g.pop()
    if not ok then error(err, 0) end
end

local function overlay(x, y, rot, w, h, r, color, a, mode)
    g.push(); g.translate(x, y); g.rotate(rot or 0)
    if mode == "add" then g.setBlendMode("add") end
    T.rrect(-w/2, -h/2, w, h, r, color, a)
    g.setBlendMode("alpha")
    g.pop()
end


-- ===== Inclinación 3D al pasar el ratón (estilo Balatro) =====
-- Una carta bajo el ratón (o con o.hover = true) se inclina en perspectiva hacia el cursor, en las dos direcciones: el borde más
-- cercano al ratón se hunde y el opuesto se acerca. La inclinación, el vuelo y la escala son un muelle (sube, se pasa un poco y se
-- asienta; al salir vuelve igual). La carta se pinta a un lienzo y se dibuja con una malla de 6x8 celdas cuyos vértices se proyectan
-- (giro en X e Y + perspectiva), con un destello que se mueve con la inclinación y una sombra de profundidad. El foil recibe la misma
-- inclinación (o.tilt del shader) y las gemas/insignias se pintan aparte, por encima, con más paralaje (V.badgeLayer).
-- Opciones de V.card: hover = true/false (el que llama sabe si el ratón la toca; si es nil se decide por la posición del ratón y solo
-- la carta de arriba de las que se solapan), hkey = clave del estado (por defecto fkey o id), tilt = {tx, ty[, k]} (valores ya
-- calculados), noTilt = true (nunca). Sin animaciones (Opciones > Movimiento) no hay inclinación.
V.TILT_MAX = .30            -- ángulo (rad) con el ratón en el borde de la carta
V.TILT_D = 800              -- distancia de la cámara, en unidades de carta (menor = más perspectiva)
V.BADGE_Z = 13              -- cuánto flotan las insignias sobre la cara (unidades de carta)
V.TILT_LIFT = .018          -- la carta sube (fracción de su ancho) y crece un poco con el ratón encima
V.TILT_GROW = .035
V.blockHover = false        -- main.lua: hay una transición, un panel o una ventana modal por encima
local TM = 36               -- margen del lienzo alrededor de la carta (foil con aura, capa pop que sobresale)
local NX, NY = 6, 8         -- celdas de la malla
local hovSt, hovSweepT = {}, 0
local tiltFx            -- puntos de pantalla de la carta mientras se pinta a su lienzo (para el movimiento del foil)
local claim, claimN, claimF = nil, nil, -1

local function frameId()
    if FX.hooked and FX.hooked() then return FX.frame() end
    return math.floor(love.timer.getTime() * 60)
end

-- ¿el ratón (en coordenadas virtuales) cae dentro del recorte activo? (una carta medio oculta por el scroll no reacciona fuera)
local function inScissor(mx, my)
    local sx, sy, sw, sh = g.getScissor()
    if type(sx) ~= "number" or type(sw) ~= "number" then return true end
    local s = T.screenScale or 1
    local x0, y0 = sx / s + (T.X0 or 0), sy / s + (T.Y0 or 0)
    return mx >= x0 and mx <= x0 + sw / s and my >= y0 and my <= y0 + sh / s
end

local function springAxis(st, f, vf, target, kS, kD, h)
    local v = st[vf] + ((target - st[f]) * kS - st[vf] * kD) * h
    st[vf] = v
    st[f] = st[f] + v * h
end

-- Estado de la carta: devuelve tx, ty (−1..1, con el rebote del muelle) y k (0..1, fuerza) o nil si está en reposo.
local function tiltOf(o, id, x, y, w, h)
    if o.back or o.noTilt or not id then return nil end
    if o.tilt then
        local tx, ty = o.tilt[1] or 0, o.tilt[2] or 0
        local k = o.tilt[3] or math.max(math.abs(tx), math.abs(ty))
        if k < .004 or w < 40 then return nil end
        return tx, ty, k
    end
    if w < 40 then return nil end
    local mx, my = V.mx, V.my
    local fr = frameId()
    if fr ~= claimF then claim, claimN, claimF = claimN, nil, fr end
    if not V.animTime() then return nil end
    local key = tostring(o.hkey or o.fkey or id)
    local over = o.hover
    if over == nil then
        -- por posición: solo la carta que se pinta la última de las que están bajo el ratón (la de arriba) se inclina
        if w < 60 or not mx or V.blockHover then over = false
        elseif math.abs(mx - x) < w / 2 and math.abs(my - y) < h / 2 and inScissor(mx, my) then
            claimN = {key = key, x = x, y = y}
            over = claim ~= nil and claim.key == key and math.abs(claim.x - x) < w * .5 and math.abs(claim.y - y) < h * .5
        else over = false end
    end
    local st = hovSt[key]
    if not st then
        if not over or not mx then return nil end
        st = {x = 0, y = 0, k = 0, vx = 0, vy = 0, vk = 0, f = -1}
        hovSt[key] = st
    end
    if st.f ~= fr then
        st.f = fr
        local dt = math.max(.001, math.min(.05, V.dt or love.timer.getDelta() or 1 / 60))
        local tx, ty, tk = 0, 0, 0
        if over and mx then
            tx = math.max(-1, math.min(1, (mx - x) / (w / 2)))
            ty = math.max(-1, math.min(1, (my - y) / (h / 2)))
            tk = 1
        end
        local n = math.max(1, math.ceil(dt / .012))
        local hh = dt / n
        for _ = 1, n do
            springAxis(st, "x", "vx", tx, 170, 15, hh)
            springAxis(st, "y", "vy", ty, 170, 15, hh)
            springAxis(st, "k", "vk", tk, 230, 21, hh)
        end
        st.seen = love.timer.getTime()
        if not over and math.abs(st.x) < .004 and math.abs(st.y) < .004 and st.k < .004 and math.abs(st.vx) + math.abs(st.vy) + math.abs(st.vk) < .03 then
            hovSt[key] = nil
            return nil
        end
    end
    local now = love.timer.getTime()
    if now - hovSweepT > 3 then
        hovSweepT = now
        for k2, v2 in pairs(hovSt) do if now - (v2.seen or 0) > 1.5 then hovSt[k2] = nil end end
    end
    return st.x, st.y, math.max(0, math.min(1.15, st.k))
end

-- Proyección de un punto de la carta (centrado, unidades de carta; z = altura sobre la cara) con el giro en Y (tx) y en X (ty) y
-- perspectiva. El borde del lado del ratón se aleja de quien mira.
local tiltQuad = {}
local function proj(X, Y, Z, tx, ty)
    local ay, ax = tx * V.TILT_MAX, ty * V.TILT_MAX
    local cy_, sy_, cx_, sx_ = math.cos(ay), math.sin(ay), math.cos(ax), math.sin(ax)
    local X1 = X * cy_ + Z * sy_
    local Z1 = -X * sy_ + Z * cy_
    local Y2 = Y * cx_ + Z1 * sx_
    local Z2 = -Y * sx_ + Z1 * cx_
    local D = V.TILT_D
    local sc = D / math.max(D * .2, D - Z2)
    return X1 * sc, Y2 * sc
end

local TILT_SRC = [[
extern vec2 uTilt;
extern number uK;
extern vec2 uCan;
extern number uMar;
extern vec2 uCard;
vec4 effect(vec4 col, Image tex, vec2 uv, vec2 sc) {
    vec4 t = Texel(tex, uv);
    vec2 q = (uv * uCan - vec2(uMar)) / uCard;
    vec2 c = vec2(0.5) - uTilt * vec2(0.55, 0.45);
    float tl = min(1.0, length(uTilt));
    float d = length((q - c) * vec2(1.0, 0.72));
    float glow = 1.0 - smoothstep(0.0, 0.62, d);
    float band = 1.0 - smoothstep(0.0, 0.15, abs(dot(q - c, normalize(vec2(1.0, 0.8)))));
    float amt = uK * (0.06 + 0.24 * tl);
    vec3 add = vec3(1.0, 0.97, 0.88) * (glow * glow * 0.55 + band * 0.20) * amt * t.a;
    float shade = 1.0 - 0.20 * dot(q - vec2(0.5), uTilt) * uK;
    return vec4(t.rgb * shade + add, t.a) * col;
}
]]
local tiltShader
local function getTiltShader()
    if tiltShader == nil then
        local ok, sh = pcall(g.newShader, TILT_SRC)
        tiltShader = ok and sh or false
        if not ok then print("cardview: el shader de inclinación no compila (" .. tostring(sh) .. ")") end
    end
    return tiltShader
end

local tiltMesh, tiltVerts
local function getTiltMesh()
    if tiltMesh == nil then
        local ok, m = pcall(function()
            local verts, map = {}, {}
            for j = 0, NY do for i = 0, NX do verts[#verts + 1] = {0, 0, i / NX, j / NY, 1, 1, 1, 1} end end
            for j = 0, NY - 1 do for i = 0, NX - 1 do
                local a = j * (NX + 1) + i + 1
                local b, c, d = a + 1, a + NX + 1, a + NX + 2
                map[#map + 1] = a; map[#map + 1] = b; map[#map + 1] = c
                map[#map + 1] = b; map[#map + 1] = d; map[#map + 1] = c
            end end
            local mesh = g.newMesh(verts, "triangles", "stream")
            mesh:setVertexMap(map)
            tiltVerts = verts
            return mesh
        end)
        tiltMesh = ok and m or false
        if not ok then print("cardview: no se puede crear la malla de inclinación (" .. tostring(m) .. ")") end
    end
    return tiltMesh
end

-- Lienzos de la carta inclinada: uno por tamaño (se pinta y se usa al instante), con tope.
local tiltPool, tiltPoolN = {}, 0
local function tiltCanvas(cw, ch)
    local key = cw .. "x" .. ch
    local cv = tiltPool[key]
    if cv == nil then
        if tiltPoolN >= 6 then for k2 in pairs(tiltPool) do tiltPool[k2] = nil end; tiltPoolN = 0 end
        local ok, c = pcall(g.newCanvas, cw, ch, {dpiscale = 1})
        cv = ok and c or false
        if cv then cv:setFilter("linear", "linear") end
        tiltPool[key] = cv
        tiltPoolN = tiltPoolN + 1
    end
    return cv
end

-- Dibuja la carta inclinada: inner() pinta la carta en su sistema (0..CW, 0..CH). Devuelve false si no se pudo (el que llama la pinta
-- plana). El sistema actual de dibujo es el de pantalla (virtual); x, y = centro, sx, sy = escala de la carta.
local function drawTilted(inner, x, y, rot, sx, sy, tx, ty, k, A, D, gray, tpts)
    local sh, mesh = getTiltShader(), getTiltMesh()
    if not mesh then return false end
    local W, H = V.CW, V.CH
    local dpi = g.getDPIScale and g.getDPIScale() or 1
    local ppu = math.max(.05, (T.screenScale or 1) * math.abs(sy) * dpi)
    local kq = math.max(.5, math.min(3, 2 ^ (math.ceil(math.log(ppu) / math.log(2) * 3 - .02) / 3)))
    local cw, ch = math.ceil((W + 2 * TM) * kq), math.ceil((H + 2 * TM) * kq)
    local cv = tiltCanvas(cw, ch)
    if not cv then return false end
    local oa, od, ol, onw, gg0 = T.gAlpha, T.gDim, T.localScale, T.noWave, T.gGray
    g.push("all")
    local ok, err = pcall(function()
        g.setCanvas(cv); g.setStencilTest(); g.setScissor(); g.setShader(); g.setBlendMode("alpha")
        g.origin(); g.clear(0, 0, 0, 0)
        g.scale(cw / (W + 2 * TM), ch / (H + 2 * TM))
        g.translate(TM, TM)
        T.gAlpha, T.gDim, T.noWave, T.gGray = 1, 1, true, nil
        T.localScale = (cw / (W + 2 * TM)) / (T.screenScale or 1)
        tiltFx = tpts
        if gray == "inv" then inInvert(inner) elseif gray then inGray(inner) else inner() end
    end)
    tiltFx = nil
    T.gAlpha, T.gDim, T.localScale, T.noWave, T.gGray = oa, od, ol, onw, gg0
    g.pop()
    T.refreshScissor()
    if not ok then error(err, 0) end
    -- malla proyectada
    local verts = tiltVerts
    local n = 0
    for j = 0, NY do
        local Y = -H / 2 - TM + j / NY * (H + 2 * TM)
        for i = 0, NX do
            local X = -W / 2 - TM + i / NX * (W + 2 * TM)
            local px, py = proj(X, Y, 0, tx, ty)
            n = n + 1
            local vt = verts[n]
            vt[1], vt[2] = px, py
        end
    end
    mesh:setVertices(verts)
    mesh:setTexture(cv)
    if sh then
        pcall(sh.send, sh, "uTilt", {tx, ty}); pcall(sh.send, sh, "uK", k)
        pcall(sh.send, sh, "uCan", {W + 2 * TM, H + 2 * TM}); pcall(sh.send, sh, "uMar", TM); pcall(sh.send, sh, "uCard", {W, H})
    end
    local prevSh = g.getShader()
    local bm, am = g.getBlendMode()
    local r, gg, b, al = g.getColor()
    g.push()
    g.translate(x, y); g.rotate(rot or 0); g.scale(sx, sy)
    g.setShader(sh or nil)
    g.setBlendMode("alpha", "premultiplied")
    g.setColor(D * A, D * A, D * A, A)
    g.draw(mesh)
    g.pop()
    g.setShader(prevSh)
    g.setBlendMode(bm, am)
    g.setColor(r, gg, b, al)
    return true
end

-- ===== Capa de insignias (coste, ataque, vida) =====
-- Van por encima de la carta como una capa aparte: con una sombra que cae sobre la cara y, al inclinarse la carta, con más paralaje
-- que la cara (flotan). Sin inclinación quedan exactamente donde estaban, ahora con su sombra.
local BD = {n = 0}
local function badgeCtx(id, up, asFull, board)
    local card = C.byId[id]
    local W, H = V.CW, V.CH
    BD.n = 0
    if not card then return 0 end
    local st, im = styleImages(card)
    st = st or {}
    local _, _, rar = frameColors(card)
    BD.im, BD.num, BD.rar = im or {}, st.numberColor, rar
    local function add(kind, x, y, r)
        local n = BD.n + 1
        BD.n = n
        local b = BD[n]
        if not b then b = {}; BD[n] = b end
        b.kind, b.x, b.y, b.r = kind, x, y, r
    end
    local unitish = card.type == "unit" or card.type == "reinforce"
    if board then
        if unitish then add("atk", 40, H - 40, 30); add("hp", W - 40, H - 40, 30) end
    else
        if (not asFull) or card.token ~= true then add("cost", 36, 32, 25) end
        if unitish then add("atk", 38, H - 36, 24); add("hp", W - 38, H - 36, 24) end
    end
    BD.cost = V.costOverride or C.cost(id, up)
    if unitish then
        local a, h = C.stats(id, up)
        local ac, hc = st.numberColor, st.numberColor
        local lv = V.liveStats
        if lv then a, h, ac, hc = liveValues(a, h, lv, st.numberColor) end
        BD.atk, BD.hp, BD.ac, BD.hc = a, h, ac, hc
    end
    return BD.n
end

local function badgeDraw(b, cx, cy)
    local im = BD.im
    if b.kind == "cost" then costGem(cx, cy, b.r, BD.cost, BD.rar, im.costGem, BD.num)
    elseif b.kind == "atk" then statBadge("atk", cx, cy, b.r, BD.atk, V.atkColor, BD.ac, im.atkBadge)
    else statBadge("hp", cx, cy, b.r, BD.hp, V.hpColor, BD.hc, im.hpBadge) end
end

-- Pinta las insignias de la carta (id) centrada en (x, y) con la misma transformación que V.card (rot, escalas sx/sy), alfa a, tenue dim.
-- tx, ty, k = inclinación (nil: plana).
local function badgeLayer(id, up, asFull, board, x, y, rot, sx, sy, a, dim, tx, ty, k, w)
    local n = badgeCtx(id, up, asFull, board)
    if n == 0 then return end
    V.setPieceStyle(C.byId[id])
    local oa, od, ol, onw = T.gAlpha, T.gDim, T.localScale, T.noWave
    T.noWave = true
    T.gAlpha = oa * a
    T.localScale = ol * math.max(.05, math.abs(sy))
    g.push()
    g.translate(x, y); g.rotate(rot or 0); g.scale(sx, sy)
    local W, H = V.CW, V.CH
    local tilted = tx and (math.abs(tx) > 1e-4 or math.abs(ty) > 1e-4 or (k or 0) > 1e-3)
    local Z, e = V.BADGE_Z, 8
    local sRZ = V.TILT_D / (V.TILT_D - Z)
    local shadow = w >= 44
    local ok, err = pcall(function()
        for i = 1, n do
            local b = BD[i]
            local u, v = b.x - W / 2, b.y - H / 2
            local px, py, ba, bb, bc, bd = u, v, 1, 0, 0, 1
            local shx, shy = u, v
            if tilted then
                local p0x, p0y = proj(u, v, Z, tx, ty)
                local pux, puy = proj(u + e, v, Z, tx, ty)
                local pvx, pvy = proj(u, v + e, Z, tx, ty)
                px, py = p0x - u * (sRZ - 1), p0y - v * (sRZ - 1)
                ba, bc = (pux - p0x) / e / sRZ, (puy - p0y) / e / sRZ
                bb, bd = (pvx - p0x) / e / sRZ, (pvy - p0y) / e / sRZ
                local grow = 1 + .04 * math.min(1, k or 0)
                ba, bb, bc, bd = ba * grow, bb * grow, bc * grow, bd * grow
                shx, shy = proj(u, v, 0, tx, ty)
            end
            -- sombra: silueta oscura que cae sobre la cara (más lejos cuanto más flota la insignia)
            if shadow then
                g.push()
                T.gDim = 0
                local oa2 = T.gAlpha
                T.gAlpha = oa2 * .42
                g.translate(shx + 1.5, shy + 3)
                if tilted and math.abs(ba) > .05 then g.shear(0, bc / ba); g.scale(ba, bd - bb * bc / ba); g.shear(bb / ba, 0) end
                badgeDraw(b, 0, 0)
                T.gAlpha = oa2
                T.gDim = od * dim
                g.pop()
            end
            T.gDim = od * dim
            g.push()
            g.translate(px, py)
            if tilted and math.abs(ba) > .05 then g.shear(0, bc / ba); g.scale(ba, bd - bb * bc / ba); g.shear(bb / ba, 0) end
            badgeDraw(b, 0, 0)
            g.pop()
        end
    end)
    g.pop()
    T.gAlpha, T.gDim, T.localScale, T.noWave = oa, od, ol, onw
    if not ok then error(err, 0) end
end

-- Una carta ampliada (vista grande al pasar el ratón, álbum, tienda, mazo...) siempre lleva su foil: no cuenta para el tope
-- de cartas con efecto por fotograma (en una rejilla llena de foils, la grande se pinta la última y se quedaba sin él).
V.BIG_W = 180
-- Carta centrada en (x,y) con ancho w. o: {rot, alpha, flip (−1..1), back, glow, dim, shadow, outline, flash, foil, full, foilStyle, prio (la carta nunca pierde el efecto por el tope por fotograma),
--   cos (acabados de otro jugador: ver V.variant), gray (desaturada y oscurecida: no es tu turno), owner (de quién es el dorso: nil = tú, false = el del juego, ficha de
--   otro jugador o id de cosmético «card_back:...»)}
-- Carga de una carta con presupuesto por fotograma: decodificar el PNG de la ilustración, pixelarla (getPixel por píxel) y hornear la
-- capa pop es lo caro de la PRIMERA vez que se ve una carta. En una rejilla de 100+ cartas, al hacer scroll entraban 7 cartas nuevas
-- de golpe en un solo fotograma y el juego se congelaba. Ahora se reparte: pasados ~6 ms de carga en un fotograma, las demás cartas
-- nuevas se pintan de dorso un instante y aparecen en los siguientes fotogramas (la primera de cada fotograma siempre se carga).
local warmed, warmFrame, warmSpent, warmT = {}, -1, 0, 0
V.WARM_BUDGET = .006
local warmWait = {}
function V.warm(id, asFull, w, eager)
    local key = asFull and ("f/" .. id) or id
    if warmed[key] then return true end
    local fr = FX.frame()
    local t0 = love.timer.getTime()
    if warmFrame ~= fr or t0 - warmT > .1 then warmFrame, warmSpent, warmT = fr, 0, t0 end   -- (el reloj cubre el caso sin beginFrame)
    if not eager and warmSpent > V.WARM_BUDGET then
        -- nunca de dorso para siempre: tras 0,15 s esperando se carga igualmente
        warmWait[key] = warmWait[key] or t0
        if t0 - warmWait[key] < .15 then return false end
    end
    warmWait[key] = nil
    pcall(function()
        local cd = C.byId[id]
        -- (V.art decide copia suave o imagen completa según el tamaño en pantalla: aquí, el de la carta que se va a ver)
        local dpi = (g.getDPIScale and g.getDPIScale()) or 1
        A.need = (w or 150) * .9 * (T.screenScale or 1) * dpi
        if asFull then
            local fpath = cd and (cd.mod and cd.fullartPath or (not cd.mod and ("art/fullart/" .. id .. ".png"))) or nil
            if fpath and T.image(fpath) then V.smooth(T.image(fpath))
            else V.art(id, 5, 5, V.CW - 10, V.CH - 10, .3, 0) end
        else
            V.art(id, 16, 52, V.CW - 32, 201, .45, 0)
        end
        A.need = nil
        if w and w >= V.POP_MIN_W then hasPop(id, asFull) end
    end)
    A.need = nil
    warmSpent = warmSpent + (love.timer.getTime() - t0)
    warmed[key] = true
    return true
end

-- Baile suave de cada carta fuera del combate (el combate ya aplica el suyo con I.off y I.active). Cada carta tiene periodo y
-- fase propios; con el ratón encima se calma poco a poco (sin saltos). Se apaga con la opción de movimiento, o con o.float == false.
local floatHov, floatT = {}, -1
function V.floatOf(id, x, y, w, o)
    if o.float == false or o.nopop or not id or o.back or (o.flip and o.flip < 0) or w < 36 then return 0, 0 end
    if IDLE.active then return 0, 0 end
    local t = V.animTime()
    if not t then return 0, 0 end
    local key = tostring(o.fkey or id)
    local dt = 0
    if t ~= floatT then dt = math.min(.05, math.max(0, t - (floatT > 0 and floatT or t))); floatT = t end
    local h = w * V.CH / V.CW
    local over = V.mx and V.my and math.abs(V.mx - x) < w / 2 and math.abs(V.my - y) < h / 2
    local k = floatHov[key] or 1
    if dt > 0 then k = k + ((over and 0 or 1) - k) * math.min(1, dt * 8); floatHov[key] = k end
    local ph = IDLE.phase(key)
    local per = 2.6 + (ph % 1.7)
    local per2 = 3.4 + ((ph * 1.7) % 2.1)
    local dy = math.sin(t * 6.2832 / per + ph) * 2
    local r = math.sin(t * 6.2832 / per2 + ph * 2.3) * 1.2 * .01745
    return dy * k, r * k
end

function V.card(id, up, x, y, w, o)
    o = o or {}
    -- Sketch (BlackCard): carta de papel dibujada a lápiz, en su propio módulo (ui/sketchcard.lua)
    if (id == "s4_sketch" or o.sketch) and not o.back and (o.flip or 1) > 0 then
        -- la carta no flota: está quieta en idle y lo que se mueve es lo de dentro (líneas, letras, capas)
        return require("ui.sketchcard").card(id, up, x, y, w, o)
    end
    V.costOverride = o.cost   -- coste real (Colosos) en lugar del de la carta; lo lee badgeCtx
    LC.on = false
    local fdy, frot = V.floatOf(id, x, y, w, o)
    y = y + fdy
    -- inclinación 3D con el ratón (muelle): sube y crece un poco; el giro lo hace la malla de drawTilted
    local tx, ty, tk = tiltOf(o, id, x, y, w, w * V.CH / V.CW)
    if id and w >= 70 then noteCard(x, y, w) end
    if tx then
        w = w * (1 + V.TILT_GROW * math.min(1, tk))
        y = y - math.min(1, tk) * w * V.TILT_LIFT
    end
    local s = w / V.CW
    local rot = (o.rot or 0) + frot
    local fx = o.flip or 1
    local showBack = o.back or fx < 0 or not id
    local invAll = (not showBack) and (not o.gray) and C.byId[id] and C.byId[id].invert and true or false
    local a = o.alpha or 1
    local h = w * V.CH / V.CW
    local ww = w * math.abs(fx)
    local tkk = tk and math.min(1, tk) or 0
    -- con la carta inclinada, la sombra y la luz siguen su forma proyectada (se mueven y giran con ella)
    local pcx, pcy, pw2, ph2 = x, y, ww, h
    if tx and tkk > .001 then
        local tq = tiltQuad
        local fxs = math.abs(fx)
        local cr, sr = math.cos(rot), math.sin(rot)
        local n = 0
        local W2, H2, R = V.CW / 2, V.CH / 2, 14
        local minx, maxx, miny, maxy = 1e9, -1e9, 1e9, -1e9
        for c = 0, 3 do   -- esquinas redondeadas: 4 puntos por esquina
            local sxn = (c == 0 or c == 3) and -1 or 1
            local syn = (c < 2) and -1 or 1
            local a0 = ({math.pi, 1.5 * math.pi, 0, .5 * math.pi})[c + 1]
            for i = 0, 3 do
                local an = a0 + i / 3 * (math.pi / 2)
                local X = sxn * (W2 - R) + math.cos(an) * R
                local Y = syn * (H2 - R) + math.sin(an) * R
                local px, py = proj(X, Y, 0, tx, ty)
                px, py = px * s * fxs, py * s
                local qx, qy = x + px * cr - py * sr, y + px * sr + py * cr
                n = n + 1; tq[2 * n - 1], tq[2 * n] = qx, qy
                if qx < minx then minx = qx end; if qx > maxx then maxx = qx end
                if qy < miny then miny = qy end; if qy > maxy then maxy = qy end
            end
        end
        for i = 2 * n + 1, #tq do tq[i] = nil end
        pcx, pcy = (minx + maxx) / 2, (miny + maxy) / 2
        local sx0, sy0 = math.abs(cr) * ww + math.abs(sr) * h, math.abs(sr) * ww + math.abs(cr) * h
        pw2, ph2 = ww * (maxx - minx) / math.max(1, sx0), h * (maxy - miny) / math.max(1, sy0)
        if o.shadow ~= false then
            local dx, dy = (o.shadowDX or 6) * (1 + .8 * tkk), (o.shadowDY or 10) * (1 + .8 * tkk)
            T.color({0, 0, 0}, (o.shadowA or .35) * a * (1 + .25 * tkk))
            g.push(); g.translate(dx, dy)
            pcall(g.polygon, "fill", tq)
            g.pop()
        end
    elseif o.shadow ~= false then overlay(x + (o.shadowDX or 6) * (1 + .8 * tkk), y + (o.shadowDY or 10) * (1 + .8 * tkk), rot, ww, h, 14 * s * 2, {0,0,0}, (o.shadowA or .35) * a * (1 + .25 * tkk)) end
    -- caja real de la carta en pantalla (con la inclinación 3D): la usan las aureolas que se pintan detrás (ui/aura.lua)
    V.lastBox = {pcx, pcy, pw2, ph2, rot}
    -- o.under(q): para pintar algo detrás de la carta con su forma real de ESTE fotograma (las 4 esquinas en pantalla, con el giro,
    -- el volteo, el baile y la inclinación 3D). Lo usa la aureola de la apertura de sobres, que antes iba con la caja del fotograma
    -- anterior y siempre rectangular, así que se quedaba atrás y no seguía la forma de la carta al moverse o inclinarse.
    if o.under then
        local tilted = tx and tkk > .001 and not showBack and math.abs(fx) > .98
        local fxs = math.abs(fx)
        local cr, sr = math.cos(rot), math.sin(rot)
        local W2, H2 = V.CW / 2, V.CH / 2
        local q = {hw = pw2 / 2, hh = ph2 / 2, rad = 14 * s, s = s}
        for i, cn in ipairs({{-W2, -H2}, {W2, -H2}, {W2, H2}, {-W2, H2}}) do
            local px, py = cn[1], cn[2]
            if tilted then px, py = proj(px, py, 0, tx, ty) end
            px, py = px * s * fxs, py * s
            q[2 * i - 1], q[2 * i] = x + px * cr - py * sr, y + px * sr + py * cr
        end
        o.under(q)
    end
    -- sin halos grandes detrás de la carta: la selección es una luz suave alrededor de la carta (V.cardLight) en el combate
    -- resplandor pequeño que sale de detrás de la carta (misma posición y giro; la carta lo tapa y solo asoma por los bordes)
    -- con la carta inclinada en 3D la luz sigue su perspectiva (si no, el rectángulo de su caja asomaba por los lados)
    local lightMap
    if tx and tkk > .001 and not showBack and math.abs(fx) > .98 then
        local cr0, sr0 = math.cos(rot), math.sin(rot)
        lightMap = function(X, Y)
            local px, py = proj(X / s, Y / s, 0, tx, ty)
            px, py = px * s, py * s
            return x + px * cr0 - py * sr0, y + px * sr0 + py * cr0
        end
    end
    if o.glow and not V.pixelHalo then
        local la, ls = math.min(1, .75 * (o.glowPulse or 1)) * a, o.sparkSeed or (x * .013 + y * .007)
        if lightMap then V.cardLightMapped(lightMap, ww, h, o.glow, la, ls, .4)
        else V.cardLight(pcx, pcy, pw2, ph2, rot, o.glow, la, ls, true, .4) end
    end
    if V.pixelHalo and (o.outline or o.glow) then
        -- luz alrededor, detrás de la carta, del color del halo/selección (el de selección, outline, manda sobre el glow)
        local lcol = o.outline or o.glow
        local lk = o.outline and (o.outlineAlpha or 1) or (o.glowPulse or 1)
        V.cardLight(pcx, pcy, pw2, ph2, rot, lcol, math.min(1, lk + .25) * a, o.sparkSeed or (x * .013 + y * .007), true, .4)
    end
    local ftilt = tx and {tx, ty} or o.tilt
    local asFull, boardMode = false, o.board
    local dimk = o.dimK or (o.dim and .55 or 1)
    -- contenido de la carta en su sistema (0..CW, 0..CH), sin gemas ni insignias (van en su capa, ver badgeLayer)
    local noBadgesNow = false
    local function inner()
        skipBadges = true
        if showBack then drawBack(o.owner)
        else
            local vf, vfull, vstyle = V.variant(id, o.cos)
            local foil = o.foil; if foil == nil then foil = vf end
            local full = o.full; if full == nil then full = vfull end
            local fstyle = o.foilStyle or vstyle
            local cd = C.byId[id]
            -- las cartas «Joana» verticales son siempre full art (con su barrido de luz)
            local always = cd.fullOnly == true
            asFull = full or always or cd.token == true or o.board
            local function body()
                -- contexto de las capas con parallax (V.layeredArt) y texto troleado del Jester
                LC.on, LC.o, LC.x, LC.y, LC.w, LC.ft = true, o, x, y, w, ftilt
                LC.troll = nil
                if cd.black and V.animTime() then local bs = blackSt[tostring(o.hkey or o.fkey or id)]; LC.troll = bs and bs.troll or nil end
                -- BlackCard en carta completa o tablero: su figura se pinta dentro de drawFull, antes del texto
                if cd.black and (asFull or o.board) and w >= V.BLACK_MIN_W and not o.nopop then
                    blackFullCall = {id, function() blackPost(id, true, o, x, y, w, ftilt) end}
                end
                local okb, eb = pcall(function()
                    if o.board then drawFull(id, up, true) elseif asFull then drawFull(id, up) else drawFace(id, up) end
                end)
                blackFullCall = nil
                LC.on = false
                if not okb then error(eb, 0) end
            end
            local arcano = cd.rarity == 4
            if o.lazy and not V.warm(id, asFull, w, o.eager) then drawBack(o.owner); noBadgesNow = true; skipBadges = false; return end   -- carga repartida solo en rejillas grandes (o.lazy)
            -- cuerpo estático: se pinta una vez a un lienzo y se reutiliza (sin valores vivos de criatura; las cartas grandes, en directo)
            local ckey
            if V.FACE_CACHE and not V.liveStats and not o.noCache and cd and w <= 330 then   -- caché de caras APAGADA: daba cartas vacías o negras
                ckey = table.concat({id, up and "+" or "", asFull and "f" or "n", o.board and "b" or "", require("idioma").lang or "es"}, "|")
            end
            if (foil or (full and not o.board) or (always and not o.board) or arcano) and not o.gray and not invAll then
                local motion, particles = fxOptions()
                if not FX.card({kind = asFull and "full" or "face", W = V.CW, H = V.CH, fn = body,
                        foil = foil, foilStyle = foil and V.foilStyle(id, fstyle) or nil, id = id,
                        sweep = ((full or always) and not o.board) and true or nil, aura = arcano and C.rarities[4].color or nil,
                        seed = FX.seedOf(id), x = x, y = y, w = w, ckey = ckey, motion = motion, particles = particles,
                        mx = V.mx, my = V.my, tilt = ftilt, tpts = tiltFx, prio = o.prio or w >= V.BIG_W,
                        top = o.top or tx ~= nil or w >= V.BIG_W or nil}) then body() end
            else
                if not (ckey and FX.plainBody(ckey, V.CW, V.CH, body)) then body() end
            end
            -- capa pop-out por encima de todo (nunca con el dorso, ni en cartas pequeñas, ni mientras arde)
            if not o.nopop and w >= V.POP_MIN_W then
                local sp = hasPop(id, asFull)
                if sp then
                    -- en las Full Art la descripción va abajo, sobre la ilustración: la capa que sobresale no puede taparla
                    -- (solo sale por arriba y por los lados, hasta donde empieza el texto)
                    local osx, osy, osw, osh = g.getScissor()
                    if asFull then
                        local minx, miny, maxx, maxy
                        for _, pt in ipairs({{-80, -220}, {V.CW + 80, -220}, {-80, V.CH - 156}, {V.CW + 80, V.CH - 156}}) do
                            local qx, qy = g.transformPoint(pt[1], pt[2])
                            if qx and qy then
                                minx = math.min(minx or qx, qx); maxx = math.max(maxx or qx, qx)
                                miny = math.min(miny or qy, qy); maxy = math.max(maxy or qy, qy)
                            end
                        end
                        if minx then g.intersectScissor(minx, miny, maxx - minx, maxy - miny) end
                    end
                    drawPop(sp, o, x, y, w, ftilt)
                    if asFull then if osx then g.setScissor(osx, osy, osw, osh) else g.setScissor() end end
                end
                if cd.black and w >= V.BLACK_MIN_W and not (asFull or o.board) then blackPost(id, false, o, x, y, w, ftilt) end
            end
        end
        skipBadges = false
    end
    local function draw()
        withCard(x, y, rot, s * math.abs(fx), s, V.CW, V.CH, a, dimk, inner)
    end
    local function drawBadges(tx2, ty2, k2)
        if showBack or noBadgesNow or o.noBadges then return end
        badgeLayer(id, up, asFull, boardMode, x, y, rot, s * math.abs(fx), s, a, dimk, tx2, ty2, k2, w)
    end
    local drawn = false
    if tx and not showBack and math.abs(fx) > .98 then
        -- puntos de pantalla de la carta (centro, mitad derecha, mitad inferior) para el movimiento del foil dentro del lienzo
        local tpts
        g.push(); g.translate(x, y); g.rotate(rot); g.scale(s * math.abs(fx), s); g.translate(-V.CW / 2, -V.CH / 2)
        local cx, cy = g.transformPoint(V.CW / 2, V.CH / 2)
        local ex, ey = g.transformPoint(V.CW, V.CH / 2)
        local bx, by = g.transformPoint(V.CW / 2, V.CH)
        g.pop()
        if type(cx) == "number" and type(ey) == "number" and type(bx) == "number" and type(by) == "number" then tpts = {cx, cy, ex, ey, bx, by} end
        local od = T.gDim
        local ok = drawTilted(inner, x, y, rot, s * math.abs(fx), s, tx, ty, math.min(1, tk), T.gAlpha * a, od * dimk, o.gray or (invAll and "inv") or nil, tpts)
        if ok then
            drawn = true
            local okb, errb
            if o.gray then okb, errb = pcall(inGray, function() drawBadges(tx, ty, math.min(1, tk)) end) else okb, errb = pcall(drawBadges, tx, ty, math.min(1, tk)) end
            if not okb then error(errb, 0) end
        end
    end
    if not drawn then
        local okd, errd
        if o.gray then okd, errd = pcall(inGray, draw) elseif invAll then okd, errd = pcall(inInvert, draw) else okd, errd = pcall(draw) end
        if not okd then error(errd, 0) end
        local okb, errb
        if o.gray then okb, errb = pcall(inGray, function() drawBadges(nil, nil, 0) end) else okb, errb = pcall(drawBadges, nil, nil, 0) end
        if not okb then error(errb, 0) end
    end
    if o.flash and o.flash > 0 then overlay(x, y, rot, ww, h, 14 * s * 2, {1,1,1}, o.flash * .6 * a, "add") end
    if V.pixelHalo and (o.outline or o.glow) then
        -- (la luz ya se pintó detrás de la carta)
    elseif o.outline then
        g.push(); g.translate(x, y); g.rotate(rot)
        g.setLineWidth(3)
        T.color(o.outline, (o.outlineAlpha or 1) * a)
        g.rectangle("line", -ww/2 - 2, -h/2 - 2, ww + 4, h + 4, 10 * s * 2, 10 * s * 2)
        g.setLineWidth(1)
        g.pop()
    end
end

function V.back(x, y, w, o)
    o = o or {}
    o.back = true
    V.card(nil, false, x, y, w, o)
end

-- Ficha de criatura en el tablero con estadísticas actuales. Ya no hay un diseño de «ficha» aparte: es la misma carta simple
-- del tablero que V.unitCard. w es el ANCHO del hueco (como antes, ratio V.TW:V.TH): la carta ocupa su alto.
function V.unit(unit, atk, x, y, w, o)
    local h = w * V.TH / V.TW
    return V.unitCard(unit, atk, x, y, h * V.CW / V.CH, o)
end

-- Criatura en la mesa con el diseño SIMPLE del tablero (V.card con o.board: arte completo, nombre en cinta, palabra clave con el
-- icono del palo, ataque y vida en las esquinas de abajo), escalada al hueco, con ataque/vida actuales
-- y los indicadores de estado (daño, Égida, aturdida, recién llegada) encima. Mismas opciones que V.unit.
-- o.hover = true: el ratón está encima (la carta sube un poco, crece algo y se inclina en 3D hacia el ratón con un muelle: ver tiltOf);
-- o.key identifica la carta para ese estado; o.mx/o.my = ratón (por defecto V.mx/V.my).
V._bt = V._bt or {}
function V.unitCard(unit, atk, x, y, w, o)
    o = o or {}
    local a = o.alpha or 1
    local rot = o.rot or 0
    local sc = o.scale or 1
    local W = w * sc
    local h = W * V.CH / V.CW
    local flipX = nil
    if o.squash and o.squash ~= 0 then   -- aterrizaje: más ancha y más baja un instante (sq > 0)
        local sq = o.squash
        flipX = (1 + sq) / (1 - sq); W = W * (1 - sq); h = h * (1 - sq)
    end
    local cd = C.byId[unit.id]
    local base, bhp = C.stats(unit.id, unit.up)
    V.liveStats = {atk = atk, hp = o.liveHp or unit.hp, max = o.liveMax or unit.max}
    local ok, err = pcall(V.card, unit.id, unit.up, x, y, W, {face = o.face, rot = rot, alpha = a, shadow = o.shadow, glow = o.glow, shadowDX = o.shadowDX, shadowDY = o.shadowDY, shadowA = o.shadowA,
        glowPulse = o.glowPulse, flash = o.flash, foil = o.foil, cos = o.cos, prio = o.prio or o.hover, board = true, flip = flipX,
        hover = o.hover and true or false, hkey = "unit:" .. tostring(o.key or unit.uid or unit),
        dimK = (o.dim and .6 or 1) * (unit.stun and .78 or 1), tilt = o.tilt, outline = o.outline, outlineAlpha = o.outlineAlpha,
        sparkSeed = (unit.uid or 0) * .31,
        sketch = unit.sketch or nil, sketchAnim = o.sketchAnim, sketchFull = o.sketchFull,
        -- recién llegada (aún no puede atacar): en gris, sin etiquetas encima
        gray = o.gray or (unit.sick and not (unit.kw and unit.kw.haste) and o.showSick and not unit.stun) or nil})
    V.liveStats = nil
    if not ok then error(err, 0) end
    local oa = T.gAlpha
    T.gAlpha = oa * a
    g.push()
    g.translate(x, y)
    g.rotate(rot)
    local P = math.max(2, math.floor(3 * (W / 136) + .5))
    -- ficha de estado en pixel art: contorno oscuro y esquinas en escalón, centrada en (cx, cy)
    local function chip(cx, cy, hw, hh, fill, icon, icol, pulse)
        local x0, y0 = math.floor((cx - hw) / P) * P, math.floor((cy - hh) / P) * P
        local w2, h2 = math.floor(hw * 2 / P) * P, math.floor(hh * 2 / P) * P
        T.color({.03,.02,.05}, .95); chamfer(x0 - P, y0 - P, w2 + 2 * P, h2 + 2 * P, 1, P)
        T.color(T.gold, .9); chamfer(x0, y0, w2, h2, 1, P)
        T.color(fill, .98 * (pulse or 1)); chamfer(x0 + P, y0 + P, w2 - 2 * P, h2 - 2 * P, 1, P)
        if icon then T.icon(icon, x0 + w2 / 2, y0 + h2 / 2, math.min(w2, h2) * .3, icol or {1,1,1}) end
    end
    local ci = 9 * (W / 136) + 4
    if unit.aegis then
        -- Égida: doble marco escalonado dorado y escudo encajado en el borde superior
        T.color({.03,.02,.04}, .8); pixelOutline(-W/2 - 2 * P, -h/2 - 2 * P, W + 4 * P, h + 4 * P, P)
        T.color(T.gold, .95); pixelOutline(-W/2 - P, -h/2 - P, W + 2 * P, h + 2 * P, P)
        chip(0, -h/2 - P, ci, ci * .85, {.16,.12,.04}, "shield", T.gold)
    end
    if unit.mute then
        -- silenciada: velo morado sobre el recuadro de texto (su habilidad ya no cuenta) con la palabra en medio
        local bx, by, bw, bh = -W * .30, h * .26, W * .60, h * .11
        T.color({.12,.04,.18}, .78); chamfer(math.floor(bx / P) * P, math.floor(by / P) * P, math.floor(bw / P) * P, math.floor(bh / P) * P, 1, P)
        local fs = math.max(10, math.floor(14 * (W / 136) + .5))
        T.text("Silenciada", bx, by + bh / 2 - fs * .62, "ui", fs, {.88,.72,1}, bw, "center")
    end
    if unit.stun then
        -- aturdida: cinta de peligro en pixel art (contorno escalonado, casillas de P px que avanzan por el borde)
        local t = V.animTime() or 0
        local th, n = 2, 0
        local x0, y0 = -W/2 - th * P, -h/2 - th * P
        local cw, ch = math.floor((W + 2 * th * P) / P), math.floor((h + 2 * th * P) / P)
        x0 = x0 - ((W + 2 * th * P) - cw * P) / 2; y0 = y0 - ((h + 2 * th * P) - ch * P) / 2
        local shift = math.floor(t * 5)
        local function cell(i, j)
            local corner = (i < 1 or i > cw - 2) and (j < 1 or j > ch - 2)   -- esquinas recortadas en escalón
            if corner and (i == 0 or i == cw - 1 or j == 0 or j == ch - 1) then return end
            T.color(((i + j + shift) % 4 < 2) and {1,.80,.12} or {.07,.05,.05}, .96)
            g.rectangle("fill", x0 + i * P, y0 + j * P, P, P)
        end
        for i = 0, cw - 1 do for k = 0, th - 1 do cell(i, k); cell(i, ch - 1 - k) end end
        for j = th, ch - 1 - th do for k = 0, th - 1 do cell(k, j); cell(cw - 1 - k, j) end end
        V.stunIcon(0, -h/2 + 2 * P, math.max(14, 76 * (W / V.TW)), V.animTime(), a)
    end
    g.pop()
    T.gAlpha = oa
end

-- Cinta de peligro e icono de una ficha aturdida centrada en (0, 0) con tamaño w x h (en el sistema de la ficha).
function V.stunMarks(card, w, h, a)
    local s = w / V.TW
    local st, im = styleImages(card)
    local t = V.animTime()
    local bw = math.max(3, 11 * s)
    local shape, cr
    if im and im.frame then
        -- marco propio de un mod: rectángulo redondeado en escalón de T.rrect (radio 16)
        cr = 10 * s
        shape = function(x, y, ww, hh) T.rrect(x, y, ww, hh, 16 * s, {1,1,1}) end
    else
        -- ficha del juego: esquinas en escalón (3 escalones de 6 unidades)
        local Q = 6 * s
        cr = 3 * Q
        shape = function(x, y, ww, hh) g.setColor(1, 1, 1, 1); chamfer(x, y, ww, hh, 3, Q) end
    end
    V.hazardTape(-w / 2, -h / 2, w, h, cr, bw, shape, t, a)
    V.stunIcon(0, -h / 2 + 2 * s, math.max(14, 76 * s), t, a)
end

-- Carta de póker centrada.
function V.poker(card, x, y, w, o)
    o = o or {}
    local s = w / V.PW
    local fx = o.flip or 1
    local a = o.alpha or 1
    local rot = o.rot or 0
    local h = w * V.PH / V.PW
    overlay(x + 4, y + 7, rot, w * math.abs(fx), h, 8, {0,0,0}, .35 * a)
    if o.glow then V.cardLight(x, y, w * math.abs(fx), h, rot, o.glow, .75 * a, x * .013 + y * .007, true, .4) end
    if fx < 0 then
        withCard(x, y, rot, s * math.abs(fx), s, V.PW, V.PH, a, 1, function()
            local own = V.cosImage("poker_back", o.owner)
            if own then
                -- dorso de póker equipado (cosmético 7:10)
                T.rrect(0, 0, V.PW, V.PH, 12, {.03,.02,.04})
                T.drawCover(own, 5, 5, V.PW - 10, V.PH - 10)
                g.setLineWidth(3); T.rrect(3, 3, V.PW - 6, V.PH - 6, 10, {.03,.02,.04}, 1, "line")
                g.setLineWidth(2); T.rrect(3.5, 3.5, V.PW - 7, V.PH - 7, 10, T.gold, .85, "line"); g.setLineWidth(1)
                return
            end
            T.rrect(0, 0, V.PW, V.PH, 12, {.18,.10,.26})
            g.setLineWidth(3); T.rrect(8, 8, V.PW - 16, V.PH - 16, 8, T.gold, .7, "line"); g.setLineWidth(1)
            T.suitIcon(4, V.PW / 2, V.PH / 2, 30, T.gold)
        end)
        return
    end
    local function face() withCard(x, y, rot, s * math.abs(fx), s, V.PW, V.PH, a, o.dim and .5 or 1, function() drawPoker(card) end) end
    if o.gray then inGray(face) else face() end
    if card.mod and card.mod ~= "wild" and fx > 0 and o.badge ~= false then
        T.glow(x, y - h * .45, w * .5, PK.mods[card.mod].color, .25 * a)
    end
end

-- Cuadros con la explicación de las palabras clave de una carta.
function V.keywordHelp(id, x, y, w, extra, maxY)
    local card = C.byId[id]
    local items = {}
    for _, k in ipairs(C.keywordOrder) do
        if card.kw[k] then items[#items+1] = C.keywords[k] end
    end
    -- palabra clave que concede un equipo («Equipa: ... y Acecho»)
    if card.equip and card.equip.kw and C.keywords[card.equip.kw] and not card.kw[card.equip.kw] then
        items[#items+1] = C.keywords[card.equip.kw]
    end
    -- palabras clave que da a otra (Detrás, Pareja, Equipa con segunda palabra clave...) o que nombra su texto
    -- (p. ej. «Detrás: la de delante tiene Acumula»): también se explican
    local seen = {}
    for _, it in ipairs(items) do seen[it] = true end
    local function addKw(k) local kd = k and C.keywords[k]; if kd and not seen[kd] then seen[kd] = true; items[#items+1] = kd end end
    addKw(card.behind and card.behind.kw); addKw(card.pairBonus and card.pairBonus.kw); addKw(card.equip and card.equip.kw2)
    if card.text and card.text ~= "" then
        for k, kd in pairs(C.keywords) do
            if not seen[kd] and kd.name and #kd.name > 2 and card.text:find(kd.name, 1, true) then seen[kd] = true; items[#items+1] = kd end
        end
    end
    -- términos de la Casa de Eclipse (Augurio, Combo, Silencio...)
    for _, k in ipairs(card.terms or {}) do if C.terms and C.terms[k] and not seen[C.terms[k]] then seen[C.terms[k]] = true; items[#items+1] = C.terms[k] end end
    if card.text and card.text ~= "" and C.terms then
        for _, td in pairs(C.terms) do
            if not seen[td] and td.name and #td.name > 3 and card.text:find(td.name, 1, true) then seen[td] = true; items[#items+1] = td end
        end
    end
    for _, e in ipairs(extra or {}) do items[#items+1] = e end
    if card.instant and not seen[C.keywords.instant] then table.insert(items, 1, C.keywords.instant) end
    if card.type == "reinforce" and not seen[C.keywords.reinforce] then table.insert(items, 1, C.keywords.reinforce) end
    -- estados (p. ej. «Aturdida»): siempre los primeros, con su color
    for i = #items, 1, -1 do
        if items[i].first then table.insert(items, 1, table.remove(items, i)) end
    end
    local VT = require("ui.ventana")
    for _, it in ipairs(items) do
        -- caja que crece con el texto: margen interior seguro del marco (V.fitBox) y título + texto dentro
        local _, pad = VT.fitBox(w, 40)
        local tw = w - 2 * pad
        local hasIcon = it.icon == "stun"
        local nameSize = 15
        local nameW = tw - (hasIcon and 26 or 0)
        while nameSize > 11 and T.width(it.name, "ui", nameSize) > nameW do nameSize = nameSize - 1 end
        local nameH = T.font("ui", nameSize):getHeight()
        local n, lh = T.lines(it.text, "body", 14, tw)
        local content = nameH + 3 + n * lh
        local h
        h, pad = VT.fitBox(w, content)
        tw = w - 2 * pad
        n, lh = T.lines(it.text, "body", 14, tw)
        content = nameH + 3 + n * lh
        h, pad = VT.fitBox(w, content)
        if maxY and y + h > maxY then break end   -- nunca tapa la interfaz de debajo
        T.panel(x, y, w, h, {r=8, fill=it.fill or {.07,.05,.10}, border=it.border or T.goldDk})
        local tx = x + pad
        if hasIcon then V.stunIcon(x + pad + 10, y + pad + nameH / 2, 22, nil); tx = x + pad + 26 end
        T.text(it.name, tx, y + pad, "ui", nameSize, it.color or T.gold, nameW)
        T.rich(it.text, x + pad, y + pad + nameH + 3, "body", 14, T.paper, tw)
        y = y + h + 6
    end
    return y
end

-- Olvida las ilustraciones guardadas en memoria (al recargar los mods).
function V.resetArt()
    boldNames = nil   -- los mods pueden traer palabras clave nuevas
    for _, r in pairs(A.recs) do
        if r then
            if r.full and r.full ~= r.small then pcall(r.full.release, r.full) end
            if r.small then pcall(r.small.release, r.small) end
        end
    end
    A.recs, A.views, A.res, A.own, A.fulls, A.focus = {}, {}, {}, {}, {}, {}
    for k in pairs(circleMeshes) do circleMeshes[k] = nil end
    for k in pairs(fullQuads) do fullQuads[k] = nil end
    for k in pairs(parQuads) do parQuads[k] = nil end
    FX.clearBodies()
    for k in pairs(warmed) do warmed[k] = nil end
end

return V
