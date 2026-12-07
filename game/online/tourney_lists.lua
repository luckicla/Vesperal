-- Torneos: tablas de clasificación (liguilla, suizo, grupos) y jornadas con sus partidas, con desplazamiento vertical.
-- Todo sale de bracket.tables / bracket.rounds (los calcula el servidor). Usa retratos y fuentes del juego.
local I = require("online.i18n_torneos")
local T = require("ui.theme")
local U = require("ui.common")
local UI = require("online.ui")
local Model = require("online.tourney_model")
local D = require("online.tourney_draw")
local g = love.graphics

local Ls = {}

local function clamp(x, a, b) return math.max(a, math.min(b, x)) end

-- Desplazamiento vertical -----------------------------------------------------------------------------------------------
function Ls.scroll() return {y = 0, target = 0, max = 0, drag = nil} end

function Ls.update(app, sc, content, view, dt)
    sc.max = math.max(0, content - view)
    sc.target = clamp(sc.target, 0, sc.max)
    sc.y = sc.y + (sc.target - sc.y) * math.min(1, (dt or app.dt) * 14)
    if math.abs(sc.y - sc.target) < .1 then sc.y = sc.target end
end

function Ls.wheel(sc, dy) sc.target = clamp(sc.target - dy * 60, 0, math.max(0, sc.max)) end

-- Barra de desplazamiento vertical (la misma forma que la horizontal del juego).
function Ls.bar(app, sc, x, y, h)
    if sc.max <= 0 then return end
    local P = 3
    T.color({.04,.02,.05}); g.rectangle("fill", x, y, 3 * P, h)
    T.color({.16,.12,.22}); g.rectangle("fill", x + P, y + P, P, h - 2 * P)
    local kh = math.max(12 * P, h * h / (h + sc.max))
    local ky = y + (h - kh) * (sc.y / sc.max)
    T.color({.04,.02,.05}); g.rectangle("fill", x - P, ky, 5 * P, kh)
    T.color(T.gold); g.rectangle("fill", x, ky + P, 3 * P, kh - 2 * P)
    T.color({1,.95,.7}); g.rectangle("fill", x, ky + P, P, kh - 2 * P)
    if T.inside(x - 2 * P, y, 7 * P, h, app.mx, app.my) and love.mouse.isDown(1) and not sc.drag then
        sc.target = clamp((app.my - y - kh / 2) / (h - kh) * sc.max, 0, sc.max)
    end
end

-- Tablas ------------------------------------------------------------------------------------------------------------------
local ROW_H, HEAD_H = 34, 26

-- Alto de una tabla con n filas.
function Ls.tableHeight(n) return HEAD_H + n * ROW_H + 6 end

local function cell(txt, x, y, w, c, a, kind, size)
    T.text(txt, x, y, kind or "ui", size or 14, c or T.paper, w, "center", a)
end

