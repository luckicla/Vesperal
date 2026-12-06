-- Tu mesa de la partida de relevos a pantalla completa. Es el mismo aspecto y las mismas interacciones del combate
-- (scenes/combat.lua: tablero de 4 carriles, mano, baza de póker, maná), pero el estado viene del servidor y las
-- acciones se envían por relay_client. Aquí no se decide nada: el servidor valida cada jugada.
--
-- Coordenadas y piezas copiadas del combate (misma rejilla, mismas cartas con ui/cardview.lua).
local T = require("ui.theme")
local V = require("ui.cardview")
local X = require("ui.fx")
local U = require("ui.common")
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local UI = require("online.ui")
local H = require("online.relay_hud")
local g = love.graphics

local TB = {}

local LANE_X = {336, 500, 664, 828}
local ROW_Y = {foe = 209, me = 399}
local UW = 132
local UH = UW * V.TH / V.TW
local HERO = {foe = {x = 582, y = 58, r = 30}, me = {x = 66, y = 556, r = 40}}
local HAND_W, HAND_Y = 128, 640
local PANEL = {x = 912, y = 318, w = 356, h = 394}
local suitCol = function(s) return C.suits[s].color end

local function slotRect(row, lane) return LANE_X[lane] - UW / 2 - 4, ROW_Y[row] - UH / 2 - 4, UW + 8, UH + 8 end

local function handLayout(n)
    local list = {}
    if n == 0 then return list end
    local spacing = math.min(112, 470 / math.max(1, n - 1))
    if n == 1 then spacing = 0 end
    local total = spacing * (n - 1)
    for i = 1, n do
        local k = n == 1 and 0 or (i - 1) / (n - 1) * 2 - 1
        list[i] = {x = 577 - total / 2 + (i - 1) * spacing, y = HAND_Y + k * k * 14, r = k * .09}
    end
    return list
end

local function foeHandPos(i, n)
    local spacing = math.min(26, 150 / math.max(1, n))
    return 740 + (i - 1) * spacing, 34, (i - (n + 1) / 2) * .06
end

local function approach(v, tx, ty, ts, tr, dt, k)
    k = math.min(1, dt * (k or 12))
    v.x = v.x + (tx - v.x) * k
    v.y = v.y + (ty - v.y) * k
    v.s = v.s + (ts - v.s) * k
    v.r = v.r + ((tr or 0) - v.r) * k
    v.flash = math.max(0, (v.flash or 0) - dt * 3)
end

local function phaseOf(k)
    if type(k) == "number" then return (k * 2.399) % 6.2832 end
    local h = 0
    for c in tostring(k):gmatch(".") do h = (h * 31 + c:byte()) % 9973 end
    return h * .0063
end

-- ---------------------------------------------------------------------------------------------
-- Estado
-- ---------------------------------------------------------------------------------------------
function TB.new(app)
    return {fx = X.new(app), vis = {}, ghosts = {}, swapSel = {}, sel = nil, drag = nil, press = nil, msg = nil,
        lag = nil, heroFlash = {me = 0, foe = 0}, pokerDeal = app.t, seen = {}, units = {}, queue = {}, nextAt = 0,
        hoverHand = nil, key = nil, wait = nil}
end

-- Vuelve a empezar cuando cambia la mesa o la silla (rotación): sin restos de la partida anterior.
function TB.reset(st, app)
    st.vis, st.ghosts, st.swapSel, st.sel, st.drag, st.press = {}, {}, {}, nil, nil, nil
    st.lag, st.seen, st.units, st.queue, st.nextAt = nil, {}, {}, {}, 0
    st.pokerDeal = app.t
    st.fx = X.new(app)
end

local function visOf(st, uid, x, y, s)
    local v = st.vis[uid]
    if not v then v = {x = x or 577, y = y or 360, s = s or .3, r = 0, a = 1, flash = 0}; st.vis[uid] = v end
    return v
end

local function rows(my)
    local me = my.side
    return me, me == "p" and "e" or "p"
end

local function rowOf(my, side) return side == my.side and "me" or "foe" end

-- ---------------------------------------------------------------------------------------------
-- Eventos del servidor (solo de tu mesa)
-- ---------------------------------------------------------------------------------------------
local function speed(app) return app.data.options.speed == "Rápida" and .55 or 1 end

