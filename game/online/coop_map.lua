-- Mapa de la expedición conjunta: cada jugador vota el siguiente lugar y se ve quién vota qué.
-- Reutiliza el aspecto del mapa del juego (marcos, iconos, caminos punteados, jefe latiendo).
local T = require("ui.theme")
local V = require("ui.cardview")
local K = require("data.content")
local CU = require("online.coop_ui")
local UI = require("online.ui")
local g = love.graphics

local M = {}

local X0, DX = 150, 162
local ROWS = {[1] = 206, [2] = 332, [3] = 458}
local icons = {duel = "swords", elite = "skull", shop = "bag", rest = "fire", event = "question", treasure = "chest", boss = "crown"}
local emblemName = {duel = "mapa_duelo", elite = "mapa_elite", shop = "mapa_tienda", rest = "mapa_hoguera", event = "mapa_evento", treasure = "mapa_tesoro", boss = "mapa_jefe"}
local colors = {duel = {.85,.80,.78}, elite = {1,.45,.4}, shop = T.gold, rest = {1,.6,.3}, event = {.65,.6,1}, treasure = {1,.85,.45}, boss = {1,.35,.35}}

local function setCols(n) DX = n >= 7 and 162 or math.floor(980 / math.max(1, n - 1)) end

local function nodePos(n)
    local y = ROWS[n.row] or 326
    local jitter = ((n.col * 37 + n.row * 53) % 23) - 11
    if n.type == "boss" then return X0 + (n.col - 1) * DX + 10, 326 end
    return X0 + (n.col - 1) * DX, y + jitter
end
M.nodePos = nodePos

-- Movimiento en reposo (igual que el mapa del juego).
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

local function dotted(x1, y1, x2, y2, c, a, w)
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    local n = math.floor(len / 12)
    for i = 1, n - 1 do
        local k = i / n
        local P = 3
        local sx, sy = math.floor((x1 + dx * k) / P) * P, math.floor((y1 + dy * k) / P) * P
        local sz = (w or 2.2) >= 2.6 and 2 * P or P + 1
        T.color({.06,.04,.06}, math.min(1, a + .2))
        g.rectangle("fill", sx - 2, sy - 2, sz + 4, sz + 4)
        T.color(c, a)
        g.rectangle("fill", sx, sy, sz, sz)
    end
end

local function nodeAt(map, col, row) local c = map.map[col]; return c and c[row] end

