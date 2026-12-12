local T = require("ui.theme")
local VW = require("ui.ventana")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local I = require("ui.idle")
local K = require("data.content")
local C = require("data.cards")
local Lang = require("idioma")
local Z = require("ui.sello")
local MA = require("ui.menuart")
local g = love.graphics
local S = {}

local showcase = {"s1_10", "s4_9", "s2_8"}
-- cartas del escaparate que se pueden agarrar: estado del muelle de cada una, la que llevas cogida y dónde se dibujó cada una
local grab, held, rects = {}, nil, {}
local function cardAt(x, y)
    for _, i in ipairs({held and held.i or 3, 3, 2, 1}) do
        local r = rects[i]
        if r then
            local c, s = math.cos(-r.rot), math.sin(-r.rot)
            local lx, ly = (x - r.x) * c - (y - r.y) * s, (x - r.x) * s + (y - r.y) * c
            if math.abs(lx) <= r.w / 2 and math.abs(ly) <= r.h / 2 then return i end
        end
    end
    return nil
end

-- Vesperal Online (app.mode == "online") usa ESTE mismo menú; lo que cambia (logotipo, columna de botones con el selector
-- de modos, victorias online y ficha de la cuenta) está en online/mainmenu.lua, que en el juego normal no se carga.
local function onlineMenu(app)
    if app.mode == "online" then return require("online.mainmenu") end
end

function S.enter(app)
    S.t0 = app.t
    -- al volver de la pantalla Mods (o tras importar uno) se aplican los cambios con la recarga segura
    local Mods = require("mods")
    if Mods.dirty then
        local ok, err = pcall(Mods.reload, app)
        if not ok then app:notify("No se pudieron recargar los mods.", T.red) end
        app:save()
    end
    local OM = onlineMenu(app)
    if OM then OM.enter(app) end
    -- intro del arranque (el sello): solo una vez por partida, nunca al volver al menú
    if app.introPending then app.introPending = nil; Z.startIntro(app) end   -- main.lua lo marca al arrancar
end

local function continueRun(app)
    local run = app.data.run
    local screen = run.screen
    app.sealNext = true   -- carga con el sello y el título del acto (ui/sello.lua)
    if screen == "fight" then app:go("combat")
    elseif screen == "reward" then app:go("reward")
    elseif screen == "shop" then app:go("shop")
    elseif screen == "rest" then app:go("rest")
    elseif screen == "event" then app:go("event")
    elseif screen == "summary" then app:go("summary")
    elseif screen == "cashout" then app:go("cashout")
    else app:go("map") end
end

