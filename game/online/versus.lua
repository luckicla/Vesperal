-- Presentación «VS» antes de cada partida online (duelo rápido, clasificatoria, duelo de sala, torneo, cooperativo,
-- relevos y todos contra todos). Un único módulo que usan todas las escenas de partida.
--
-- Secuencia (VS.TOTAL ≈ 3,75 s; el servidor da 4 s más de margen en el primer plazo: supabase/functions/_shared/intro.ts):
--   0,00  entran las fichas de perfil con fuerza (retrato con su marco, nombre, placa, emblema, título, liga y puntuación)
--   0,50  «VS» en el centro con golpe de cámara: temblor, destello, onda, chispas y el sonido más fuerte del juego
--   1,65  las fichas se encogen hasta el retrato y vuelan al sitio de cada jugador en la mesa
--   2,25  cuenta atrás 3, 2, 1 (pulso y golpe por número) y «¡Ya!»
-- Clic o Espacio la saltan a partir del primer segundo. Mientras dura, la escena no reproduce eventos ni acepta jugadas.
-- Sin movimiento (Opciones): nada tiembla ni se desliza; las fichas y el «VS» aparecen y se van con fundidos cortos.
--
-- Uso desde una escena:
--   VS.begin(app, {key = match_id, mode = "duel", label = "Clasificatoria", layout = "sides" | "ring",
--                  cx = 577, cy = 300,                      -- centro de la cuenta atrás (el del tablero)
--                  entries = {{who = fila del jugador, me = true, side = 1, target = function() return x, y, size end}, ...}})
--     entry: who = {user_id, username, display_name, avatar_path, avatar_art, frame_item, title_item, emblem_item,
--                   nameplate_item, background_item, cosmetics, rating, league}
--            side = 1 (tu lado / tu equipo) o 2 (rivales); boss = {name, title, portrait, art, kind, border} para el jefe del
--            cooperativo y para los rivales de la expedición offline (scenes/combat.lua; ui/runfx.lua): kind = "boss"/"elite"/nil
--            (corona del retrato), border = color del marco;
--            sub = texto bajo el nombre en lugar de la liga; target() = caja del retrato en la mesa (nil: se desvanece).
--   VS.active()  -> true mientras se presenta (la escena bloquea su entrada y su reproducción de eventos)
--   VS.update(dt) / VS.draw() (encima de todo) / VS.mousepressed(x, y, b) / VS.keypressed(key) (true = consumido)
--   VS.seen(key) -> true si esa partida ya se presentó en esta sesión (reconexiones: no se repite)
-- Imagen: art/ui/vs.png (1024x512, transparente). Sin ella se dibuja un «VS» con la letra de títulos del juego.
local T = require("ui.theme")
local V = require("ui.cardview")
local X = require("ui.fx")
local UI = require("online.ui")
local Cos = require("online.cosmetics")
local MU = require("online.match_ui")
local g = love.graphics

local VS = {}

-- Tiempos (s)
VS.HIT = .5          -- impacto del «VS»
VS.HOLD = 1.65       -- empiezan a viajar los retratos
VS.SLIDE = .6
VS.COUNT = 2.25      -- 3
VS.STEP = .45        -- cada número
VS.GO = VS.COUNT + 3 * VS.STEP        -- «¡Ya!»
VS.TOTAL = VS.GO + .4
VS.SKIP_AFTER = 1
VS.IMAGE = "art/ui/vs.png"

local cur = nil
local seenKeys = {}

local function clamp(x) return math.max(0, math.min(1, x)) end
local function easeOut(t) t = clamp(t); return 1 - (1 - t) ^ 3 end
local function easeInOut(t) t = clamp(t); return t < .5 and 4 * t * t * t or 1 - (-2 * t + 2) ^ 3 / 2 end
local function backOut(t) t = clamp(t); local c = 1.9; local e = t - 1; return 1 + e * e * ((c + 1) * e + c) end
local function lerp(a, b, k) return a + (b - a) * k end
local function str(v) return type(v) == "string" and v ~= "" and v or nil end

local SIDE_COL = {{.36, .70, .80}, {.86, .32, .30}}
local GOLD = {1, .82, .38}

function VS.active() return cur ~= nil end
function VS.seen(key) return key ~= nil and seenKeys[key] == true end
function VS.current() return cur end
function VS.stop() cur = nil end