-- S: escena (S.view, S.client, S.act(action, cb), S.votes[uid] = fila, S.voteT[uid] = instante)
-- res: resultado de la votación que se está mostrando {row, col, tie, t0} (opcional)
function M.draw(S, app, mv, res)
    local v = S.view
    local B = require("ui.backdrop")
    B.draw(app, "map", .3)
    CU.topBar(app, S, {leave = function() CU.confirmLeave(app, function() S.leave() end) end})
    setCols(mv.cols or 7)
    local live = not res and v.phase == "map"
    -- título
    T.rrect(40, 72, 640, 66, 10, {.04,.03,.06}, .78)
    if res then
        T.text(res.tie and "Empate: decide el azar" or "El camino está elegido", 56, 82, "display", 30, T.paper)
        T.text("Seguís hacia el lugar más votado.", 58, 118, "ui", 15, T.muted)
    else
        T.text("Elegid vuestro camino", 56, 82, "display", 30, T.paper)
        T.text("Cada uno vota un lugar. Gana el más votado y el empate lo decide el azar.", 58, 118, "ui", 15, T.muted)
    end
    -- a quién queda por votar
    local pending = 0
    for _, tm in ipairs(v.team) do
        if not tm.abandoned and not tm.away and not S.votes[tm.user_id] then pending = pending + 1 end
    end
    if live then
        local txt = pending == 0 and "Todos han votado" or ("Faltan " .. pending .. (pending == 1 and " voto" or " votos"))
        T.rrect(700, 84, 230, 34, 17, {.04,.03,.06}, .8)
        T.text(txt, 700, 91, "ui", 15, pending == 0 and T.green or T.muted, 230, "center")
    end
    local reach = {}
    if live then for _, r in ipairs(mv.reachable or {}) do reach[r] = true end end
    local nextCol = (mv.pos and mv.pos.col or 0) + 1
    local voteCol = res and res.col or nextCol
    -- caminos
    for c = 1, (mv.cols or 1) - 1 do
        for _, n in pairs(mv.map[c] or {}) do
            local x1, y1 = nodePos(n)
            for _, r2 in ipairs(n.next or {}) do
                local m = nodeAt(mv, c + 1, r2)
                if m then
                    local x2, y2 = nodePos(m)
                    local walked = mv.visited[c] == n.row and mv.visited[c + 1] == r2
                    local open = mv.pos and mv.pos.col == c and mv.pos.row == n.row and reach[r2] and m.col == nextCol
                    if walked then dotted(x1, y1, x2, y2, T.gold, .95, 3)
                    elseif open then dotted(x1, y1, x2, y2, T.gold, .55 + .3 * math.sin(app.t * 4), 2.6)
                    else dotted(x1, y1, x2, y2, {.62,.55,.66}, .75, 2) end
                end
            end
        end
    end
    -- votos por fila de la columna siguiente
    local byRow = {}
    for uid, row in pairs(S.votes) do
        byRow[row] = byRow[row] or {}
        byRow[row][#byRow[row] + 1] = uid
    end
    for _, list in pairs(byRow) do table.sort(list) end
    -- nodos
    local hovered
    for c = 1, (mv.cols or 1) do
        for _, n in pairs(mv.map[c] or {}) do
            local x, y = nodePos(n)
            local r = n.type == "boss" and 46 or 30
            local visited = mv.visited[c] == n.row
            local past = mv.pos and c <= mv.pos.col and not visited
            local can = reach[n.row] and n.col == nextCol
            local chosen = res and res.col == n.col and res.row == n.row
            local over = can and ((app.mx - x) ^ 2 + (app.my - y) ^ 2 < (r + 6) ^ 2) and not app.modal
            local col = colors[n.type]
            local bob, beat = idle(app, n, can, past)
            local voted = byRow[n.row] and n.col == voteCol and #byRow[n.row] or 0
            if can then
                local p = math.sin(app.t * 3 + c) * .5 + .5
                T.glow(x, y + bob, r * 2.4, col, .25 + .25 * p + (over and .3 or 0) + math.min(.3, voted * .1))
            end
            if chosen then
                local k = app.data.options.motion and math.min(1, (app.t - res.t0) / .6) or 1
                T.glow(x, y + bob, r * (2.4 + 1.6 * k), T.gold, .55 * (1 - k * .3))
            end
            local scale = (over and 1.12 or 1) * beat * (chosen and 1.12 or 1)
            local P = 3
            local rr = math.floor(r * scale / P) * P
            local sx, sy = math.floor(x / P + .5) * P, math.floor(y / P + .5) * P
            local qx, qy = sx, math.floor((y + bob) / P + .5) * P
            local dim = res and not chosen and n.col == res.col
            local frameImg = T.image(n.type == "boss" and "art/mapa/marco_jefe.png" or (can and "art/mapa/marco_activo.png") or "art/mapa/marco.png")
            T.color({0,0,0}, .5); V.pixelDisc(sx + P, sy + 2 * P, rr + 2 * P, P)
            if n.type == "boss" then
                local enemy = K.enemyById[n.enemy]
                if enemy then
                    V.roundPortrait(qx, qy, rr - 2 * P, {.80,.62,.20}, enemy.portrait or (not enemy.mod and ("art/retratos/" .. (enemy.face or enemy.id) .. ".png")) or nil,
                        enemy.art, past and .4 or (dim and .5 or 1), "boss")
                else
                    V.bossFrame(qx, qy, (rr - 2 * P) * V.BOSS_K, past and .4 or (dim and .5 or 1))
                end
            elseif T.emblem(emblemName[n.type]) then
                -- art/ui/emblemas/mapa_<tipo>.png sustituye al marco + icono de código (igual que en el mapa normal)
                T.drawEmblem(emblemName[n.type], qx, qy, rr * 1.25, past and .45 or (dim and .4 or (can and 1 or .8)), 0, true)
            else
                local ring = visited and T.gold or can and col or {.42,.36,.50}
                local al = past and .5 or (dim and .45 or 1)
                if frameImg then
                    T.drawFit(frameImg, qx, qy, rr * 1.25, al)
                else
                    local O = {.04,.02,.05}
                    T.color(O, al); V.pixelDisc(qx, qy, rr + 2 * P, P)
                    T.color(T.mix(ring, {0,0,0}, .45), al); V.pixelDisc(qx, qy + P, rr + P, P)
                    T.color(T.mix(ring, {1,1,1}, .25), al); V.pixelDisc(qx, qy - P, rr + P, P)
                    T.color(ring, al); V.pixelDisc(qx, qy, rr, P)
                    T.color(O, al); V.pixelDisc(qx, qy, rr - P, P)
                    T.color(visited and {.30,.22,.14} or {.11,.08,.15}, al); V.pixelDisc(qx, qy, rr - 2 * P, P)
                end
                T.icon(icons[n.type], qx, qy, r * .55 * scale, col, past and .35 or (can and 1 or (dim and .4 or .75)))
            end
            if visited then V.pixelGem(qx + rr * .75, qy - rr * .75, P, T.gold) end
            if over then hovered = n end
            -- quién ha votado este lugar
            if n.col == voteCol and byRow[n.row] then
                CU.voteBubbles(app, S, byRow[n.row], qx, qy - rr - 24, 26, S.voteT)
            end
            if can and not S.client:busy() then
                T.hit(app, x - r, y - r, r * 2, r * 2, function() S.vote(n.row) end)
            end
        end
    end
    -- «Estás aquí»
    if mv.pos then
        local x = X0 + (mv.pos.col - 1) * DX
        T.text("Estáis aquí", x - 60, 518, "ui", 13, T.gold, 120, "center")
    end
    -- placas del equipo (quién ha votado)
    local n = #v.team
    local pw, ph, gap = 288, 64, 16
    local gx = math.floor((T.W - (n * pw + (n - 1) * gap)) / 2)
    for i, tm in ipairs(v.team) do
        local voted = S.votes[tm.user_id]
        local st, sc
        if tm.abandoned or tm.away then st = nil
        elseif voted or res then st, sc = "Ha votado", T.green      -- al mostrar el resultado ya votaron todos (o el azar)
        elseif live then st, sc = "Pensando...", T.muted end
        CU.plate(app, gx + (i - 1) * (pw + gap), 560, pw, ph, tm, {mine = tm.user_id == v.you, statusText = st, statusColor = sc,
            pulse = voted ~= nil and live, profile = true})
    end
    if hovered then
        local info = K.nodeTypes[hovered.type]
        local title, body = info.name, info.text
        if hovered.enemy then
            local e = K.enemyById[hovered.enemy]
            if e then
                title = info.name .. ": " .. e.name
                body = body .. "\n\nVida " .. e.hp .. (e.passive and (" · " .. e.passive) or "")
                if hovered.type == "boss" then body = body .. "\n\nEn la expedición conjunta el guardián es más duro: doble línea de carriles, más maná y varias fases." end
            end
        end
        T.tooltip(app, title, body)
    end
    -- leyenda
    local lx = 170
    for _, k in ipairs({"duel", "elite", "event", "shop", "rest", "treasure", "boss"}) do
        T.icon(icons[k], lx, 676, 10, colors[k])
        T.text(K.nodeTypes[k].name, lx + 16, 666, "ui", 14, T.muted)
        lx = lx + 140
    end
end

return M
