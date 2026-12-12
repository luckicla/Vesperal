local utf8 = require("utf8")
local Lang = require("idioma")
-- Estilo común: colores, fuentes, paneles, botones e iconos vectoriales.
local g = love.graphics
local T = {}

-- Recorte (scissor) y lienzos en LÖVE 11.5: al cambiar de lienzo, setCanvas vuelve a aplicar el
-- recorte activo ANTES de apuntar el nuevo destino (Graphics::setCanvasInternal mira aún el destino
-- anterior), así que al volver de un lienzo a la pantalla el recorte queda volteado en vertical:
-- deja de limitar por arriba y corta abajo donde no toca. Lo mismo pasa en el pop() de un
-- push("all") que cambió de lienzo. Fijarlo otra vez con el destino ya cambiado lo deja bien.
function T.refreshScissor()
    local x, y, w, h = g.getScissor()
    if x then g.setScissor(x, y, w, h) end
end
if not g.__vesperalScissorFix then
    g.__vesperalScissorFix = true
    local setCanvas, pop, getCanvas = g.setCanvas, g.pop, g.getCanvas
    g.setCanvas = function(...)
        setCanvas(...)
        T.refreshScissor()
    end
    g.pop = function()
        local before = getCanvas()
        pop()
        if getCanvas() ~= before then T.refreshScissor() end
    end
end

T.W, T.H = 1280, 720
T.ink    = {.055,.040,.080}
T.paper  = {.96,.92,.84}
T.muted  = {.70,.65,.76}
T.faint  = {.48,.43,.54}
T.gold   = {1.00,.78,.42}
T.goldDk = {.62,.44,.22}
T.red    = {1.00,.36,.33}
T.green  = {.48,.92,.50}
T.blue   = {.40,.78,1.00}
T.violet = {.76,.58,1.00}
T.panelFill = {.090,.066,.120}
T.panel2 = {.130,.095,.170}
T.line   = {.36,.28,.42}

local files = {
    display = "fonts/titulo.ttf",
    ui      = "fonts/texto.ttf",
    body    = "fonts/texto.ttf",
    bold    = "fonts/titulo.ttf",
    italic  = "fonts/texto.ttf",
    num     = "fonts/titulo.ttf",
    serif   = "fonts/caja.ttf",        -- rótulos de las cajas (Cardo, estilo naipe de lujo)
    serifR  = "fonts/caja-texto.ttf",
    hand    = "fonts/mano.ttf",            -- letra a mano de Sketch (Comic Relief, SIL OFL)
    handB   = "fonts/mano-negrita.ttf",
}
local fallback = {display="fonts/ArchivoBlack-Regular.ttf", ui="fonts/FiraSans-Bold.ttf", body="fonts/FiraSans-SemiBold.ttf",
    bold="fonts/FiraSans-Bold.ttf", italic="fonts/FiraSans-SemiBoldItalic.ttf", num="fonts/FiraSans-Bold.ttf",
    serif="fonts/FiraSans-Bold.ttf", serifR="fonts/FiraSans-SemiBold.ttf", hand="fonts/FiraSans-SemiBold.ttf", handB="fonts/FiraSans-Bold.ttf"}
for k, f in pairs(files) do
    if not love.filesystem.getInfo(f) then files[k] = fallback[k] end
end

-- Escala real de la pantalla y de la carta que se dibuja: el texto se rasteriza al
-- tamaño final en píxeles para que se lea nítido a cualquier resolución.
T.screenScale = 1
T.localScale = 1
T.gAlpha = 1
T.gDim = 1

local cache = {}
function T.pixelScale() return 1 end
local function rawFont(kind, px)
    px = math.max(5, math.min(160, math.floor(px + .5)))
    local key = kind .. px
    local f = cache[key]
    if not f then
        -- se rasteriza a escala de píxel 1: así, en pantallas de alta densidad (móvil), cada píxel
        -- de la letra cae exactamente en un píxel de la pantalla y no se reescala (5, s... nítidas)
        local ok, res = pcall(g.newFont, files[kind], px, "normal", 1)
        if not ok then ok, res = pcall(g.newFont, files[kind], px) end
        f = ok and res or g.newFont(px)
        f:setFilter("linear", "linear")
        cache[key] = f
    end
    return f
end
-- Fuente a tamaño de diseño (para medir).
function T.font(kind, size) return rawFont(kind, size) end

-- Imágenes opcionales (iconos, reliquias...). Devuelve false si no existe.
local imgCache = {}
-- Cinta «NUEVA» en pixel art (contorno oscuro, oro y brillo; texto sin contorno).
function T.newTag(cx, y, label)
    label = label or "NUEVA"
    local P = 3
    local tw = T.width(label, "ui", 14)
    local w = math.floor((tw + 26) / P) * P
    local x = math.floor((cx - w / 2) / P) * P
    y = math.floor(y / P) * P
    local h = 8 * P
    T.color({.04,.02,.05})
    g.rectangle("fill", x + P, y, w - 2 * P, h); g.rectangle("fill", x, y + P, w, h - 2 * P)
    -- puntas de cinta
    g.rectangle("fill", x - 2 * P, y + 2 * P, 2 * P, h - 4 * P); g.rectangle("fill", x + w, y + 2 * P, 2 * P, h - 4 * P)
    T.color({.72,.50,.16}); g.rectangle("fill", x + P, y + P, w - 2 * P, h - 2 * P)
    T.color(T.gold); g.rectangle("fill", x + P, y + P, w - 2 * P, h - 3 * P)
    T.color({1,.95,.7}); g.rectangle("fill", x + 2 * P, y + P, w - 4 * P, P)
    T.color({.72,.50,.16}); g.rectangle("fill", x - P, y + 3 * P, P, h - 6 * P); g.rectangle("fill", x + w, y + 3 * P, P, h - 6 * P)
    local nt = T.noOutline; T.noOutline = true
    T.text(label, x, y + 4, "ui", 14, {.18,.09,.04}, w, "center")
    T.noOutline = nt
end
-- Dibuja una imagen cubriendo (x, y, w, h) sin deformarla: recorta lo que sobra por los lados.
local coverQuads = {}
-- El trozo recortado se guarda por imagen y tamaño exacto del recorte (antes se redondeaba a píxeles enteros y dos
-- rectángulos casi iguales compartían recorte, con una deformación de hasta 1 px).
local nCoverQuads = 0
function T.drawCover(img, x, y, w, h, a)
    if w <= 0 or h <= 0 then return end
    local iw, ih = img:getDimensions()
    local sc = math.max(w / iw, h / ih)
    local qw, qh = math.min(iw, w / sc), math.min(ih, h / sc)
    local key = string.format("%s/%.3f/%.3f", tostring(img), qw, qh)
    local q = coverQuads[key]
    if not q then
        if nCoverQuads > 512 then coverQuads, nCoverQuads = {}, 0 end
        q = g.newQuad((iw - qw) / 2, (ih - qh) / 2, qw, qh, iw, ih)
        coverQuads[key], nCoverQuads = q, nCoverQuads + 1
    end
    T.color({1,1,1}, a)
    g.draw(img, q, x, y, 0, sc, sc)
end
-- Dibuja una imagen entera dentro de (x, y, w, h) sin deformarla (escala uniforme, centrada; sobra hueco a los lados).
function T.drawContain(img, x, y, w, h, a)
    if w <= 0 or h <= 0 then return end
    local iw, ih = img:getDimensions()
    local s = math.min(w / iw, h / ih)
    T.color({1,1,1}, a)
    g.draw(img, x + w / 2, y + h / 2, 0, s, s, iw / 2, ih / 2)
end
local imgRetry = {}     -- ruta -> {t=hora del próximo intento, n=intentos, exists=bool}
function T.forgetImage(path) imgCache[path] = nil; imgRetry[path] = nil end
T.imagePath = setmetatable({}, {__mode = "k"})   -- imagen -> ruta (para medirla: V.frameInner)
-- Carga una imagen probando varias vías (ruta directa con y sin mipmaps; datos de imagen con y sin mipmaps).
local function loadImage(path)
    local function finish(i)
        pcall(function() i:setFilter("linear", "nearest") end)
        pcall(function() i:setMipmapFilter("linear", 0) end)
        return i
    end
    local ok, i = pcall(g.newImage, path, {mipmaps=true})
    if ok and i then return finish(i) end
    local err = tostring(i)
    ok, i = pcall(g.newImage, path)
    if ok and i then return finish(i) end
    local okD, d = pcall(love.image.newImageData, path)
    if okD and d then
        ok, i = pcall(g.newImage, d, {mipmaps=true})
        if ok and i then return finish(i) end
        ok, i = pcall(g.newImage, d)
        if ok and i then return finish(i) end
        err = tostring(i)
    else
        err = tostring(d)
    end
    return nil, err
end
-- Una carga fallida NO se guarda para siempre: «false» solo dura unos segundos y luego se vuelve a intentar
-- (la imagen puede haberse pedido en un mal momento: durante la carga repartida del arranque, con un lienzo activo,
-- al recargar mods...). T.imageState(path) dice si el archivo existe aunque aún no se haya podido cargar.
T.imageErrors = {}      -- ruta -> último error (para depurar)
function T.imageState(path)
    local st = imgRetry[path]
    return st and st.exists or false