-- ---------------------------------------------------------------------------------------------
-- Datos de cada ficha
-- ---------------------------------------------------------------------------------------------
local function isMe(e)
    if e.me ~= nil then return e.me end
    local ok, Auth = pcall(require, "online.auth")
    local uid = type(e.who) == "table" and (e.who.user_id or e.who.id)
    return ok and uid ~= nil and uid == Auth.userId()
end

local function nameOf(e)
    if e.boss then return e.boss.name or "?" end
    local w = e.who or {}
    if e.me then
        local ok, Auth = pcall(require, "online.auth")
        local n = str(w.display_name) or str(w.username) or (ok and Auth.username and Auth.username())
        return n or "Tú"
    end
    return str(w.display_name) or str(w.username) or str(w.name) or "..."
end

-- Cosméticos equipados: los que trae la fila, completados con get_cosmetics (Cos.of) o con los tuyos (Shop.mine).
local function eqOf(e)
    local eq = {}
    if e.boss then return eq end
    local w = e.who or {}
    local okPV, PV = pcall(require, "online.profileview")
    if okPV then eq = PV.eqOf(w) end
    if w.avatar_art then return eq end           -- rival automático: sin cosméticos
    for _, k in ipairs({"frame", "title", "emblem", "background", "nameplate"}) do
        if eq[k] == nil then
            local v
            if e.me then v = Cos.mine(k) else v = Cos.of(w, k) end
            if str(v) then eq[k] = v end
        end
    end
    eq.phrase = nil          -- la frase no cabe en la ficha de la presentación
    return eq
end

local function itemOf(e)
    local okPV, PV = pcall(require, "online.profileview")
    if okPV then return PV.itemOf(e.who) end
    return function() return nil end
end

-- ---------------------------------------------------------------------------------------------
-- Disposición: rectángulos de las fichas (x, y, w, h) y desde dónde entran
-- ---------------------------------------------------------------------------------------------
local function cardSize(n)
    if n <= 2 then return 430, 156 end
    if n <= 4 then return 340, 122 end
    if n <= 6 then return 292, 106 end
    return 252, 92
end

local function layoutSides(list)
    local cols = {{}, {}}
    for _, e in ipairs(list) do table.insert(cols[e.side == 2 and 2 or 1], e) end
    for s = 1, 2 do
        local c = cols[s]
        local n = #c
        -- cada columna con su tamaño: un jefe solo enfrente de un grupo sale en grande
        local w, h, gap
        if n <= 1 then w, h, gap = 430, 156, 0
        elseif n == 2 then w, h, gap = 380, 136, 18
        else
            w, gap = 330, 10
            h = math.min(118, math.floor((640 - (n - 1) * gap) / n))
        end
        local total = n * h + (n - 1) * gap
        local y0 = math.floor(360 - total / 2) + (n <= 1 and 8 or 0)
        for i, e in ipairs(c) do
            local x = s == 1 and 52 or (T.W - 52 - w)
            -- en columna, una ligera curva hacia el centro (como un abanico alrededor del VS)
            if n >= 3 then
                local k = (i - (n + 1) / 2) / ((n - 1) / 2)
                x = x + (s == 1 and -1 or 1) * math.floor(28 * k * k)
            end
            e.rect = {x = x, y = y0 + (i - 1) * (h + gap), w = w, h = h}
            e.from = {dx = s == 1 and -(x + w + 80) or (T.W - x + 80), dy = 0}
            e.delay = (i - 1) * .06 + (s == 2 and .04 or 0)
        end
    end
end

-- Todos contra todos: tú abajo y el resto repartido alrededor del VS (3: triángulo, 4: rombo, más: elipse).
local function layoutRing(list)
    local n = #list
    local w, h = cardSize(n)
    table.sort(list, function(a, b)
        if a.me ~= b.me then return a.me end
        return (a.order or 0) < (b.order or 0)
    end)
    local pos = {}
    if n == 3 then
        pos = {{640, 590}, {300, 150}, {980, 150}}
    elseif n == 4 then
        pos = {{640, 616}, {245, 360}, {640, 104}, {1035, 360}}
    else
        local rx, ry = n <= 6 and 452 or 470, n <= 6 and 262 or 278
        for i = 1, n do
            local an = math.pi / 2 + (i - 1) * (2 * math.pi / n)
            pos[i] = {640 + math.cos(an) * rx, 360 + math.sin(an) * ry}
        end
    end
    for i, e in ipairs(list) do
        local cx, cy = pos[i][1], pos[i][2]
        local x = math.floor(math.max(12, math.min(T.W - 12 - w, cx - w / 2)))
        local y = math.floor(math.max(10, math.min(T.H - 10 - h, cy - h / 2)))
        e.rect = {x = x, y = y, w = w, h = h}
        local dx, dy = cx - 640, cy - 360
        local d = math.sqrt(dx * dx + dy * dy) + .001
        e.from = {dx = dx / d * 760, dy = dy / d * 520}
        e.delay = (i - 1) * .055
    end
