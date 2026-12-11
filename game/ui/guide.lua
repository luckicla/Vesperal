-- Milo, el guía del juego (femboy coqueto) con bocadillos de UNA línea que señala y enfoca lo que hay que tocar.
-- Usa art/ui/guia.png y art/ui/guia_habla.png si existen; si no, el retrato de la carta «El Loco» (que es otra cosa).
-- Solo hay dos imágenes (callada y hablando): el humor (feliz al acertar, impaciente si tarda) se hace con movimiento,
-- destellos y un cartelito, sin caras nuevas.
--
-- Gd.say(app, lines, opts)
--   lines: lista de frases. Cada una puede ser un texto o una tabla:
--     {text = "...",
--      focus = {x,y,w,h} o function() -> {x,y,w,h} | nil   foco: se oscurece el resto y se enmarca en dorado
--                                                           (una función se evalúa en cada fotograma: sigue al botón)
--      arrow = true | "down" | "up" | "right"               flecha que señala el foco (rebota)
--      wait = function() -> bool                            paso que espera a que el jugador lo haga: mientras tanto
--                                                           los clics y teclas llegan a la escena; al cumplirse, sigue
--      tap = true | "swallow"                               paso que sigue cuando el jugador TOCA el foco (con "swallow" el
--                                                           clic no llega a la escena: sirve para explicar un botón sin pulsarlo)
--      (con wait o tap y foco, los clics fuera del foco se ignoran: Jester no avanza hasta que lo toques)
--      next = true                                          (con wait) botón «Siguiente» para saltarse ese paso
--      nudge = "frase"                                      lo que dice si el jugador tarda (por defecto, una de las de NUDGES)
--      onShow = function()                                  se llama al mostrar la frase
--      at = "top" | "bottom" | {x, y}                       dónde va Jester (por defecto abajo, a su lado)
--      side = "left" | "right", bw = ancho del bocadillo}
--   opts: {focus, side, done = fn, skip = fn (con ella sale el botón «Saltar»), bw, at}
--
-- Gd.tip(app, id, linea, opts)   una frase suelta que sale UNA sola vez por cuenta (ajustes: options["tip_"..id]) la primera
--                                vez que aparece algo nuevo. false si ya se vio o hay otra guía/ventana.
-- Gd.resetTips(app)              «Volver a ver el tutorial»: las vuelve a activar todas.
local T = require("ui.theme")
local V = require("ui.cardview")
local Lang = require("idioma")
local g = love.graphics
local Gd = {}

local CPS = 55 -- letras por segundo
local IMPATIENT = 8     -- segundos esperando al jugador antes de impacientarse
local HAPPY = 1.1       -- segundos de alegría tras un acierto
Gd.NAME = "Milo"

local NUDGES = {"¿Hola? Aquí, cielo :l", "Te espero, ¿eh? :3", "Que no muerdo... mucho ;3"}
local PRAISES = {"¡Eso es! c:", "¡Así, así! :3", "Mmm, qué bien :P"}

function Gd.say(app, lines, opts)
    opts = opts or {}
    app.guide = {lines=lines, i=1, t0=app.t, opts=opts, last=0}
    Gd._shown(app)
end

function Gd.active(app) return app.guide ~= nil end

function Gd.tipSeen(app, id)
    local o = app.data and app.data.options
    return o ~= nil and o["tip_" .. id] == true
end

-- Una frase, una vez por cuenta. Siempre se puede saltar («Saltar»).
function Gd.tip(app, id, line, opts)
    if app.guide or app.modal or Gd.tipSeen(app, id) then return false end
    app.data.options = app.data.options or {}
    app.data.options["tip_" .. id] = true
    pcall(function() app:save() end)
    opts = opts or {}
    opts.skip = opts.skip or function() end
    Gd.say(app, {line}, opts)
    return true
end

function Gd.resetTips(app)
    local o = app.data and app.data.options
    if not o then return end
    for k in pairs(o) do
        if type(k) == "string" and k:sub(1, 4) == "tip_" then o[k] = nil end
    end
end