end
function T.image(path)
    local img = imgCache[path]
    if img then return img end
    local now = love.timer and love.timer.getTime() or 0
    local st = imgRetry[path]
    if img == false and st and now < st.t then return false end
    st = st or {n = 0}
    imgRetry[path] = st
    img = false
    st.exists = false
    local okI, info = pcall(love.filesystem.getInfo, path)
    if okI and info then
        st.exists = true
        local i, err = loadImage(path)
        if i then
            img = i
            T.imagePath[i] = path
            T.imageErrors[path] = nil
            imgRetry[path] = nil
        else
            T.imageErrors[path] = err
        end
    end
    if not img then
        st.n = (st.n or 0) + 1
        -- ausente: se vuelve a mirar cada 5 s (un mod puede añadirla); existe pero falló: cada 0,5 s al principio, luego cada 3 s
        st.t = now + (st.exists and (st.n < 10 and .5 or 3) or 5)
    end
    imgCache[path] = img
    return img
end
-- Emblemas opcionales: art/ui/emblemas/<nombre>.png (PNG cuadrado, fondo transparente; ya lleva su aro y su icono).
-- Si existe, sustituye al aro + icono dibujados con código. Devuelve la imagen o false.
function T.emblem(name)
    return name and T.image("art/ui/emblemas/" .. name .. ".png") or false
end
-- Dibuja el emblema `name` centrado en (x, y) cabiendo en un cuadrado de lado 2r (r = radio del aro de código).
-- hv (0..1) = realce con el ratón encima; con las animaciones activas respira un poco, como los iconos. Devuelve true si se dibujó.
function T.drawEmblem(name, x, y, r, a, hv, still)
    local img = T.emblem(name)
    if not img then return false end
    local k = 1 + (hv or 0) * .06
    if not still and T.relicMotion ~= false then
        local tt = love.timer and love.timer.getTime() or 0
        k = k * (1 + math.sin(tt * 1.3 + x * .013 + y * .007) * .02)
    end
    T.drawFit(img, x, y, r * k, a)
    return true
end
-- Dibuja una imagen centrada que cabe en un cuadrado de lado 2r.
function T.drawFit(img, x, y, r, a)
    local iw, ih = img:getDimensions()
    local s = (r * 2) / math.max(iw, ih)
    T.color({1,1,1}, a)
    g.draw(img, x, y, 0, s, s, iw / 2, ih / 2)
end

function T.color(c, a)
    local d = T.gDim
    g.setColor(c[1] * d, c[2] * d, c[3] * d, (c[4] or 1) * (a or 1) * T.gAlpha)
end

function T.mix(a, b, t)
    return {a[1] + (b[1]-a[1])*t, a[2] + (b[2]-a[2])*t, a[3] + (b[3]-a[3])*t}
end

-- Texto. align: left/center/right. Si w es nil, no se ajusta.
-- El texto se rasteriza a una escala fija por tramos (x0.25, x0.5, x1, x2...) y luego se
-- escala como una imagen: así no "baila" ni cambia de línea mientras una carta crece o gira.
local LOG2 = math.log(2)
local function quantScale(ls)
    if ls > .97 and ls < 1.03 then return 1 end
    return 2 ^ math.ceil(math.log(ls) / LOG2 - .02)
end
-- Onda por letra (valor por defecto de T.text / T.shadowText / T.spaced para rótulos cortos de una línea).
-- T.waveAmp = intensidad global (1 normal; las escenas de carga/espera la bajan a ~0.3).
-- T.noWave = true apaga la onda mientras se dibuja (cartas, tooltips, registros, cajas de texto...).
-- Solo cambia el desplazamiento vertical de cada letra al DIBUJAR: medidas, ajuste de línea y alineación no cambian.
T.waveAmp = 1
T.noWave = false
local WAVE_KINDS = {display = 1.6, ui = 1, bold = 1, num = 1}   -- cuerpo/serif/cursiva son texto de lectura: sin onda
local LOWWAVE = {"^Cargando", "^Conectando", "^Esperando", "^Buscando", "^Loading", "^Connecting", "^Waiting", "^Searching", "^Reservando"}
local waveCache, waveCount = {}, 0
local waveSeed, waveSeedN = {}, 0
local function glyphXs(f, s)
    local fc = waveCache[f]
    if not fc then
        if waveCount > 3000 then waveCache = {}; waveCount = 0 end
        fc = {}; waveCache[f] = fc
    end
    local e = fc[s]
    if e then return e end
    local chars, xs, n = {}, {}, 0
    local pos = 1
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        n = n + 1
        chars[n] = ch
        xs[n] = f:getWidth(s:sub(1, pos - 1))
        pos = pos + #ch
    end
    e = {chars = chars, xs = xs, n = n}
    fc[s] = e; waveCount = waveCount + 1
    return e