-- Columna de botones del juego normal: Jugar (o Continuar | Nuevo), Bazar, Álbum, Estadísticas, Opciones, Créditos y Salir.
local function drawColumn(app, BX, BW, y, mob)
    local run = app.data.run
    if run then
        -- botón partido: Continuar | Nuevo. El que tiene el ratón encima crece y se come al otro.
        local gap, H = 12, 66
        local mx, my = app.mx, app.my
        S.split = S.split or 0
        local half = (BW - gap) / 2
        local function widths(sv)
            local wc = half + sv * (BW * .82 - half)
            return wc, BW - gap - wc
        end
        local wc, wn = widths(S.split)
        local target = 0
        if not app.modal and my >= y - 6 and my <= y + H + 6 then
            if mx >= BX and mx < BX + wc + gap / 2 then target = 1
            elseif mx >= BX + wc + gap / 2 and mx <= BX + BW then target = -1 end
        end
        S.split = S.split + (target - S.split) * math.min(1, app.dt * 10)
        wc, wn = widths(S.split)
        local bobC = math.sin(app.t * 2.1) * 3
        local bobN = math.sin(app.t * 2.1 + 2.2) * 3
        -- el texto siempre cabe en una línea: si no, letra más pequeña y luego la versión corta
        -- en cuanto el texto largo no cabe holgado a tamaño normal, se pasa al corto
        local function fit(long, short, w)
            for sz = 26, 23, -1 do
                if T.width(long, "display", sz) <= w - 48 then return long, sz end
            end
            for sz = 26, 15, -1 do
                if T.width(short, "display", sz) <= w - 36 then return short, sz end
            end
            return short, 14
        end
        local lc, fc = fit("Continuar expedición", "Continuar", wc)
        local ln, fn = fit("Nueva expedición", "Nuevo", wn)
        -- a partir del 70% del recorrido, el pequeño pasa a su texto corto
        if S.split >= .7 then ln, fn = fit("Nuevo", "Nuevo", wn) end
        if S.split <= -.7 then lc, fc = fit("Continuar", "Continuar", wc) end
        Z.button(app, "m_cont", lc, BX, y + bobC, wc, H, function() continueRun(app) end,
            {kind="grande", size=fc, font="display", pulse=true, recolor=Z.HUE.gold})
        Z.button(app, "m_new", ln, BX + wc + gap, y + bobN, wn, H, function()
            app.modal = S.confirmModal(app, "¿Abandonar la expedición actual?", "Perderás el progreso de esta expedición.", function()
                app.data.run = nil; app:save(); app:go("newrun")
            end)
        end, {kind="grande", size=fn, font="display"})
        local deck = K.deckById[run.deck]
        T.text(deck.name .. " · Acto " .. run.act .. " · Vida " .. run.hp .. "/" .. run.max, BX, y + H + 8, "ui", 16, T.paper, BW, "center")
        y = y + H + 40
    else
        Z.button(app, "m_new", "Jugar", BX, y, BW, 66, function() app:go("newrun") end,
            {kind="grande", size=28, font="display", pulse=true, recolor=Z.HUE.gold})
        y = y + (mob and 92 or 82)
    end
    local items = {
        {"Bazar", "bazaar", "bag"},
        {"Álbum", "album", "book"},
        {"Estadísticas", "stats", "crown"},
        {"Opciones", "options", "gear"},
    }
    -- en el móvil, botones más altos y más separados (más fáciles de pulsar)
    local gapX = mob and 22 or 14
    local rowH, btnH, minorH = mob and 76 or 60, mob and 60 or 50, mob and 48 or 40
    local cw = (BW - gapX) / 2
    for i, it in ipairs(items) do
        local bx = BX + ((i - 1) % 2) * (cw + gapX)
        local by = y + math.floor((i - 1) / 2) * rowH
        Z.button(app, "m_" .. it[2], it[1], bx, by, cw, btnH, function() app:go(it[2]) end, {kind="normal", icon=it[3], size=mob and 22 or 20})
    end
    -- secundarios pequeños, centrados bajo la rejilla
    local sw, sh = mob and 172 or 150, mob and 42 or 36
    local sx = BX + (BW - (2 * sw + gapX)) / 2
    local my2 = y + 2 * rowH + (mob and 14 or 10)
    Z.button(app, "m_credits", "Créditos", sx, my2, sw, sh, function() app.modal = S.creditsModal(app) end, {kind="peq", size=mob and 17 or 15})
    Z.button(app, "m_quit", "Salir", sx + sw + gapX, my2, sw, sh, function() app.modal = S.quitModal(app, 1) end, {kind="peq", size=mob and 17 or 15})
end