local function lineOf(gd, i)
    local l = gd.lines and gd.lines[i or gd.i]   -- (un guía sin líneas no rompe nada)
    if type(l) == "table" then return l end
    return {text = l}
end
Gd.lineOf = lineOf

function Gd._shown(app)
    local gd = app.guide
    if not gd then return end
    local l = lineOf(gd)
    if l.onShow then pcall(l.onShow) end
end

local function current(app)
    local gd = app.guide
    -- se traduce la frase entera y luego se escribe letra a letra (traducir trozos no funciona)
    local text = Lang.tr(lineOf(gd).text or "")
    local n = math.floor((app.t - gd.t0) * CPS)
    return gd, text, n
end

local function nextLine(app)
    local gd = app.guide
    local prev = lineOf(gd)
    if prev.wait or prev.tap then gd.happyAt = app.t; gd.praise = PRAISES[(gd.i - 1) % #PRAISES + 1] end
    gd.i = gd.i + 1
    gd.t0 = app.t
    gd.last = 0
    gd.start = nil
    gd.tapped = nil
    app:play("tap", 1.3)
    if gd.i > #gd.lines then
        app.guide = nil
        if gd.opts.done then gd.opts.done() end
    else
        Gd._shown(app)
    end
end

-- Termina la guía ya (botón «Saltar»): llama a opts.skip (o a done si no hay skip)
function Gd.skip(app)
    local gd = app.guide
    if not gd then return end
    app.guide = nil
    app:play("tap", 1.1)
    if gd.opts.skip then gd.opts.skip() elseif gd.opts.done then gd.opts.done() end
end

function Gd.advance(app)
    if not app.guide then return end
    local gd, text, n = current(app)
    local len = #text
    if n < len then
        gd.t0 = app.t - len / CPS - 1
        return
    end
    -- un paso que espera al jugador no se pasa con un clic (solo con «Siguiente» si lo tiene)
    local l = lineOf(gd)
    if l.wait or l.tap then return end
    nextLine(app)
end

-- ¿Deja pasar los clics y teclas a la escena? (pasos que esperan a que el jugador haga algo)
function Gd.passthrough(app)
    local gd = app.guide
    if gd == nil then return false end
    local l = lineOf(gd)
    return l.wait ~= nil or l.tap ~= nil
end

function Gd.update(app)
    local gd = app.guide
    if not gd then return end
    local l = lineOf(gd)
    if gd.tapped then nextLine(app); return end   -- tocó el foco (el clic ya llegó a la escena)
    if l.wait then
        local ok, done = pcall(l.wait)
        if ok and done then nextLine(app); return end
    end
    local _, text, n = current(app)
    if n > gd.last and n <= #text then
        local ch = text:sub(n, n)
        if ch ~= " " and n % 2 == 0 then app:play("hover", .8 + (n * 37 % 9) / 18) end
        gd.last = n
    end
end

-- Clic en los botones del bocadillo («Saltar», «Siguiente»). true = consumido.
function Gd.mousepressed(app, x, y, b)
    local gd = app.guide
    if not gd or b ~= 1 then return false end
    for _, h in ipairs(gd.btns or {}) do
        if T.inside(h.x, h.y, h.w, h.h, x, y) then h.fn(); return true end
    end
    -- El guía NUNCA bloquea el juego: el clic siempre llega a la escena. En los pasos «toca aquí» (tap), tocar lo señalado
    -- o cualquier otra cosa hace avanzar el consejo (antes se ignoraban los clics fuera del foco y el jugador se quedaba sin
    -- poder jugar ni entrar en nada si no veía o no encontraba lo señalado).
    if not gd.lines then return false end
    local l = lineOf(gd)
    if l.tap then
        local f = Gd.focusRect(app)
        if f and T.inside(f.x - 4, f.y - 4, f.w + 8, f.h + 8, x, y) then
            if l.tap == "swallow" then nextLine(app); return true end   -- tocó lo señalado: avanza el recorrido
            gd.tapped = true
        else
            -- tocó otra cosa: se cierra el consejo (como «Saltar») y el clic llega al juego, así nunca se queda atascado
            Gd.skip(app)
            return false
        end
    end
    return false
end

-- mood: nil | "happy" (salta y suelta destellos) | "impatient" (se balancea y suspira). Sin imágenes nuevas.
local function mascot(app, x, y, talking, scale, mood, since)
    scale = scale or 1
    local bob = math.sin(app.t * 3) * 6 + (talking and math.abs(math.sin(app.t * 18)) * 4 or 0)
    local rot = math.sin(app.t * 1.5) * .04
    local sq = talking and 1 + math.sin(app.t * 18) * .02 or 1
    if mood == "happy" then
        local k = math.max(0, app.t - (since or app.t))
        bob = bob - math.abs(math.sin(k * 9)) * 34 * math.max(0, 1 - k / HAPPY)
        sq = 1 + math.sin(k * 18) * .03
    elseif mood == "impatient" then
        rot = math.sin(app.t * 7) * .1
        bob = bob + math.abs(math.sin(app.t * 7)) * 4
    end
    -- poses sueltas (presentación de Milo, ui/milo.lua): mood "flota" / "pillado" usan art/ui/guia_<mood>.png si existe
    local pose = (mood == "flota" or mood == "pillado") and T.image("art/ui/guia_" .. mood .. ".png") or nil
    local img = pose or T.image(talking and math.floor(app.t * 8) % 2 == 0 and "art/ui/guia_habla.png" or "art/ui/guia.png")
        or T.image("art/ui/guia.png")
    if not pose then T.color({0,0,0}, .4); g.ellipse("fill", x, y + 92 * scale, 70 * scale, 14 * scale, 24) end
    if img then
        local iw, ih = img:getDimensions()
        local s = 190 * scale / math.max(iw, ih)
        T.color({1,1,1})
        g.draw(img, x, y + 90 * scale + bob, rot, s * sq, s / sq, iw / 2, ih)
    else
        T.glow(x, y + bob, 110 * scale, T.gold, .35)
        V.portrait("s4_7", x, y + bob, 62 * scale)
        g.setLineWidth(4); T.color(T.gold); g.circle("line", x, y + bob, 64 * scale, 48); g.setLineWidth(1)
        T.star(x + 52 * scale, y - 50 * scale + bob, 9 + math.sin(app.t * 5) * 2, T.gold)
    end
    if mood == "happy" then
        local k = math.max(0, app.t - (since or app.t))
        if k < HAPPY then
            for i = 1, 6 do
                local a = i * 1.05 + k * 2
                T.star(x + math.cos(a) * 80 * scale, y + 20 * scale + math.sin(a) * 70 * scale - k * 30, 5 + (i % 3) * 2, T.gold, 1 - k / HAPPY)
            end
        end
    elseif mood == "impatient" then
        T.text("...", x + 40 * scale, y - 70 * scale + math.sin(app.t * 4) * 4, "bold", 26, T.gold, 80, "left")
    end
end

Gd.mascot = mascot   -- Jester suelto (ui/cursorpicker.lua)

-- Flecha pixelada que rebota señalando el rectángulo f (desde arriba, abajo o un lado, donde haya sitio)
local function arrow(app, f, want)
    local b = math.abs(math.sin(app.t * 5)) * 10
    local cx, cy = f.x + f.w / 2, f.y + f.h / 2
    local dir = want
    if dir then
    elseif f.y > T.Y0 + 90 then dir = "down"
    elseif f.y + f.h < T.Y1 - 90 then dir = "up"
    else dir = "right" end
    local tx, ty, rot
    if dir == "down" then tx, ty, rot = cx, f.y - 12 - b, 0
    elseif dir == "up" then tx, ty, rot = cx, f.y + f.h + 12 + b, math.pi
    else tx, ty, rot = f.x - 12 - b, cy, -math.pi / 2 end
    g.push()
    g.translate(tx, ty)
    g.rotate(rot)
    -- punta en (0,0) señalando hacia abajo; contorno oscuro, cuerpo dorado y un brillo
    local P = 3
    local body = {
        {-4,-14, 8,10}, {-10,-4, 20,4}, {-7,0, 14,3}, {-4,3, 8,3}, {-1,6, 2,2},
    }
    T.color({.08,.04,.02}, .9)
    for _, r in ipairs(body) do g.rectangle("fill", r[1] - 2, r[2] - 2 - 30, r[3] + 4, r[4] + 4) end
    T.color(T.gold)
    for _, r in ipairs(body) do g.rectangle("fill", r[1], r[2] - 30, r[3], r[4]) end
    T.color({1,.95,.7}, .9)
    g.rectangle("fill", -4, -44, P, 10)
    g.pop()
end

local function dimAround(f)
    local dim = {.02,.01,.04}
    T.color(dim, .62)
    g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, math.max(0, f.y - T.Y0))
    g.rectangle("fill", T.X0, f.y + f.h, T.X1 - T.X0, math.max(0, T.Y1 - f.y - f.h))
    g.rectangle("fill", T.X0, f.y, math.max(0, f.x - T.X0), f.h)
    g.rectangle("fill", f.x + f.w, f.y, math.max(0, T.X1 - f.x - f.w), f.h)