-- Una tabla de clasificación. rows = bracket.tables.*; opts = {title, advance = n clasificados, swiss = bool}.
function Ls.drawTable(app, ctx, rows, x, y, w, opts)
    opts = opts or {}
    local h = Ls.tableHeight(#rows)
    T.rrect(x - 1, y - 1, w + 2, h + 2, 8, {.30,.24,.38}, .9)
    T.rrect(x, y, w, h, 7, {.075,.055,.105}, .95)
    -- cabecera
    T.rrect(x + 2, y + 2, w - 4, HEAD_H - 2, 5, {.045,.032,.07}, 1)
    local cols = {{"#", 36}, {"", 30}, {"Jugador", 0}, {"PJ", 38}, {"G", 38}, {"P", 38}, {"Pts", 46}, {"+/-", 46}}
    if opts.swiss then cols[#cols + 1] = {"Bch", 46} end
    local fixed = 0
    for _, c in ipairs(cols) do fixed = fixed + c[2] end
    local nameW = math.max(80, w - fixed - 24)
    local cx = x + 10
    local pos = {}
    for i, c in ipairs(cols) do
        local cw = c[2] == 0 and nameW or c[2]
        pos[i] = {x = cx, w = cw}
        if c[1] ~= "" then
            T.spaced(c[1], cx, y + 6, "ui", 11, T.muted, cw, i == 3 and "left" or "center", .12, .95)
        end
        cx = cx + cw
    end
    if opts.title then
        -- el título va sobre la tabla, en el hueco que deja quien la llama
    end
    for i, r in ipairs(rows) do
        local ry = y + HEAD_H + (i - 1) * ROW_H
        local mine = r.user_id == ctx.me
        local out = r.dropped
        local qual = opts.advance and r.rank and r.rank <= opts.advance
        if mine then T.rrect(x + 3, ry + 1, w - 6, ROW_H - 2, 5, {.28,.20,.09}, 1) end
        if i % 2 == 0 and not mine then T.color({1,1,1}, .03); g.rectangle("fill", x + 4, ry + 1, w - 8, ROW_H - 2) end
        if qual then T.color(T.green, .9); g.rectangle("fill", x + 3, ry + 4, 3, ROW_H - 8) end
        local a = out and .45 or 1
        cell(tostring(r.rank or i), pos[1].x, ry + 8, pos[1].w, qual and T.green or T.muted, a, "bold", 14)
        D.portrait(app, ctx.players[r.user_id], pos[2].x + 4, ry + 5, ROW_H - 10, a, mine)
        local nm = UI.fit(Model.nameOf(ctx.players, r.user_id), "ui", 15, pos[3].w - 6)
        UI.userText(nm, pos[3].x + 4, ry + 8, "ui", 15, mine and T.gold or T.paper, nil, nil, a)
        -- pulsar a un jugador abre su ficha con sus cosméticos
        if ctx.clip then
            require("online.profileview").hit(app, ctx.players[r.user_id] or {user_id = r.user_id}, pos[2].x, ry + 2,
                pos[3].x + pos[3].w - pos[2].x, ROW_H - 4, {clip = ctx.clip})
        end
        if r.dropped then
            local tw = UI.userWidth(nm, "ui", 15)
            if tw + 70 < pos[3].w then T.text("RETIRADO", pos[3].x + 4 + tw + 8, ry + 11, "ui", 10, T.red, nil, nil, .9) end
        end
        cell(tostring(r.played or 0), pos[4].x, ry + 8, pos[4].w, T.muted, a)
        cell(tostring(r.wins or 0), pos[5].x, ry + 8, pos[5].w, T.paper, a)
        cell(tostring(r.losses or 0), pos[6].x, ry + 8, pos[6].w, T.paper, a)
        cell(tostring(r.points or 0), pos[7].x, ry + 8, pos[7].w, T.gold, a, "bold", 15)
        local diff = (r.gw or 0) - (r.gl or 0)
        cell((diff > 0 and "+" or "") .. diff, pos[8].x, ry + 8, pos[8].w, diff > 0 and T.green or (diff < 0 and T.red or T.muted), a)
        if opts.swiss then cell(tostring(r.buch or 0), pos[9].x, ry + 8, pos[9].w, T.muted, a) end
    end
    return h
end

-- Varias tablas (los grupos) en una cuadrícula de 1 o 2 columnas dentro de un área con desplazamiento.
-- Devuelve el alto total del contenido.
function Ls.drawGroups(app, ctx, tables, x, y, w, sc)
    local cols = (w >= 880 and #tables > 1) and 2 or 1
    local gap = 18
    local cw = (w - gap * (cols - 1)) / cols
    local ys = {}
    for c = 1, cols do ys[c] = 0 end
    for i, t in ipairs(tables) do
        -- la columna más baja
        local c = 1
        for k = 2, cols do if ys[k] < ys[c] then c = k end end
        local tx = x + (c - 1) * (cw + gap)
        local ty = y + ys[c] - sc.y
        T.spaced(t.title, tx + 6, ty + 2, "ui", 14, T.gold, cw, "left", .22, .95)
        if t.advance then
            T.text(I.f("Pasan %d", t.advance), tx, ty + 2, "ui", 12, T.green, cw - 6, "right")
        end
        Ls.drawTable(app, ctx, t.rows, tx, ty + 24, cw, {advance = t.advance})
        ys[c] = ys[c] + 24 + Ls.tableHeight(#t.rows) + 16
    end
    local total = 0
    for c = 1, cols do total = math.max(total, ys[c]) end
    return total
end

-- Jornadas --------------------------------------------------------------------------------------------------------------

-- Rondas de la lista (según formato).
function Ls.roundsFor(bracket)
    local stage = bracket.format == "round_robin" and "league" or (bracket.format == "swiss" and "swiss" or "group")
    return Model.stageRounds(bracket, stage), stage
end

-- La primera ronda con partidas sin terminar (o la última).
function Ls.currentRound(rounds)
    for i, r in ipairs(rounds) do
        for _, m in ipairs(r.matches) do if not Model.finished(m) then return i end end
    end
    return math.max(1, #rounds)
end

local CARD_W, CARD_H = 288, 84
Ls.CARD_W, Ls.CARD_H = CARD_W, CARD_H

local REASON = {no_show = "No se presentó", walkover = "Incomparecencia", both_absent = "Ausentes", abandoned = "Abandono",
    timeout = "Tiempo", withdrawn = "Retirada"}

local function cardRow(app, ctx, m, side, x, y, w, t)
    local uid = m[side]
    local win = m.status == "done" and uid and m.winner == uid
    local lose = m.status == "done" and uid and m.loser == uid
    local a = lose and .5 or 1
    if win then
        T.rrect(x, y, w, 26, 4, {.30,.21,.09}, 1)
        T.color(T.gold, .9); g.rectangle("fill", x, y + 2, 3, 22)
    end
    if uid then
        D.portrait(app, ctx.players[uid], x + 8, y + 3, 20, a, uid == ctx.me)
        local sc = m.score and (side == "a" and m.score.a or m.score.b)
        local nameW = w - 8 - 20 - 10 - (sc and 26 or 8)
        local nm = UI.fit(Model.nameOf(ctx.players, uid), "ui", 14, nameW)
        UI.userText(nm, x + 36, y + 5, "ui", 14, win and T.gold or (uid == ctx.me and T.paper or {.90,.86,.80}), nil, nil, a)
        if ctx.clip then
            require("online.profileview").hit(app, ctx.players[uid] or {user_id = uid}, x + 4, y + 1, nameW + 34, 24, {clip = ctx.clip})
        end
        if sc then T.text(tostring(sc), x + w - 28, y + 5, "bold", 14, win and T.gold or T.muted, 20, "right", a) end
    else
        T.text(m.status == "bye" and "Descansa" or "Por decidir", x + 36, y + 6, "ui", 13, T.faint)
    end
end

-- Una partida de una jornada.
function Ls.drawCard(app, ctx, m, x, y, label)
    local mine = m.a == ctx.me or m.b == ctx.me
    local playing = m.status == "playing"
    local border = mine and T.gold or T.line
    if playing then border = T.mix(T.blue, {1,1,1}, .3 * (math.sin(app.t * 5) * .5 + .5)) end
    T.rrect(x, y + 4, CARD_W, CARD_H, 7, {0,0,0}, .35)
    T.rrect(x - 1.5, y - 1.5, CARD_W + 3, CARD_H + 3, 8, border, 1)
    T.rrect(x, y, CARD_W, CARD_H, 7, {.105,.078,.145}, 1)
    T.rrect(x + 2, y + 2, CARD_W - 4, 15, 4, {.065,.045,.095}, 1)
    if label then T.text(label, x + 8, y + 3, "ui", 11, T.muted, CARD_W - 120, "left") end
    local st = m.status == "playing" and "EN JUEGO" or (m.status == "done" and (REASON[m.reason or ""] or "FINAL")) or
        (m.status == "bye" and "DESCANSA" or "PENDIENTE")
    if m.status == "done" and not REASON[m.reason or ""] then st = "FINAL" end
    local col = playing and T.blue or T.faint
    T.text(st, x + 8, y + 3, "ui", 11, col, CARD_W - 16, "right", playing and (.7 + .3 * math.sin(app.t * 6)) or .9)
    cardRow(app, ctx, m, "a", x + 4, y + 20, CARD_W - 8)
    T.color({1,1,1}, .06); g.rectangle("fill", x + 8, y + 46, CARD_W - 16, 1)
    cardRow(app, ctx, m, "b", x + 4, y + 52, CARD_W - 8)
end

-- Selector de rondas + cuadrícula de partidas de la ronda elegida, con desplazamiento.
-- state = {sel = índice}. Devuelve el alto del contenido de la cuadrícula.
function Ls.drawRounds(app, ctx, rounds, state, x, y, w, h, sc)
    if #rounds == 0 then
        T.text("Todavía no hay jornadas.", x, y + 30, "ui", 18, T.muted, w, "center")
        return 0
    end
    state.sel = clamp(state.sel or Ls.currentRound(rounds), 1, #rounds)
    -- fichas de ronda (se reparten en filas si hay muchas)
    local chipW, chipH, gap = 56, 32, 8
    local perRow = math.max(1, math.floor((w + gap) / (chipW + gap)))
    local rows = math.ceil(#rounds / perRow)
    for i, r in ipairs(rounds) do
        local rx = x + ((i - 1) % perRow) * (chipW + gap)
        local ry = y + math.floor((i - 1) / perRow) * (chipH + gap)
        local all = true
        for _, m in ipairs(r.matches) do if not Model.finished(m) then all = false end end
        local label = (rounds[1].stage == "swiss" and "R" or "J") .. r.round
        T.button(app, "tl_r" .. i, label, rx, ry, chipW, chipH, function() state.sel = i; sc.target = 0 end,
            {style = (state.sel == i) and "gold" or (all and "ghost" or "normal"), size = 14, selected = state.sel == i, r = 6})
    end
    local top = y + rows * (chipH + gap) + 6
    -- cuadrícula
    local r = rounds[state.sel]
    local cols = math.max(1, math.floor((w + 16) / (CARD_W + 16)))
    local rowsN = math.ceil(#r.matches / cols)
    local content = rowsN * (CARD_H + 18)
    local viewH = y + h - top
    Ls.update(app, sc, content, viewH, app.dt)
    U.scissorVirtual(x - 6, top - 4, w + 12 + 20, viewH + 8)
    local ox = x + (w - (cols * CARD_W + (cols - 1) * 16)) / 2
    for i, m in ipairs(r.matches) do
        local cx = ox + ((i - 1) % cols) * (CARD_W + 16)
        local cy = top + math.floor((i - 1) / cols) * (CARD_H + 18) - sc.y
        if cy + CARD_H > top - 10 and cy < top + viewH + 10 then
            local label = nil
            if m.group ~= nil then label = I.f("Grupo %s", string.char(65 + m.group)) end
            Ls.drawCard(app, ctx, m, cx, cy, label)
        end
    end
    g.setScissor()
    Ls.bar(app, sc, x + w + 6, top, viewH)
    return content
end

return Ls