-- Intro: el logotipo se monta con piezas (teselas de la propia imagen, en filas con cortes desplazados) que vuelan hasta su sitio.
local drawLogoTiles
local logoTiles = {}
local function tilesOf(logo, cut)
    cut = cut or 1
    local key = tostring(logo) .. cut
    local t = logoTiles[key]
    if t then return t end
    t = {}
    local iw, ih0 = logo:getDimensions()
    local ih = math.floor(ih0 * cut)              -- solo la parte de arriba (el rótulo ONLINE entra después)
    local rows, cols = 3, 6
    local seed = 7
    local function rnd() seed = (seed * 16807) % 2147483647; return seed / 2147483647 end
    for r = 1, rows do
        local cuts = {0}
        for c = 1, cols - 1 do cuts[#cuts + 1] = (c + (rnd() - .5) * .6) / cols end
        cuts[#cuts + 1] = 1
        local y0, y1 = math.floor((r - 1) / rows * ih), math.floor(r / rows * ih)
        for c = 1, cols do
            local x0, x1 = math.floor(cuts[c] * iw), math.floor(cuts[c + 1] * iw)
            local ang = rnd() * math.pi * 2
            t[#t + 1] = {q = g.newQuad(x0, y0, x1 - x0, y1 - y0, iw, ih0), x = x0, y = y0, w = x1 - x0, h = y1 - y0,
                dx = math.cos(ang), dy = math.sin(ang), dist = 260 + rnd() * 260, rot = (rnd() - .5) * 1.1, delay = rnd() * .45}
        end
    end
    logoTiles[key] = t
    return t
end
-- logo_online.png: la franja de abajo (ONLINE) se separa del resto para que aparezca después
local ONLINE_CUT = .865
local stripQ = {}
local function drawStrip(logo, lx, ly, s, a, dy)
    local iw, ih = logo:getDimensions()
    local y0 = math.floor(ih * ONLINE_CUT)
    stripQ[logo] = stripQ[logo] or {top = g.newQuad(0, 0, iw, y0, iw, ih), bot = g.newQuad(0, y0, iw, ih - y0, iw, ih), y0 = y0}
    local Q = stripQ[logo]
    return Q, y0
end
function drawLogoTiles(logo, lx, ly, s, p, cut)
    for _, t in ipairs(tilesOf(logo, cut)) do
        local k = math.max(0, math.min(1, (p - t.delay) / .55))
        if k > 0 then
            local c = .9
            local e = 1 + (c + 1) * (k - 1) ^ 3 + c * (k - 1) ^ 2
            local hx, hy = lx + (t.x + t.w / 2) * s, ly + (t.y + t.h / 2) * s
            local px, py = hx + t.dx * t.dist * (1 - e), hy + t.dy * t.dist * (1 - e)
            g.setColor(1, 1, 1, math.min(1, k * 5))
            g.draw(logo, t.q, px, py, t.rot * (1 - e), s, s, t.w / 2, t.h / 2)
        end
    end
end

function S.draw(app)
    -- parallax del ratón casi imperceptible (ui/idle.lua): fondo 3.5 px, cartas ~3, logo 2, botones 1.5; solo PC. Los hits no se mueven.
    local bx, by = I.par(app, 3.5)
    g.push()
    if bx ~= 0 or by ~= 0 then
        g.translate(T.W / 2 + bx, T.H / 2 + by); g.scale(1.012); g.translate(-T.W / 2, -T.H / 2)   -- un poco de margen para que no asomen bordes
    end
    B.draw(app, "menu", .15)
    g.pop()
    local k = math.min(1, (app.t - S.t0) / .6)
    local e = 1 - (1 - k) ^ 3
    -- intro del arranque (ui/sello.lua): el logotipo, los paneles y las cartas entran en su momento
    local IS = Z.introState()
    local oldGA = T.gAlpha
    if IS then e = IS.ui end
    -- en pantallas más anchas que 16:9 (móviles, ultrapanorámicos) se reparte hacia los lados
    local Lw = math.floor(math.max(T.X0, -240) * .8)    -- cartas del lado izquierdo
    local R = math.floor(math.min(T.X1 - T.W, 240) * .8)  -- cartas del lado derecho
    local L = 278    -- botones y barra de abajo centrados (columna de 556 de ancho: x = 84 + L = 362)
    local mob = app.mobile
    local OM = onlineMenu(app)
    -- nubes de los lados (art/ui/nubes_izq.png y nubes_der.png, opcionales): detrás del logo, entran desde los laterales
    MA.clouds(app, IS and IS.clouds or e)
    -- logotipo centrado arriba. Offline: art/ui/logo_vesperial.png; online: art/ui/logo_vesperial_online.png. Si faltan, el de siempre
    -- (Vesperal Online: logo_online.png; si falta, el normal con el rótulo «Online»).
    local newLogo = MA.logo(app.mode == "online")
    local logo = newLogo or (OM and OM.logo() or app.logo)
    local rect
    if logo then
        local w, h = logo:getDimensions()
        rect = MA.rect(app, logo)
        local s = rect.s
        local bobM, breath = MA.breath(app)
        local bob = bobM
        local lpx, lpy = I.par(app, 2)
        local lx = rect.x
        local lk, lsc = e, breath
        if IS then lk = math.min(1, IS.logo * 6); lsc = 1 end
        local ly0 = rect.y + bob
        local lcx, lcy = lx + w * s / 2, ly0 + h * s / 2
        -- el sello de la intro (offline, con logo nuevo) es el propio logo: necesita saber dónde acaba
        Z.menuLogo = {img = logo, cx = lcx + lpx, cy = lcy + lpy, s = s * lsc, w = w, h = h}
        g.push(); g.translate(lpx, lpy)
        -- el logotipo también se puede coger y mover (ui/grab.lua)
        do
            local Gb = require("ui.grab")
            local gx, gy, gr = Gb.offset(app, "logo", lx + lpx, ly0 + lpy, w * s, h * s, Gb.on(app))
            if gx ~= 0 or gy ~= 0 or gr ~= 0 then
                g.translate(gx, gy)
                g.translate(lcx, lcy); g.rotate(gr); g.translate(-lcx, -lcy)
            end
        end
        if lsc ~= 1 then g.translate(lcx, lcy); g.scale(lsc); g.translate(-lcx, -lcy) end
        local logoInFlight = IS and IS.logoMode and IS.logo < 1     -- lo pinta ui/sello.lua mientras cae y sube a su sitio
        -- luz detrás del logo: elipse suave que se funde a transparente (sin bordes)
        MA.glow(lcx, lcy, w * s * .62 + 40, h * s * .78 + 40, T.gold,
            (.12 + .05 * math.sin(app.t * 2) + (IS and (1 - IS.logo) * .35 or 0)) * (IS and lk or 1))
        local split = IS and OM and not newLogo and logo ~= app.logo     -- logo propio de Online (antiguo): primero VESPERAL, luego ONLINE
        if logoInFlight then
            -- (nada: el logo va por encima, en la capa de la intro)
        elseif IS and IS.logo < 1 then
            drawLogoTiles(logo, lx, ly0, s, IS.logo, split and ONLINE_CUT or 1)
        elseif split then
            local Q, y0 = drawStrip(logo)
            local ok = IS.online or 1
            g.setColor(1, 1, 1, lk)
            g.draw(logo, Q.top, lx, ly0, 0, s, s)
            g.setColor(1, 1, 1, lk * ok)
            g.draw(logo, Q.bot, lx, ly0 + y0 * s + (1 - ok) * 12, 0, s, s)
        else
            g.setColor(1, 1, 1, lk)
            g.draw(logo, lx, ly0 + (IS and 0 or (1 - e) * -30), 0, s, s)
            if IS and not IS.logoMode and IS.logoT < .25 then   -- destello pequeño al encajar la última pieza
                local mode = g.getBlendMode()
                g.setBlendMode("add")
                g.setColor(1, .93, .75, math.max(0, 1 - IS.logoT * 5) * .45)
                g.draw(logo, lx, ly0, 0, s, s)
                g.setBlendMode(mode)
            end
        end
        if OM and not newLogo and logo == app.logo then
            -- «Online» aparece después, ya montado el logotipo
            local ok = IS and IS.online or 1
            T.spaced("Online", rect.x, ly0 + h * s - 4 + (1 - ok) * 10, "display", 26, T.gold, rect.w, "center", .5, IS and ok or lk)
        end
        g.pop()
        -- Milo, sentado en la R del logo: se le puede pulsar para hablar con él (ui/milochat.lua)
        if newLogo and not IS and not app.modal and not app.guide then
            local MC = require("ui.milochat")
            local hx, hy, hw, hh = MC.hitRect(Z.menuLogo)
            if hx then
                T.hit(app, hx, hy, hw, hh, function() MC.open(app) end, "milo_chat")
                if T.inside(hx, hy, hw, hh, app.mx or -1, app.my or -1) then
                    T.text("¡Háblame! :3", hx - 40, hy + hh + 2 + math.sin(app.t * 4) * 3, "bold", 16, {1, .7, .88}, hw + 80, "center")
                end
            end
        end
    else
        Z.menuLogo = nil
        T.shadowText("VESPERIAL", T.W / 2 - 300, 70, "display", 90, T.gold, 600, "center")
    end
    -- botones (tan anchos como el logotipo)
    local BX, BW = 84 + L, 556
    local y = rect and MA.buttonsY(app, rect) or (mob and 250 or 270)
    local cpx, cpy = I.par(app, 1.5)
    g.push(); g.translate(cpx, cpy)
    Z.ox, Z.oy = cpx, cpy   -- los hits de los botones con imagen siguen al dibujo
    if OM then OM.column(app, BX, BW, y, mob) else drawColumn(app, BX, BW, y, mob) end
    Z.ox, Z.oy = 0, 0
    g.pop()
    if IS then T.gAlpha = oldGA * e end
    -- Mods: botón de icono arriba a la derecha del todo, solo si hay algún mod instalado (activo o no)
    local Mods = require("mods")
    local nMods = Mods.installedCount()
    if nMods > 0 then
        local act = Mods.activeCount()
        local sz = mob and 64 or 54
        local mx0 = math.min(T.X1, T.W + 240) - sz - (mob and 22 or 16)
        local my0 = math.max(T.Y0, 0) + (mob and 18 or 14)
        local mpx, mpy = I.par(app, 1.8)
        g.push(); g.translate(mpx, mpy)
        Z.ox, Z.oy = mpx, mpy
        local over = Z.button(app, "m_mods", "", mx0, my0, sz, sz, function() app:go("mods") end,
            {kind="peq", icon="mods", size=mob and 30 or 26, selected=act > 0})
        Z.ox, Z.oy = 0, 0
        -- marca con el número de mods activos
        local bx, by = mx0 + sz - 6, my0 + 4
        T.color({.03,.02,.05}); g.circle("fill", bx, by, 13, 20)
        T.color(act > 0 and T.green or T.faint); g.circle("fill", bx, by, 11, 20)
        T.text(tostring(act), bx - 11, by - 8, "bold", 14, {.04,.12,.06}, 22, "center")
        g.pop()
        if over then
            T.tooltip(app, "Mods", act .. " / " .. nMods .. " " .. Lang.tr("activos") .. ". " .. Lang.tr("Pulsa para elegir mods, ver sus capturas y qué añaden."),
                {x=mx0 - 260, y=my0 + sz + 8, w=290})
        end
    end
    -- versión y aviso de actualización (capa propia del parallax)
    local vpx, vpy = I.par(app, 1)
    g.push(); g.translate(vpx, vpy)
    T.text("v" .. (app.version or "?"), T.W - 90, T.H - 26, "ui", 13, T.faint, 70, "right")
    if app.update then
        local u = app.update
        if u.ready then
            Z.ox, Z.oy = vpx, vpy
            Z.button(app, "m_update", "Versión " .. u.version .. " lista · Reiniciar", T.W - 380, T.H - 76, 360, 44, function()
                app:save(); love.event.quit("restart")
            end, {kind="normal", size=15, pulse=true})
            Z.ox, Z.oy = 0, 0
        elseif u.downloading then
            local dots = string.rep(".", math.floor(app.t * 2) % 4)
            T.text("Descargando la versión " .. u.version .. dots, T.W - 380, T.H - 62, "ui", 15, T.gold, 360, "right")
        else
            Z.ox, Z.oy = vpx, vpy
            Z.button(app, "m_update", "Nueva versión " .. u.version .. " · Descargar", T.W - 380, T.H - 76, 360, 44, function()
                love.system.openURL(u.url)
            end, {kind="normal", size=15, pulse=true})
            Z.ox, Z.oy = 0, 0
        end
    end
    g.pop()
    -- estado del perfil (barra inferior: capa propia del parallax)
    local d = app.data
    local ppx, ppy = I.par(app, 1.2)
    g.push(); g.translate(ppx, ppy)
    T.panel(84 + L, 646, 556, 52, {r=10, fill={.06,.04,.08}, alpha=.85})
    T.icon("coin", 112 + L, 672, 12, T.gold)
    T.text(require("ui.oro").str(d.oro) .. " oro", 132 + L, 660, "bold", 20, T.gold)
    local owned, total = 0, 0
    -- las cartas de mods no cuentan en el total del juego base
    for _, c in ipairs(C.list) do
        if not c.mod then
            total = total + 1
            if c.rarity == 1 or (d.collection[c.id] or 0) > 0 then owned = owned + 1 end
        end
    end
    T.icon("book", 282 + L, 672, 12, T.paper)
    T.text(owned .. "/" .. total .. " cartas", 302 + L, 661, "ui", 18, T.paper)
    T.icon("crown", 470 + L, 672, 12, T.gold)
    if OM then OM.drawWins(app, 490 + L, 661, 136) else T.text(d.wins .. " victorias", 490 + L, 661, "ui", 18, T.paper) end
    g.pop()
    -- cartas flotantes
    local motion = app.data.options.motion
    local t = motion and app.t or 0
    local cdx, cdy = I.par(app, 3)   -- capas de cartas: ~3 px (cada una un poco distinta)
    -- a los lados de la columna de botones (izquierda: una; derecha: dos); el último campo es el lado (-1 izquierda, 1 derecha)
    local cards = {{showcase[1], 165, 505, -.22, -1}, {showcase[3], 1175, 520, .22, 1}, {showcase[2], 1045, 440, .03, 1}}
    if MA.hasClouds() then cards = {}; held = nil; rects = {} end   -- con nubes, el marco son ellas: sin cartas a los lados
    -- se pueden agarrar: la carta sigue al ratón con un poco de retraso, se ladea con la velocidad y al soltarla vuelve
    -- a su sitio con un rebote (muelle). La que tienes cogida se dibuja encima de las demás.
    local dt = math.min(.05, love.timer.getDelta())
    if held and not app.mobile and not love.mouse.isDown(1) then held = nil end
    local order = {}
    for i = 1, #cards do order[i] = i end
    if held then table.remove(order, held.i); order[#order + 1] = held.i end
    for _, i in ipairs(order) do
        local c = cards[i]
        local fy = math.sin(t * .9 + i * 1.7) * 8
        local w = i == 3 and 250 or 215
        local lay = i == 3 and 1.15 or (i == 1 and .8 or .95)
        local x = c[2] + (c[5] < 0 and Lw or R) + cdx * lay + (1 - e) * 80 * c[5]
        local py = c[3] + fy + cdy * lay
        local g2 = grab[i]
        if not g2 then g2 = {dx = 0, dy = 0, vx = 0, vy = 0, r = 0, lift = 0}; grab[i] = g2 end
        local mine = held and held.i == i
        local tx, ty = 0, 0
        if mine then tx, ty = app.mx - held.ox - x, app.my - held.oy - py end
        local k, damp = mine and 420 or 1100, mine and 26 or 46
        for _ = 1, 4 do   -- en 4 pasos: estable aunque un fotograma tarde
            local h = dt / 4
            g2.vx = g2.vx + ((tx - g2.dx) * k - g2.vx * damp) * h
            g2.vy = g2.vy + ((ty - g2.dy) * k - g2.vy * damp) * h
            g2.dx, g2.dy = g2.dx + g2.vx * h, g2.dy + g2.vy * h
        end
        local tr = math.max(-.4, math.min(.4, g2.vx * .0012))
        g2.r = g2.r + (tr - g2.r) * math.min(1, dt * 12)
        g2.lift = g2.lift + ((mine and 1 or 0) - g2.lift) * math.min(1, dt * 10)
        local cx, cy = x + g2.dx, py + g2.dy
        local cw = w * (1 + .08 * g2.lift)
        local rot = c[4] + g2.r
        rects[i] = {x = cx, y = cy, w = cw, h = cw * V.CH / V.CW, rot = rot}
        T.glow(cx, cy, cw * 1.1, C.suits[C.byId[c[1]].suit].color, .16 + .12 * g2.lift)
        V.card(c[1], false, cx, cy, cw, {rot=rot, alpha=e, eager=true, shadow=g2.lift > .05})
    end
    -- cursor: mano abierta encima de una carta, cerrada mientras la llevas
    if held then require("ui.cursor").hint(app, "agarrar")
    elseif not app.modal and cardAt(app.mx or -9999, app.my or -9999) then require("ui.cursor").hint(app, "abierta") end
    if app.data.options.particles and motion then
        for i = 1, 14 do
            local px = (i * 97 + t * (8 + i)) % 1100 + 90
            local py = 700 - ((t * (14 + i * 3) + i * 53) % 640)
            T.glow(px, py, 6 + (i % 3) * 3, T.gold, .5)
        end
    end
    T.gAlpha = oldGA
    if OM then OM.overlay(app) end
end

function S.confirmModal(app, title, body, yes)
    return {
        outside = function() app.modal = nil end,
        draw = function()
            VW.dim(app, .75)
            -- alto calculado según las líneas del título y del texto (nada se pisa)
            local nt, lt = T.lines(title, "display", 26, 420)
            local nb, lb = T.lines(body, "body", 17, 400)
            local h = 30 + nt * lt + 12 + nb * lb + 30 + 48 + 26
            local y0 = math.floor(T.H / 2 - h / 2)
            VW.begin(app, T.W/2 - 230, y0, 460, h)
            T.text(title, T.W/2 - 210, y0 + 30, "display", 26, T.gold, 420, "center")
            local by = y0 + 30 + nt * lt + 12
            T.text(body, T.W/2 - 200, by, "body", 17, T.paper, 400, "center")
            local bty = by + nb * lb + 30
            VW.button(app, "cf_no", "Cancelar", T.W/2 - 200, bty, 190, 48, function() app.modal = nil end, {style="ghost"})
            VW.button(app, "cf_yes", "Sí, empezar de nuevo", T.W/2 + 10, bty, 190, 48, function() app.modal = nil; yes() end, {style="danger", size=15})
            VW.finish(app)
        end,
    }
end

-- Créditos. Para añadir o cambiar nombres, edita esta lista.
S.CREDITS = {
    {"Creado por", {"luckicla"}},
    {"Diseño, dirección y arte", {"luckicla"}},
    {"Diseño de Milo", {"luckicla (boceto original)"}},
    {"Ilustraciones de las cartas especiales", {"Joana Margareta"}},
    {"Música", {"Sketchbook · Unknown Lands · Workshop", "Forbidden Luxuries · Reverence"}},
    {"Tipografías (SIL Open Font License)", {"Pixelify Sans · Cardo · Fira Sans · Archivo Black"}},
    {"Motor", {"LÖVE 11.5"}},
}
function S.creditsModal(app)
    return {
        outside = function() app.modal = nil end,
        draw = function()
            VW.dim(app, .8)
            local w, h = 560, 562   -- cabe la sección de ilustraciones sin tapar el botón
            local x, y = T.W / 2 - w / 2, 100
            VW.begin(app, x, y, w, h)
            T.text("Vesperial", x, y + 22, "display", 40, T.gold, w, "center")
            T.text("Un juego de luckicla", x, y + 74, "ui", 17, T.paper, w, "center")
            T.color(T.gold, .5); g.rectangle("fill", T.W / 2 - 60, y + 106, 120, 2)
            local cy = y + 124
            for i = 2, #S.CREDITS do
                local sec = S.CREDITS[i]
                T.text(sec[1], x, cy, "ui", 13, T.muted, w, "center")
                cy = cy + 20
                for _, line in ipairs(sec[2]) do
                    T.text(line, x + 20, cy, "body", 17, T.paper, w - 40, "center")
                    cy = cy + 22
                end
                cy = cy + 12
            end
            VW.button(app, "cr_back", "Volver", T.W / 2 - 100, y + h - 64, 200, 46, function() app.modal = nil end, {style="ghost"})
            VW.finish(app)
        end,
    }
end

-- Salir: tres pasos, con cariño
function S.quitModal(app, step)
    local texts = {
        {"¿Seguro?", "¿Quieres salir del juego?", {"No", function() app.modal = nil end, "ghost"}, {"Sí", function() app.modal = S.quitModal(app, 2) end, "danger"}},
        {"¿De verdad de verdad?", "¡Noo, quédate! Aún quedan cartas por descubrir y mesas por ganar.", {"Me quedo", function() app.modal = nil end, "gold"}, {"Que sí, que me voy", function() app.modal = S.quitModal(app, 3) end, "danger"}},
        {"Vale...", "Te guardamos la partida. Te echaremos de menos. Vuelve pronto.", nil, {"Cerrar", function() app:save(); love.event.quit() end, "danger"}},
    }
    local d = texts[step]
    return {
        outside = function() app.modal = nil end,
        draw = function()
            VW.dim(app, .75)
            local w = 480
            local nb, lb = T.lines(d[2], "body", 17, w - 60)
            local h = 30 + 40 + 14 + nb * lb + 30 + 48 + 26
            local x0, y0 = T.W / 2 - w / 2, math.floor(T.H / 2 - h / 2)
            VW.begin(app, x0, y0, w, h)
            T.text(d[1], x0, y0 + 26, "display", 30, T.gold, w, "center")
            T.text(d[2], x0 + 30, y0 + 80, "body", 17, T.paper, w - 60, "center")
            local by = y0 + 80 + nb * lb + 30
            if d[3] then
                VW.button(app, "q_a" .. step, d[3][1], T.W / 2 - 210, by, 200, 48, d[3][2], {style=d[3][3], size=16})
                VW.button(app, "q_b" .. step, d[4][1], T.W / 2 + 10, by, 200, 48, d[4][2], {style=d[4][3], size=15})
            else
                VW.button(app, "q_b" .. step, d[4][1], T.W / 2 - 100, by, 200, 48, d[4][2], {style=d[4][3], size=16})
            end
            VW.finish(app)
        end,
    }
end

function S.mousepressed(app, x, y, b)
    local OM = onlineMenu(app)
    if OM ~= nil and OM.mousepressed(app, x, y, b) then return true end
    if b == 1 then
        local i = cardAt(x, y)
        if i then held = {i = i, ox = x - rects[i].x, oy = y - rects[i].y}; return true end
    end
    return false
end
function S.mousereleased(app, x, y, b)
    if b == 1 then held = nil end
end
function S.textinput(app, text)
    local OM = onlineMenu(app)
    if OM then OM.textinput(app, text) end
end

function S.keypressed(app, key)
    local OM = onlineMenu(app)
    if OM then return OM.keypressed(app, key) end
    if key == "return" then
        if app.data.run then continueRun(app) else app:go("newrun") end
        return true
    end
    if key == "escape" then app.modal = S.quitModal(app, 1); return true end
end

return S