end

local function resolveFocus(l, gd)
    local f = l.focus
    if f == nil and type(gd.lines[gd.i]) ~= "table" then f = gd.opts.focus end
    if type(f) == "function" then
        local ok, r = pcall(f)
        f = ok and r or nil
    end
    if type(f) == "table" and f.x and f.w then return f end
    return nil
end

-- Rectángulo del foco de la frase actual (o nil)
function Gd.focusRect(app)
    local gd = app.guide
    if not gd then return nil end
    return resolveFocus(lineOf(gd), gd)
end

local function smallButton(app, gd, label, x, y, w, h, fn, gold)
    local over = T.inside(x, y, w, h, app.mx, app.my)
    local base = gold and {.80,.58,.22} or {.35,.22,.12}
    T.rrect(x, y + 2, w, h, 7, {0,0,0}, .25)
    T.rrect(x, y, w, h, 7, gold and (over and {.95,.75,.32} or base) or (over and {.92,.86,.74} or {.88,.82,.70}))
    g.setLineWidth(2); T.rrect(x, y, w, h, 7, {.35,.22,.12}, 1, "line"); g.setLineWidth(1)
    T.text(label, x, y + h / 2 - 9, "ui", 15, gold and {.16,.08,.04} or {.30,.20,.14}, w, "center")
    gd.btns[#gd.btns + 1] = {x=x, y=y, w=w, h=h, fn=fn}
end

function Gd.draw(app)
    local gd = app.guide
    if not gd then return end
    gd.btns = {}
    gd.start = gd.start or gd.t0
    local k = math.min(1, (app.t - gd.start) * 4)
    local l = lineOf(gd)
    -- oscurece todo menos la zona señalada
    local f = resolveFocus(l, gd)
    if f then
        local p = math.sin(app.t * 5) * .5 + .5
        dimAround(f)
        g.setLineWidth(3)
        T.rrect(f.x - 4, f.y - 4, f.w + 8, f.h + 8, 10, T.gold, .6 + .4 * p, "line")
        g.setLineWidth(1)
        if l.arrow then arrow(app, {x=f.x - 4, y=f.y - 4, w=f.w + 8, h=f.h + 8}, type(l.arrow) == "string" and l.arrow or nil) end
    elseif not l.wait then
        T.fill({.02,.01,.04}, .45)
    end
    local _, text, n = current(app)
    local shown = text:sub(1, math.min(#text, n))
    -- evita cortar un carácter UTF-8 a medias
    while #shown > 0 and shown:byte(#shown) >= 128 and shown:byte(#shown) < 192 do shown = shown:sub(1, -2) end
    if #shown > 0 and shown:byte(#shown) >= 192 then shown = shown:sub(1, -2) end
    local talking = n < #text
    local side = l.side or gd.opts.side
    local right = side == "right"
    local at = l.at or gd.opts.at
    local mx = right and 1150 or 130
    local my = 560
    local scale = 1
    if at == "top" then my = 150; scale = .8
    elseif type(at) == "table" then mx, my = at[1] or mx, at[2] or my; scale = at.scale or scale end
    -- humor: feliz un momento tras un acierto; impaciente si el jugador tarda en tocar lo señalado
    local waiting = (l.wait or l.tap) and not talking
    local mood
    if gd.happyAt and app.t - gd.happyAt < HAPPY then mood = "happy"
    elseif waiting and app.t - gd.t0 > IMPATIENT then mood = "impatient" end
    if gd.shakeAt and app.t - gd.shakeAt < .5 then mx = mx + math.sin((app.t - gd.shakeAt) * 50) * 6 end
    mascot(app, mx, my - (1 - k) * 60, talking, scale, mood, gd.happyAt)
    -- bocadillo (alto según el texto)
    local bw = l.bw or gd.opts.bw or 480
    local prevLang = Lang.lang; Lang.lang = "es"   -- ya está traducido
    local nl, lh = T.lines(text, "body", 20, bw - 44)
    Lang.lang = prevLang
    local bh = math.max(96, 18 + nl * lh + 50)
    local bx = right and mx - 110 * scale - bw or mx + 110 * scale
    local by = my - 120 * scale
    if by + bh > T.Y1 - 6 then by = T.Y1 - 6 - bh end
    local pop = 1 + (1 - k) * .2
    g.push()
    g.translate(bx + bw / 2, by + bh / 2)
    g.scale(pop)
    g.translate(-bx - bw / 2, -by - bh / 2)
    T.rrect(bx + 4, by + 8, bw, bh, 14, {0,0,0}, .45)
    T.rrect(bx, by, bw, bh, 14, {.97,.93,.84})
    g.setLineWidth(3); T.rrect(bx, by, bw, bh, 14, {.35,.22,.12}, 1, "line"); g.setLineWidth(1)
    local tx = right and bx + bw or bx
    local ty = math.min(by + bh - 40, my - 30 * scale)
    T.color({.97,.93,.84})
    if right then g.polygon("fill", tx - 2, ty, tx + 30, ty + 22, tx - 2, ty + 26)
    else g.polygon("fill", tx + 2, ty, tx - 30, ty + 22, tx + 2, ty + 26) end
    Lang.lang = "es"
    T.text(shown, bx + 22, by + 18, "body", 20, {.16,.10,.12}, bw - 44)
    Lang.lang = prevLang
    g.pop()
    if #gd.lines > 1 then T.text(gd.i .. "/" .. #gd.lines, bx + 16, by + bh - 26, "ui", 13, {.45,.32,.25}) end
    -- cartelitos: elogio tras un acierto / pullita si tarda
    local function pill(text, py)
        local pw = T.width(Lang.tr(text), "ui", 16) + 28
        local px = math.max(T.X0 + 8, math.min(T.X1 - pw - 8, mx - pw / 2))
        T.rrect(px, py, pw, 30, 15, {.97,.93,.84}, .96)
        g.setLineWidth(2); T.rrect(px, py, pw, 30, 15, {.35,.22,.12}, 1, "line"); g.setLineWidth(1)
        T.text(text, px, py + 5, "ui", 16, {.30,.14,.20}, pw, "center")
    end
    if mood == "happy" and gd.praise then pill(gd.praise, my - 150 * scale)
    elseif mood == "impatient" then pill(l.nudge or NUDGES[math.floor(app.t / 6) % #NUDGES + 1], my - 150 * scale) end
    -- botones: «Saltar» (si la guía se puede saltar) y «Siguiente» en los pasos que esperan al jugador
    if gd.opts.skip then
        local sw = math.max(80, T.width(Lang.tr("Saltar"), "ui", 15) + 24)
        smallButton(app, gd, "Saltar", bx + bw - sw - 12, by - 16, sw, 28, function() Gd.skip(app) end)
    end
    if l.wait then
        if l.next then
            local nw = math.max(110, T.width(Lang.tr("Siguiente"), "ui", 15) + 28)
            smallButton(app, gd, "Siguiente", bx + bw - nw - 14, by + bh - 40, nw, 30, function() nextLine(app) end, true)
        end
    elseif not talking and not l.tap then
        T.text("clic para seguir", bx + bw - 170, by + bh - 28, "ui", 14, {.45,.32,.25}, 150, "right", .6 + .4 * math.sin(app.t * 5))
    end
end

return Gd