function TB.onEvent(st, app, my, ev)
    local d, kind = ev.data or {}, ev.kind
    local fx = st.fx
    if kind == "turn" then
        local mine = d.side == my.side
        X.banner(fx, mine and "Tu turno" or "Turno rival", nil, mine and T.gold or T.red, .95 * speed(app) + .2)
        app:play("turn")
        if mine then st.swapSel = {} end
        st.nextAt = app.t + .5
    elseif kind == "draw" then
        if d.side == my.side and d.inst then
            local v = visOf(st, d.inst.uid, 62, 680, .36)
            v.drawn = app.t
            app:play("draw")
        end
    elseif kind == "play" then
        app:play("place")
        st.nextAt = app.t + .25 * speed(app)
    elseif kind == "summon" then
        local u, row = d.unit, rowOf(my, d.side)
        if u and d.lane then
            local x, y = LANE_X[d.lane], ROW_Y[row]
            local v = visOf(st, u.uid, x, y - 40, 1.3)
            v.x, v.y, v.s, v.landing = x, y - 30, 1.35, app.t
            X.burst(fx, x, y + UH / 2 - 10, {.85,.75,.6}, 16, 160, .5, 4)
            local card = C.byId[u.id]
            if card then X.burst(fx, x, y, suitCol(card.suit), 12, 120, .6, 5) end
            X.shake(fx, 3)
        end
        st.nextAt = app.t + .3 * speed(app)
    elseif kind == "attack" then
        local row = rowOf(my, d.side)
        local lane = d.lane
        local u = st.units[d.side .. lane]
        local sx, sy = LANE_X[lane], ROW_Y[row]
        local tx, ty
        if d.to and d.to.hero then tx, ty = HERO[rowOf(my, d.to.hero)].x, HERO[rowOf(my, d.to.hero)].y
        elseif d.to and d.to.lane then tx, ty = LANE_X[d.to.lane], ROW_Y[rowOf(my, d.to.side)] end
        if u and tx then
            local v = visOf(st, u.uid, sx, sy, 1)
            local dx, dy = tx - sx, ty - sy
            local len = math.sqrt(dx * dx + dy * dy) + .001
            local reach = math.min(len - 60, 120)
            v.lunge = {t0 = app.t, dx = dx / len * reach, dy = dy / len * reach}
        end
        app:play("hit")
        st.nextAt = app.t + .28 * speed(app)
    elseif kind == "damage" then
        local row = rowOf(my, d.side)
        local x, y = LANE_X[d.lane], ROW_Y[row]
        local u = d.unit
        local v = u and st.vis[u.uid]
        if v then v.flash = 1 end
        X.float(fx, x, y - 10, "-" .. (d.n or 0), T.red, 40 + math.min(24, (d.n or 0) * 3))
        X.burst(fx, x, y, {1,.55,.35}, 10 + (d.n or 0) * 3, 220, .5, 5)
        X.ring(fx, x, y, 60 + (d.n or 0) * 8, {1,.7,.4}, .35)
        X.shake(fx, 3 + (d.n or 0) * 1.2)
        app:play("hit", .9 + love.math.random() * .25)
    elseif kind == "hero_damage" then
        local row = rowOf(my, d.side)
        local h = HERO[row]
        if (d.soak or 0) > 0 then X.float(fx, h.x + 40, h.y - 10, "-" .. d.soak, T.blue, 26, {font = "bold"}) end
        if (d.n or 0) > 0 then
            X.float(fx, h.x, h.y - 30, "-" .. d.n, T.red, 44)
            X.burst(fx, h.x, h.y, {1,.4,.35}, 14, 200, .5, 5)
            X.shake(fx, 4 + d.n)
            st.heroFlash[row] = 1
            app:play("hit", .8)
        end
    elseif kind == "heal" then
        local h = HERO[rowOf(my, d.side)]
        X.float(fx, h.x, h.y - 30, "+" .. (d.n or 0), T.green, 34)
        X.burst(fx, h.x, h.y, {.5,.95,.55}, 10, 120, .6, 4)
    elseif kind == "shield" then
        local h = HERO[rowOf(my, d.side)]
        X.float(fx, h.x, h.y - 30, "+" .. (d.n or 0), T.blue, 34)
    elseif kind == "mana" then
        local h = HERO[rowOf(my, d.side)]
        X.float(fx, h.x + 30, h.y + 10, "+" .. (d.n or 0), T.violet, 26)
    elseif kind == "death" then
        local row = rowOf(my, d.side)
        if d.unit then
            st.ghosts[#st.ghosts + 1] = {unit = d.unit, x = LANE_X[d.lane], y = ROW_Y[row], t0 = app.t}
            X.burst(fx, LANE_X[d.lane], ROW_Y[row], {.7,.6,.8}, 14, 160, .6, 5)
        end
    elseif kind == "poker_play" then
        local res = d.res
        if res and res.name then
            X.banner(fx, res.name, d.side == my.side and "Tu baza" or "Baza rival", d.side == my.side and T.gold or T.red, 1.1 * speed(app))
        end
        st.nextAt = app.t + .5 * speed(app)
    elseif kind == "timeout" then
        if d.side == my.side then
            X.banner(fx, "Tiempo agotado", "Pierdes el turno", T.red, 1.1)
        end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Actualización
-- ---------------------------------------------------------------------------------------------
function TB.update(st, app, dt, ctx)
    local my = ctx.my
    local v = my.view
    local me, foe = rows(my)
    local S, Fo = v.sides[me], v.sides[foe]
    X.update(st.fx, dt)
    -- cola de eventos con ritmo (el servidor manda el turno rival de golpe: se anima uno a uno)
    if app.t >= st.nextAt then
        local ev = table.remove(st.queue, 1)
        local guard = 0
        while ev and guard < 8 do
            guard = guard + 1
            TB.onEvent(st, app, my, ev)
            if app.t < st.nextAt then break end
            ev = table.remove(st.queue, 1)
        end
    end
    if #st.queue > 60 then st.queue = {} end
    st.lag = st.lag or {me = S.hp, foe = Fo.hp}
    -- unidades: crear / quitar visuales
    local present = {}
    for _, side in ipairs({me, foe}) do
        local row = rowOf(my, side)
        for l = 1, 4 do
            local u = v.sides[side].lanes[l]
            if u then
                u.kw = u.kw or {}
                present[u.uid] = true
                st.units[side .. l] = u
                local vv = st.vis[u.uid]
                if not vv then
                    vv = visOf(st, u.uid, LANE_X[l], ROW_Y[row], 1)
                    vv.s = 1
                    if st.seen.units and not st.seen.units[u.uid] then vv.landing = app.t end
                end
                approach(vv, LANE_X[l], ROW_Y[row], 1, 0, dt, 11)
            else
                st.units[side .. l] = nil
            end
        end
    end
    -- unidades que ya no están: se funden (por si no llegó el evento de muerte)
    if st.seen.units then
        for uid, info in pairs(st.seen.units) do
            if not present[uid] and not info.ghosted then
                info.ghosted = true
                local dup = false
                for _, gh in ipairs(st.ghosts) do if gh.unit.uid == uid then dup = true end end
                if not dup then st.ghosts[#st.ghosts + 1] = {unit = info.unit, x = info.x, y = info.y, t0 = app.t} end
            end
        end
    end
    local seen = {}
    for _, side in ipairs({me, foe}) do
        local row = rowOf(my, side)
        for l = 1, 4 do
            local u = v.sides[side].lanes[l]
            if u then seen[u.uid] = {unit = u, x = LANE_X[l], y = ROW_Y[row]} end
        end
    end
    st.seen.units = seen
    for i = #st.ghosts, 1, -1 do if app.t - st.ghosts[i].t0 > .7 then table.remove(st.ghosts, i) end end
    -- mano
    local hand = S.hand or {}
    local opts = my.can_act and v.options or nil
    local lay = handLayout(#hand)
    if not st.drag then
        st.hoverHand = nil
        if not app.modal and my.can_act then st.hoverHand = TB.handIndexAt(st, hand, lay, app.mx, app.my) end
        if st.press and st.hoverHand ~= st.press.hi then st.hoverHand = st.press.hi end
    end
    local firstSync = not st.handSeen
    for i, inst in ipairs(hand) do
        local vv = st.vis[inst.uid]
        if not vv then
            vv = visOf(st, inst.uid, 60 + i * 10, 720, .2)
            if not firstSync then vv.x, vv.y, vv.s, vv.drawn = 62, 680, .36, app.t end
        end
        local tx, ty, ts, tr = lay[i].x, lay[i].y, 1, lay[i].r
        if st.drag and st.drag.hi == i then tx, ty, ts, tr = app.mx, app.my, .9, 0
        elseif st.hoverHand == i then tx, ty, ts, tr = lay[i].x, 520, 216 / HAND_W, 0
        elseif st.sel == i then ty, ts, tr = lay[i].y - 40, 1.08, 0 end
        approach(vv, tx, ty, ts, tr, dt, st.drag and st.drag.hi == i and 30 or 14)
    end
    st.handSeen = true
    if st.sel and not (hand[st.sel] and my.can_act) then st.sel = nil end
    -- barras de vida con rastro
    for key, side in pairs({me = me, foe = foe}) do
        local hp = v.sides[side].hp
        if st.lag[key] < hp then st.lag[key] = hp else st.lag[key] = st.lag[key] + (hp - st.lag[key]) * math.min(1, dt * 2.2) end
        st.heroFlash[key] = math.max(0, st.heroFlash[key] - dt * 3)
    end
    -- el turno (por si cambió sin evento): el reparto de póker se anima al empezar
    local sig = tostring(S.poker and S.poker.handCount) .. ":" .. tostring(S.turns)
    if st.pokerSig ~= sig then st.pokerSig = sig; st.pokerDeal = app.t end
end

-- ---------------------------------------------------------------------------------------------
-- Interacción
-- ---------------------------------------------------------------------------------------------
local function optionOf(my, hi)
    local o = my.view.options
    if not o or not o.hand then return nil end
    for _, h in ipairs(o.hand) do if h.index == hi then return h end end
    return nil
end

function TB.handIndexAt(st, hand, lay, mx, my)
    local found
    for i, _ in ipairs(hand) do
        local x, y, w = lay[i].x, lay[i].y, HAND_W
        if st.hoverHand == i or (st.press and st.press.hi == i) then x, y, w = lay[i].x, 520, 216 end
        local h = w * 1.4
        if T.inside(x - w / 2, y - h / 2, w, h, mx, my) then found = i end
    end
    return found
end

local function targetAt(my, hi, mx, my_)
    local opt = optionOf(my, hi)
    if not opt or not opt.playable then return nil end
    for _, t in ipairs(opt.targets or {}) do
        if t.none then
            if my_ < 500 and mx > 250 and mx < 905 then return t end
        elseif t.hero then
            local h = HERO[rowOf(my, t.hero)]
            local dx, dy = mx - h.x, my_ - h.y
            if dx * dx + dy * dy < (h.r + 16) ^ 2 then return t end
        elseif t.side then
            local x, y, w, h = slotRect(rowOf(my, t.side), t.lane)
            if T.inside(x, y, w, h, mx, my_) then return t end
        elseif t.lane then
            local x, y, w, h = slotRect("me", t.lane)
            if T.inside(x, y, w, h, mx, my_) then return t end
        end
    end
    return nil
end

local function message(st, app, text) st.msg = {text = text, t = app.t}; app:play("error") end

local function send(ctx, action)
    if ctx.client then ctx.client:act(action) end
end

local function playCard(st, app, ctx, hi, target)
    local my = ctx.my
    local opt = optionOf(my, hi)
    if not opt then return false end
    if not opt.playable then
        message(st, app, (opt.cost or 0) > (my.view.sides[my.side].mana or 0) and "No tienes maná suficiente." or "No hay dónde jugarla.")
        return false
    end
    local hand = my.view.sides[my.side].hand
    send(ctx, {type = "play", index = hi, uid = hand[hi] and hand[hi].uid, target = target})
    st.sel = nil
    return true
end

local function needsTarget(opt)
    if not opt or not opt.targets then return false end
    for _, t in ipairs(opt.targets) do if not t.none then return true end end
    return false
end

function TB.mousepressed(st, app, ctx, x, y, b)
    local my = ctx.my
    if b == 2 then st.sel = nil; st.drag = nil; st.press = nil; st.swapSel = {}; return true end
    if b ~= 1 or not my.can_act or ctx.client:pending() then return false end
    if st.sel then
        local t = targetAt(my, st.sel, x, y)
        if t then playCard(st, app, ctx, st.sel, (not t.none) and t or nil); return true end
    end
    local hand = my.view.sides[my.side].hand or {}
    local hi = TB.handIndexAt(st, hand, handLayout(#hand), x, y)
    if hi then st.press = {hi = hi, x = x, y = y}; return true end
    if st.sel then
        for i = #app.hits, 1, -1 do
            local h = app.hits[i]
            if T.inside(h.x, h.y, h.w, h.h, x, y) then return false end
        end
        st.sel = nil
        return true
    end
    return false
end

function TB.mousemoved(st, app, x, y)
    if st.press and not st.drag then
        local dx, dy = x - st.press.x, y - st.press.y
        if dx * dx + dy * dy > 18 * 18 then st.drag = {hi = st.press.hi}; st.sel = nil end
    end
end

function TB.mousereleased(st, app, ctx, x, y, b)
    if b ~= 1 then return end
    local my = ctx.my
    if st.drag then
        local hi = st.drag.hi
        st.drag, st.press = nil, nil
        local t = targetAt(my, hi, x, y)
        if t then playCard(st, app, ctx, hi, (not t.none) and t or nil)
        elseif y < 520 then
            local opt = optionOf(my, hi)
            if opt and opt.playable then message(st, app, "Suéltala sobre un objetivo válido (resaltado en dorado).")
            else playCard(st, app, ctx, hi, nil) end
        end
        return
    end
    if st.press then
        local hi = st.press.hi
        st.press = nil
        local opt = optionOf(my, hi)
        if st.sel == hi then
            local card = C.byId[(my.view.sides[my.side].hand[hi] or {}).id]
            if opt and opt.playable and not needsTarget(opt) and card and card.type ~= "unit" then playCard(st, app, ctx, hi, nil)
            else st.sel = nil end
        else
            st.sel = hi
            if opt and not opt.playable then
                message(st, app, (opt.cost or 0) > (my.view.sides[my.side].mana or 0) and "No tienes maná suficiente." or "No hay dónde jugarla.")
            end
        end
    end
end

function TB.keypressed(st, app, ctx, key)
    local my = ctx.my
    if key == "escape" then
        if st.sel or st.drag then st.sel, st.drag = nil, nil; return true end
        return false
    end
    if not my.can_act or ctx.client:pending() then return false end
    if key == "space" then st.sel = nil; send(ctx, {type = "end_turn"}); return true end
    local n = tonumber(key)
    local pk = my.view.sides[my.side].poker
    if n and n >= 1 and n <= 5 and pk and not pk.used and pk.swapsLeft > 0 then
        st.swapSel[n] = not st.swapSel[n] or nil
        return true
    end
    if key == "return" and pk and not pk.used then send(ctx, {type = "poker_play"}); return true end
    return false
end

-- ---------------------------------------------------------------------------------------------
-- Dibujo
-- ---------------------------------------------------------------------------------------------
local function lungeOffset(app, v)
    local l = v.lunge
    if not l then return 0, 0 end
    local t = app.t - l.t0
    local k
    if t < .16 then k = (t / .16) ^ 2
    elseif t < .5 then k = 1 - ((t - .16) / .34)
    else v.lunge = nil; return 0, 0 end
    k = math.max(0, k)
    return l.dx * k, l.dy * k
end

local function drawSlot(app, row, lane, highlight)
    local x, y, w, h = slotRect(row, lane)
    local c = row == "me" and {.30,.55,.62} or {.62,.32,.34}
    T.rrect(x, y, w, h, 14, {.02,.015,.04}, .45)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 14, c, .28, "line")
    T.suitIcon(4, x + w / 2, y + h / 2, 14, c, .14)
    if highlight then
        local p = math.sin(app.t * 6) * .5 + .5
        T.glow(x + w / 2, y + h / 2, w * .9, T.gold, .25 + .2 * p)
        g.setLineWidth(2.5)
        T.rrect(x + .5, y + .5, w - 1, h - 1, 14, T.gold, .7 + .3 * p, "line")
        g.setLineWidth(1)
    end
end

local function drawUnit(st, app, my, side, lane, u, glow)
    local row = rowOf(my, side)
    local v = st.vis[u.uid] or {x = LANE_X[lane], y = ROW_Y[row], s = 1, r = 0, flash = 0}
    local ox, oy = lungeOffset(app, v)
    local land = v.landing and math.max(0, 1 - (app.t - v.landing) / .25) or 0
    local ib, ir = 0, 0
    if app.data.options.motion and ox == 0 and oy == 0 and land == 0 and (v.flash or 0) < .01 then
        local ph = (u.uid or lane) * 1.37
        ib = math.sin(app.t * 1.1 + ph) * .8
        ir = math.sin(app.t * .7 + ph * 1.9) * .0035
    end
    V.unit(u, u.atk or 0, v.x + ox, v.y + oy + ib, UW * v.s, {rot = ir, flash = v.flash, glow = glow,
        glowPulse = math.sin(app.t * 6) * .3 + .7, showSick = row == "me", scale = 1 + land * .08,
        foil = (row == "me" and V.variant(u.id)) or nil})
end

local function drawArtifacts(app, my, side, S)
    local row = rowOf(my, side)
    local arts = S.artifacts or {}
    if row == "foe" and #arts == 0 then return end
    local x0, y0 = row == "me" and 152 or 340, row == "me" and 518 or 108
    local Pp = 3
    local function frame(cx, cy, size, fill, border)
        local x, y = math.floor((cx - size / 2) / Pp + .5) * Pp, math.floor((cy - size / 2) / Pp + .5) * Pp
        T.color({.03,.02,.05})
        g.rectangle("fill", x + Pp, y, size - 2 * Pp, size)
        g.rectangle("fill", x, y + Pp, size, size - 2 * Pp)
        T.color(border)
        g.rectangle("fill", x + 2 * Pp, y + Pp, size - 4 * Pp, Pp)
        g.rectangle("fill", x + 2 * Pp, y + size - 2 * Pp, size - 4 * Pp, Pp)
        g.rectangle("fill", x + Pp, y + 2 * Pp, Pp, size - 4 * Pp)
        g.rectangle("fill", x + size - 2 * Pp, y + 2 * Pp, Pp, size - 4 * Pp)
        T.color(fill)
        g.rectangle("fill", x + 2 * Pp, y + 2 * Pp, size - 4 * Pp, size - 4 * Pp)
        return x + 2 * Pp, y + 2 * Pp, size - 4 * Pp
    end
    for i = 1, 4 do
        local x, y = x0 + (i - 1) * 40, y0
        local ar = arts[i]
        if ar and C.byId[ar.id] then
            local card = C.byId[ar.id]
            local ix, iy, is = frame(x, y, 36, {.06,.04,.09}, C.rarities[card.rarity].color)
            V.art(ar.id, ix, iy, is, is, .4)
            if T.inside(x - 18, y - 18, 36, 36, app.mx, app.my) then
                T.tooltip(app, card.name .. " · Artefacto", C.describe(ar.id, ar.up), {color = C.suits[card.suit].color})
            end
        else
            frame(x, y, 36, {.05,.04,.08}, {.22,.18,.28})
        end
    end
end

-- Héroe de una silla: retrato del jugador sentado (o la ilustración del héroe), vida, escudo y maná
local function drawHero(st, app, ctx, row)
    local my, view, ppl = ctx.my, ctx.view, ctx.ppl
    local v = my.view
    local me, foe = rows(my)
    local side = row == "me" and me or foe
    local s = v.sides[side]
    local tb = view.tables[my.table + 1]
    local uid = tb[side].user_id
    local team = side == "p" and 1 or 2
    local art, heroName = H.heroArt(tb[side].deck)
    local h = HERO[row]
    local fl = st.heroFlash[row]
    local ox = fl > 0 and math.sin(app.t * 80) * fl * 5 or 0
    H.portrait(ppl, uid, h.x + ox, h.y, h.r, team, art, 1)
    if fl > 0 then T.color({1,.3,.25}, fl * .5); V.pixelDisc(h.x + ox, h.y, h.r - 6, 3) end
    if (s.shield or 0) > 0 then
        T.color(T.blue, .45 + .15 * math.sin(app.t * 3))
        V.pixelRing(math.floor(h.x / 3 + .5) * 3, math.floor(h.y / 3 + .5) * 3, h.r + 18, 4, 3)
        T.icon("shield", h.x + h.r * .8, h.y + h.r * .75, 16, {.25,.5,.85})
        T.shadowText(tostring(s.shield), h.x + h.r * .8 - 16, h.y + h.r * .75 - 11, "bold", 18, {1,1,1}, 32, "center")
    end
    if row == "foe" then
        local nm = UI.fit(H.name(ppl, uid), "display", 25, 225)
        UI.userText(nm, 290, 12, "display", 25, T.paper, 230, "right")
        T.text(heroName or "", 290, 42, "ui", 13, T.muted, 230, "right")
        T.bar(330, 66, 190, 14, s.hp, s.max, {.85,.25,.25}, st.lag.foe)
        T.text(math.max(0, s.hp) .. " / " .. s.max, 330, 82, "bold", 16, T.paper, 190, "right")
        T.icon("mana", 646, 50, 9, {.5,.6,1})
        T.text(s.mana .. "/" .. s.cap, 660, 40, "num", 15, T.paper)
        T.icon("deck", 646, 78, 9, T.muted)
        T.text(tostring(s.deckCount), 660, 68, "num", 15, T.muted)
        if T.inside(h.x - h.r, h.y - h.r, h.r * 2, h.r * 2, app.mx, app.my) or T.inside(300, 10, 220, 90, app.mx, app.my) then
            T.tooltip(app, H.name(ppl, uid), (heroName or "") .. "\n\nVida " .. math.max(0, s.hp) .. "/" .. s.max .. " · Escudo " .. (s.shield or 0) ..
                " · Maná " .. s.mana .. "/" .. s.cap .. "\nCartas en mano: " .. s.handCount .. " · En el mazo: " .. s.deckCount)
        end
    else
        local IX = 142
        T.rrect(IX - 10, 544, 138, 166, 10, {.04,.03,.06}, .78)
        UI.userText(UI.fit(H.name(ppl, uid), "display", 21, 124), IX, 549, "display", 21, T.paper, 124)
        T.bar(IX, 580, 116, 12, s.hp, s.max, {.30,.80,.45}, st.lag.me)
        T.text(math.max(0, s.hp) .. " / " .. s.max, IX, 594, "num", 16, T.paper)
        local total = math.max(s.cap, s.mana)
        T.text("Maná " .. s.mana .. "/" .. s.cap, IX, 622, "ui", 15, T.violet)
        for i = 1, total do
            local col = (i - 1) % 5
            local rw = math.floor((i - 1) / 5)
            local gx = IX + 10 + col * 22
            local gy = 652 + rw * 22
            local full = i <= s.mana
            local extra = i > s.cap
            T.icon("mana", gx, gy, 9, full and (extra and T.violet or {.45,.58,1}) or {.2,.2,.3}, full and 1 or .22)
        end
        -- montones
        T.icon("deck", 28, 640, 11, T.muted)
        T.text(tostring(s.deckCount), 46, 631, "num", 16, T.paper, 56)
        T.text("Mazo", 28, 654, "ui", 12, T.faint, 80)
        T.icon("card", 28, 686, 11, T.muted)
        T.text(tostring(s.discardCount or 0), 46, 677, "num", 16, T.paper, 56)
        T.text("Usadas", 28, 700, "ui", 12, T.faint, 80)
        if T.inside(h.x - h.r, h.y - h.r, h.r * 2, h.r * 2, app.mx, app.my) then
            T.tooltip(app, "Tu héroe", (heroName or "") .. ": vida " .. math.max(0, s.hp) .. "/" .. s.max ..
                ". El escudo absorbe daño y se pierde al empezar tu siguiente turno.")
        end
    end
end

local function chips(split, x, y, size, center, w)
    local items = {}
    local names = {"daño", "escudo", "vida", "maná"}
    for s = 1, 4 do if (split[s] or 0) > 0 then items[#items + 1] = {s = s, n = split[s]} end end
    local short = false
    local widths, total
    local function measure()
        widths, total = {}, 0
        for i, it in ipairs(items) do
            local label = short and tostring(it.n) or (it.n .. " " .. names[it.s])
            widths[i] = size * 1.25 + T.width(label, "bold", size) + 18
            total = total + widths[i]
        end
    end
    measure()
    while w and total > w and size > 11 do size = size - 1; measure() end
    if w and total > w then short = true; measure() end
    local cx = center and x + (w - total) / 2 or x
    for i, it in ipairs(items) do
        local col = suitCol(it.s)
        local Q = 2
        local px, py = math.floor(cx / Q) * Q, math.floor(y / Q) * Q
        local pw, ph = math.floor((widths[i] - 8) / Q) * Q, math.floor((size + 12) / Q) * Q
        local rr = ph / 2
        local function pill(xx, yy, ww, hh, c, a)
            local r2 = hh / 2
            T.color(c, a)
            V.pixelDisc(xx + r2, yy + r2, r2, Q); V.pixelDisc(xx + ww - r2, yy + r2, r2, Q)
            g.rectangle("fill", xx + r2, yy, ww - 2 * r2, hh)
        end
        pill(px - Q, py - Q, pw + 2 * Q, ph + 2 * Q, T.mix(col, {0,0,0}, .25), .9)
        pill(px, py, pw, ph, C.suits[it.s].dark, .95)
        T.color({1,1,1}, .12); g.rectangle("fill", px + rr, py + Q, pw - 2 * rr, Q)
        T.suitIcon(it.s, cx + size * .7, y + (size + 12) / 2, size * .45, col)
        T.text(short and tostring(it.n) or (it.n .. " " .. names[it.s]), cx + size * 1.25, y + 5, "bold", size, T.paper)
        cx = cx + widths[i]
    end
    return #items
end

-- Baza de póker: igual que el combate
local function drawPokerPanel(st, app, ctx)
    local my = ctx.my
    local S = my.view.sides[my.side]
    local p = S.poker
    local px, py, pw, ph = PANEL.x, PANEL.y, PANEL.w, PANEL.h
    T.panel(px, py, pw, ph, {fill = {.07,.05,.10}, gold = true})
    T.text("Baza de póker", px + 16, py + 10, "display", 22, T.gold)
    local info = p.used and "Usada este turno" or ("Cambios: " .. (p.swapsLeft or 0))
    T.text(info, px + pw - 176, py + 16, "ui", 13, T.muted, 160, "right")
    local hand = p.hand or {}
    local res = (#hand > 0) and p.result or nil
    local scoring = {}
    if res and res.scoring then for _, i in ipairs(res.scoring) do scoring[i] = true end end
    local cw = 64
    local myTurn = my.can_act and not ctx.client:pending()
    for i = 1, 5 do
        local c = hand[i]
        local x = px + 40 + (i - 1) * 70
        local y = py + 100
        if c then
            local over = T.inside(x - cw / 2, y - 46, cw, 92, app.mx, app.my) and not st.drag
            local sel = st.swapSel[i]
            local deal = math.max(0, math.min(1, (app.t - st.pokerDeal - (i - 1) * .07) / .25))
            local flip = deal * 2 - 1
            local lift = (sel and 16 or 0) + (over and myTurn and not p.used and 5 or 0)
            local glow = (scoring[i] and not sel) and T.gold or nil
            V.poker(c, x, y - lift, cw, {flip = flip, glow = glow and nil, dim = sel})
            if scoring[i] and not sel and flip > 0 then T.rrect(x - 18, y + 50 - lift, 36, 4, 2, T.gold, .9) end
            if sel then
                T.rrect(x - 30, y - lift - 12, 60, 22, 6, {.05,.03,.08}, .9)
                T.text("Cambiar", x - 30, y - lift - 9, "ui", 12, T.gold, 60, "center")
            end
            if over and c.mod and P.mods[c.mod] then
                local m = P.mods[c.mod]
                T.tooltip(app, "Carta " .. m.name, m.text, {color = m.color})
            end
            if myTurn and not p.used and (p.swapsLeft or 0) > 0 then
                T.hit(app, x - cw / 2, y - 46 - lift, cw, 92, function()
                    st.swapSel[i] = not st.swapSel[i] or nil
                    app:play("flip")
                end)
            end
        else
            T.rrect(x - cw / 2, y - 46, cw, 92, 8, {0,0,0}, .25)
            T.rrect(x - cw / 2 + .5, y - 45.5, cw - 1, 91, 8, T.line, .5, "line")
        end
    end
    local ry = py + 162
    if res and not p.used then
        local bad = (res.order or 9) <= 1
        T.text(res.name or "", px + 16, ry - 4, "display", 26, bad and T.red or T.paper, pw - 32, "center")
        local bonus = res.bonus or 0
        local line = "Potencia " .. (res.total or 0) .. (bonus > 0 and ("  (+" .. bonus .. ")") or bonus < 0 and ("  (" .. bonus .. ")") or "")
        if (res.mult or 1) > 1.001 then
            local parts = {}
            for _, pt in ipairs(res.multParts or {}) do parts[#parts + 1] = pt[1] end
            line = line .. "   x" .. string.format("%.2f", res.mult):gsub("0+$", ""):gsub("%.$", "") .. " " .. table.concat(parts, "·")
        end
        local ls = 14
        while T.width(line, "ui", ls) > pw - 32 and ls > 10 do ls = ls - 1 end
        T.text(line, px + 16, ry + 26 + (14 - ls) / 2, "ui", ls, (res.mult or 1) > 1.001 and T.gold or T.muted, pw - 32, "center")
        if bad then
            T.text("¡Cuidado! Carta alta da 2 de escudo al rival", px + 16, ry + 44, "ui", 12, T.red, pw - 32, "center")
        elseif (p.streak or 0) > 0 then
            T.text("Racha de " .. p.streak .. (p.streak == 1 and " baza" or " bazas"), px + 16, ry + 44, "ui", 12, T.gold, pw - 32, "center")
        end
        if res.split then chips(res.split, px + 10, ry + 60, 16, true, pw - 20) end
    elseif p.used then
        T.text("Vuelve a tener cartas en tu próximo turno.", px + 20, ry + 22, "ui", 15, T.muted, pw - 40, "center")
    end
    local nsel = 0
    for _ in pairs(st.swapSel) do nsel = nsel + 1 end
    local by = py + ph - 108
    T.button(app, "pk_swap", nsel > 0 and ("Cambiar " .. nsel) or "Cambiar", px + 16, by, 104, 42,
        (myTurn and not p.used and (p.swapsLeft or 0) > 0 and nsel > 0) and function()
            local idx = {}
            for i = 1, 5 do if st.swapSel[i] then idx[#idx + 1] = i end end
            st.swapSel = {}
            send(ctx, {type = "poker_swap", idx = idx})
        end or nil, {size = 15})
    if p.canRevert and not p.used then
        T.button(app, "pk_revert", "Volver", px + 126, by, 92, 42, myTurn and function()
            send(ctx, {type = "poker_revert"})
        end or nil, {style = "danger", size = 15})
    else
        T.button(app, "pk_suggest", "Sugerir", px + 126, by, 92, 42,
            (myTurn and not p.used and (p.swapsLeft or 0) > 0) and function()
                st.swapSel = {}
                local tb = ctx.view.tables[my.table + 1]
                local d = K.deckById[tb[my.side].deck or "starter"]
                local list = P.suggestSwap(hand, d and d.suit)
                for _, i in ipairs(list) do st.swapSel[i] = true end
                if #list == 0 then app:notify("Tu jugada ya es buena: úsala.") end
            end or nil, {style = "ghost", size = 15})
    end
    T.button(app, "pk_play", "Usar baza", px + 224, by, 120, 42,
        (myTurn and not p.used and #hand > 0) and function()
            st.swapSel = {}
            send(ctx, {type = "poker_play"})
        end or nil, {style = "gold", size = 16})
    local ly = py + ph - 50
    T.divider(px + 16, ly - 6, pw - 32, T.goldDk, .6)
    local names = {"Daño", "Escudo", "Vida", "Maná"}
    for s = 1, 4 do
        local x = px + 22 + (s - 1) * 84
        T.suitIcon(s, x + 8, ly + 18, 9, suitCol(s))
        T.text(names[s], x + 22, ly + 9, "ui", 14, T.paper)
    end
end

-- Dibuja la mesa completa. ctx = {view, my, ppl, client, onOverview}
function TB.draw(st, app, ctx)
    local my, view, ppl = ctx.my, ctx.view, ctx.ppl
    local v = my.view
    local me, foe = rows(my)
    local S, Fo = v.sides[me], v.sides[foe]
    local opts = my.can_act and v.options or nil
    local ox, oy = X.offset(st.fx)
    g.push()
    g.translate(ox, oy)
    -- mesa
    T.rrect(262, 106, 640, 400, 26, {.02,.015,.035}, .55)
    T.rrect(262.5, 106.5, 639, 399, 26, T.goldDk, .35, "line")
    T.color(T.gold, .18); g.rectangle("fill", 280, 304, 604, 1)
    T.text("RIVAL", 276, 116, "ui", 11, {.85,.45,.45}, nil, nil, .7)
    T.text("TU LADO", 276, 486, "ui", 11, {.45,.8,.85}, nil, nil, .7)
    -- objetivos válidos de la carta elegida o arrastrada
    local activeHi = st.drag and st.drag.hi or st.sel
    local targets = {}
    if activeHi then
        local opt = optionOf(my, activeHi)
        if opt and opt.playable then targets = opt.targets or {} end
    end
    local function isTarget(kind, row, lane)
        for _, t in ipairs(targets) do
            if kind == "lane" and t.lane == lane and not t.side and not t.hero then return true end
            if kind == "unit" and t.side and rowOf(my, t.side) == row and t.lane == lane then return true end
            if kind == "hero" and t.hero and rowOf(my, t.hero) == row then return true end
            if kind == "none" and t.none then return true end
        end
        return false
    end
    for l = 1, 4 do
        drawSlot(app, "foe", l, false)
        drawSlot(app, "me", l, isTarget("lane", "me", l))
    end
    if isTarget("none") then
        local p = math.sin(app.t * 5) * .5 + .5
        T.rrect(264, 108, 636, 396, 26, T.gold, .05 + .05 * p)
        g.setLineWidth(2); T.rrect(264.5, 108.5, 635, 395, 26, T.gold, .5 + .3 * p, "line"); g.setLineWidth(1)
    end
    -- criaturas
    local hoverUnit
    for _, side in ipairs({foe, me}) do
        local row = rowOf(my, side)
        for l = 1, 4 do
            local u = v.sides[side].lanes[l]
            if u then
                drawUnit(st, app, my, side, l, u, isTarget("unit", row, l) and T.gold or nil)
                local x, y, w, h = slotRect(row, l)
                if T.inside(x, y, w, h, app.mx, app.my) and not st.drag and not st.hoverHand then hoverUnit = u end
            end
        end
    end
    for _, gh in ipairs(st.ghosts) do
        local k = (app.t - gh.t0) / .7
        gh.unit.kw = gh.unit.kw or {}
        V.unit(gh.unit, gh.unit.atk or 0, gh.x, gh.y + k * 20, UW * (1 - k * .3), {alpha = 1 - k, rot = k * .3, flash = 1 - k})
    end
    if isTarget("hero", "foe") then
        local p = math.sin(app.t * 6) * .5 + .5
        T.glow(HERO.foe.x, HERO.foe.y, 110, T.gold, .4 + .3 * p)
    end
    drawHero(st, app, ctx, "foe")
    drawHero(st, app, ctx, "me")
    drawArtifacts(app, my, me, S)
    drawArtifacts(app, my, foe, Fo)
    -- mano rival (dorsos)
    for i = 1, Fo.handCount or 0 do
        local x, y, r = foeHandPos(i, Fo.handCount)
        V.back(x, y, 46, {rot = r})
    end
    g.pop()
    -- columna izquierda: vista previa al pasar el ratón por una criatura
    if hoverUnit then
        U.preview(app, hoverUnit.id, hoverUnit.up, 28, 140, 210, nil, 560)
    end
    -- cartas de la mano
    local hand = S.hand or {}
    local lay = handLayout(#hand)
    local top = st.drag and st.drag.hi or st.hoverHand
    for i, inst in ipairs(hand) do
        if i ~= top then
            local vv = st.vis[inst.uid]
            if vv then
                local opt = optionOf(my, i)
                local can = opt and opt.playable
                local fl = vv.drawn and math.min(1, (app.t - vv.drawn) / .45) * 2 - 1 or 1
                local dy = 0
                if app.data.options.motion and fl >= 1 then dy = math.sin(app.t * 1.25 + phaseOf(inst.uid)) * 2.4 * .65 end
                V.card(inst.id, inst.up, vv.x, vv.y + dy, HAND_W * vv.s, {rot = vv.r, flip = fl,
                    outline = can and my.can_act and fl > 0 and {.45,.9,1} or nil,
                    outlineAlpha = .65 + .35 * math.sin(app.t * 4), dim = my.can_act and not can})
            end
        end
    end
    g.push(); g.translate(ox, oy)
    X.draw(st.fx)
    g.pop()
    if top and hand[top] then
        local inst = hand[top]
        local vv = st.vis[inst.uid]
        if vv then
            local opt = optionOf(my, top)
            V.card(inst.id, inst.up, vv.x, vv.y, HAND_W * vv.s, {rot = vv.r,
                glow = st.drag and ((opt and opt.playable) and T.gold or T.red) or nil})
            if not st.drag and st.hoverHand == top then V.keywordHelp(inst.id, vv.x + HAND_W * vv.s / 2 + 12, 400, 220, nil, 700) end
        end
    end
    X.drawBanners(st.fx)
    drawPokerPanel(st, app, ctx)
    -- aviso de errores y mensajes
    if st.msg and app.t - st.msg.t < 2.2 then
        local k = math.min(1, (2.2 - (app.t - st.msg.t)) * 3)
        T.text(st.msg.text, 262, 508, "ui", 15, T.red, 640, "center", k)
    end
end

return TB
