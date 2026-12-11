-- Cursor del ratón personalizado: 23 «manos» (art/cursores/<NN_nombre>/cursor_<NN>_<nombre>_<variante>[@2x].png).
--
--   Cur.update(app)           al final de love.draw (main.lua): elige la variante según el contexto y la aplica
--   Cur.hint(app, v, weak)    una escena pide una variante para ESTE fotograma («agarrar», «apuntar», «abierta»,
--                             «prohibido», «esperar»); weak = solo si no hay nada más fuerte (p. ej. hover de un botón)
--   Cur.hand(app, o)          atajo para las manos de cartas: {drag=, sel=, aim=, hover=, can=}
--   Cur.noHit(app, x, y, w, h)   botón desactivado (T.button / Z.button): el cursor pasa a «prohibido» encima
--   Cur.preview(app, id)      ESTE fotograma el cursor real usa ese juego (selector de manos)
--   Cur.SETS                  lista {id=, name=} de las 23 manos; Cur.image(id, variante) -> Image pixelada
--
-- Opción guardada: app.data.options.cursor = id de la mano o "sistema" (nil = sistema hasta que se elige).
-- En móvil no hay cursor. Todo va con pcall: un fallo aquí nunca rompe el juego.
local Cur = {}

local DIR = "art/cursores/"
Cur.VARIANTS = {"normal", "hover", "click", "abierta", "agarrar", "apuntar", "prohibido", "esperar"}
local POINTING = {normal = true, hover = true, click = true, apuntar = true, tijera_abierta = true, tijera_cerrada = true}

local NAMES = {"Espectral", "Bruja", "Hada", "Sombra", "Templo", "Cristal", "Esqueleto", "Rúnica", "Tarotista", "Ascuas", "Zarza",
    "Lunar", "Eclipse", "Lacre", "Abismo", "Esqueleto rúnico", "Mago", "Alquimista", "Oráculo", "Nigromante", "Micelio", "Sirena", "Relojero"}