end
local function waveInfo(s, kind, size, w)
    if T.noWave or T.waveAmp <= 0 or #s == 0 or #s > 90 then return nil end
    if #s > 35 and #(s:gsub("[\128-\191]", "")) > 35 then return nil end   -- frases largas: texto de lectura, sin onda
    local boost = WAVE_KINDS[kind]
    if not boost then return nil end
    if s:find("\n", 1, true) then return nil end
    local V = package.loaded["ui.cardview"]
    local op = V and V.profile and V.profile.options
    if op and op.motion == false then return nil end
    local info = waveSeed[s]
    if not info then
        local low = 1
        for _, pat in ipairs(LOWWAVE) do if s:find(pat) then low = .3; break end end
        local ph = 0
        for i = 1, math.min(#s, 12) do ph = (ph * 31 + s:byte(i)) % 9973 end
        info = {low, ph * .0063}
        waveSeed[s] = info; waveSeedN = waveSeedN + 1
        if waveSeedN > 3000 then waveSeed = {}; waveSeedN = 0 end
    end
    local amp = .5 * boost * T.waveAmp * info[1] * (T.waveBtn or 1)   -- sutil; en botones casi nada (T.waveBtn = .4 → 0,2 px)
    if (T.transFade or 0) > 0 then amp = amp * .3 end
    return amp, info[2]
end

local IS_MOBILE = love.system and (love.system.getOS() == "Android" or love.system.getOS() == "iOS")
local textImpl
function T.text(s, x, y, kind, size, c, w, align, a)
    s = Lang.tr(s)
    local amp, ph
    if T.waveAmp > 0 and not T.noWave and WAVE_KINDS[kind] then
        if T.waveAmpFix then
            amp, ph = T.waveAmpFix, T.wavePh or 0            -- T.spaced: la amplitud y la fase las pone él, letra a letra
        else
            amp, ph = waveInfo(s, kind, size, w)
            if amp then
                if w and rawFont(kind, size):getWidth(s) > w then amp = nil      -- se partiría en varias líneas: texto de lectura
                elseif IS_MOBILE and #s > 30 and #(s:gsub("[\128-\191]", "")) > 30 then amp = nil end
                if amp then ph = ph + (x * .013 + y * .019) end
            end
        end
        if amp then return textImpl(s, x, y, kind, size, c, w, align, a, amp, ph) end
    end
    return textImpl(s, x, y, kind, size, c, w, align, a)
end
textImpl = function(s, x, y, kind, size, c, w, align, a, wamp, wph)
    local dpi = (g.getDPIScale and g.getDPIScale()) or 1
    local k = T.screenScale * quantScale(T.localScale) * dpi
    local f = rawFont(kind, size * k)
    local kk = f:getHeight() / rawFont(kind, size):getHeight() -- escala real conseguida
    if kk <= 0 then kk = k end
    g.setFont(f)
    -- el corte de líneas se calcula SIEMPRE con la fuente a tamaño base (igual que T.lines),
    -- así el texto ocupa las mismas líneas a cualquier resolución y nunca se sale de su caja
    local wrapped
    local wt = wamp and love.timer.getTime() * 1.5 or 0
    -- dibuja una línea: con onda, letra a letra (misma posición x que el texto entero, solo cambia la y)
    local function emit(str, px, py)
        if not wamp then g.print(str, px, py); return end
        local e = glyphXs(f, str)
        local chars, xs = e.chars, e.xs
        local ka = wamp * kk
        for i = 1, e.n do
            local ch = chars[i]
            if ch ~= " " then g.print(ch, px + xs[i], py + math.sin(wt - i * .45 + wph) * ka) end
        end
    end
    local function printLines(str, ox, oy)
        if not wrapped then
            local _, ls = rawFont(kind, size):getWrap(str, w)
            wrapped = ls
        end
        local lh = f:getHeight() * (f.getLineHeight and f:getLineHeight() or 1)
        local W = w * kk
        for i, line in ipairs(wrapped) do
            local lx = 0
            if align == "center" then lx = (W - f:getWidth(line)) / 2
            elseif align == "right" then lx = W - f:getWidth(line) end
            emit(line, math.floor(ox + lx + .5), oy + (i - 1) * lh)
        end
    end
    g.push()
    g.translate(x, y)
    g.scale(1 / kk)
    -- títulos: contorno oscuro grueso (aspecto de rótulo de fantasía, más legible)
    if kind == "display" and not T.noOutline then
        local o = math.max(1, math.floor(size * kk / 13 + .5))
        T.color({.06,.02,.08}, (a or 1) * .95)
        for _, d in ipairs({{-o,0},{o,0},{0,-o},{0,o},{-o,-o},{o,-o},{-o,o},{o,o},{0,o*2},{o,o*2},{-o,o*2}}) do
            if w then printLines(s, d[1], d[2]) else emit(s, d[1], d[2]) end
        end
    end
    T.color(c or T.paper, a)
    if w then printLines(s, 0, 0) else emit(s, 0, 0) end
    g.pop()
    return rawFont(kind, size)
end

-- Texto con palabras en NEGRITA (falsa: la fuente pixel no tiene negrita, así que cada trozo en negrita se dibuja otra vez
-- desplazado 1 px de carta a la derecha). Misma firma que T.text, más `spans`: lista ordenada de {desde, hasta} (bytes del
-- texto YA traducido). Sin `spans` se usa T.boldSpans(texto) (gancho que pone ui/cardview.lua: nombres de palabras clave y
-- términos). La anchura de cada letra no cambia: el corte de líneas es el de siempre (T.lines vale igual) y nunca se sale
-- de su caja. Sin onda (se usa en cartas y ayudas, donde T.noWave está activo).
T.boldSpans = nil
function T.rich(s, x, y, kind, size, c, w, align, a, spans)
    s = Lang.tr(s)
    spans = spans or (T.boldSpans and T.boldSpans(s))
    if not spans or #spans == 0 or s == "" then return T.text(s, x, y, kind, size, c, w, align, a) end
    local dpi = (g.getDPIScale and g.getDPIScale()) or 1
    local k = T.screenScale * quantScale(T.localScale) * dpi
    local f = rawFont(kind, size * k)
    local kk = f:getHeight() / rawFont(kind, size):getHeight()
    if kk <= 0 then kk = k end
    local lines
    if w then local _, ls = rawFont(kind, size):getWrap(s, w); lines = ls else lines = {s} end
    g.setFont(f)
    T.color(c or T.paper, a)
    g.push()
    g.translate(x, y)
    g.scale(1 / kk)
    local lh = f:getHeight() * (f.getLineHeight and f:getLineHeight() or 1)
    local W = (w or 0) * kk
    local off = math.max(1, math.floor(kk + .5))      -- 1 px de carta
    local pos = 1
    for li, line in ipairs(lines) do
        local a0, b0 = s:find(line, pos, true)
        if not a0 then a0, b0 = pos, pos - 1 end
        pos = b0 + 1
        local lx = 0
        if w and align == "center" then lx = (W - f:getWidth(line)) / 2
        elseif w and align == "right" then lx = W - f:getWidth(line) end
        lx = math.floor(lx + .5)
        local ly = (li - 1) * lh
        g.print(line, lx, ly)
        for _, sp in ipairs(spans) do
            local i, j = math.max(sp[1], a0), math.min(sp[2], b0)
            if i <= j then g.print(s:sub(i, j), lx + f:getWidth(line:sub(1, i - a0)) + off, ly) end
        end
    end
    g.pop()
    return rawFont(kind, size)
end

-- Texto con sombra suave para leer sobre ilustraciones.
function T.shadowText(s, x, y, kind, size, c, w, align, a)
    if kind == "display" then return T.text(s, x, y, kind, size, c, w, align, a) end
    local o = math.max(1, math.floor(size / 12))
    T.text(s, x + o, y + o, kind, size, {.05,.02,.08}, w, align, .85 * (a or 1))
    T.text(s, x, y, kind, size, c, w, align, a)
end

function T.width(s, kind, size) return T.font(kind, size):getWidth(Lang.tr(s)) end

-- Mayúsculas que respetan tildes y eñes.
local UP = {["á"]="Á",["é"]="É",["í"]="Í",["ó"]="Ó",["ú"]="Ú",["ñ"]="Ñ",["ü"]="Ü"}
function T.upper(s) return (s:gsub("[\195][\128-\191]", function(ch) return UP[ch] or ch end):upper()) end

-- Rótulo en mayúsculas con letras espaciadas (como el texto impreso de una caja de naipes).
-- Si no cabe en w, reduce el tamaño. track = espacio extra entre letras (fracción del tamaño).
function T.spaced(s, x, y, kind, size, c, w, align, track, a, wave)
    s = T.upper(Lang.tr(s))
    track = track or .25
    local chars = {}
    for _, cp in utf8.codes(s) do chars[#chars+1] = utf8.char(cp) end
    local function total(sz)
        local t = 0
        for _, ch in ipairs(chars) do t = t + T.width(ch, kind, sz) end
        return t + track * sz * math.max(0, #chars - 1)
    end
    local tw = total(size)
    if w and tw > w then size = size * w / tw; tw = total(size) end
    local cx = x
    if w and align == "center" then cx = x + (w - tw) / 2 elseif w and align == "right" then cx = x + w - tw end
    local nt = T.noOutline; T.noOutline = true
    local wk, wt, wph, wamp = 0, 0, 0, 0
    local oNW, oFix, oPh = T.noWave, T.waveAmpFix, T.wavePh
    if wave then
        local I = require("ui.idle")
        if I.active then wt, wph, wamp = I.app.t * 3, I.phase(x * .01 + y * .017), (type(wave) == "number" and wave or 1.2) * I.k end
        T.noWave = true       -- ya tiene su propia onda (combate): sin doble movimiento
    elseif #chars <= (IS_MOBILE and 30 or 60) then
        local amp, ph0 = waveInfo(s, kind, size, nil)   -- onda por defecto: una sola fase continua a lo largo del rótulo
        if amp then T.waveAmpFix = amp; wph = ph0 + x * .013 + y * .019 else T.noWave = true end
    else
        T.noWave = true
    end
    for _, ch in ipairs(chars) do
        wk = wk + 1
        if T.waveAmpFix then T.wavePh = wph - wk * .45 end
        T.text(ch, cx, y + (wamp > 0 and math.sin(wt - wk * .7 + wph) * wamp or 0), kind, size, c, nil, nil, a)
        cx = cx + T.width(ch, kind, size) + track * size
    end
    T.noWave, T.waveAmpFix, T.wavePh = oNW, oFix, oPh
    T.noOutline = nt
    return size
end


-- Texto con onda: cada letra sube y baja un poco (1-2 px) con su propio desfase. Misma firma que T.text
-- (sin ajuste de línea: una sola línea). o = {amp = px, speed = rapidez, seed = fase}. Con el movimiento apagado
-- (o fuera del combate) es un T.text normal. Recorre el texto por caracteres UTF-8 (á, ñ...) sin la librería utf8.
local CHAR = "[%z\1-\127\194-\244][\128-\191]*"
function T.waveText(s, x, y, kind, size, c, w, align, a, o)
    local I = require("ui.idle")
    if not I.active then return T.text(s, x, y, kind, size, c, w, align, a) end
    s = Lang.tr(s)
    o = o or {}
    local f = rawFont(kind, size)
    local chars, ws, total = {}, {}, 0
    for ch in s:gmatch(CHAR) do
        chars[#chars + 1] = ch
        local cw = f:getWidth(ch)
        ws[#ws + 1] = cw; total = total + cw
    end
    local cx = x
    if w and align == "center" then cx = x + (w - total) / 2 elseif w and align == "right" then cx = x + w - total end
    local amp = (o.amp or 1.4) * I.k
    local t = I.app.t * (o.speed or 3)
    local ph = I.phase(o.seed or (x * .01 + y * .017))
    local onw = T.noWave; T.noWave = true     -- ya ondula por su cuenta: T.text no suma otra onda
    for i, ch in ipairs(chars) do
        if ch ~= " " then T.text(ch, cx, y + math.sin(t - i * .7 + ph) * amp, kind, size, c, nil, nil, a) end
        cx = cx + ws[i]
    end
    T.noWave = onw
    return f
end

-- Cuadradito suave (cajas del HUD: artefactos...): borde de línea redondeada y relleno sin escalones de píxel.
function T.srect(x, y, w, h, r, c, a, mode)
    T.color(c, a)
    g.rectangle(mode or "fill", x, y, w, h, r, r, 16)
end
-- Caja de hueco centrada en (cx, cy); devuelve x, y, lado del interior (para dibujar dentro a resolución completa).
function T.smoothBox(cx, cy, size, fill, border, a)
    local x, y = cx - size / 2, cy - size / 2
    T.srect(x - 1.5, y - 1.5, size + 3, size + 3, 9, {.03, .02, .05}, .92 * (a or 1))
    T.srect(x, y, size, size, 7, fill, a)
    g.setLineWidth(2); T.srect(x + 1, y + 1, size - 2, size - 2, 6, border, a, "line"); g.setLineWidth(1)
    return x + 3, y + 3, size - 6
end

-- Filete fino con un rombo en el centro.
function T.rule(x, y, w, c, a)
    T.color(c, a or .9)
    g.rectangle("fill", x, y, w / 2 - 6, 1)
    g.rectangle("fill", x + w / 2 + 6, y, w / 2 - 6, 1)
    g.polygon("fill", x + w / 2, y - 3.5, x + w / 2 + 3.5, y + .5, x + w / 2, y + 4.5, x + w / 2 - 3.5, y + .5)
end

function T.lines(s, kind, size, w)
    s = Lang.tr(s)
    local _, lines = T.font(kind, size):getWrap(s, w)
    return #lines, T.font(kind, size):getHeight()
end

-- Rellena toda la ventana (también los márgenes en pantallas 16:10).
function T.fill(c, a)
    T.color(c, a)
    g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0)
end
T.X0, T.Y0, T.X1, T.Y1 = 0, 0, 1280, 720

function T.inside(x, y, w, h, mx, my)
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end

-- Rectángulo con esquinas escalonadas (estilo píxel).
function T.rrect(x, y, w, h, r, c, a, mode)
    T.color(c, a)
    r = r or 0
    if r <= 0 or w < 8 or h < 8 then
        g.rectangle(mode or "fill", x, y, w, h)
        return
    end
    local s = math.max(2, math.min(math.floor(r / 3 + .5), 5, math.floor(w / 6), math.floor(h / 6)))
    if (mode or "fill") == "fill" then
        g.rectangle("fill", x, y + 2*s, w, h - 4*s)
        g.rectangle("fill", x + s, y + s, w - 2*s, s)
        g.rectangle("fill", x + s, y + h - 2*s, w - 2*s, s)
        g.rectangle("fill", x + 2*s, y, w - 4*s, s)
        g.rectangle("fill", x + 2*s, y + h - s, w - 4*s, s)
    else
        g.polygon("line", x + 2*s, y, x + w - 2*s, y, x + w - 2*s, y + s, x + w - s, y + s, x + w - s, y + 2*s,
            x + w, y + 2*s, x + w, y + h - 2*s, x + w - s, y + h - 2*s, x + w - s, y + h - s, x + w - 2*s, y + h - s,
            x + w - 2*s, y + h, x + 2*s, y + h, x + 2*s, y + h - s, x + s, y + h - s, x + s, y + h - 2*s,
            x, y + h - 2*s, x, y + 2*s, x + s, y + 2*s, x + s, y + s, x + 2*s, y + s)
    end
end

-- Imágenes de apoyo generadas al cargar (degradado vertical y brillo radial).
function T.load()
    local glow = love.image.newImageData(64, 64)
    glow:mapPixel(function(x, y)
        -- el borde de la imagen llega a 0 (radio = mitad del lado menos medio píxel): sin cortes cuadrados al ampliarlo
        local dx, dy = (x - 31.5) / 31.5, (y - 31.5) / 31.5
        local d = math.sqrt(dx*dx + dy*dy)
        local v = math.max(0, 1 - d)
        return 1, 1, 1, v * v
    end)
    T.glowImg = g.newImage(glow)
    -- el filtro por defecto de LÖVE amplía con «nearest»: el brillo se veía a bloques y recortado en cuadrado
    T.glowImg:setFilter("linear", "linear")
    T.glowImg:setWrap("clamp", "clamp")
    local grad = love.image.newImageData(1, 64)
    grad:mapPixel(function(x, y) return 1, 1, 1, 1 - y / 63 end)
    T.gradImg = g.newImage(grad)
    T.gradImg:setFilter("linear", "linear")
    local dot = love.image.newImageData(16, 16)
    dot:mapPixel(function(x, y)
        local dx, dy = (x - 7.5) / 7.5, (y - 7.5) / 7.5
        local v = math.max(0, 1 - math.sqrt(dx*dx + dy*dy))
        return 1, 1, 1, v ^ 1.5
    end)
    T.dotImg = g.newImage(dot)
    T.dotImg:setFilter("linear", "linear")
end

-- Brillo aditivo.
function T.glow(x, y, r, c, a)
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    T.color(c, a)
    g.draw(T.glowImg, x, y, 0, r / 32, r / 32, 32, 32)
    g.setBlendMode(mode)
end

-- Sombra suave y redonda (mismo desplazamiento abajo-derecha que la de las cartas): reutiliza el degradado radial T.glowImg en negro.
function T.softShadow(x, y, r, a)
    g.setColor(0, 0, 0, (a or .5) * T.gAlpha)
    local rr = r * 1.18
    g.draw(T.glowImg, x + r * .14, y + r * .24, 0, rr / 32, rr / 32, 32, 32)
end

-- Degradado vertical: de c1 (arriba) a transparente, sobre un color base.
function T.vgrad(x, y, w, h, c, a, flip)
    T.color(c, a)
    if flip then g.draw(T.gradImg, x, y + h, 0, w, -h / 64)
    else g.draw(T.gradImg, x, y, 0, w, h / 64) end
end

-- Panel plano: marco panel_a en 9 trozos + interior de colores del fondo (ui/ventana.lua). Las cajas demasiado pequeñas, o sin
-- aplicación (pruebas sueltas), usan el dibujo antiguo.
function T.panel(x, y, w, h, opts)
    opts = opts or {}
    local okV, V = pcall(require, "ui.ventana")
    if okV and not opts.legacy then
        local fl = opts.fill
        -- el color de relleno antiguo solo dice «más claro» (cursor encima / elegido): se traduce en brillo del interior
        local boost = 0
        if fl and (fl[1] + fl[2] + fl[3]) > .42 then boost = .22 end
        local hl = opts.border == T.gold or opts.hl
        if hl then boost = boost + .2 end
        local okF, drawn = pcall(V.flat, nil, x, y, w, h, {alpha = opts.alpha, boost = boost, hl = hl, dark = opts.dark, calm = opts.calm})
        if okF and drawn then return end
    end
    local r = opts.r or 12
    local a = opts.alpha or .96
    T.rrect(x, y + 6, w, h, r, {.02,.01,.04}, .55 * a)
    T.rrect(x - 2, y - 2, w + 4, h + 4, r, opts.border or {.30,.24,.38}, a)
    T.rrect(x, y, w, h, r, opts.fill or T.panelFill, a)
    T.color({1,1,1}, .05 * a)
    g.rectangle("fill", x + 6, y + 3, w - 12, 3)
    if opts.gold then
        g.setLineWidth(2)
        T.rrect(x + 5, y + 5, w - 10, h - 10, math.max(4, r - 4), T.gold, .25 * a, "line")
        g.setLineWidth(1)
    end
end

-- Estrella de cuatro puntas (adorno).
function T.star(x, y, r, c, a)
    T.color(c, a)
    g.polygon("fill", x, y - r, x + r*.22, y - r*.22, x + r, y, x + r*.22, y + r*.22,
        x, y + r, x - r*.22, y + r*.22, x - r, y, x - r*.22, y - r*.22)
end

function T.divider(x, y, w, c, a)
    c = c or T.gold
    T.color(c, (a or 1) * .45)
    g.setLineWidth(1)
    g.line(x, y, x + w/2 - 10, y)
    g.line(x + w/2 + 10, y, x + w, y)
    T.star(x + w/2, y, 5, c, a)
end

-- Botones (modo inmediato). Registra la zona en app.hits.
local hover = {}
local palettes = {
    normal = {base={.36,.20,.62}, light={.52,.34,.84}, dark={.19,.09,.36}},
    gold   = {base={.90,.36,.16}, light={1.0,.52,.25}, dark={.52,.16,.06}},
    green  = {base={.36,.20,.62}, light={.52,.34,.84}, dark={.19,.09,.36}},   -- (todo botón es violeta salvo el rojo y el dorado)
    danger = {base={.78,.18,.22}, light={.92,.30,.32}, dark={.40,.07,.10}},
    ghost  = {base={.17,.13,.24}, light={.26,.20,.36}, dark={.07,.05,.11}},
}
local function buttonBody(app, id, label, x, y, w, h, fn, opts)
    opts = opts or {}
    local enabled = fn ~= nil and not opts.disabled
    if opts.disabled then require("ui.cursor").noHit(app, x, y, w, h) end   -- cursor «prohibido» encima
    local over = enabled and T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover
    local hv = hover[id] or 0
    hv = hv + ((over and 1 or 0) - hv) * math.min(1, app.dt * 16)
    hover[id] = hv
    local pal = palettes[opts.style or "normal"] or palettes.normal
    local pressed = over and love.mouse.isDown(1)
    local depth = 5
    local lift = pressed and depth - 1 or (hv > .5 and -1 or 0)
    local r = opts.r or 9
    local base = enabled and T.mix(pal.base, pal.light, hv) or {.20,.18,.24}
    local dark = enabled and pal.dark or {.10,.09,.12}
    local txt = enabled and {1,.98,.94} or {.50,.46,.54}
    if opts.selected and enabled then base = T.mix(base, {1,1,1}, .12) end
    if opts.pulse and enabled then
        local p = (math.sin(app.t * 5) * .5 + .5)
        T.rrect(x - 4, y - 4 + lift, w + 8, h + 8, r + 2, pal.light, .25 + .35 * p)
    end
    -- sombra dura y canto
    T.rrect(x, y + depth + 2, w, h - 2, r, {0,0,0}, .45)
    T.rrect(x, y + depth, w, h - depth + 1, r, dark)
    local yy = y + lift
    local fh = h - depth + 1
    T.rrect(x, yy, w, fh, r, base)
    if enabled then
        -- degradado: claro arriba, oscuro abajo
        T.vgrad(x + 3, yy + 2, w - 6, fh * .55, pal.light, .55)
        T.vgrad(x + 3, yy + fh * .45, w - 6, fh * .55 - 2, pal.dark, .55, true)
        -- destello que recorre el botón
        local period = 3.2
        local ph = ((app.t + (x * .003 + y * .002)) % period) / period
        local speedUp = hv > .5 and 1 or 0
        local cx = x - 60 + (w + 120) * (hv > .5 and ((app.t * 1.6) % 1) or ph)
        local mode = g.getBlendMode()
        g.setBlendMode("add")
        for i = -6, 6 do
            local bx = cx + i * 4
            local x0, x1 = math.max(x + 4, bx), math.min(x + w - 4, bx + 4)
            if x1 > x0 then
                local k = 1 - math.abs(i) / 7
                T.color({1, .95, .85}, (.10 + .10 * speedUp) * k)
                g.rectangle("fill", x0, yy + 3, x1 - x0, fh - 6)
            end
        end
        g.setBlendMode(mode)
    end
    -- brillo superior en píxeles
    T.color({1,1,1}, enabled and .22 or .05)
    g.rectangle("fill", x + 6, yy + 3, w - 12, 2)
    if opts.selected then
        g.setLineWidth(2)
        T.rrect(x - 3, yy - 3, w + 6, h - depth + 7, r + 1, T.gold, 1, "line")
        g.setLineWidth(1)
    end
    local size = opts.size or (h < 34 and 15 or h < 46 and 18 or 21)
    local kind = opts.font or "ui"
    local f = T.font(kind, size)
    local ty = yy + (h - depth - f:getHeight()) / 2 + 1
    if opts.icon then
        local tw = label ~= "" and f:getWidth(label) or 0
        local iw = size * 1.05
        local total = tw + iw + (label ~= "" and 8 or 0)
        local sx = x + (w - total) / 2
        T.icon(opts.icon, sx + iw/2 + 1, yy + (h - depth) / 2 + 2, size * .52, {0,0,0}, .35)
        T.icon(opts.icon, sx + iw/2, yy + (h - depth) / 2 + 1, size * .52, opts.iconColor or txt)
        if label ~= "" then T.shadowText(label, sx + iw + 8, ty, kind, size, txt) end
    else
        T.shadowText(label, x + 6, ty, kind, size, txt, w - 12, "center")
    end
    -- contenido propio del que llama (iconos, cifras...): se dibuja con el mismo
    -- desplazamiento que la cara del botón para que se hunda y suba con él
    if opts.content then
        g.push(); g.translate(0, lift)
        opts.content(x, y, w, h, txt, hv)
        g.pop()
    end
    T.buttonLift = lift
    if enabled then
        app.hits[#app.hits+1] = {x=x, y=y, w=w, h=h, fn=fn, id=id}
    end
    return over, lift
end

-- En el combate (ui/idle.lua activo) cada botón late con un pulso suave y propio; los hits siguen donde estaban.
-- Todos los botones del juego llevan la piel del menú (Z.button, ui/sello.lua), violeta por defecto: style "danger" = rojo;
-- los que llevan `selected` (pestañas y selectores) usan T.choice: violeta apagado / dorado el elegido.
function T.button(app, id, label, x, y, w, h, fn, opts)
    opts = opts or {}
    local Z = require("ui.sello")
    if Z.intro or opts.legacy or not app.data then return T.buttonLegacy(app, id, label, x, y, w, h, fn, opts) end
    -- selectores y pestañas (`selected` dado): violeta apagado; el elegido, dorado y más brillante (T.choice)
    if opts.selected ~= nil and not opts.kind and not opts.recolor and opts.style ~= "danger" then
        return T.choice(app, id, label, x, y, w, h, fn, opts)
    end
    local zo = {kind = opts.kind or (h >= 100 and "grande" or (h > 62 and "normal" or "peq")), size = opts.size, icon = opts.icon,
        iconColor = opts.iconColor, font = opts.font, disabled = opts.disabled, selected = opts.selected, content = opts.content,
        tint = opts.tint, pulse = opts.pulse or (opts.style == "gold" and fn ~= nil and not opts.disabled),
        gems = opts.gems}   -- («Terminar turno» pide sus gemas en batalla: antes se perdía aquí)
    if opts.recolor ~= nil then zo.recolor = opts.recolor
    elseif opts.style == "danger" then zo.recolor = Z.HUE.red
    elseif opts.style == "orange" then zo.recolor = Z.HUE.gold end
    local over, lift = Z.button(app, id, label, x, y, w, h, fn, zo)
    T.buttonLift = lift
    return over, lift
end

-- Selector / pestaña con la piel del menú: el elegido (opts.selected) es dorado, más brillante y con pulso; los demás, violeta apagado.
-- opts: selected, kind ("peq" por defecto), size, icon, iconColor, font, disabled, content.
function T.choice(app, id, label, x, y, w, h, fn, opts)
    opts = opts or {}
    local Z = require("ui.sello")
    local sel = opts.selected == true
    local zo = {kind = opts.kind or (h >= 100 and "grande" or (h > 62 and "normal" or "peq")), size = opts.size, icon = opts.icon,
        iconColor = opts.iconColor, font = opts.font, disabled = opts.disabled, selected = sel, content = opts.content,
        pulse = sel and fn ~= nil and not opts.disabled,
        recolor = sel and Z.HUE.gold or Z.HUE.violet,
        tint = (not sel) and {.74, .70, .84} or nil}
    local over, lift = Z.button(app, id, label, x, y, w, h, fn, zo)
    T.buttonLift = lift
    return over, lift
end

function T.buttonLegacy(app, id, label, x, y, w, h, fn, opts)
    local I = require("ui.idle")
    local ob = T.waveBtn
    T.waveBtn = .4   -- etiquetas de botón: onda mínima
    if not I.active or (opts and opts.noIdle) then
        local ok, a, b = pcall(buttonBody, app, id, label, x, y, w, h, fn, opts)
        T.waveBtn = ob
        if not ok then error(a, 0) end
        return a, b
    end
    local key = "btn:" .. tostring(id)
    I.pulse(key, x + w / 2, y + h / 2, .014, 3 + I.phase(key) % 2)
    local ok, a, b = pcall(buttonBody, app, id, label, x, y, w, h, fn, opts)
    T.waveBtn = ob
    love.graphics.pop()
    if not ok then error(a, 0) end
    return a, b
end

-- Zona clicable sin dibujo.
function T.hit(app, x, y, w, h, fn, id)
    app.hits[#app.hits+1] = {x=x, y=y, w=w, h=h, fn=fn, id=id}
    return T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover
end

-- «Haz clic en cualquier sitio para …»: zona de clic de toda la pantalla (regístrala ANTES que los botones, para que estos
-- manden) y el texto translúcido que respira abajo. what = «volver al menú», etc. y = alto del texto (por defecto, abajo).
function T.tapAnywhere(app, what, fn, y, a)
    if fn then T.hit(app, T.X0 or 0, T.Y0 or 0, (T.X1 or T.W) - (T.X0 or 0), (T.Y1 or T.H) - (T.Y0 or 0), fn, "tap_anywhere") end
    local txt = (app.mobile and "Toca en cualquier sitio para " or "Haz clic en cualquier sitio para ") .. what
    local k = .45 + .25 * math.sin((app.t or 0) * 2.4)
    T.text(txt, 0, y or (T.H - 44), "ui", 17, T.paper, T.W, "center", k * (a or 1))
end

-- Iconos -----------------------------------------------------------------
local function circle(mode, x, y, r) g.circle(mode, x, y, r, math.max(12, math.floor(r * 1.4))) end

local suitFiles = {"ascuas", "marea", "zarza", "eclipse"}
function T.suitIcon(s, x, y, r, c, a)
    local img = T.image("art/iconos/palo_" .. suitFiles[s] .. ".png")
    if img then T.drawFit(img, x, y, r * 1.15, a); return end
    T.color(c or {1,1,1}, a)
    if s == 1 then -- llama
        g.polygon("fill", x, y - r, x + r*.38, y - r*.38, x + r*.72, y + r*.05, x + r*.66, y + r*.52,
            x + r*.35, y + r*.88, x, y + r, x - r*.35, y + r*.88, x - r*.66, y + r*.52, x - r*.70, y + r*.02,
            x - r*.40, y - r*.30, x - r*.22, y + r*.05, x - r*.05, y - r*.45)
        T.color({1,1,1}, (a or 1) * .55)
        g.polygon("fill", x, y + r*.05, x + r*.28, y + r*.45, x + r*.2, y + r*.78, x, y + r*.86,
            x - r*.2, y + r*.78, x - r*.28, y + r*.45)
    elseif s == 2 then -- gota
        g.polygon("fill", x, y - r, x + r*.42, y - r*.32, x + r*.66, y + r*.18, x + r*.62, y + r*.55,
            x + r*.38, y + r*.86, x, y + r, x - r*.38, y + r*.86, x - r*.62, y + r*.55, x - r*.66, y + r*.18,
            x - r*.42, y - r*.32)
        T.color({1,1,1}, (a or 1) * .5)
        circle("fill", x - r*.22, y + r*.32, r*.16)
    elseif s == 3 then -- hoja
        g.polygon("fill", x, y - r, x + r*.45, y - r*.6, x + r*.68, y - r*.05, x + r*.55, y + r*.45,
            x + r*.2, y + r*.78, x, y + r*.82, x - r*.2, y + r*.78, x - r*.55, y + r*.45, x - r*.68, y - r*.05,
            x - r*.45, y - r*.6)
        T.color({0,0,0}, (a or 1) * .35)
        g.setLineWidth(math.max(1, r * .12))
        g.line(x, y - r*.7, x, y + r)
        g.setLineWidth(1)
    else -- luna
        circle("fill", x, y, r * .86)
        T.color({0,0,0}, (a or 1) * .55)
        circle("fill", x + r*.38, y - r*.24, r * .68)
    end
end

-- Versión en pixel art de una imagen (reducida a res x res, con transparencia y filtro nítido).
local pixImgs = {}
-- Imagen grande (ilustraciones de eventos, fondos) recortada para cubrir un hueco de
-- gw x gh "píxeles gordos", promediando cada celda: pixel art limpio y uniforme en vez
-- del escalado irregular de una imagen grande reducida con «nearest».
local coverImgs = {}
function T.pixelCover(path, gw, gh)
    local key = path .. "#" .. gw .. "x" .. gh
    local img = coverImgs[key]
    if img ~= nil then return img or nil end
    coverImgs[key] = false
    if not love.filesystem.getInfo(path) then return nil end
    local ok, src = pcall(love.image.newImageData, path)
    if not ok or not src then return nil end
    local sw, sh = src:getDimensions()
    local sc = math.max(gw / sw, gh / sh)
    local cw, ch = gw / sc, gh / sc
    local ox, oy = (sw - cw) / 2, (sh - ch) / 2
    local stepX, stepY = cw / gw, ch / gh
    local out = love.image.newImageData(gw, gh)
    local S = 3
    for j = 0, gh - 1 do
        for i = 0, gw - 1 do
            local r, gg, b, n = 0, 0, 0, 0
            for v = 0, S - 1 do
                local sy = math.min(sh - 1, math.floor(oy + (j + (v + .5) / S) * stepY))
                for u = 0, S - 1 do
                    local sx = math.min(sw - 1, math.floor(ox + (i + (u + .5) / S) * stepX))
                    local r2, g2, b2 = src:getPixel(sx, sy)
                    r, gg, b, n = r + r2, gg + g2, b + b2, n + 1
                end
            end
            out:setPixel(i, j, r / n, gg / n, b / n, 1)
        end
    end
    local ok2, im = pcall(g.newImage, out)
    if ok2 then im:setFilter("nearest", "nearest"); coverImgs[key] = im; return im end
    return nil
end
function T.pixelImage(path, res)
    local key = path .. "#" .. res
    local img = pixImgs[key]
    if img == nil then
        img = false
        if love.filesystem.getInfo(path) then
            local ok, src = pcall(love.image.newImageData, path)
            if ok and src then
                local sw, sh = src:getDimensions()
                local side = math.max(sw, sh)
                local out = love.image.newImageData(res, res)
                local step = side / res
                local ox, oy = (sw - side) / 2, (sh - side) / 2
                for j = 0, res - 1 do
                    for i = 0, res - 1 do
                        local r, gg, b, a, n = 0, 0, 0, 0, 0
                        for _, d in ipairs({{.25,.25}, {.75,.25}, {.25,.75}, {.75,.75}}) do
                            local sx = math.floor(ox + (i + d[1]) * step)
                            local sy = math.floor(oy + (j + d[2]) * step)
                            if sx >= 0 and sy >= 0 and sx < sw and sy < sh then
                                local r2, g2, b2, a2 = src:getPixel(sx, sy)
                                r, gg, b, a = r + r2 * a2, gg + g2 * a2, b + b2 * a2, a + a2
                            end
                            n = n + 1
                        end
                        if a > 0 then out:setPixel(i, j, r / a, gg / a, b / a, (a / n) > .45 and 1 or 0)
                        else out:setPixel(i, j, 0, 0, 0, 0) end
                    end
                end
                local ok2, im = pcall(g.newImage, out)
                if ok2 then im:setFilter("nearest", "nearest"); img = im end
            end
        end
        pixImgs[key] = img
    end
    return img
end

-- El maná es morado: el icono de la gema (que es azul) se pinta girando su tono con un shader,
-- sin imagen nueva.
local HUE_SRC = [[
extern number shift;
vec3 rgb2hsv(vec3 c) {
    vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
    vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
    vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-10;
    return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}
vec3 hsv2rgb(vec3 c) {
    vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
    vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}
vec4 effect(vec4 col, Image tex, vec2 tc, vec2 sc) {
    vec4 t = Texel(tex, tc);
    vec3 h = rgb2hsv(t.rgb);
    h.x = fract(h.x + shift);
    return vec4(hsv2rgb(h), t.a) * col;
}
]]
local hueShader
local HUE = {mana = .2}
-- Pinta en morado lo que se dibuje entre manaBegin y manaEnd (gema del coste de las cartas, etc.).
function T.manaBegin()
    if T.gGray then return nil end
    if hueShader == nil then local ok, sh = pcall(g.newShader, HUE_SRC); hueShader = ok and sh or false end
    if not hueShader then return nil end
    local prev = g.getShader()
    pcall(hueShader.send, hueShader, "shift", HUE.mana)
    g.setShader(hueShader)
    return {prev}
end
function T.manaEnd(tok) if tok then g.setShader(tok[1]) end end
local iconBody
-- Cada icono tiene su propio movimiento pequeño (solo en el combate): el maná titila, el corazón late,
-- el resto se balancea un poco; desfasados por posición.
local ICON_ANIM = {mana = "twinkle", heart = "beat", deck = "tilt", shield = "tilt", sword = "tilt", skull = "tilt"}
function T.icon(name, x, y, r, c, a)
    local I = require("ui.idle")
    if I.active and not g.getCanvas() and name ~= "gear" then
        local key = name .. math.floor(x) .. "_" .. math.floor(y)
        local kind = ICON_ANIM[name]
        local t, ph = I.app.t, I.phase(key)
        local k, rot = 1, 0
        if kind == "twinkle" then
            local tw = I.twinkle(key, 1)
            k = 1 + (tw - .5) * .16 * I.k
            a = (a or 1) * (.82 + .18 * tw)
            rot = math.sin(t * .9 + ph) * .05 * I.k
        elseif kind == "beat" then
            local b = math.max(0, math.sin(t * 3.1 + ph)); k = 1 + b * b * .08 * I.k
        elseif kind == "tilt" then
            rot = math.sin(t * 1.1 + ph) * .07 * I.k
        else
            rot = math.sin(t * .8 + ph) * .035 * I.k
            k = 1 + math.sin(t * 1.3 + ph * 1.4) * .02 * I.k
        end
        g.push(); g.translate(x, y); g.rotate(rot); g.scale(k, k); g.translate(-x, -y)
        local ok, err = pcall(iconBody, name, x, y, r, c, a)
        g.pop()
        if not ok then error(err, 0) end
        return
    end
    return iconBody(name, x, y, r, c, a)
end
iconBody = function(name, x, y, r, c, a)
    local img = T.pixelImage("art/iconos/" .. name .. ".png", 24) or T.image("art/iconos/" .. name .. ".png")
    if img and HUE[name] and not T.gGray and not (c and c[1] == 0 and c[2] == 0 and c[3] == 0) then   -- en gris no se tiñe
        if hueShader == nil then local ok, sh = pcall(g.newShader, HUE_SRC); hueShader = ok and sh or false end
        if hueShader then
            local prev = g.getShader()
            pcall(hueShader.send, hueShader, "shift", HUE[name])
            g.setShader(hueShader)
            T.drawFit(img, x, y, r * 1.1, a)
            g.setShader(prev)
            return
        end
    end
    if img and not (c and c[1] == 0 and c[2] == 0 and c[3] == 0) then T.drawFit(img, x, y, r * 1.1, a); return end
    if img then return end
    c = c or T.paper
    T.color(c, a)
    if name == "sword" then
        g.polygon("fill", x - r*.12, y + r*.35, x - r*.12, y - r*.75, x, y - r, x + r*.12, y - r*.75, x + r*.12, y + r*.35)
        g.rectangle("fill", x - r*.5, y + r*.32, r, r*.18)
        g.rectangle("fill", x - r*.1, y + r*.5, r*.2, r*.38)
        circle("fill", x, y + r*.95, r*.14)
    elseif name == "heart" then
        circle("fill", x - r*.42, y - r*.25, r*.48)
        circle("fill", x + r*.42, y - r*.25, r*.48)
        g.polygon("fill", x - r*.88, y - r*.12, x + r*.88, y - r*.12, x, y + r*.9)
    elseif name == "shield" then
        g.polygon("fill", x - r*.8, y - r*.7, x, y - r, x + r*.8, y - r*.7, x + r*.75, y + r*.1,
            x + r*.4, y + r*.65, x, y + r, x - r*.4, y + r*.65, x - r*.75, y + r*.1)
        T.color({1,1,1}, (a or 1) * .25)
        g.polygon("fill", x, y - r*.8, x + r*.6, y - r*.55, x + r*.55, y + r*.05, x, y + r*.75)
    elseif name == "mana" then
        g.polygon("fill", x, y - r, x + r*.75, y - r*.15, x, y + r, x - r*.75, y - r*.15)
        T.color({1,1,1}, (a or 1) * .35)
        g.polygon("fill", x, y - r, x + r*.75, y - r*.15, x, y - r*.05, x - r*.75, y - r*.15)
    elseif name == "coin" or name == "chip" then
        circle("fill", x, y, r)
        T.color({0,0,0}, (a or 1) * .3)
        circle("line", x, y, r * .7)
        if name == "chip" then
            for i = 0, 5 do
                local an = i * math.pi / 3
                g.rectangle("fill", x + math.cos(an) * r * .78 - r*.1, y + math.sin(an) * r * .78 - r*.1, r*.2, r*.2)
            end
        else
            T.star(x, y, r * .45, {0,0,0}, (a or 1) * .35)
        end
    elseif name == "card" then
        g.rectangle("fill", x - r*.6, y - r*.85, r*1.2, r*1.7, r*.15, r*.15)
        T.color({0,0,0}, (a or 1) * .4)
        g.rectangle("line", x - r*.42, y - r*.65, r*.84, r*1.3, r*.1, r*.1)
    elseif name == "deck" then
        for i = 2, 0, -1 do
            T.color(c, (a or 1) * (1 - i * .25))
            g.rectangle("fill", x - r*.6 + i*r*.12, y - r*.85 - i*r*.12, r*1.2, r*1.7, r*.15, r*.15)
        end
    elseif name == "skull" then
        circle("fill", x, y - r*.15, r*.75)
        g.rectangle("fill", x - r*.45, y + r*.3, r*.9, r*.55, r*.1, r*.1)
        T.color({0,0,0}, (a or 1) * .75)
        circle("fill", x - r*.3, y - r*.1, r*.2)
        circle("fill", x + r*.3, y - r*.1, r*.2)
    elseif name == "crown" then
        g.polygon("fill", x - r, y + r*.6, x - r, y - r*.5, x - r*.5, y, x, y - r*.8, x + r*.5, y, x + r, y - r*.5, x + r, y + r*.6)
    elseif name == "swords" then
        g.push(); g.translate(x, y); g.rotate(.7); T.icon("sword", 0, 0, r, c, a); g.pop()
        g.push(); g.translate(x, y); g.rotate(-.7); T.icon("sword", 0, 0, r, c, a); g.pop()
    elseif name == "bag" then
        circle("fill", x, y + r*.2, r*.8)
        g.polygon("fill", x - r*.35, y - r*.5, x + r*.35, y - r*.5, x + r*.2, y - r*.2, x - r*.2, y - r*.2)
        g.polygon("fill", x - r*.5, y - r*.95, x + r*.5, y - r*.95, x + r*.3, y - r*.5, x - r*.3, y - r*.5)
    elseif name == "fire" then
        T.suitIcon(1, x, y - r*.1, r * .9, c, a)
        T.color(c, a)
        g.setLineWidth(math.max(1.5, r*.16))
        g.line(x - r*.8, y + r*.95, x + r*.8, y + r*.6)
        g.line(x - r*.8, y + r*.6, x + r*.8, y + r*.95)
        g.setLineWidth(1)
    elseif name == "question" then
        g.setLineWidth(math.max(2, r*.25))
        g.arc("line", "open", x, y - r*.35, r*.48, math.pi * 1.05, math.pi * 2.35, 12)
        g.line(x + r*.15, y + r*.05, x, y + r*.25, x, y + r*.42)
        g.setLineWidth(1)
        circle("fill", x, y + r*.8, r*.15)
    elseif name == "chest" then
        g.rectangle("fill", x - r*.9, y - r*.2, r*1.8, r*1.0, r*.1, r*.1)
        g.arc("fill", x, y - r*.2, r*.9, math.pi, math.pi * 2, 12)
        T.color({0,0,0}, (a or 1) * .45)
        g.rectangle("fill", x - r*.9, y - r*.25, r*1.8, r*.14)
        g.rectangle("fill", x - r*.14, y - r*.2, r*.28, r*.4)
    elseif name == "star" then
        T.star(x, y, r, c, a)
    elseif name == "x" then
        g.setLineWidth(math.max(2, r*.25))
        g.line(x - r*.6, y - r*.6, x + r*.6, y + r*.6)
        g.line(x - r*.6, y + r*.6, x + r*.6, y - r*.6)
        g.setLineWidth(1)
    elseif name == "back" then
        g.polygon("fill", x - r*.8, y, x + r*.1, y - r*.8, x + r*.1, y - r*.3, x + r*.8, y - r*.3, x + r*.8, y + r*.3, x + r*.1, y + r*.3, x + r*.1, y + r*.8)
    elseif name == "menu" then
        for i = -1, 1 do g.rectangle("fill", x - r*.8, y + i*r*.5 - r*.1, r*1.6, r*.2, r*.1, r*.1) end
    elseif name == "relic" then
        g.polygon("fill", x, y - r, x + r*.85, y - r*.2, x + r*.5, y + r*.9, x - r*.5, y + r*.9, x - r*.85, y - r*.2)
        T.color({1,1,1}, (a or 1) * .35)
        g.polygon("fill", x, y - r, x + r*.85, y - r*.2, x, y + r*.1, x - r*.85, y - r*.2)
    elseif name == "book" then
        g.polygon("fill", x - r, y - r*.7, x - r*.05, y - r*.5, x - r*.05, y + r*.8, x - r, y + r*.6)
        g.polygon("fill", x + r, y - r*.7, x + r*.05, y - r*.5, x + r*.05, y + r*.8, x + r, y + r*.6)
    elseif name == "gear" then
        circle("fill", x, y, r * .65)
        for i = 0, 7 do
            local an = i * math.pi / 4
            g.push(); g.translate(x + math.cos(an) * r * .7, y + math.sin(an) * r * .7); g.rotate(an)
            g.rectangle("fill", -r*.2, -r*.17, r*.4, r*.34); g.pop()
        end
        T.color({0,0,0}, (a or 1) * .6)
        circle("fill", x, y, r * .28)
    elseif name == "play" then
        g.polygon("fill", x - r*.5, y - r*.8, x + r*.8, y, x - r*.5, y + r*.8)
    elseif name == "swap" then
        g.setLineWidth(math.max(1.5, r*.18))
        g.arc("line", "open", x, y, r*.7, -math.pi*.9, -math.pi*.1, 10)
        g.arc("line", "open", x, y, r*.7, math.pi*.1, math.pi*.9, 10)
        g.setLineWidth(1)
        g.polygon("fill", x + r*.45, y - r*.55, x + r*.95, y - r*.35, x + r*.6, y + r*.05)
        g.polygon("fill", x - r*.45, y + r*.55, x - r*.95, y + r*.35, x - r*.6, y - r*.05)
    elseif name == "lock" then
        -- candado en pixel art (rejilla de 9x10)
        local rows = {
            "..OOOOO..",
            ".OHHHHHO.",
            ".OH...HO.",
            ".OH...HO.",
            "OOOOOOOOO",
            "OGGGGGGGO",
            "OGGGKGGGO",
            "OGGGKGGGO",
            "OSSSSSSSO",
            "OOOOOOOOO",
        }
        local P = math.max(1, math.floor(r * 2 / 10 + .5))
        local x0, y0 = math.floor(x - 4.5 * P), math.floor(y - 5 * P)
        local base = {c and c[1] or 1, c and c[2] or 1, c and c[3] or 1}
        local cols = {O={.06,.04,.08}, H=T.mix(base, {1,1,1}, .2), G={.86,.68,.30}, S={.62,.46,.18}, K={.10,.06,.04}}
        if base[1] == 0 and base[2] == 0 and base[3] == 0 then
            for k in pairs(cols) do cols[k] = {0,0,0} end   -- sombra del icono
        end
        for j, row in ipairs(rows) do
            for i = 1, #row do
                local ch = row:sub(i, i)
                if ch ~= "." then T.color(cols[ch], a); g.rectangle("fill", x0 + (i - 1) * P, y0 + (j - 1) * P, P, P) end
            end
        end
    elseif name == "mods" then
        -- pieza de puzle: cuerpo con dos clavijas (arriba y a la derecha)
        g.rectangle("fill", x - r*.72, y - r*.46, r*1.3, r*1.3, r*.12, r*.12)
        circle("fill", x - r*.07, y - r*.66, r*.3)
        circle("fill", x + r*.66, y + r*.19, r*.3)
        T.color({0,0,0}, (a or 1) * .3)
        g.rectangle("line", x - r*.5, y - r*.24, r*.86, r*.86, r*.08, r*.08)
    elseif name == "eye" then
        g.ellipse("fill", x, y, r, r*.55, 20)
        T.color({0,0,0}, (a or 1) * .7)
        circle("fill", x, y, r*.35)
    else
        circle("fill", x, y, r * .6)
    end
end

-- Icono de una reliquia, a partir de su número.
local relicShape = {"flame","drop","leaf","moon","dice","card","hourglass","thorns","lantern","cup","coin","feather","lens","banner","book","joker"}
-- Color y rareza de una reliquia por su id: las comunes brillan en dorado, las raras en azul y las legendarias en naranja.
local relicRarCache = {}
function T.relicRarity(id)
    local hit = relicRarCache[id]
    if hit then return hit end
    local ok, K = pcall(require, "data.content")
    local r = ok and K and K.relicById and K.relicById[id]
    hit = r and K.relicRar(r) or {key="common", name="Común", color=T.gold, order=1}
    relicRarCache[id] = hit
    return hit
end

-- opts (opcional): hover=true/false (por defecto se detecta con el ratón sobre el icono), idx=desfase, strong=realce fuerte,
-- still=true (quieta), lift=0..1 (entrada/salida), flash=0..1 (destello puntual)
function T.relicIcon(n, x, y, r, a, id, opts)
    a = a or 1
    opts = opts or {}
    local rar = id and T.relicRarity(id)
    local gcol = (rar and rar.key ~= "common") and rar.color or T.gold
    local gk = 1
    local still = opts.still or T.relicMotion == false
    local tt = love.timer and love.timer.getTime() or 0
    local ph = (opts.idx or (x * .013 + y * .007)) * 1.7
    local over = opts.hover
    if over == nil then
        local mx, my = T.relicMx, T.relicMy
        over = mx and (mx - x) ^ 2 + (my - y) ^ 2 <= (r * 1.15) ^ 2 or false
    end
    local breathe = still and .5 or .5 + .5 * math.sin(tt * 1.9 + ph)
    local oy = still and 0 or math.sin(tt * 1.5 + ph) * r * .09
    local hk = over and (opts.strong and 1.22 or 1.12) or 1
    -- halo de rareza que respira (siempre algo de brillo; más con el ratón encima)
    local hcol = (rar and rar.key ~= "common") and rar.color or T.gold
    T.glow(x, y + oy, r * (1.9 + .25 * breathe) * hk, hcol, (.07 + .09 * breathe + (over and .16 or 0) + (opts.flash or 0) * .4) * a)
    y = y + oy
    r = r * hk
    if rar and rar.key == "legendary" then
        gk = 1.5 + .25 * math.sin((love.timer and love.timer.getTime() or 0) * 2.4)
    elseif rar and rar.key == "rare" then
        gk = 1.25
    end
    local img = id and T.image("art/reliquias/" .. id .. ".png")
    if img then
        T.glow(x, y, r * 1.6 * gk, gcol, (rar and rar.key ~= "common" and .26 or .18) * a)
        T.drawFit(img, x, y, r * 1.15, a)
        return
    end
    if id and T.imageState("art/reliquias/" .. id .. ".png") then
        -- el archivo existe pero aún no ha cargado (se reintenta solo): nada de círculo de reserva, solo el halo
        T.glow(x, y, r * 1.6 * gk, gcol, (rar and rar.key ~= "common" and .26 or .18) * a)
        return
    end
    T.glow(x, y, r * 1.6 * gk, gcol, (rar and rar.key ~= "common" and .26 or .18) * a)
    T.color({.16,.11,.20}, a)
    circle("fill", x, y, r)
    T.color(gcol, .9 * a)
    g.setLineWidth(rar and rar.key == "legendary" and 2.4 or 1.5)
    circle("line", x, y, r)
    g.setLineWidth(1)
    local s = relicShape[n] or "card"
    local k = r * .58
    if s == "flame" then T.suitIcon(1, x, y, k, {1,.55,.35}, a)
    elseif s == "drop" then T.suitIcon(2, x, y, k, {.5,.85,1}, a)
    elseif s == "leaf" then T.suitIcon(3, x, y, k, {.55,.95,.5}, a)
    elseif s == "moon" then T.suitIcon(4, x, y, k, {.8,.65,1}, a)
    elseif s == "dice" then
        T.rrect(x - k*.8, y - k*.8, k*1.6, k*1.6, k*.3, T.paper, a)
        T.color(T.ink, a); circle("fill", x - k*.35, y - k*.35, k*.17); circle("fill", x + k*.35, y + k*.35, k*.17); circle("fill", x, y, k*.17)
    elseif s == "card" then T.icon("card", x, y, k, T.paper, a)
    elseif s == "hourglass" then
        T.color(T.gold, a)
        g.polygon("fill", x - k*.7, y - k, x + k*.7, y - k, x, y)
        g.polygon("fill", x - k*.7, y + k, x + k*.7, y + k, x, y)
    elseif s == "thorns" then
        T.color(T.green, a)
        for i = 0, 5 do
            local an = i * math.pi / 3
            g.polygon("fill", x + math.cos(an) * k, y + math.sin(an) * k, x + math.cos(an + .5) * k*.3, y + math.sin(an + .5) * k*.3, x + math.cos(an - .5) * k*.3, y + math.sin(an - .5) * k*.3)
        end
    elseif s == "lantern" then
        T.rrect(x - k*.5, y - k*.6, k, k*1.4, k*.2, T.gold, a)
        T.glow(x, y + k*.1, k*1.5, {1,.7,.3}, .6 * a)
    elseif s == "cup" then
        T.color(T.paper, a)
        g.arc("fill", x, y - k*.3, k*.75, 0, math.pi, 12)
        g.rectangle("fill", x - k*.12, y, k*.24, k*.7)
        g.rectangle("fill", x - k*.5, y + k*.65, k, k*.2)
    elseif s == "coin" then T.icon("coin", x, y, k*.9, T.gold, a)
    elseif s == "feather" then
        T.color({1,.6,.35}, a)
        g.polygon("fill", x + k*.7, y - k, x + k*.2, y + k*.1, x - k*.7, y + k, x - k*.2, y - k*.1)
    elseif s == "lens" then
        T.color(T.violet, a); circle("fill", x - k*.15, y - k*.15, k*.6)
        g.setLineWidth(k*.25); g.line(x + k*.25, y + k*.25, x + k*.8, y + k*.8); g.setLineWidth(1)
    elseif s == "banner" then
        T.color(T.red, a)
        g.polygon("fill", x - k*.5, y - k, x + k*.6, y - k, x + k*.6, y + k*.6, x + k*.05, y + k*.2, x - k*.5, y + k*.6)
    elseif s == "book" then T.icon("book", x, y, k, T.paper, a)
    elseif s == "joker" then
        T.color(T.violet, a); g.polygon("fill", x - k, y + k*.4, x - k*.6, y - k*.8, x, y + k*.1, x + k*.6, y - k*.8, x + k, y + k*.4)
        T.color(T.gold, a); circle("fill", x - k*.6, y - k*.8, k*.18); circle("fill", x + k*.6, y - k*.8, k*.18)
    end
end

-- Barra de vida con estela de daño reciente.
function T.bar(x, y, w, h, v, max, c, lag, a)
    a = a or 1
    T.rrect(x, y, w, h, h/2, {0,0,0}, .55 * a)
    local f = math.max(0, math.min(1, v / max))
    if lag and lag > v then
        local lf = math.max(0, math.min(1, lag / max))
        T.rrect(x, y, w * lf, h, h/2, {1,.85,.7}, .7 * a)
    end
    if f > 0 then
        T.rrect(x, y, math.max(h, w * f), h, h/2, c, a)
        T.vgrad(x, y, math.max(h, w * f), h * .6, {1,1,1}, .3 * a)
    end
    T.rrect(x + .5, y + .5, w - 1, h - 1, h/2, {1,1,1}, .14 * a, "line")
end

-- Tooltip: se dibuja al final del fotograma.
function T.tooltip(app, title, body, opts)
    app.tip = {title=title, body=body, opts=opts or {}}
end

function T.drawTooltip(app)
    local tip = app.tip
    if not tip then return end
    local oNW = T.noWave; T.noWave = true     -- tooltips: texto de lectura, sin onda
    local ok, err = pcall(T.drawTooltipBody, app, tip)
    T.noWave = oNW
    if not ok then error(err, 0) end
end
function T.drawTooltipBody(app, tip)
    local w = tip.opts.w or 290
    local V = require("ui.ventana")
    local hasTitle = tip.title and tip.title ~= ""
    local hasTag = tip.opts.tag and tip.opts.tag ~= ""
    local hasBody = tip.body and tip.body ~= ""
    -- el margen interior depende de la escala del marco, que depende de la altura: se mide con el margen estable (V.fitBox)
    local function measure(pad)
        local tw = w - pad * 2
        local th, nt, tlh = 0, 0, 0
        if hasTitle then
            nt, tlh = T.lines(tip.title, "ui", 17, tw)
            th = nt * tlh + 8
        end
        local tagH = hasTag and 18 or 0
        local nb, lh = 0, 0
        if hasBody then nb, lh = T.lines(tip.body, "body", 15, tw) end
        return th, tagH, nb, lh, th + tagH + nb * lh
    end
    local _, pad = V.fitBox(w, 60)
    local th, tagH, nb, lh, content = measure(pad)
    local h
    h, pad = V.fitBox(w, content)
    th, tagH, nb, lh, content = measure(pad)
    h, pad = V.fitBox(w, content)
    local x = (tip.opts.x or app.mx + 18)
    local y = (tip.opts.y or app.my + 14)
    if x + w > T.W - 8 then x = (tip.opts.x and T.W - w - 8) or app.mx - w - 14 end
    if y + h > T.H - 8 then y = T.H - h - 8 end
    x = math.max(8, x); y = math.max(8, y)
    T.panel(x, y, w, h, {r=8, fill={.07,.05,.10}, border=T.goldDk, alpha=.97})
    local tw = w - pad * 2
    if th > 0 then T.text(tip.title, x + pad, y + pad - 2, "ui", 17, tip.opts.color or T.gold, tw) end
    if tagH > 0 then T.text(tip.opts.tag, x + pad, y + pad + th - 4, "ui", 13, tip.opts.tagColor or T.muted, tw) end
    if nb > 0 then
        -- opts.rich: las palabras clave del texto salen en negrita (ayudas de cartas)
        (tip.opts.rich and T.rich or T.text)(tip.body, x + pad, y + pad + th + tagH, "body", 15, T.paper, tw)
    end
end

-- Ayuda emergente de una reliquia: nombre, rareza (con su color) y texto.
function T.relicTip(app, r)
    local rar = T.relicRarity(r.id)
    T.tooltip(app, r.name, r.text, {color=rar.color, tag=rar.name, tagColor=rar.color})
end

-- Imagen «pixelada» de otra (mismas medidas, bloques de `cell` px tomados del centro de cada bloque; filtro nearest).
-- Para el logotipo, que tiene que verse algo más pixel art. Se hace una vez al cargar.
function T.pixelated(path, cell)
    local ok, src = pcall(love.image.newImageData, path)
    if not ok or not src then return nil end
    local w, h = src:getDimensions()
    local c = math.max(1, math.floor(cell))
    local out = love.image.newImageData(w, h)
    out:mapPixel(function(x, y)
        local sx = math.min(w - 1, math.floor(x / c) * c + math.floor(c / 2))
        local sy = math.min(h - 1, math.floor(y / c) * c + math.floor(c / 2))
        return src:getPixel(sx, sy)
    end)
    local ok2, img = pcall(love.graphics.newImage, out)
    if not ok2 then return nil end
    img:setFilter("nearest", "nearest")
    return img
end

return T