end

-- Retrato dentro de la ficha (lo que viaja luego a la mesa): mismo cálculo que Cos.profileCard.
local function avatarRect(e)
    local r = e.rect
    local size = math.min(r.h - 36, 92)
    return r.x + 20, r.y + (r.h - size) / 2 - 4, size
end

-- ---------------------------------------------------------------------------------------------
-- Empezar
-- ---------------------------------------------------------------------------------------------
function VS.begin(app, opts)
    opts = opts or {}
    if opts.key and seenKeys[opts.key] then return false end
    local list = {}
    for i, e in ipairs(opts.entries or {}) do
        if type(e) == "table" and (e.who or e.boss) then
            local x = {}
            for k, v in pairs(e) do x[k] = v end
            x.who = x.who or {}
            x.me = isMe(x)
            x.side = x.side or (x.me and 1 or 2)
            x.order = x.order or i
            list[#list + 1] = x
        end
    end
    if #list < 2 then return false end
    if opts.key then seenKeys[opts.key] = true end
    local ring = opts.layout == "ring" and #list >= 3
    if ring then layoutRing(list) else layoutSides(list) end
    cur = {app = app, opts = opts, t0 = app.t, t = 0, list = list, ring = ring, fx = X.new(app),
        motion = app.data.options.motion ~= false, fired = {}, cx = opts.cx or 640, cy = opts.cy or 330,
        label = opts.label}
    local okI, info = pcall(love.filesystem.getInfo, VS.IMAGE)
    cur.img = okI and info and T.image(VS.IMAGE) or nil
    -- perfil público de cada persona (placa, título con su nombre, emblema...): llega en segundo plano si no estaba
    local okPV, PV = pcall(require, "online.profileview")
    if okPV then
        for _, e in ipairs(list) do
            local uid = e.who.user_id or e.who.id
            if uid and not e.me and not e.boss and not e.who.avatar_art and not e.noFetch then
                pcall(PV.fetch, e.who, function(ok, data)
                    if ok and type(data) == "table" and cur and cur.list == list then
                        local m = PV.merge(e.who, data)
                        -- lo que ya mandó la partida (liga, puntuación) manda sobre el perfil
                        for k, v in pairs(e.who) do if v ~= nil and m[k] == nil then m[k] = v end end
                        e.who = m
                    end
                end)
            end
        end
    end
    return true
end

-- Termina ya (saltar, o al acabar). Avisa a la escena.
local function finish()
    local c = cur
    cur = nil
    if c and c.opts.onDone then pcall(c.opts.onDone) end
end

function VS.skip()
    if not cur or cur.t < VS.SKIP_AFTER then return false end
    if cur.t < VS.GO then
        -- se salta todo: un fundido muy corto y a jugar
        cur.skipAt = cur.t
    end
    return true
end

-- ---------------------------------------------------------------------------------------------
-- Actualización y sonido
-- ---------------------------------------------------------------------------------------------
local function once(c, key, fn)
    if c.fired[key] then return end
    c.fired[key] = true
    pcall(fn)
end

function VS.update(dt)
    local c = cur
    if not c then return end
    local app = c.app
    c.t = app.t - c.t0
    local t = c.t
    X.update(c.fx, dt)
    if c.skipAt then
        if t - c.skipAt > .2 then finish() end
        return
    end
    once(c, "in", function() app:play("whoosh") end)
    if t >= VS.HIT then
        once(c, "hit", function()
            app:play("reveal_boom")
            app:play("bighit")
            local fx = c.fx
            if c.motion then
                X.shake(fx, 18)
                X.shockwave(app, 640, 340, 1.1)
                local cols = {GOLD, {.80, .42, 1}, {1, .55, .25}, {1, 1, 1}}
                for _, col in ipairs(cols) do X.burst(fx, 640, 340, col, 22, 720, 1.0, 6) end
                X.ring(fx, 640, 340, 260, GOLD, .55)
                X.ring(fx, 640, 340, 160, {.8, .45, 1}, .4)
            end
            X.flashScreen(fx, {1, .95, .85}, c.motion and .75 or .3)
        end)
    end
    -- chispas que suben mientras se sostiene el VS
    if c.motion and t > VS.HIT and t < VS.HOLD then
        c.emb = (c.emb or 0) + dt
        while c.emb > .05 do
            c.emb = c.emb - .05
            X.embers(c.fx, 470, 300, 340, 120, love.math.random() < .5 and GOLD or {.85, .5, 1}, 1)
        end
    end
    if t >= VS.HOLD then once(c, "slide", function() app:play("slide") end) end
    for i = 0, 2 do
        if t >= VS.COUNT + i * VS.STEP then
            once(c, "n" .. i, function()
                app:play("thud", 1 + i * .14)
                app:play("tap", 1.1 + i * .15)
                if c.motion then
                    X.ring(c.fx, c.cx, c.cy, 120 + i * 20, i == 2 and {1, .5, .35} or GOLD, .4)
                    X.shake(c.fx, 5 + i * 2)
                end
            end)
        end
    end
    if t >= VS.GO then
        once(c, "go", function()
            app:play("chord")
            if c.motion then
                X.burst(c.fx, c.cx, c.cy, GOLD, 26, 420, .7, 5)
                X.ring(c.fx, c.cx, c.cy, 220, GOLD, .45)
            end
        end)
    end
    if t >= VS.TOTAL then finish() end
end

-- ---------------------------------------------------------------------------------------------
-- Dibujo
-- ---------------------------------------------------------------------------------------------
local function withAlpha(a, fn)
    local old = T.gAlpha
    T.gAlpha = old * a
    local ok, err = pcall(fn)
    T.gAlpha = old
    if not ok then error(err, 0) end
end

-- Retrato (el que viaja): avatar con marco del jugador o retrato del jefe.
local function drawPortrait(c, e, x, y, size, a)
    if e.boss then
        local r = size / 2
        -- el marco pintado del jefe sobresale (corona arriba, paño abajo): radio menor para que quepa dentro de la ficha
        if (e.boss.kind or "boss") == "boss" then r = r * .8 end
        V.roundPortrait(x + size / 2, y + size / 2, r, e.boss.border or {.80, .62, .20}, e.boss.portrait, e.boss.art, a, e.boss.kind or "boss")
        return
    end
    local eq = eqOf(e)
    Cos.avatar(c.app, x, y, size, eq.frame, a, nil, (not e.me) and e.who or nil)
end

local function subText(e)
    if e.sub then return e.sub end
    if e.boss then return require("idioma").tr(e.boss.title or "Guardián") end
    local w = e.who or {}
    if w.rating then
        local lg = w.league or MU.leagueOf(tonumber(w.rating) or 1000).name
        return require("idioma").tr(lg) .. " · " .. tostring(math.floor(tonumber(w.rating) or 0))
    end
    return nil
end

-- Ficha de un jefe (cooperativo): fondo rojizo, retrato redondo dorado, nombre y título.
local function drawBossCard(c, e, x, y, w, h, a)
    T.rrect(x - 2, y - 2, w + 4, h + 4, 8, {.45, .16, .14}, a)
    T.rrect(x, y, w, h, 6, {.10, .04, .05}, a)
    T.vgrad(x, y, w, h, {.55, .14, .12}, .5 * a)
    local size = math.min(h - 36, 92)
    local ax, ay = x + 20, y + (h - size) / 2 - 4
    drawPortrait(c, e, ax, ay, size, a)
    local tx = ax + size + 22
    local tw = x + w - 14 - tx
    T.text(UI.fit(nameOf(e), "display", 22, tw), tx, ay + 6, "display", 22, T.paper, tw, "left", a)
    T.text(e.boss.title or "Guardián", tx, ay + 40, "ui", 15, {1, .55, .45}, tw, "left", a)
end

local function drawCard(c, e, x, y, a, hideAvatar)
    local r = e.rect
    local w, h = r.w, r.h
    local col = SIDE_COL[e.side == 2 and 2 or 1]
    if e.me then col = GOLD end
    -- aura del lado
    T.glow(x + w / 2, y + h / 2, w * .62, col, .22 * a)
    if e.boss then
        drawBossCard(c, e, x, y, w, h, a)
    else
        local eq = eqOf(e)
        withAlpha(a, function()
            Cos.profileCard(c.app, x, y, w, h, eq, UI.fit(nameOf(e), "display", 22, w - 150), itemOf(e), 1,
                (not e.me) and e.who or nil)
        end)
        -- liga y puntuación abajo a la derecha (o el texto propio de la escena: equipo, mesa...)
        local sub = subText(e)
        if sub then
            local sw = math.min(w - 40, T.width(sub, "ui", 14) + 12)
            local lg = (e.who or {}).league or ((e.who or {}).rating and MU.leagueOf(tonumber(e.who.rating) or 1000).name)
            local bx = x + w - 14 - sw
            if lg and not e.sub then
                MU.badge(c.app, bx - 14, y + h - 19, 9, lg, a)
                bx = bx - 2
            end
            T.rrect(bx - 6, y + h - 30, sw + 8, 22, 6, {.03, .02, .05}, .72 * a)
            UI.userText(sub, bx, y + h - 28, "ui", 14, T.paper, sw, "right", a)
        end
    end
    -- borde del lado (tú en dorado)
    T.rrect(x - 3, y - 3, w + 6, h + 6, 9, col, .9 * a, "line")
    -- etiqueta «Tú»
    if e.me then
        T.rrect(x + w - 50, y - 12, 44, 22, 6, GOLD, a)
        T.text("Tú", x + w - 50, y - 10, "bold", 14, {.10, .06, .02}, 44, "center", a)
    end
    if hideAvatar then
        -- (el retrato ya va por su cuenta hacia la mesa)
        local ax, ay, size = avatarRect(e)
        T.rrect(ax - 5 + (x - r.x), ay - 5 + (y - r.y), size + 10, size + 10, 6, {.04, .02, .06}, a)
    end
end

-- «VS» en el centro: la imagen, o el provisional con la letra de títulos (contorno, brillo y destello).
local function drawVS(c, cx, cy, scale, a)
    if a <= 0 then return end
    local t = c.app.t
    T.glow(cx, cy, 260 * scale, {.85, .45, 1}, .30 * a)
    T.glow(cx, cy, 190 * scale, GOLD, .38 * a)
    if c.img then
        local iw, ih = c.img:getDimensions()
        local s = 470 / iw * scale
        T.color({1, 1, 1}, a)
        g.draw(c.img, cx, cy, 0, s, s, iw / 2, ih / 2)
        -- destello que barre las letras
        if c.motion then
            local k = ((t - c.t0 - VS.HIT) % 1.6) / 1.6
            T.glow(cx - 160 * scale + 320 * scale * k, cy, 70 * scale, {1, 1, 1}, .25 * a * math.sin(k * math.pi))
        end
        return
    end
    g.push()
    g.translate(cx, cy)
    g.scale(scale)
    local size = 150
    -- capas: sombra violeta desplazada, dorado oscuro y dorado claro (relieve)
    T.text("VS", -200 + 7, -size * .62 + 7, "display", size, {.45, .15, .60}, 400, "center", .85 * a)
    T.text("VS", -200, -size * .62 + 3, "display", size, {.62, .38, .12}, 400, "center", a)
    T.text("VS", -200, -size * .62, "display", size, GOLD, 400, "center", a)
    g.pop()
end

local function drawCountdown(c, t)
    if t < VS.COUNT then return end
    local i = math.floor((t - VS.COUNT) / VS.STEP)
    local local_t, txt, col, dur
    if i <= 2 then
        local_t = (t - VS.COUNT) - i * VS.STEP
        txt = tostring(3 - i)
        col = i == 2 and {1, .52, .36} or GOLD
        dur = VS.STEP
    else
        local_t = t - VS.GO
        txt = "¡Ya!"
        col = {1, .95, .80}
        dur = VS.TOTAL - VS.GO
    end
    local k = clamp(local_t / dur)
    local a = math.min(1, local_t / .06) * (1 - clamp((local_t - dur + .1) / .1))
    local s = 1
    if c.motion then s = lerp(1.7, 1, easeOut(local_t / .16)) + .04 * math.sin(k * math.pi) end
    local size = txt == "¡Ya!" and 110 or 150
    T.glow(c.cx, c.cy, 150 * s, col, .35 * a)
    g.push()
    g.translate(c.cx, c.cy)
    g.scale(s)
    T.text(txt, -260, -size * .62, "display", size, col, 520, "center", a)
    g.pop()
end

function VS.draw()
    local c = cur
    if not c then return end
    local app = c.app
    local t = app.t - c.t0
    local motion = c.motion
    local skipK = c.skipAt and clamp((t - c.skipAt) / .2) or 0
    local oldA = T.gAlpha
    T.gAlpha = oldA * (1 - skipK)
    -- telón: muy oscuro durante la presentación; se aclara mientras los retratos van a la mesa y en la cuenta atrás
    local veil
    if t < VS.HOLD then veil = .9 * easeOut(t / .18)
    elseif t < VS.COUNT then veil = lerp(.9, .42, easeInOut((t - VS.HOLD) / VS.SLIDE))
    else veil = lerp(.42, 0, clamp((t - VS.COUNT) / (VS.TOTAL - VS.COUNT)) ^ 2) end
    T.color({.02, .01, .04}, veil)
    g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0)
    local ox, oy = X.offset(c.fx)
    g.push()
    g.translate(ox, oy)
    -- dos mitades de color (tu lado y el rival), separadas por una diagonal que se abre con el golpe
    local pres = t < VS.HOLD and 1 or 1 - easeInOut((t - VS.HOLD) / (VS.SLIDE * .7))
    if pres > 0 and not c.ring then
        local open = t < VS.HIT and 0 or easeOut((t - VS.HIT) / .3)
        local sl = 90
        local gap = 6 + 10 * open
        -- la diagonal y las mitades llegan hasta el borde real de la pantalla (16:9, 16:10, 4:3...)
        local X0, Y0, X1, Y1 = T.X0 - 40, T.Y0 - 4, T.X1 + 40, T.Y1 + 4
        local function dx(y) return 640 + sl - 2 * sl * y / T.H end
        local top, bot = dx(Y0), dx(Y1)
        T.color(SIDE_COL[1], .16 * pres * easeOut(t / .3))
        g.polygon("fill", X0, Y0, top - gap, Y0, bot - gap, Y1, X0, Y1)
        T.color(SIDE_COL[2], .16 * pres * easeOut(t / .3))
        g.polygon("fill", top + gap, Y0, X1, Y0, X1, Y1, bot + gap, Y1)
        -- filo de luz en la diagonal
        T.color(GOLD, .55 * pres * open)
        g.polygon("fill", top - gap, Y0, top + gap, Y0, bot + gap, Y1, bot - gap, Y1)
    elseif pres > 0 then
        T.glow(640, 360, 520, {.55, .30, .80}, .25 * pres)
    end
    -- líneas de velocidad (solo con movimiento)
    if motion and pres > 0 and t > VS.HIT then
        for i = 1, 14 do
            local yy = T.Y0 + (i * 53.7) % (T.Y1 - T.Y0)
            local sp = 900 + (i * 37) % 400
            local xx = T.X0 + ((app.t * sp + i * 211) % (T.X1 - T.X0 + 400)) - 200
            T.color({1, 1, 1}, .06 * pres)
            g.rectangle("fill", i % 2 == 0 and xx or T.X1 + T.X0 - xx, yy, 120 + (i * 13) % 90, 2)
        end
    end
    -- rótulo del modo arriba
    if c.label and pres > 0 then
        local la = pres * easeOut((t - .15) / .3)
        T.spaced(c.label, 0, c.ring and 18 or 46, "bold", 18, GOLD, T.W, "center", .32, la)
    end
    -- «VS»
    if t >= VS.HIT - .12 then
        local k = (t - (VS.HIT - .12)) / .12
        local s, a
        if motion then
            s = t < VS.HIT and lerp(2.6, 1, easeOut(k) ^ 2) or 1 + .03 * math.sin((t - VS.HIT) * 5)
            a = clamp(k * 1.5)
        else
            s, a = 1, clamp((t - VS.HIT) / .25)
        end
        if t > VS.HOLD then
            local q = easeInOut((t - VS.HOLD) / (VS.SLIDE * .8))
            a = a * (1 - q)
            if motion then s = s * lerp(1, .6, q) end
        end
        drawVS(c, 640, 340, s, a)
    end
    -- fichas
    for _, e in ipairs(c.list) do
        local r = e.rect
        local ein = t - (e.delay or 0)
        if ein > 0 then
            local x, y, a = r.x, r.y, 1
            if motion then
                local k = backOut(ein / .42)
                x = r.x + e.from.dx * (1 - k)
                y = r.y + e.from.dy * (1 - k)
                -- golpe del VS: las fichas retroceden un poco
                if t > VS.HIT and t < VS.HIT + .3 then
                    local q = math.sin((t - VS.HIT) / .3 * math.pi)
                    local dx, dy = r.x + r.w / 2 - 640, r.y + r.h / 2 - 340
                    local d = math.sqrt(dx * dx + dy * dy) + .001
                    x, y = x + dx / d * 14 * q, y + dy / d * 14 * q
                end
            else
                a = clamp(ein / .25)
            end
            local travel = t >= VS.HOLD
            if travel then a = a * (1 - easeOut((t - VS.HOLD) / (VS.SLIDE * .5))) end
            if a > 0 then drawCard(c, e, x, y, a, travel) end
        end
    end
    -- retratos que viajan a la mesa (y se quedan allí, desvaneciéndose, durante la cuenta atrás)
    if t >= VS.HOLD then
        for _, e in ipairs(c.list) do
            local ax, ay, size = avatarRect(e)
            local tx, ty, ts
            if e.target then
                local ok, a1, b1, s1 = pcall(e.target)
                if ok and a1 then tx, ty, ts = a1, b1, s1 end
            end
            local k = easeInOut((t - VS.HOLD) / VS.SLIDE)
            local x, y, s, a
            if tx then
                if motion then
                    x, y, s = lerp(ax, tx, k), lerp(ay, ty, k) - math.sin(k * math.pi) * 40, lerp(size, ts, k)
                    a = 1
                else
                    -- sin movimiento: aparece directamente en su sitio
                    x, y, s, a = tx, ty, ts, clamp((t - VS.HOLD) / .2)
                end
                -- en la cuenta atrás se funde con el retrato de verdad de la mesa
                if t > VS.COUNT then a = a * (1 - clamp((t - VS.COUNT) / (VS.TOTAL - VS.COUNT - .3))) end
            else
                x, y = ax, ay
                s = motion and lerp(size, size * .5, k) or size
                x, y = ax + (size - s) / 2, ay + (size - s) / 2
                a = 1 - k
            end
            if a > 0 then
                if tx and (not motion or k >= 1) then
                    -- aterrizado: un anillo de luz alrededor
                    local land = t - (VS.HOLD + VS.SLIDE)
                    if land > 0 and land < .5 and motion then
                        T.glow(x + s / 2, y + s / 2, s * 1.3, e.me and GOLD or SIDE_COL[e.side == 2 and 2 or 1], .5 * (1 - land / .5))
                    end
                end
                drawPortrait(c, e, x, y, s, a)
            end
            if tx and motion and k >= 1 and not e.landed then
                e.landed = true
                X.ring(c.fx, tx + ts / 2, ty + ts / 2, ts * .9, e.me and GOLD or SIDE_COL[e.side == 2 and 2 or 1], .35)
            end
        end
    end
    drawCountdown(c, t)
    X.draw(c.fx)
    g.pop()
    -- destello del golpe (pantalla completa)
    if c.fx.flash > 0 then
        T.color(c.fx.flashColor, c.fx.flash * .8)
        g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0)
    end
    -- «Clic o Espacio para saltar»
    if t >= VS.SKIP_AFTER and t < VS.COUNT then
        local ha = clamp((t - VS.SKIP_AFTER) / .3) * (1 - clamp((t - VS.HOLD) / .3))
        T.text("Clic o Espacio para saltar", 0, T.Y1 - 34, "ui", 13, T.muted, T.X1 - 24, "right", .8 * ha)
    end
    T.gAlpha = oldA
end

-- ---------------------------------------------------------------------------------------------
-- Entrada: mientras se presenta, todo se consume (la escena no recibe nada)
-- ---------------------------------------------------------------------------------------------
function VS.mousepressed(x, y, b)
    if not cur then return false end
    if b == 1 then VS.skip() end
    return true
end
function VS.mousereleased() return cur ~= nil end
function VS.keypressed(key)
    if not cur then return false end
    if key == "space" or key == "return" or key == "kpenter" then VS.skip() end
    return true
end

-- Para las pruebas: avanza a un instante concreto de la presentación.
function VS._seek(t)
    if cur then cur.t0 = cur.app.t - t end
end
function VS._forget() seenKeys = {} end

return VS