-- lista de manos: las carpetas NN_nombre de art/cursores, en orden
Cur.SETS = {}
Cur.byId = {}
do
    local ok, items = pcall(love.filesystem.getDirectoryItems, DIR)
    if ok then
        table.sort(items)
        for _, it in ipairs(items) do
            local n = it:match("^(%d%d)_%w+$")
            local info = n and love.filesystem.getInfo(DIR .. it)
            if info and info.type == "directory" then
                local s = {id = it, num = tonumber(n), name = NAMES[tonumber(n)] or it:gsub("^%d+_", "")}
                Cur.SETS[#Cur.SETS + 1] = s
                Cur.byId[it] = s
            end
        end
    end
end

-- Puntos calientes ------------------------------------------------------------------------------------------------
local HOT = {}   -- HOT[set][variante] = {x32, y32, x64, y64}
local function parseHot(path)
    local raw = love.filesystem.getInfo(path) and love.filesystem.read(path)
    if not raw then return end
    local cur
    for line in (raw .. "\n"):gmatch("(.-)\r?\n") do
        local set = line:match("^(%d%d_[%w_]+)%s*$")
        if set then cur = set; HOT[cur] = HOT[cur] or {}
        elseif cur then
            local v, a, b, c, d = line:match("^%s*([%a_]+):%s*%((%d+),%s*(%d+)%)%s*|%s*%((%d+),%s*(%d+)%)")
            if v then HOT[cur][v] = {tonumber(a), tonumber(b), tonumber(c), tonumber(d)} end
        end
    end
end
pcall(parseHot, DIR .. "puntos_calientes_originales.txt")
pcall(parseHot, DIR .. "puntos_calientes_fantasia.txt")

local function hotspot(set, variant)
    local h = HOT[set] and HOT[set][variant]
    if h then return h end
    if POINTING[variant] then return {6, 1, 12, 2} end
    return {15, 19, 30, 38}
end

-- Tamaño y cursores -----------------------------------------------------------------------------------------------
-- Como un cursor normal del sistema: 32 px en una ventana de 1280x720; crece con la pantalla (DPI o ventana grande).
function Cur.size()
    local ok, pw, ph = pcall(function() return love.graphics.getPixelWidth(), love.graphics.getPixelHeight() end)
    if not ok or type(pw) ~= "number" or pw <= 0 then return 32 end
    local r = math.min(pw / 1280, ph / 720)
    if r < 1.3 then return 32 elseif r < 1.9 then return 48 else return 64 end
end

local dataCache, curCache = {}, {}
local function loadData(set, variant, src)
    local key = set .. "|" .. variant .. "|" .. src
    local d = dataCache[key]
    if d == nil then
        local path = DIR .. set .. "/cursor_" .. set .. "_" .. variant .. (src == 64 and "@2x" or "") .. ".png"
        local ok, r = pcall(love.image.newImageData, path)
        d = ok and r or false
        dataCache[key] = d
    end
    return d or nil
end

-- reescala (vecino más cercano) la imagen a size x size
local function scaled(src, size)
    local sw, sh = src:getDimensions()
    if sw == size then return src end
    local out = love.image.newImageData(size, size)
    out:mapPixel(function(x, y)
        local sx = math.min(sw - 1, math.floor((x + .5) * sw / size))
        local sy = math.min(sh - 1, math.floor((y + .5) * sh / size))
        return src:getPixel(sx, sy)
    end)
    return out
end

local function cursorFor(set, variant, size)
    local key = set .. "|" .. variant .. "|" .. size
    local c = curCache[key]
    if c ~= nil then return c or nil end
    c = false
    local srcSize = size <= 32 and 32 or 64
    local data = loadData(set, variant, srcSize) or loadData(set, variant, 32)
    if data then
        local ok, cur = pcall(function()
            local img = scaled(data, size)
            local h = hotspot(set, variant)
            local hx, hy
            if size == 64 then hx, hy = h[3], h[4] else hx, hy = math.floor(h[1] * size / 32 + .5), math.floor(h[2] * size / 32 + .5) end
            return love.mouse.newCursor(img, hx, hy)
        end)
        if ok and cur then c = cur end
    end
    curCache[key] = c
    return c or nil
end

-- Fotogramas animados (giro al cargar y saludo en reposo): la misma imagen girada/desplazada, en un lienzo con margen
-- para que no se corten las esquinas. ang en grados; pivot "center" (gira sobre sí misma) o "wrist" (abajo, la muñeca).
local animCache = {}
local function animCursor(set, variant, size, ang, dy, pivot)
    local key = set .. "|" .. variant .. "|" .. size .. "|" .. ang .. "|" .. dy .. "|" .. pivot
    local c = animCache[key]
    if c ~= nil then return c or nil end
    c = false
    local data = loadData(set, variant, size <= 32 and 32 or 64) or loadData(set, variant, 32)
    if data then
        local ok, cur = pcall(function()
            local src = scaled(data, size)
            local pad = math.ceil(size * .22)
            local N = size + 2 * pad
            local px, py = N / 2, pivot == "wrist" and pad + size * .9 or N / 2
            local a = math.rad(ang)
            local ca, sa = math.cos(a), math.sin(a)
            local out = love.image.newImageData(N, N)
            out:mapPixel(function(x, y)
                local rx, ry = x + .5 - px, y + .5 - py
                local sx = rx * ca + ry * sa + px - pad
                local sy = -rx * sa + ry * ca + py - pad - dy
                if sx < 0 or sy < 0 or sx >= size or sy >= size then return 0, 0, 0, 0 end
                return src:getPixel(math.floor(sx), math.floor(sy))
            end)
            local h = hotspot(set, variant)
            local hx, hy
            if size == 64 then hx, hy = h[3], h[4] else hx, hy = h[1] * size / 32, h[2] * size / 32 end
            local qx, qy = hx + pad - px, hy + pad + dy - py
            local fx, fy = qx * ca - qy * sa + px, qx * sa + qy * ca + py
            fx = math.max(0, math.min(N - 1, math.floor(fx + .5)))
            fy = math.max(0, math.min(N - 1, math.floor(fy + .5)))
            return love.mouse.newCursor(out, fx, fy)
        end)
        if ok and cur then c = cur end
    end
    animCache[key] = c
    return c or nil
end

-- Imagen pixelada de una variante (para dibujar las manos en el selector)
local imgCache = {}
function Cur.image(set, variant)
    local key = set .. "|" .. variant
    local im = imgCache[key]
    if im == nil then
        im = false
        local d = loadData(set, variant, 32)
        if d then
            local ok, r = pcall(love.graphics.newImage, d)
            if ok and r then pcall(r.setFilter, r, "nearest", "nearest"); im = r end
        end
        imgCache[key] = im
    end
    return im or nil
end

-- Contexto -----------------------------------------------------------------------------------------------------------
function Cur.supported(app)
    if app and app.mobile then return false end
    local ok, r = pcall(love.mouse.isCursorSupported)
    return ok and r == true
end

-- Mano elegida (id) o nil = cursor del sistema
function Cur.chosen(app)
    local o = app and app.data and app.data.options
    local c = o and o.cursor
    if c and c ~= "sistema" and Cur.byId[c] then return c end
    return nil
end

function Cur.hint(app, v, weak)
    if weak then app.cursorWeak = app.cursorWeak or v else app.cursorHint = app.cursorHint or v end
end

function Cur.preview(app, id) app.cursorPreview = id end

function Cur.noHit(app, x, y, w, h)
    local l = app.noHits
    if not l then l = {}; app.noHits = l end
    l[#l + 1] = {x = x, y = y, w = w, h = h}
end

-- Mano de cartas: arrastrando (agarrar; apuntar si el hechizo pide objetivo), con objetivo elegido (apuntar) o con el ratón encima
function Cur.hand(app, o)
    if o.drag then Cur.hint(app, o.aim and "apuntar" or "agarrar")
    elseif o.sel then Cur.hint(app, "apuntar")
    elseif o.hover then Cur.hint(app, o.can and "abierta" or "prohibido") end
end

-- zonas clicables enormes (fondos, «clic en cualquier sitio») no cuentan como botón
local BIG = 1280 * 720 * .4
local function overList(list, mx, my)
    if not list then return false end
    for i = #list, 1, -1 do
        local h = list[i]
        if h.w and h.h and h.w * h.h < BIG and mx >= h.x and mx <= h.x + h.w and my >= h.y and my <= h.y + h.h then return true end
    end
    return false
end

local function sealBlocking(app)
    local Z = package.loaded["ui.sello"]
    if Z and Z.blocking then
        local ok, b = pcall(Z.blocking, app)
        return ok and b
    end
    return false
end

local function variantFor(app)
    if app.loading or sealBlocking(app) then return "esperar" end
    local hint = app.cursorHint
    if hint == "esperar" or hint == "agarrar" or hint == "apuntar" or hint == "tijera" or hint == "tijera_rapida" then return hint end
    local down = love.mouse.isDown(1)
    local mx, my = app.mx or -9999, app.my or -9999
    -- guía de Jester: solo sus botones reaccionan
    local gd = app.guide
    local hits = app.hits
    if gd and not require("ui.guide").passthrough(app) then hits = gd.btns end
    local overBtn = not app.blockHover and overList(hits, mx, my)
    -- pulsando: dedo encima de un botón; en vacío, la mano se cierra
    if down then return (overBtn or hint) and "click" or "agarrar" end
    if hint then return hint end
    if overBtn then
        return (love.timer.getTime() % .7) < .55 and "hover" or "normal"
    end
    if not app.blockHover and not gd and overList(app.noHits, mx, my) then return "prohibido" end
    -- fuera de botones, la mano abierta (el dedo estirado solo encima de lo que se puede pulsar)
    return app.cursorWeak or "abierta"
end

local applied   -- clave del último cursor puesto (para no llamar a setCursor cada fotograma)
local SYS = "sistema"
local lastX, lastY, stillSince = nil, nil, 0

-- animación del fotograma: al cargar («esperar») la mano da vueltas sobre sí misma; en reposo (mano abierta, ratón quieto
-- un rato) saluda de vez en cuando con un botecito. Devuelve ang, dy, pivot o nil (sin animar).
local function animFor(app, v)
    local now = love.timer.getTime()
    if v == "esperar" then return (math.floor(now * 14) % 12) * 30, 0, "center" end
    local mx, my = app.mx, app.my
    if mx ~= lastX or my ~= lastY or love.mouse.isDown(1) then lastX, lastY, stillSince = mx, my, now end
    if v ~= "abierta" then return nil end
    local idle = now - stillSince
    if idle < 2.5 then return nil end
    local ph = (idle - 2.5) % 3.2   -- cada 3,2 s: botecito y saludo (1,4 s), luego quieta
    if ph > 1.4 then return nil end
    local dy = ph < .3 and -math.floor(math.sin(ph / .3 * math.pi) * 4 + .5) or 0
    local env = math.sin(math.min(1, ph / 1.4) * math.pi)
    local ang = math.floor(math.sin(ph * 4 * math.pi) * 16 * env / 4 + .5) * 4
    if ang == 0 and dy == 0 then return nil end
    return ang, dy, "wrist"
end

function Cur.update(app)
    local preview, hint = app.cursorPreview, app.cursorHint
    local ok = pcall(function()
        if not Cur.supported(app) then return end
        local set = preview or Cur.chosen(app)
        if not set then
            if applied ~= SYS then love.mouse.setCursor(); applied = SYS end
            return
        end
        local v = variantFor(app)
        local size = Cur.size()
        -- tijeras (abrir sobres): alternan abierta/cerrada; si esa mano no trae sus imágenes, se cierra (agarrar)
        if v == "tijera" or v == "tijera_rapida" then
            local frame = math.floor(love.timer.getTime() * (v == "tijera" and 3 or 9)) % 2 == 0 and "tijera_abierta" or "tijera_cerrada"
            v = loadData(set, frame, 32) and frame or "agarrar"
        end
        local ang, dy, pivot = animFor(app, v)
        local key = set .. "|" .. v .. "|" .. size .. (ang and ("|" .. ang .. "|" .. dy) or "")
        if key == applied then return end
        local c = ang and animCursor(set, v, size, ang, dy, pivot) or cursorFor(set, v, size)
        if c then love.mouse.setCursor(c); applied = key
        elseif applied ~= SYS then love.mouse.setCursor(); applied = SYS end
    end)
    app.cursorPreview, app.cursorHint, app.cursorWeak = nil, nil, nil
    app.noHits = nil
    return ok
end

-- Primer arranque -----------------------------------------------------------------------------------------------------
-- Tras la intro, Jester pregunta una sola vez qué mano quieres (ui/cursorpicker.lua). Se llama desde love.update.
local FIRST_SCENES = {menu = true, online_menu = true}
function Cur.maybeAsk(app)
    -- el selector del primer arranque se cierra solo un momento después de elegir (con la animación de cierre)
    local m = app.modal
    if m and m.closeAt and app.t >= m.closeAt then m.closeAt = nil; if m.close then m.close() end end
    -- primero Milo se presenta (una sola vez); después, la pregunta de la mano y la del tutorial
    if not app.loading and app.data and FIRST_SCENES[app.sceneName] and not (app.trans or app.modal or app.guide or sealBlocking(app) or app.introPending)
        and require("ui.milo").start(app) then return end
    if app.mobile or app.loading or not app.data or app.data.cursorAsked or not Cur.supported(app) then return end
    if not FIRST_SCENES[app.sceneName] or app.trans or app.modal or app.guide or sealBlocking(app) or app.introPending then return end
    if app.cursorAsking then return end
    app.cursorAsking = true
    require("ui.cursorpicker").first(app)
end

return Cur
