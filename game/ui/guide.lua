-- Guía animada con bocadillos (tutorial). Usa art/ui/guia.png y art/ui/guia_habla.png
-- si existen; si no, el retrato de El Loco.
local T = require("ui.theme")
local V = require("ui.cardview")
local Lang = require("idioma")
local g = love.graphics
local Gd = {}

local CPS = 55 -- letras por segundo

-- lines: lista de textos. opts: {focus={x,y,w,h}, side="left"/"right", done=fn}
function Gd.say(app, lines, opts)
    opts = opts or {}
    app.guide = {lines=lines, i=1, t0=app.t, opts=opts, last=0}
end

function Gd.active(app) return app.guide ~= nil end

local function current(app)
    local gd = app.guide
    -- se traduce la frase entera y luego se escribe letra a letra (traducir trozos no funciona)
    local text = Lang.tr(gd.lines[gd.i] or "")
    local n = math.floor((app.t - gd.t0) * CPS)
    return gd, text, n
end

function Gd.advance(app)
    local gd, text, n = current(app)
    local len = #text
    if n < len then
        gd.t0 = app.t - len / CPS - 1
        return
    end
    gd.i = gd.i + 1
    gd.t0 = app.t
    gd.last = 0
    app:play("tap", 1.3)
    if gd.i > #gd.lines then
        app.guide = nil
        if gd.opts.done then gd.opts.done() end
    end
end

function Gd.update(app)
    local gd = app.guide
    if not gd then return end
    local _, text, n = current(app)
    if n > gd.last and n <= #text then
        local ch = text:sub(n, n)
        if ch ~= " " and n % 2 == 0 then app:play("hover", .8 + (n * 37 % 9) / 18) end
        gd.last = n
    end
end

local function mascot(app, x, y, talking)
    local bob = math.sin(app.t * 3) * 6 + (talking and math.abs(math.sin(app.t * 18)) * 4 or 0)
    local img = T.image(talking and math.floor(app.t * 8) % 2 == 0 and "art/ui/guia_habla.png" or "art/ui/guia.png")
        or T.image("art/ui/guia.png")
    T.color({0,0,0}, .4); g.ellipse("fill", x, y + 92, 70, 14, 24)
    if img then
        local iw, ih = img:getDimensions()
        local s = 190 / math.max(iw, ih)
        local sq = talking and 1 + math.sin(app.t * 18) * .02 or 1
        T.color({1,1,1})
        g.draw(img, x, y + 90 + bob, math.sin(app.t * 1.5) * .04, s * sq, s / sq, iw / 2, ih)
        return
    end
    T.glow(x, y + bob, 110, T.gold, .35)
    V.portrait("s4_7", x, y + bob, 62)
    g.setLineWidth(4); T.color(T.gold); g.circle("line", x, y + bob, 64, 48); g.setLineWidth(1)
    T.star(x + 52, y - 50 + bob, 9 + math.sin(app.t * 5) * 2, T.gold)
end

function Gd.draw(app)
    local gd = app.guide
    if not gd then return end
    local k = math.min(1, (app.t - (gd.start or gd.t0)) * 4)
    gd.start = gd.start or gd.t0
    -- oscurece todo menos la zona señalada
    local f = gd.opts.focus
    local dim = {.02,.01,.04}
    if f then
        local p = math.sin(app.t * 5) * .5 + .5
        T.color(dim, .6)
        g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, f.y - T.Y0)
        g.rectangle("fill", T.X0, f.y + f.h, T.X1 - T.X0, T.Y1 - f.y - f.h)
        g.rectangle("fill", T.X0, f.y, f.x - T.X0, f.h)
        g.rectangle("fill", f.x + f.w, f.y, T.X1 - f.x - f.w, f.h)
        g.setLineWidth(3)
        T.rrect(f.x - 4, f.y - 4, f.w + 8, f.h + 8, 10, T.gold, .6 + .4 * p, "line")
        g.setLineWidth(1)
    else
        T.fill(dim, .45)
    end
    local _, text, n = current(app)
    local shown = text:sub(1, math.min(#text, n))
    -- evita cortar un carácter UTF-8 a medias
    while #shown > 0 and shown:byte(#shown) >= 128 and shown:byte(#shown) < 192 do shown = shown:sub(1, -2) end
    if #shown > 0 and shown:byte(#shown) >= 192 then shown = shown:sub(1, -2) end
    local talking = n < #text
    local right = gd.opts.side == "right"
    local mx = right and 1150 or 130
    local my = 560
    mascot(app, mx, my - (1 - k) * 60, talking)
    -- bocadillo
    local bw, bh = 520, 150
    local bx = right and mx - 110 - bw or mx + 110
    local by = my - 120
    local pop = 1 + (1 - k) * .2
    g.push()
    g.translate(bx + bw / 2, by + bh / 2)
    g.scale(pop)
    g.translate(-bx - bw / 2, -by - bh / 2)
    T.rrect(bx + 4, by + 8, bw, bh, 14, {0,0,0}, .45)
    T.rrect(bx, by, bw, bh, 14, {.97,.93,.84})
    g.setLineWidth(3); T.rrect(bx, by, bw, bh, 14, {.35,.22,.12}, 1, "line"); g.setLineWidth(1)
    local tx = right and bx + bw or bx
    T.color({.97,.93,.84})
    if right then g.polygon("fill", tx - 2, by + 90, tx + 30, by + 112, tx - 2, by + 116)
    else g.polygon("fill", tx + 2, by + 90, tx - 30, by + 112, tx + 2, by + 116) end
    local prevLang = Lang.lang; Lang.lang = "es"   -- ya está traducido
    T.text(shown, bx + 22, by + 18, "body", 20, {.16,.10,.12}, bw - 44)
    Lang.lang = prevLang
    if not talking then
        T.text("clic para seguir", bx + bw - 170, by + bh - 28, "ui", 14, {.45,.32,.25}, 150, "right", .6 + .4 * math.sin(app.t * 5))
    end
    g.pop()
    local idx = gd.i .. "/" .. #gd.lines
    T.text(idx, bx + 16, by + bh - 26, "ui", 13, {.45,.32,.25})
end

return Gd
