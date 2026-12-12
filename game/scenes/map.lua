-- Mapa del acto: elegir el siguiente encuentro.
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local K = require("data.content")
local R = require("logic.run")
local Gd = require("ui.guide")
local RF = require("ui.runfx")
local g = love.graphics
local S = {}

local X0, DX = 150, 162
local function setCols(n) DX = n >= 7 and 162 or math.floor(980 / (n - 1)) end
local ROWS = {[1]=226, [2]=380, [3]=534}
local icons = {duel="swords", elite="skull", shop="bag", rest="fire", event="question", treasure="chest", boss="crown"}
-- art/ui/emblemas/<nombre>.png: si existe, sustituye al marco + icono de código del nodo
local emblemName = {duel="mapa_duelo", elite="mapa_elite", shop="mapa_tienda", rest="mapa_hoguera", event="mapa_evento", treasure="mapa_tesoro", boss="mapa_jefe"}
local colors = {duel={.85,.80,.78}, elite={1,.45,.4}, shop=T.gold, rest={1,.6,.3}, event={.65,.6,1}, treasure={1,.85,.45}, boss={1,.35,.35}}

local function nodePos(n)
    local y = ROWS[n.row]
    local jitter = ((n.col * 37 + n.row * 53) % 23) - 11
    if n.type == "boss" then return X0 + (n.col - 1) * DX + 10, 380 end
    return X0 + (n.col - 1) * DX, y + jitter
end

-- Movimiento en reposo de los lugares (solo el dibujo: la zona de clic no se mueve).
-- Flotan suave arriba y abajo con desfase por columna y fila; los que puedes elegir van algo más vivos
-- y el guardián late despacio (dos golpes y pausa). Devuelve el desplazamiento vertical y la escala.
local function idle(app, n, can, past)
    if not app.data.options.motion then return 0, 1 end
    local t = app.t
    if n.type == "boss" then
        local p = (t % 2.8) / 2.8
        local function bump(c) return math.max(0, 1 - math.abs(p - c) / .1) ^ 2 end
        return 0, 1 + .075 * (bump(.08) + .6 * bump(.26))
    end
    if past then return 0, 1 end
    local ph = n.col * .9 + n.row * 1.7
    if can then return math.sin(t * 2.6 + ph) * 3.5, 1 end
    return math.sin(t * 1.5 + ph) * 2, 1
end

function S.enter(app, args)
    S.t0 = app.t
    -- vista de solo lectura (desde un duelo, tienda...): no se puede elegir camino, solo mirar y volver
    S.peek = args and args.peek and args.back or nil
    local run = app.data.run
    if run and run.tutorial and not run.tutMap then
        run.tutMap = true
        Gd.say(app, {{text = "Soy Milo. Elige un duelo iluminado, cielo.", focus = {x=100, y=180, w=110, h=400}, arrow = true, tap = true}},
            {side = "right", skip = function() end})
    end
end

local function dotted(x1, y1, x2, y2, c, a, w, frac)
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx*dx + dy*dy)
    local n = math.floor(len / 12)
    local last = n - 1
    if frac then last = math.floor((n - 1) * frac) end
    for i = 1, last do
        local k = i / n
        local cx = x1 + dx * k
        local cy = y1 + dy * k + math.sin(k * math.pi) * 0
        -- puntos cuadrados en la rejilla de píxeles
        local P = 3
        local sx, sy = math.floor(cx / P) * P, math.floor(cy / P) * P
        local sz = (w or 2.2) >= 2.6 and 2 * P or P + 1
        T.color({.06,.04,.06}, math.min(1, a + .2))
        g.rectangle("fill", sx - 2, sy - 2, sz + 4, sz + 4)
        T.color(c, a)
        g.rectangle("fill", sx, sy, sz, sz)
    end
end

