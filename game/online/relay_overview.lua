-- Vista general de la partida de relevos: todas las mesas en pequeño con su estado, el banquillo y la
-- animación de rotación (los retratos viajan de una silla a otra mientras las mesas se iluminan).
-- Solo dibuja; la escena (scenes/relay.lua) le da la vista del servidor y recibe los clics.
local T = require("ui.theme")
local V = require("ui.cardview")
local X = require("ui.fx")
local UI = require("online.ui")
local H = require("online.relay_hud")
local Auth = require("online.auth")
local g = love.graphics

local O = {}

local AX, AY, AW, AH = 40, 124, 1200, 504      -- zona de las mesas (bajo el marcador)
local GAP = 22

local function ease(t) t = math.max(0, math.min(1, t)); return t * t * (3 - 2 * t) end
local function easeOut(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

-- Rejilla de n mesas: devuelve {x, y, w, h} por mesa (índice 1-based), centradas en la zona.
function O.layout(n)
    local cols = n <= 3 and n or (n == 4 and 2 or 3)
    local rows = math.ceil(n / cols)
    local cw = math.min(n <= 2 and 540 or 380, (AW - GAP * (cols - 1)) / cols)
    local ch = math.min(n <= 2 and 330 or 236, (AH - GAP * (rows - 1)) / rows)
    local totW = cols * cw + (cols - 1) * GAP
    local totH = rows * ch + (rows - 1) * GAP
    local x0, y0 = AX + (AW - totW) / 2, AY + (AH - totH) / 2
    local out = {}
    for i = 1, n do
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
        -- última fila incompleta: centrada
        local inRow = math.min(cols, n - r * cols)
        local off = (cols - inRow) * (cw + GAP) / 2
        out[i] = {x = x0 + c * (cw + GAP) + (r == rows - 1 and off or 0), y = y0 + r * (ch + GAP), w = cw, h = ch}
    end
    return out
end

-- Datos de una fila (silla) dentro de la tarjeta de una mesa: arriba el otro equipo y abajo el tuyo.
local HEAD = 32
local function rowRect(rc, row)
    local rh = (rc.h - HEAD - 12) / 2
    return rc.x + 12, rc.y + HEAD + (row - 1) * rh, rc.w - 24, rh
end

-- Posición del retrato de la silla `team` (1/2) de una mesa: bottomTeam = equipo que se dibuja abajo.
local function chairPos(rc, team, bottomTeam)
    local row = (team == bottomTeam) and 2 or 1
    local rx, ry, rw, rh = rowRect(rc, row)
    return rx + 36, ry + rh / 2 - 6
end

local function bottomTeamOf(view) return (view.team == 2) and 2 or 1 end

-- Posiciones del banquillo (abajo, en fila)
local function benchPos(view, uid)
    local list = {}
    for team = 1, 2 do
        for _, m in ipairs(view.teams[team].members) do if m.bench then list[#list + 1] = m.user_id end end
    end
    for i, u in ipairs(list) do if u == uid then return 330 + (i - 1) * 74, 676 end end
    return 330, 676
end

-- ---------------------------------------------------------------------------------------------
-- Estado propio (animaciones)
-- ---------------------------------------------------------------------------------------------
function O.new(app)
    return {fx = X.new(app), rot = nil, pulse = {}, hov = {}, lastRound = nil, tipTable = nil}
end

-- ¿Qué silla ocupa quién ahora mismo (durante la rotación se interpola)?
-- devuelve uid, alpha
local function occupant(st, view, tb, team)
    local side = team == 1 and "p" or "e"
    local now = st.rot and (st.rot.now or 0) or nil
    if not st.rot then return tb[side].user_id, 1 end
    local newUid = tb[side].user_id
    local mv = st.rot.byUser[newUid]
    -- el nuevo ocupante llega cuando acaba su vuelo
    local oldUid
    for _, m in ipairs(st.rot.moves) do
        if m.to_table == tb.idx and m.team == team then oldUid = m.from_user end
    end
    if mv and mv.arrive and now >= mv.arrive then return newUid, easeOut((now - mv.arrive) / .35) end
    if mv and mv.depart == nil then return newUid, 1 end
    if oldUid and oldUid ~= newUid then
        local om = st.rot.byUser[oldUid]
        if om and now < om.depart then return oldUid, 1 end
    end
    return nil, 0
end

-- Empieza la animación de rotación con los movimientos que manda el servidor (view.rotation_log).
-- fast = relevo por reloj: la misma animación en algo menos de 2 s (el servidor da ese margen tras girar).
function O.startRotation(st, app, view, sub, fast)
    local log = view.rotation_log
    if not log or not log.moves then return false end
    local rects = O.layout(#view.tables)
    local bottom = bottomTeamOf(view)
    local moves, byUser = {}, {}
    local k = 0
    for _, m in ipairs(log.moves) do
        local mv = {user_id = m.user_id, team = m.team, to_table = m.to_table, from_table = m.from_table, from_user = m.from_user,
                    bench = m.bench and true or false}
        local sx, sy, ex, ey
        if m.from_table ~= nil then sx, sy = chairPos(rects[m.from_table + 1], m.team, bottom) else sx, sy = benchPos(view, m.user_id) end
        if m.to_table ~= nil then ex, ey = chairPos(rects[m.to_table + 1], m.team, bottom) else ex, ey = benchPos(view, m.user_id) end
        mv.sx, mv.sy, mv.ex, mv.ey = sx, sy, ex, ey
        if sx ~= ex or sy ~= ey then
            mv.depart = fast and (.2 + k * .04) or (.75 + k * .09)
            mv.arrive = mv.depart + (fast and .8 or 1.25)
            k = k + 1
        end
        moves[#moves + 1] = mv
        byUser[m.user_id] = mv
    end
    local last = 0
    for _, mv in ipairs(moves) do if mv.arrive and mv.arrive > last then last = mv.arrive end end
    st.rot = {t0 = app.t, now = 0, moves = moves, byUser = byUser, dur = last + (fast and .4 or .9), round = log.round,
              cx = AX + AW / 2, cy = AY + AH / 2}
    st.rotSeen = log.relevo or log.round
    X.banner(st.fx, fast and "¡Relevo!" or "¡Rotación!", sub or ("Ronda " .. log.round), T.gold, fast and 1.2 or 1.6)
    if fast then pcall(function() app:play("whoosh") end) end
    return true
end

function O.rotating(st) return st.rot ~= nil end

-- avanza animaciones; devuelve true cuando termina la rotación
function O.update(st, app, dt)
    X.update(st.fx, dt)
    if not st.rot then return false end
    local r = st.rot
    r.now = app.data.options.motion and (app.t - r.t0) or r.dur
    if app.data.options.motion then
        for _, mv in ipairs(r.moves) do
            if mv.depart and r.now >= mv.depart and r.now < mv.arrive then
                local k = (r.now - mv.depart) / (mv.arrive - mv.depart)
                local x, y = O.flightPos(r, mv, k)
                if love.math.random() < .55 then
                    X.burst(st.fx, x, y, mv.team == 1 and {.55,.88,.95} or {1,.55,.5}, 1, 40, .5, 4)
                end
            elseif mv.arrive and not mv.landed and r.now >= mv.arrive then
                mv.landed = true
                X.ring(st.fx, mv.ex, mv.ey, 40, mv.team == 1 and {.55,.88,.95} or {1,.55,.5}, .5)
                X.burst(st.fx, mv.ex, mv.ey, T.gold, 8, 120, .5, 4)
                if mv.to_table ~= nil then st.pulse[mv.to_table] = app.t end
                pcall(function() app:play("flip") end)
            end
        end
    end
    if r.now >= r.dur then st.rot = nil; return true end
    return false
end

-- Posición del retrato en vuelo: curva que pasa cerca del centro de la sala (las mesas «giran»)
function O.flightPos(r, mv, k)
    local e = ease(k)
    local mx, my = (mv.sx + mv.ex) / 2, (mv.sy + mv.ey) / 2
    local cx = mx + (r.cx - mx) * .45
    local cy = my + (r.cy - my) * .45
    -- sentido de giro: los equipos van en sentidos contrarios
    local nx, ny = -(mv.ey - mv.sy), (mv.ex - mv.sx)
    local nl = math.sqrt(nx * nx + ny * ny) + .001
    local bulge = (mv.team == 1 and 1 or -1) * 46
    cx, cy = cx + nx / nl * bulge, cy + ny / nl * bulge
    local a, b = 1 - e, e
    return a * a * mv.sx + 2 * a * b * cx + b * b * mv.ex, a * a * mv.sy + 2 * a * b * cy + b * b * mv.ey
end

-- ---------------------------------------------------------------------------------------------
-- Dibujo de una mesa pequeña
-- ---------------------------------------------------------------------------------------------
local function statusOf(view, tb, ppl)
    if not tb.open then return "Mesa caída", T.red end
    if view.over then return "Fin", T.muted end
    if tb.done then return "Espera a las demás", T.muted end      -- (solo en el relevo clásico)
    local side = tb.active
    return "Juega", side == "p" and H.TEAM_TXT[1] or H.TEAM_TXT[2]
end

local function drawLanes(rx, ry, rw, rh, lanes, tb, side, a, cos)
    local uw = math.max(40, math.min(60, (rw - 150 - 3 * 6) / 4))
    local uh = uw * V.TH / V.TW
    local lx = rx + rw - 4 * uw - 3 * 6
    for l = 1, 4 do
        local cx, cy = lx + (l - 1) * (uw + 6) + uw / 2, ry + rh / 2
        T.rrect(cx - uw / 2, cy - uh / 2, uw, uh, 6, {.02,.015,.04}, .5 * a)
        T.rrect(cx - uw / 2 + .5, cy - uh / 2 + .5, uw - 1, uh - 1, 6, side == "p" and {.30,.55,.62} or {.62,.32,.34}, .28 * a, "line")
        local u = lanes and lanes[l]
        if u then
            u.kw = u.kw or {}
            V.unit(u, u.atk or 0, cx, cy, uw - 2, {alpha = a, cos = cos})
        end
    end
end

-- Dibuja la tarjeta de la mesa tb dentro del rectángulo rc.
function O.drawTable(app, st, view, ppl, tb, rc, mine, lift)
    local a = 1
    local bottom = bottomTeamOf(view)
    local pulse = st.pulse[tb.idx] and math.max(0, 1 - (app.t - st.pulse[tb.idx]) / .9) or 0
    local over = T.inside(rc.x, rc.y, rc.w, rc.h, app.mx, app.my) and not app.blockHover and not app.modal
    local hv = st.hov[tb.idx] or 0
    hv = hv + ((over and mine and 1 or 0) - hv) * math.min(1, app.dt * 12)
    st.hov[tb.idx] = hv
    local y = rc.y - (lift or 0) - hv * 3
    local fill = tb.open and {.075,.055,.105} or {.05,.04,.07}
    T.panel(rc.x, y, rc.w, rc.h, {r = 12, fill = fill, border = mine and T.goldDk or {.30,.24,.38}, gold = mine})
    if mine then
        local p = math.sin(app.t * 3) * .5 + .5
        g.setLineWidth(2)
        T.rrect(rc.x - 3, y - 3, rc.w + 6, rc.h + 6, 14, T.gold, .35 + .25 * p + pulse * .4, "line")
        g.setLineWidth(1)
    elseif pulse > 0 then
        g.setLineWidth(2)
        T.rrect(rc.x - 3, y - 3, rc.w + 6, rc.h + 6, 14, T.gold, pulse * .6, "line")
        g.setLineWidth(1)
    end
    -- cabecera
    T.text("Mesa " .. (tb.idx + 1), rc.x + 16, y + 6, "display", 21, mine and T.gold or T.paper, 120)
    local stText, stCol = statusOf(view, tb, ppl)
    local clock = (tb.open and not tb.done and not view.over) and H.clock(st.remaining and st.remaining(tb.idx)) or nil
    local who = ""
    if stText == "Juega" then
        local uid = tb[tb.active].user_id
        who = H.name(ppl, uid)
    end
    local rightW = rc.w - 150
    if who ~= "" then
        local label = UI.fit(who, "ui", 15, rightW - 80)
        local lw = UI.userWidth(label, "ui", 15)
        UI.userText(label, rc.x + rc.w - 16 - lw, y + 11, "ui", 15, stCol, lw + 4, "right")
        T.text("Juega", rc.x + rc.w - 16 - lw - 10 - T.width("Juega", "ui", 15), y + 11, "ui", 15, T.muted)
        if clock and clock ~= "" then T.text(clock, rc.x + 110, y + 8, "num", 17, T.muted, 56, "left") end
    else
        T.text(stText, rc.x + 130, y + 11, "ui", 15, stCol, rc.w - 146, "right")
    end
    T.color({.4,.32,.5}, .5); g.rectangle("fill", rc.x + 14, y + HEAD - 2, rc.w - 28, 1)
    -- filas: arriba el otro equipo, abajo el tuyo
    for _, team in ipairs({3 - bottom, bottom}) do
        local row = (team == bottom) and 2 or 1
        local rx, ry0, rw, rh = rowRect(rc, row)
        local ry = ry0 - (lift or 0) - hv * 3
        local side = team == 1 and "p" or "e"
        local ch = tb[side]
        local uid, ua = occupant(st, view, tb, team)
        local col = H.TEAM_COL[team]
        -- fondo de la fila con el color del equipo
        T.rrect(rx, ry + 2, rw, rh - 4, 8, col, .08)
        T.rrect(rx + .5, ry + 2.5, rw - 1, rh - 5, 8, col, .30, "line")
        local px, py = rx + 36, ry + rh / 2 - 6
        local art, heroName = H.heroArt(ch.deck)
        if uid then
            H.portrait(ppl, uid, px, py, 17, team, art, ua * a)
            if ua > .9 and st.pv then st.pv[#st.pv + 1] = {uid = uid, x = px - 20, y = ry + 4, w = 136, h = 40} end
        else
            -- silla vacía mientras viaja el retrato: no se dibuja nada (sin adornos inventados)
        end
        local tx = rx + 72
        local tw = rw - 150 - 72 + 16
        if uid then
            UI.userText(UI.fit(H.name(ppl, uid), "ui", 14, 78), tx, ry + 7, "ui", 14, T.paper, 80, "left", ua)
        end
        T.text(heroName or "", tx, ry + 24, "ui", 11, T.faint, 80, "left", ua)
        -- vida y maná
        local bw = 124
        T.bar(rx + 8, ry + rh - 21, bw, 8, math.max(0, ch.hp), ch.max, tb.open and col or {.4,.3,.3}, nil, a)
        T.text(math.max(0, ch.hp) .. "/" .. ch.max, rx + 8, ry + rh - 12, "num", 12, T.paper, 62, "left")
        T.icon("mana", rx + 82, ry + rh - 6, 6, T.violet)
        T.text(ch.mana .. "/" .. ch.cap, rx + 91, ry + rh - 12, "num", 12, T.muted, 40, "left")
        drawLanes(rx, ry, rw, rh, ch.lanes, tb, side, a, (uid and uid == Auth.userId()) and nil or {})   -- las de otros: nunca con TUS foils
        if ch.afk and uid then T.text("Inactivo", px - 30, ry + 2, "ui", 10, T.red, 60, "center") end
    end
    -- cierre: velo y estandarte
    if not tb.open then
        T.rrect(rc.x, y, rc.w, rc.h, 12, {0,0,0}, .62)
        local team = tb.winner == "p" and 1 or 2
        local bw, bh = math.min(rc.w - 40, 230), 66
        T.panel(rc.x + (rc.w - bw) / 2, y + rc.h / 2 - bh / 2, bw, bh, {r = 10, fill = {.06,.04,.09}, border = H.TEAM_COL[team]})
        T.text("Gana", rc.x, y + rc.h / 2 - 26, "ui", 14, T.muted, rc.w, "center")
        H.teamLabel(view, team, rc.x, y + rc.h / 2 - 8, rc.w, "display", 26)
    end
    if mine and over then
        T.text("Pulsa para abrirla", rc.x, y + rc.h - 24, "ui", 12, T.gold, rc.w, "center")
    end
end

-- Zona clicable (la escena decide qué hacer)
function O.hit(app, rc, fn) T.hit(app, rc.x, rc.y, rc.w, rc.h, fn) end

-- ---------------------------------------------------------------------------------------------
-- Escena completa de la vista general (mesas + banquillo + rotación)
-- ---------------------------------------------------------------------------------------------
function O.draw(app, st, view, ppl, onOpen)
    local n = #view.tables
    local rects = O.layout(n)
    local rotT = st.rot and st.rot.now or nil
    -- las mesas se elevan al empezar y se posan al acabar la rotación
    local lift = 0
    if rotT then
        local d = st.rot.dur
        lift = 8 * ease(math.min(rotT / .5, (d - rotT) / .5))
    end
    local mineIdx = view.my and view.my.table
    st.pv = {}
    for i, tb in ipairs(view.tables) do
        local mine = mineIdx == tb.idx
        O.drawTable(app, st, view, ppl, tb, rects[i], mine, lift)
        if onOpen and not st.rot then
            if mine then O.hit(app, rects[i], function() onOpen(tb.idx) end) end
        end
    end
    O.drawBench(app, st, view, ppl)
    -- el retrato o el nombre de cada jugador abre su ficha con sus cosméticos (encima de la zona «abrir mesa»)
    if not st.rot then
        local PV = require("online.profileview")
        for _, z in ipairs(st.pv) do PV.hit(app, H.who(ppl, z.uid), z.x, z.y, z.w, z.h) end
    end
    if st.rot then O.drawRotation(app, st, view, ppl, rects) end
    X.draw(st.fx)
    X.drawBanners(st.fx)
end

function O.drawBench(app, st, view, ppl)
    local list = {}
    for team = 1, 2 do
        for _, m in ipairs(view.teams[team].members) do if m.bench then list[#list + 1] = {uid = m.user_id, team = team} end end
    end
    if #list == 0 then return end
    local w = 300 + #list * 74 + 20
    local x = 40
    T.panel(x, 640, math.min(w, 1200), 66, {r = 10, fill = {.07,.05,.10}})
    T.text("Banquillo", x + 16, 664, "display", 20, T.muted, 130)
    for i, b in ipairs(list) do
        local px, py = 330 + (i - 1) * 74, 676
        local moving = st.rot and st.rot.byUser[b.uid] and st.rot.byUser[b.uid].arrive and st.rot.now < st.rot.byUser[b.uid].arrive
        if not moving then
            local art = H.heroArt("starter")
            H.portrait(ppl, b.uid, px, py, 14, b.team, art, .9)
            UI.userText(UI.fit(H.name(ppl, b.uid), "ui", 11, 68), px - 34, py + 25, "ui", 11, T.muted, 68, "center")
            if st.pv then st.pv[#st.pv + 1] = {uid = b.uid, x = px - 34, y = py - 16, w = 68, h = 56} end
        end
    end
end

function O.drawRotation(app, st, view, ppl, rects)
    local r = st.rot
    local now = r.now
    local fade = math.min(ease(now / .4), ease((r.dur - now) / .5))
    -- veladura suave sobre el fondo para que se lea el viaje
    T.fill({.02,.01,.04}, .35 * fade)
    -- anillo giratorio: cuentas doradas que dan vueltas alrededor del centro
    local cx, cy = r.cx, r.cy
    local rx, ry = 430, 215
    local motion = app.data.options.motion
    for i = 1, 36 do
        local an = i / 36 * math.pi * 2 + (motion and now * 1.3 or 0)
        local x, y = cx + math.cos(an) * rx, cy + math.sin(an) * ry
        local k = (math.sin(an * 2 - now * 3) * .5 + .5)
        T.color(T.gold, (.12 + .30 * k) * fade)
        g.rectangle("fill", math.floor(x / 3) * 3, math.floor(y / 3) * 3, 6, 6)
    end
    -- retratos en vuelo
    for _, mv in ipairs(r.moves) do
        if mv.depart and now >= mv.depart and now < mv.arrive then
            local k = (now - mv.depart) / (mv.arrive - mv.depart)
            local x, y = O.flightPos(r, mv, k)
            local sc = 1 + math.sin(k * math.pi) * .25
            local dst = mv.to_table ~= nil and view.tables[mv.to_table + 1] or nil
            local art = H.heroArt(dst and dst[mv.team == 1 and "p" or "e"].deck or "starter")
            T.glow(x, y, 46 * sc, mv.team == 1 and {.4,.8,.95} or {1,.45,.4}, .35)
            H.portrait(ppl, mv.user_id, x, y, 17 * sc, mv.team, art, 1)
        end
    end
end

return O