function S.draw(app)
    local run = app.data.run
    B.draw(app, "map", .3)
    setCols(R.cols(run))
    -- apertura del mapa (ui/runfx.lua): la niebla se abre desde donde estás y los lugares y caminos aparecen poco a poco
    local rv = (not S.peek) and RF.mapState(app) or nil
    local ox, oy = X0, 380
    if run.pos then
        local pn = R.node(run, run.pos.col, run.pos.row)
        if pn then ox, oy = nodePos(pn) end
    end
    local function nodeT(x, y)   -- instante (0-1) en que aparece un lugar: antes los más cercanos al origen
        local d = math.sqrt((x - ox) ^ 2 + (y - oy) ^ 2)
        return .06 + .5 * math.min(1, d / 1150)
    end
    local function ease(k) k = math.max(0, math.min(1, k)); return 1 - (1 - k) ^ 3 end
    local revealAll = rv and rv.motion
    U.runBar(app, {back=S.peek})
    T.rrect(40, 72, 640, 70, 10, {.04,.03,.06}, .78)
    T.rrect(150, 652, 980, 44, 10, {.04,.03,.06}, .78)
    if S.peek then
        T.text("Tu camino", 56, 82, "display", 30, T.paper)
        T.text("Vista del mapa: aquí ves lo que llevas hecho y lo que queda.", 58, 118, "ui", 15, T.muted)
    else
        T.text("Elige tu camino", 56, 82, "display", 30, T.paper)
        T.text("Pulsa uno de los lugares iluminados. Los caminos solo avanzan hacia la derecha.", 58, 118, "ui", 15, T.muted)
    end
    local reach = {}
    if not S.peek then for _, n in ipairs(R.reachable(run)) do reach[n] = true end end
    -- Experto: niebla. Solo se ve la siguiente columna; lo de más allá es un misterio.
    local fogFrom = run.difficulty == "Experto" and ((run.pos and run.pos.col or 0) + 2) or math.huge
    local function hidden(n) return n.col >= fogFrom end
    -- caminos
    for c = 1, R.cols(run) - 1 do
        for _, n in pairs(run.map[c]) do
            local x1, y1 = nodePos(n)
            for _, r2 in ipairs(n.next) do
                local m = R.node(run, c + 1, r2)
                if m then
                    local x2, y2 = nodePos(m)
                    local frac
                    local ax, ay, bx, by = x1, y1, x2, y2
                    if revealAll then
                        local ta, tb = nodeT(x1, y1), nodeT(x2, y2)
                        if ta > tb then ax, ay, bx, by = x2, y2, x1, y1; ta, tb = tb, ta end
                        frac = math.max(0, math.min(1, (rv.p - ta) / (tb - ta + .14)))
                    end
                    local walked = run.visited[c] == n.row and run.visited[c + 1] == r2
                    local open = run.pos and run.pos.col == c and run.pos.row == n.row and reach[m]
                    if walked then dotted(ax, ay, bx, by, T.gold, .95, 3, frac)
                    elseif open then dotted(ax, ay, bx, by, T.gold, .55 + .3 * math.sin(app.t * 4), 2.6, frac)
                    elseif hidden(m) then dotted(ax, ay, bx, by, {.45,.40,.50}, .22, 2, frac)
                    else dotted(ax, ay, bx, by, {.62,.55,.66}, .75, 2, frac) end
                end
            end
        end
    end
    -- nodos
    local hovered
    for c = 1, R.cols(run) do
        for _, n in pairs(run.map[c]) do
            local x, y = nodePos(n)
            local r = n.type == "boss" and 46 or 30
            local visited = run.visited[c] == n.row
            local past = run.pos and c <= run.pos.col and not visited
            local can = reach[n]
            local over = can and ((app.mx - x) ^ 2 + (app.my - y) ^ 2 < (r + 6) ^ 2)
            local col = colors[n.type]
            local bob, beat = idle(app, n, can, past)
            local oldGA = T.gAlpha
            local popped = false
            if revealAll then
                local k = ease((rv.p - nodeT(x, y)) / .3)
                T.gAlpha = oldGA * k
                g.push(); g.translate(x, y); local sc = .55 + .45 * k + .12 * math.sin(k * math.pi); g.scale(sc, sc); g.translate(-x, -y)
                popped = true
            end
            if can then
                local p = math.sin(app.t * 3 + c) * .5 + .5
                local gk = n.type == "rest" and .4 or 1   -- la hoguera brillaba demasiado
                T.glow(x, y + bob, r * 2.4, col, (.25 + .25 * p + (over and .3 or 0)) * gk)
            end
            local scale = (over and 1.12 or 1) * beat
            local P = 3
            local rr = math.floor(r * scale / P) * P
            local sx, sy = math.floor(x / P + .5) * P, math.floor(y / P + .5) * P   -- sitio fijo (sombra)
            local qx, qy = sx, math.floor((y + bob) / P + .5) * P
            local fogNode = hidden(n) and not can and not visited
            local frameImg = T.image(n.type == "boss" and "art/mapa/marco_jefe.png" or (can and "art/mapa/marco_activo.png") or "art/mapa/marco.png")
            -- guardián y élite: el mismo marco que en el combate (roundPortrait con su corona), que ya lleva su sombra suave
            local foe = (n.type == "boss" or n.type == "elite") and n.enemy and K.enemyById[n.enemy] or nil
            local portrait = foe and (foe.portrait or (not foe.mod and ("art/retratos/" .. (foe.face or foe.id) .. ".png")) or nil)
            if not (foe and not fogNode) then
                -- sombra suave abajo a la derecha (como en las cartas y los paneles)
                T.softShadow(sx, sy, rr + 2 * P, (past and .3 or .5))
            end
            if fogNode then
                -- niebla: disco de píxeles apagado con un «?»
                T.color({.04,.03,.06}, .9); V.pixelDisc(qx, qy, rr + P, P)
                T.color({.10,.08,.14}, .9); V.pixelDisc(qx, qy, rr - P, P)
                T.text("?", qx - rr, qy - 14, "display", n.type == "boss" and 34 or 26, {.62,.55,.70}, rr * 2, "center")
                if n.type == "boss" then V.bossFrame(qx, qy, (rr - 2 * P) * V.BOSS_K, .85) end   -- el jefe oculto también lleva su marco
            elseif foe then
                local boss = n.type == "boss"
                V.roundPortrait(qx, qy, rr - 2 * P, boss and {.80,.62,.20} or {.72,.26,.26}, portrait, foe.art, past and .4 or 1,
                    boss and "boss" or "elite", true)
            elseif T.emblem(emblemName[n.type]) then
                T.drawEmblem(emblemName[n.type], qx, qy, rr * 1.25, past and .45 or (can and 1 or .8), 0, true)
            else
                local ring = visited and T.gold or can and col or {.42,.36,.50}
                if n.type == "boss" and V.bossFrame(qx, qy, (rr - 2 * P) * V.BOSS_K, past and .5 or 1) then
                    -- marco pintado del jefe, centrado en su hueco (como en el combate)
                elseif frameImg then
                    T.drawFit(frameImg, qx, qy, rr * 1.25, past and .5 or 1)
                else
                    -- marco en pixel art: contorno, anillo con luz y sombra, fondo oscuro
                    local O = {.04,.02,.05}
                    T.color(O, past and .6 or 1); V.pixelDisc(qx, qy, rr + 2 * P, P)
                    T.color(T.mix(ring, {0,0,0}, .45), past and .5 or 1); V.pixelDisc(qx, qy + P, rr + P, P)
                    T.color(T.mix(ring, {1,1,1}, .25), past and .5 or 1); V.pixelDisc(qx, qy - P, rr + P, P)
                    T.color(ring, past and .5 or 1); V.pixelDisc(qx, qy, rr, P)
                    T.color(O, past and .6 or 1); V.pixelDisc(qx, qy, rr - P, P)
                    T.color(visited and {.30,.22,.14} or {.11,.08,.15}, past and .5 or 1); V.pixelDisc(qx, qy, rr - 2 * P, P)
                end
                T.icon(icons[n.type], qx, qy, r * .55 * scale, col, past and .35 or (can and 1 or .75))
            end
            if visited then V.pixelGem(qx + rr * .75, qy - rr * .75, P, T.gold) end
            if popped then g.pop(); T.gAlpha = oldGA end
            if over then hovered = n end
            if can then
                T.hit(app, x - r, y - r, r * 2, r * 2, function()
                    R.enter(run, n, app.data)
                    app:save()
                    local to = ({fight="combat", shop="shop", rest="rest", event="event", reward="reward"})[run.screen]
                    app:go(to or "map")
                end)
            end
        end
    end
    -- semilla de la expedición (arriba a la derecha, con botón para copiarla)
    U.seedChip(app, 1256, 70, run, "map_seed")
    -- columna actual
    if run.pos then
        local x = X0 + (run.pos.col - 1) * DX
        T.text("Estás aquí", x - 60, 610, "ui", 13, T.gold, 120, "center")
    end
    if hovered then
        local info = K.nodeTypes[hovered.type]
        local title = info.name
        local body = info.text
        if hovered.enemy then
            local e = K.enemyById[hovered.enemy]
            S.hoverEnemy = e
            title = info.name .. ": " .. e.name
            body = body .. "\n\nVida " .. e.hp .. (e.passive and (" · " .. e.passive) or "")
        end
        T.tooltip(app, title, body)
    end
    -- leyenda
    local lx = 170
    for _, k in ipairs({"duel", "elite", "event", "shop", "rest", "treasure", "boss"}) do
        -- el mismo emblema que en el mapa (si existe); si no, el icono de siempre
        if T.emblem(emblemName[k]) then T.drawEmblem(emblemName[k], lx, 676, 15, 1, 0, true)
        else T.icon(icons[k], lx, 676, 10, colors[k]) end
        T.text(K.nodeTypes[k].name, lx + 16, 666, "ui", 14, T.muted)
        lx = lx + 140
    end
    RF.mapFog(app, rv, ox, oy)
end

return S
