-- Combate cooperativo. Reutiliza la mesa del duelo (carriles, criaturas, héroes, mano y baza de póker) y le añade:
--   * una columna de compañeros (foto, vida y carriles de cada uno); pulsa uno para mirar su mesa,
--   * la vida común del enemigo con las marcas de sus fases,
--   * pasar una carta a un compañero y cartas en pareja.
-- Todo se dibuja a partir de la vista que manda el servidor; las animaciones salen de los eventos.
local T = require("ui.theme")
local WS = require("online.waitscreen")
local V = require("ui.cardview")
local Burn = require("ui.burn")
local X = require("ui.fx")
local U = require("ui.common")
local B = require("ui.backdrop")
local I = require("ui.idle")
local Dg = require("ui.dragfx")
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local CU = require("online.coop_ui")
local UI = require("online.ui")
local g = love.graphics

local M = {}

local LANES = 4
local LANE_X = {336, 500, 664, 828}
local ROW_Y = {e = 209, p = 399}
local UW = 132
local UH = UW * V.TH / V.TW
local HERO = {e = {x = 582, y = 58, r = 30}, p = {x = 66, y = 556, r = 40}}
local PILE = {x = 14, y = 612, w = 114, h = 98}
local HAND_W, HAND_Y = 128, 598   -- la mano entera dentro de los 720 px (antes 640: se cortaba por abajo en ventanas 16:9)
local TABLE = {x = 262, y = 106, w = 640, h = 400}
local COLX, COLW = 912, 356
local PLATE_GAP = 4
local function plateH(S)
    local n = math.max(1, #S.view.team)
    return ({78, 78, 72, 66})[math.min(n, 4)]
end
local suitCol = function(s) return C.suits[s].color end

local function ease(k) k = math.max(0, math.min(1, k)); return 1 - (1 - k) ^ 3 end

local function speed(app) return app.data.options.speed == "Rápida" and .55 or 1 end

local function slotRect(side, lane)
    return LANE_X[lane] - UW / 2 - 4, ROW_Y[side] - UH / 2 - 4, UW + 8, UH + 8
end

local function posOf(ref)
    if not ref then return 577, 300 end
    if ref.hero then return HERO[ref.hero].x, HERO[ref.hero].y end
    if ref.side and ref.lane then return LANE_X[ref.lane], ROW_Y[ref.side] end
    if ref.hand then return ref.hand == "p" and 577 or 820, ref.hand == "p" and 560 or 40 end
    if ref.poker then return ref.poker == "p" and COLX + COLW / 2 or 577, ref.poker == "p" and 500 or 300 end
    return 577, 300
end

local function handLayout(n, w)
    local list = {}
    if n == 0 then return list end
    local spacing = math.min(w * .875, 470 / math.max(1, n - 1))
    if n == 1 then spacing = 0 end
    local total = spacing * (n - 1)
    for i = 1, n do
        local k = n == 1 and 0 or (i - 1) / (n - 1) * 2 - 1
        list[i] = {x = 577 - total / 2 + (i - 1) * spacing, y = (w == HAND_W and HAND_Y or 668) + k * k * 14, r = k * .09}
    end
    return list
end

local function nm(S, uid)
    for _, tm in ipairs(S.view.team) do if tm.user_id == uid then return CU.name(uid, tm.seat) end end
    return CU.name(uid)
end

local function tableOf(S, uid)
    local f = S.view.fight
    return f and f.tables and f.tables[uid or S.focus or S.view.you]
end

-- Acabados (foil con estilo, full art) de las cartas de un lado de la mesa que se mira. Mesa tuya: nil (V.card usa tu perfil);
-- la de un compañero: lo que manda el servidor (view.cos[uid]); el guardián y servidor viejo: {} (nunca con TUS foils).
local function cosOf(S, side, uid)
    if side == "e" then return {} end
    uid = uid or S.focus or S.view.you
    if uid == S.view.you then return nil end
    local all = S.view.cos
    return type(all) == "table" and type(all[uid]) == "table" and all[uid] or {}
end

local function teamOf(S, uid)
    for _, tm in ipairs(S.view.team) do if tm.user_id == uid then return tm end end
end

-- Estado ----------------------------------------------------------------------------------
function M.enter(S, app)
    S.focus = S.view.you
    S.f = {t0 = app.t, fx = X.new(app), later = {}, cursor = app.t, hv = {}, fl = {}, lunge = {}, land = {}, ghosts = {},
        sel = nil, swapSel = {}, passMode = false, log = {}, showcase = nil, burns = {}, heroFlash = {e = 0, p = 0}, lagPool = nil,
        pokerDeal = app.t, pokerSig = nil, an = {}, rise = {}, flights = {}, msg = nil, lastHand = 0, plateFlash = {},
        press = nil, drag = nil, hover = nil, pile = {}, pend = {}, dest = {}, fly = {}}
end

local function logLine(S, app, text, col)
    local F = S.f
    table.insert(F.log, 1, {text = text, t = app.t, c = col or T.muted})
    while #F.log > 6 do table.remove(F.log) end
end
M.logLine = logLine

local function later(S, app, delay, fn)
    local F = S.f
    local at = math.max(F.cursor, app.t) + (delay or 0)
    F.later[#F.later + 1] = {t = at, fn = fn}
    return at
end

-- Los eventos se encolan con pequeños retrasos para que se lean de uno en uno.
local GAP = {play = .34, attack = .5, damage = .12, hero_damage = .22, summon = .2, death = .18, round = .55, boss_phase = 1.5,
    player_down = 1.0, fight_start = 1.2, pair = .5, pass = .5, enrage = .6, heal = .15, bolt = .15, punish = .8}

local function addBurn(F, app, inst, dur, S, side)
    Burn.add(F.burns, inst, app.t, dur, S and cosOf(S, side or "p"))
end

function M.event(S, app, ev)
    local F = S.f
    if not F then return end
    local k, d = ev.kind, ev.data or {}
    local fx = F.fx
    local sp = speed(app)
    local behind = F.cursor - app.t
    local gap = (GAP[k] or 0) * sp
    if behind > 5 then gap = gap * .25 end
    if F.cursor < app.t then F.cursor = app.t end
    local mineT = (d.tbl == nil) or d.tbl == S.focus
    local function at(fn) F.later[#F.later + 1] = {t = F.cursor, fn = fn} end

    -- globales ---------------------------------------------------------------------------
    if k == "fight_start" then
        local en = d.enemy or {}
        local kind = d.kind == "boss" and "Guardián" or d.kind == "elite" and "Élite" or "Duelo"
        at(function()
            X.banner(fx, en.name or "Enemigo", kind .. (d.double and " · doble línea" or ""), d.kind == "boss" and T.red or T.gold, 1.4 * sp + .3)
            app:play("turn")
        end)
        F.round = 1
        logLine(S, app, kind .. ": " .. (en.name or ""), T.gold)
    elseif k == "round" then
        F.round = d.n
        at(function()
            X.banner(fx, "Ronda " .. d.n, "Jugad a la vez", T.gold, .9 * sp + .2)
            F.pokerDeal = app.t
            F.swapSel = {}
            F.sel = nil
            F.passMode = false
        end)
    elseif k == "boss_phase" then
        at(function()
            X.banner(fx, d.name or "Nueva fase", d.text, T.red, 2.1)
            X.shake(fx, 7)
            X.flashScreen(fx, {1,.2,.15}, .22)
            app:play("bighit")
        end)
        logLine(S, app, "Fase " .. (d.n or "?") .. ": " .. (d.name or ""), T.red)
    elseif k == "player_down" then
        local who = nm(S, d.user)
        at(function()
            X.banner(fx, who .. " ha caído", "Los demás siguen", T.red, 1.5)
            app:play("death")
        end)
        logLine(S, app, who .. " ha caído", T.red)
    elseif k == "enrage" then
        at(function() X.float(fx, HERO.e.x, HERO.e.y + 40, "¡Se enfurece! +1/+1", T.red, 24, {font = "display", life = 1.4}) end)
        logLine(S, app, "El enemigo se enfurece (+1/+1)", T.red)
    elseif k == "pair" then
        local text = d.text or "Cartas en pareja"
        at(function()
            X.float(fx, 577, 300, "Pareja de " .. (C.suits[d.suit] and C.suits[d.suit].name or ""), suitCol(d.suit or 1), 28, {font = "display", life = 1.5})
            X.ring(fx, 577, 300, 120, suitCol(d.suit or 1), .6)
        end)
        logLine(S, app, nm(S, d.a) .. " y " .. nm(S, d.b) .. ": " .. text, suitCol(d.suit or 1))
    elseif k == "pass" then
        at(function() F.flights[#F.flights + 1] = {from = d.from, to = d.to, t0 = app.t, inst = d.inst} app:play("slide") end)
        logLine(S, app, nm(S, d.from) .. " pasa una carta a " .. nm(S, d.to))
    elseif k == "punish" then
        at(function() X.float(fx, HERO.p.x + 120, 480, "Castigo -" .. (d.n or 0), T.red, 26, {font = "display", life = 1.4}) end)
        logLine(S, app, nm(S, d.target) .. " recibe el castigo del jefe", T.red)
    elseif k == "fight_win" then
        at(function() X.banner(fx, "Victoria", "El enemigo cae", T.gold, 1.4); app:play("rare") end)
    elseif k == "fight_lose" then
        at(function() X.banner(fx, "Derrota", "Nadie queda en pie", T.red, 1.6) end)
    elseif k == "timeout" or k == "away" then
        if d.user then logLine(S, app, nm(S, d.user) .. (k == "away" and " pasa a piloto automático" or " se ha quedado sin tiempo"), T.muted) end
    end

    -- de la mesa que se está mirando -----------------------------------------------------
    if mineT and d.tbl then
        if k == "play" then
            local inst = d.inst
            if inst and inst.uid and d.tbl == S.view.you then
                -- adónde vuela la carta que sale de TU mano (se usa cuando la vista ya no la trae)
                local tg = d.target or {}
                local dx, dy = 577, 300
                if tg.lane and not tg.side then dx, dy = LANE_X[tg.lane], ROW_Y.p else dx, dy = posOf(tg) end
                F.dest[inst.uid] = {x = dx, y = dy, t = app.t}
            end
            if inst and (d.side == "e" or (C.byId[inst.id] and C.byId[inst.id].type == "spell")) then
                local sp2 = C.byId[inst.id] and C.byId[inst.id].type == "spell"
                at(function() F.showcase = {inst = inst, t0 = app.t, side = d.side, dur = 1.0 * sp, hold = sp2 or nil} app:play("place") end)
            end
        elseif k == "burn" then
            if d.inst then F.burnedUid = d.inst.uid; at(function() F.showcase = nil; addBurn(F, app, d.inst, 1.3, S, d.side); app:play("burn", .8) end) end
        elseif k == "spell_done" then
            local inst = d.inst
            local c = inst and C.byId[inst.id]
            if inst and c and c.type == "spell" and F.burnedUid ~= inst.uid then
                at(function() addBurn(F, app, inst, 1.0, S, d.side); app:play("burn", .8) end)
            end
            at(function() if F.showcase and F.showcase.hold then F.showcase = nil end end)
        elseif k == "summon" then
            local u = d.unit
            if u then
                -- la vista ya trae la unidad: se oculta hasta su turno de animación (con tope por si se pierde el evento)
                if u.uid then F.pend[u.uid] = F.cursor + 2.5 end
                at(function()
                    local x, y = LANE_X[d.lane], ROW_Y[d.side]
                    if u.uid then F.pend[u.uid] = nil end
                    F.land[u.uid] = app.t
                    X.burst(fx, x, y + UH / 2 - 10, {.85,.75,.6}, 14, 160, .5, 4)
                    X.burst(fx, x, y, suitCol(C.byId[u.id].suit), 10, 120, .6, 5)
                    X.shake(fx, 2)
                    local rar = C.byId[u.id].rarity or 1
                    if rar >= 3 then
                        local rc = C.rarities[rar].color
                        X.flashScreen(fx, rc, rar == 4 and .3 or .2)
                        X.ring(fx, x, y, 90, rc, .6); X.ring(fx, x, y, 140, rc, .8)
                        X.burst(fx, x, y, rc, rar == 4 and 36 or 24, 240, .8, 6)
                        X.shake(fx, rar == 4 and 9 or 6)
                        if rar == 4 then app:play("reveal_boom"); app:play("reveal_jingle") else app:play("rare") end
                    end
                    app:play("place")
                end)
            end
        elseif k == "attack" then
            at(function()
                local sx, sy = LANE_X[d.lane], ROW_Y[d.side]
                local tx, ty = posOf(d.to)
                local dx, dy = tx - sx, ty - sy
                local len = math.sqrt(dx * dx + dy * dy)
                if len > 1 then F.lunge[d.side .. d.lane] = {t0 = app.t, dx = dx / len * 38, dy = dy / len * 38} end
            end)
        elseif k == "damage" then
            at(function()
                local x, y = LANE_X[d.lane], ROW_Y[d.side]
                if d.unit then F.fl[d.unit.uid] = 1 end
                X.float(fx, x, y - 10, "-" .. d.n, T.red, 36 + math.min(22, d.n * 3))
                X.burst(fx, x, y, {1,.55,.35}, 8 + d.n * 2, 220, .5, 5)
                X.ring(fx, x, y, 54 + d.n * 6, {1,.7,.4}, .35)
                X.shake(fx, 2 + d.n)
                app:play("hit", .9 + math.random() * .25)
            end)
        elseif k == "hero_damage" then
            at(function()
                local h = HERO[d.side]
                if not h then return end
                if (d.soak or 0) > 0 then X.float(fx, h.x + 40, h.y - 10, "-" .. d.soak, T.blue, 24, {font = "bold"}) end
                if (d.n or 0) > 0 then
                    X.float(fx, h.x, h.y, "-" .. d.n, T.red, 42 + math.min(26, d.n * 3))
                    X.burst(fx, h.x, h.y, {1,.4,.3}, 12 + d.n * 2, 260, .6, 6)
                    X.shake(fx, 3 + d.n)
                    F.heroFlash[d.side] = 1
                    app:play(d.n >= 5 and "bighit" or "hit")
                    if d.side == "p" and d.n >= 5 then X.flashScreen(fx, {1,.2,.15}, .16) end
                else app:play("shield") end
            end)
        elseif k == "heal" then
            at(function()
                local h = HERO[d.side]
                if h then X.float(fx, h.x, h.y - 20, "+" .. d.n, T.green, 32); X.burst(fx, h.x, h.y, T.green, 14, 150, .8, 5); app:play("heal") end
            end)
        elseif k == "shield" then
            at(function()
                local h = HERO[d.side]
                if h then X.float(fx, h.x, h.y - 20, "+" .. d.n .. " escudo", T.blue, 24, {font = "ui"}); X.ring(fx, h.x, h.y, h.r + 26, T.blue, .6) end
            end)
        elseif k == "mana" then
            at(function()
                local x, y = d.side == "p" and 210 or 700, d.side == "p" and 650 or 80
                X.float(fx, x, y, "+" .. d.n .. " maná", T.violet, 24, {font = "ui"})
            end)
        elseif k == "buff" then
            at(function()
                local x, y = LANE_X[d.lane], ROW_Y[d.side]
                X.float(fx, x, y - 30, "+" .. (d.a or 0) .. "/+" .. (d.h or 0), T.gold, 26)
                X.embers(fx, x - UW / 2, y - UH / 2, UW, UH, T.gold, 10)
            end)
        elseif k == "death" then
            local u = d.unit
            if u then
                -- la vista ya no la tiene: se queda en su casilla (fantasma quieto) hasta que le toca morir
                local gh = {unit = u, x = LANE_X[d.lane], y = ROW_Y[d.side], t0 = nil, side = d.side, lane = d.lane, until_ = F.cursor + 2.5}
                F.ghosts[#F.ghosts + 1] = gh
                at(function()
                    local x, y = LANE_X[d.lane], ROW_Y[d.side]
                    gh.t0 = app.t
                    local col = suitCol(C.byId[u.id].suit)
                    X.burst(fx, x, y, col, 30, 280, .9, 6)
                    X.ring(fx, x, y, 100, col, .5)
                    X.float(fx, x, y - 50, d.side == "e" and "¡Derribada!" or "Caída", d.side == "e" and T.gold or T.muted, 24, {font = "display", life = 1.2})
                    app:play("death")
                end)
            end
        elseif k == "undo" then
            -- una carta jugada este turno vuelve a la mano (deshacer)
            at(function()
                local x, y = d.lane and LANE_X[d.lane] or HERO.p.x, d.lane and ROW_Y[d.side] or HERO.p.y
                X.burst(fx, x, y, T.blue, 18, 170, .55, 5)
                X.float(fx, x, y - 40, "A la mano", T.blue, 22, {font = "ui"})
                app:play("whoosh")
            end)
        elseif k == "bounce" then
            at(function()
                X.float(fx, LANE_X[d.lane], ROW_Y[d.side], d.silent and "¡Robada!" or "A la mano", d.silent and T.violet or T.blue, 22, {font = "display"})
            end)
        elseif k == "reinforce" or k == "reinforce_in" then
            at(function()
                X.float(fx, LANE_X[d.lane], ROW_Y[d.side] + (k == "reinforce" and 40 or -40), k == "reinforce" and "Refuerzo" or "¡Refuerzo!", T.gold, 22, {font = "display"})
                if k == "reinforce_in" then X.burst(fx, LANE_X[d.lane], ROW_Y[d.side], T.gold, 20, 200, .7, 6) end
            end)
        elseif k == "bolt" then
            at(function()
                local fx1, fy1 = posOf(d.from)
                local tx, ty = posOf(d.to)
                X.bolt(fx, fx1, fy1, tx, ty, suitCol(d.suit or 1), .35, d.big)
            end)
        elseif k == "poker_play" then
            at(function()
                local res = d.res
                if res and res.name then
                    X.float(fx, COLX + COLW / 2, 470, res.name, T.gold, 26, {font = "display", life = 1.5})
                end
            end)
        elseif k == "stun" then
            at(function() X.float(fx, 577, 300, "¡Aturdidos!", {1,.82,.2}, 26, {font = "display", life = 1.3}) end)
        end
    end
    F.cursor = F.cursor + gap
end

function M.update(S, app, dt)
    local F = S.f
    if not F then return end
    X.update(F.fx, dt)
    -- eventos que ya toca mostrar
    local i = 1
    while i <= #F.later do
        local l = F.later[i]
        if l.t <= app.t then
            table.remove(F.later, i)
            pcall(l.fn)
        else i = i + 1 end
    end
    for k2 in pairs(F.fl) do F.fl[k2] = F.fl[k2] - dt * 4; if F.fl[k2] <= 0 then F.fl[k2] = nil end end
    for s in pairs(F.heroFlash) do F.heroFlash[s] = math.max(0, F.heroFlash[s] - dt * 3) end
    for j = #F.ghosts, 1, -1 do
        local gh = F.ghosts[j]
        if (gh.t0 and app.t - gh.t0 > .7) or (not gh.t0 and app.t > gh.until_) then table.remove(F.ghosts, j) end
    end
    for uid, t in pairs(F.pend) do if app.t > t then F.pend[uid] = nil end end
    for j = #F.flights, 1, -1 do if app.t - F.flights[j].t0 > .8 then table.remove(F.flights, j) end end
    if F.showcase and app.t - F.showcase.t0 > (F.showcase.hold and 8 or F.showcase.dur) then F.showcase = nil end
    local tb = tableOf(S)
    if tb then
        local pool = S.view.fight.pool
        F.lagPool = F.lagPool or pool.hp
        if F.lagPool > pool.hp then F.lagPool = math.max(pool.hp, F.lagPool - math.max(1, F.lagPool - pool.hp) * dt * 2.2) else F.lagPool = pool.hp end
        local sig = {}
        for _, c in ipairs(tb.p.poker.hand or {}) do sig[#sig + 1] = c.r .. c.s .. (c.mod or "") end
        sig = table.concat(sig, ",")
        if sig ~= F.pokerSig then
            F.pokerSig = sig
            F.pokerDeal = app.t
            F.swapSel = {}
        end
    end
    -- limpia la selección si la carta ya no existe
    local opts = S.view.fight and S.view.fight.options
    if F.sel and (not opts or not opts.hand[F.sel] or S.focus ~= S.view.you) then F.sel = nil; F.passMode = false end
    M.updateHand(S, app, dt)
end

-- Mano propia: posición, arrastre y objetivos ------------------------------------------------
-- La mano del jugador se dibuja SIEMPRE abajo (también mirando la mesa de un compañero o tras caer), como en el
-- combate del juego. Su animación se hace en update con dt (no en draw): una carta nueva nace ya en pantalla, se
-- recoloca si su posición deja de ser un número válido y nunca puede quedarse fuera de la ventana.
local function myTable(S) return S.view and S.view.fight and S.view.fight.tables and S.view.fight.tables[S.view.you] end
M.myTable = myTable

local function myHand(S)
    local tb = myTable(S)
    return (tb and tb.p and type(tb.p.hand) == "table") and tb.p.hand or {}
end

local function finite(n) return type(n) == "number" and n == n and n > -1e5 and n < 1e5 end

-- Rectángulo de pulsación de la carta i de la mano (la que tiene el ratón encima sube un poco).
local function handRect(lay, i, lift)
    local l = lay[i]
    return l.x - HAND_W / 2, l.y - HAND_W * .7 - (lift or 0), HAND_W, HAND_W * 1.4 + (lift or 0)
end

local function handIndexAt(S, mx, my)
    local hand = myHand(S)
    local lay = handLayout(#hand, HAND_W)
    local found
    for i = 1, #hand do
        local x, y, w, h = handRect(lay, i, (S.f and S.f.hover == i) and 26 or 0)
        if T.inside(x, y, w, h, mx, my) then found = i end
    end
    return found
end
M.handIndexAt = handIndexAt

-- ¿Puede el jugador tocar su mano ahora?
local function canActNow(S, app)
    local tb = myTable(S)
    local fight = S.view and S.view.fight
    return tb ~= nil and not tb.down and not tb.ended and fight ~= nil and fight.options ~= nil and not S.client:busy() and not app.modal
end
M.canActNow = canActNow

-- Deshacer: la carta de tu mesa que aún puedes devolver a la mano ({uid, kind, lane}) mientras la miras y puedes actuar
local function undoInfo(S, app)
    local tb = myTable(S)
    if not tb or S.focus ~= S.view.you or not canActNow(S, app) then return nil end
    local un = tb.p and tb.p.undo
    return type(un) == "table" and un.lane and un or nil
end
M.undoInfo = undoInfo

-- Placa de un compañero en la columna de la derecha (para pasarle una carta soltándola encima).
local function plateRect(S, uid)
    local y = 60
    local ph = plateH(S)
    for _, tm in ipairs(S.view.team) do
        if tm.user_id == uid then return COLX, y, COLW, ph end
        y = y + ph + PLATE_GAP
    end
end

-- Objetivo (de los que da el servidor para la carta i) bajo el punto (mx, my) de MI mesa.
local function targetAt(S, i, mx, my)
    local opts = S.view.fight and S.view.fight.options
    local o = opts and opts.hand and opts.hand[i]
    if not o then return nil end
    for _, t in ipairs(o.targets or {}) do
        if t.none then
            if T.inside(TABLE.x, TABLE.y, TABLE.w, TABLE.h, mx, my) then return t end
        elseif t.hero then
            local h = HERO[t.hero]
            if h and (mx - h.x) ^ 2 + (my - h.y) ^ 2 < (h.r + 16) ^ 2 then return t end
        elseif t.side and t.lane then
            local x, y, w, h = slotRect(t.side, t.lane)
            if T.inside(x, y, w, h, mx, my) then return t end
        elseif t.lane then
            local x, y, w, h = slotRect("p", t.lane)
            if T.inside(x, y, w, h, mx, my) then return t end
        end
    end
    return nil
end
M.targetAt = targetAt

-- Compañero al que se le puede pasar la carta soltándola sobre su placa.
local function passAt(S, mx, my)
    local opts = S.view.fight and S.view.fight.options
    for _, uid in ipairs(opts and opts.pass or {}) do
        local x, y, w, h = plateRect(S, uid)
        if x and T.inside(x, y, w, h, mx, my) then return uid end
    end
end

function M.updateHand(S, app, dt)
    local F = S.f
    if not F then return end
    local hand = myHand(S)
    local lay = handLayout(#hand, HAND_W)
    -- el arrastre empieza al mover con el botón pulsado (como en el combate del juego)
    if F.press and not F.drag then
        local down = love.mouse and love.mouse.isDown and love.mouse.isDown(1)
        local dx, dy = app.mx - F.press.x, app.my - F.press.y
        if down == false then F.press = nil
        elseif dx * dx + dy * dy > 64 and canActNow(S, app) then
            F.drag = {uid = F.press.uid}
            F.sel, F.passMode = nil, false
            S.focus = S.view.you          -- los objetivos se ven en tu mesa
            app:play("tap")
        end
    end
    -- índice de la carta arrastrada (la mano puede cambiar mientras tanto)
    local dragI
    if F.drag then
        for i, inst in ipairs(hand) do if inst.uid == F.drag.uid then dragI = i end end
        if not dragI then F.drag = nil end
    end
    F.dragI = dragI
    F.hover = nil
    if not F.drag and not app.modal and not app.blockHover then F.hover = handIndexAt(S, app.mx, app.my) end
    local alive = {}
    for i, inst in ipairs(hand) do
        alive[inst.uid] = true
        local l = lay[i]
        local v = F.hv[inst.uid]
        if v then v.inst = inst end
        if not v or not (finite(v.x) and finite(v.y) and finite(v.s) and finite(v.r)) then
            -- nace en su sitio, un poco más abajo (dentro de la pantalla) y se da la vuelta
            -- nace en la pila del mazo (pequeña) y vuela a su sitio dándose la vuelta; al empezar, ya en su sitio
            local fromDeck = F.handInit and not (v and v.born)
            v = {x = fromDeck and (PILE.x + 28) or l.x, y = fromDeck and (PILE.y + 38) or (l.y + 50), s = fromDeck and .3 or .85, r = l.r,
                born = v and v.born or app.t}
            F.hv[inst.uid] = v
        end
        local tx, ty, ts, tr, speed = l.x, l.y, 1, l.r, 14
        if dragI == i then tx, ty, ts, tr = app.mx, app.my, 1, 0
        elseif F.hover == i or F.sel == i then ty, ts = l.y - 26, 1.08 end
        if dragI == i then Dg.step(v, tx, ty, dt, ts)
        else
            Dg.release(v, dt)
            local k = math.min(1, math.max(0, dt or 0) * speed)
            v.x, v.y = v.x + (tx - v.x) * k, v.y + (ty - v.y) * k
            v.s, v.r = v.s + (ts - v.s) * k, v.r + (tr - v.r) * k
        end
        -- red de seguridad: una carta de la mano nunca se queda fuera de la ventana
        if dragI ~= i then
            v.x = math.max(T.X0 or 0, math.min((T.X1 or T.W), v.x))
            v.y = math.max(0, math.min(T.H - 40, v.y))
        end
    end
    F.handInit = true
    for uid, v in pairs(F.hv) do
        if not alive[uid] then
            -- la carta ya no está en la mano: si se ha jugado, vuela a su destino (y se encoge al llegar)
            local dst = F.dest[uid]
            if v.inst and finite(v.x) and finite(v.y) and dst then
                F.fly[#F.fly + 1] = {inst = v.inst, x0 = v.x, y0 = v.y, s0 = v.s, r0 = v.r, x1 = dst and dst.x or 577, y1 = dst and dst.y or 300, t0 = app.t}
            end
            F.dest[uid] = nil
            F.hv[uid] = nil
        end
    end
    for j = #F.fly, 1, -1 do if app.t - F.fly[j].t0 > .42 then table.remove(F.fly, j) end end
end

-- Pulsación sobre la propia mano: prepara clic o arrastre. Devuelve true si la usa.
function M.mousepressed(S, app, x, y, b)
    local F = S.f
    if not F then return false end
    if b == 2 then
        if F.drag or F.sel or F.passMode then F.drag, F.press, F.sel, F.passMode = nil, nil, nil, false; return true end
        -- clic derecho en el retrato de abajo: la ficha de perfil de quien lleva esa mesa (sus cosméticos)
        local tb = tableOf(S)
        local h = HERO.p
        if tb and tb.user_id and (x - h.x) ^ 2 + (y - h.y) ^ 2 < (h.r + 14) ^ 2 and not app.modal then
            require("online.profileview").open(app, CU.who(tb.user_id))
            return true
        end
        return false
    end
    if b ~= 1 then return false end
    -- doble clic sobre la carta que jugaste este turno: vuelve a la mano (lo valida el servidor)
    local un = undoInfo(S, app)
    if un and not F.drag then
        local rx, ry, rw, rh = slotRect("p", un.lane)
        if T.inside(rx, ry, rw, rh, x, y) then
            local lc = F.lastUndoClick
            if lc and lc.uid == un.uid and app.t - lc.t < .45 then
                F.lastUndoClick, F.sel = nil, nil
                S.act({type = "undo", uid = un.uid})
            else
                F.lastUndoClick = {uid = un.uid, t = app.t}
            end
            return true
        end
    end
    local i = handIndexAt(S, x, y)
    if not i then
        -- fijar la criatura bajo el ratón en el panel izquierdo (si el clic no tiene otro uso)
        local tb = tableOf(S)
        if tb and not F.sel and not F.drag and not app.modal then
            local hit
            for _, sd in ipairs({"e", "p"}) do
                for l = 1, LANES do
                    local u = tb[sd].lanes[l]
                    local rx, ry, rw, rh = slotRect(sd, l)
                    if u and T.inside(rx, ry, rw, rh, x, y) then hit = u.uid end
                end
            end
            if hit then F.pin = hit; app:play("tap"); return true end
            local onBtn = false
            for k = #app.hits, 1, -1 do local h = app.hits[k]; if T.inside(h.x, h.y, h.w, h.h, x, y) then onBtn = true; break end end
            if not onBtn then F.pin = nil end
        end
        return false
    end
    local inst = myHand(S)[i]
    F.press = {i = i, uid = inst.uid, x = x, y = y}
    return true
end

-- Clic (sin arrastrar) sobre la carta i: la misma lógica de siempre (seleccionar, segundo clic = lanzar).
local function clickCard(S, app, i)
    local F = S.f
    local hand = myHand(S)
    local inst = hand[i]
    local tb = myTable(S)
    if not inst or not tb then return end
    if tb.down then F.msg = {text = "Has caído: no puedes jugar cartas en este combate.", t = app.t}; app:play("error"); return end
    if tb.ended then F.msg = {text = "Ya has terminado tu turno.", t = app.t}; app:play("error"); return end
    if not canActNow(S, app) then return end
    S.focus = S.view.you
    local opts = S.view.fight.options
    local o = opts and opts.hand[i]
    if not o or not o.playable then
        -- sin jugada posible se puede elegir igualmente para pasarla a un compañero
        if o and opts.pass and #opts.pass > 0 then F.sel = i; F.passMode = false; app:play("tap") end
        F.msg = {text = o and o.cost and o.cost > (tb.p.mana or 0) and "No tienes maná suficiente para esta carta." or "Esta carta no se puede jugar ahora.", t = app.t}
        app:play("error")
        return
    end
    if F.sel == i then
        -- segunda pulsación: si solo hay «sin objetivo», se lanza
        local onlyNone = #o.targets == 1 and o.targets[1].none
        if onlyNone then S.act({type = "play", index = i, uid = inst.uid, target = {none = true}}) end
        F.sel = nil
    else
        F.sel = i; F.passMode = false
        app:play("tap")
    end
end

function M.mousereleased(S, app, x, y, b)
    local F = S.f
    if not F or b ~= 1 then return false end
    if F.drag then
        local i = F.dragI
        F.drag, F.press = nil, nil
        local hand = myHand(S)
        local inst = i and hand[i]
        if not inst or not canActNow(S, app) then return true end
        local t = targetAt(S, i, x, y)
        local to = passAt(S, x, y)
        local opts = S.view.fight.options
        local o = opts and opts.hand[i]
        if t and o and o.playable then
            S.act({type = "play", index = i, uid = inst.uid, target = t.none and {none = true} or t})
            F.sel = nil
        elseif to then
            S.act({type = "pass", index = i, to = to, uid = inst.uid})
            F.sel, F.passMode = nil, false
        elseif y < 540 then
            -- soltada fuera de un objetivo: vuelve a la mano
            F.msg = {text = (o and not o.playable) and (o.cost and o.cost > (myTable(S).p.mana or 0) and "No tienes maná suficiente para esta carta."
                or "Esta carta no se puede jugar ahora.") or "Suéltala sobre un objetivo válido (resaltado en dorado).", t = app.t}
            app:play("error")
        end
        return true
    end
    if F.press then
        local i = F.press.i
        local uid = F.press.uid
        F.press = nil
        local hand = myHand(S)
        if hand[i] and hand[i].uid == uid then clickCard(S, app, i) end
        return true
    end
    return false
end

-- Dibujo ----------------------------------------------------------------------------------
-- Hueco del tablero: fondo estático. highlight = true: destino válido al arrastrar; "dim": no válido.
local function drawSlot(app, side, lane, highlight)
    local x, y, w, h = slotRect(side, lane)
    local c = side == "p" and {.30,.55,.62} or {.62,.32,.34}
    T.rrect(x, y, w, h, 14, {.02,.015,.04}, .45)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 14, c, .28, "line")
    T.suitIcon(4, x + w / 2, y + h / 2, 14, c, .14)
    if highlight == true then Dg.slotMark(x, y, w, h, 14, T.gold, x * .01)
    elseif highlight == "dim" then Dg.slotDim(x, y, w, h, 14) end
end

local function lungeOffset(app, F, key)
    local l = F.lunge[key]
    if not l then return 0, 0 end
    local t = app.t - l.t0
    local k
    if t < .16 then k = (t / .16) ^ 2
    elseif t < .5 then k = 1 - ((t - .16) / .34)
    else F.lunge[key] = nil; return 0, 0 end
    k = math.max(0, k)
    return l.dx * k, l.dy * k
end


local function drawUnit(S, app, side, lane, u, atk, glow, un, dimmed)
    local F = S.f
    local ox, oy = lungeOffset(app, F, side .. lane)
    local land = F.land[u.uid] and math.max(0, 1 - (app.t - F.land[u.uid]) / .25) or 0
    local cx0, cy0 = LANE_X[lane], ROW_Y[side]
    local cw = UW * .9
    local drop = 0
    if u.backup then
        -- el Refuerzo asoma por detrás; al pasar el ratón sube
        local hover = T.inside(cx0 - UW / 2 - 4, cy0 - UH / 2 - 4, UW + 30, UH + 8, app.mx, app.my) and not app.modal
        local r = F.rise[u.uid] or 0
        r = r + ((hover and 1 or 0) - r) * math.min(1, app.dt * 10)
        F.rise[u.uid] = r
        local e = r * r * (3 - 2 * r)
        -- con Formación hay más Refuerzos: asoman detrás del primero, un poco más arriba y a la derecha
        local list = u.backups or {u.backup}
        for k = #list, 2, -1 do
            local bk = list[k]
            V.card(bk.id, bk.up, cx0 + 10 * k + e * (8 + 18 * (k - 1)), cy0 - 8 * k - e * (UH * .42 + 22 * (k - 1)), cw,
                {cos = cosOf(S, side), shadow = e > .1, rot = e * .05 * k, dim = e < .5})
        end
        V.card(u.backup.id, u.backup.up, cx0 + 10 + e * 8, cy0 - 8 - e * (UH * .42), cw, {cos = cosOf(S, side), shadow = e > .1, rot = e * .05, dim = e < .5, glow = e > .6 and T.gold or nil, glowPulse = .4})
        if e > .6 then
            local tw = T.width("Refuerzo", "ui", 12) + 14
            T.rrect(cx0 + 18 - tw / 2, cy0 - 8 - e * (UH * .42) - cw * .7 - 18, tw, 16, 4, {.08,.05,.03}, .95)
            T.text("Refuerzo", cx0 + 18 - tw / 2, cy0 - 8 - e * (UH * .42) - cw * .7 - 17, "ui", 12, T.gold, tw, "center")
        end
        drop = e * 14
    end
    local ib, ir, ix, isc = 0, 0, 0, 1
    do
        F.idleRest = F.idleRest or {}
        local key = "unit" .. tostring(u.uid or lane)
        local calm = I.active and ox == 0 and oy == 0 and land == 0
        local rest = F.idleRest[key] or (calm and 1 or 0)
        rest = rest + ((calm and 1 or 0) - rest) * math.min(1, (app.dt or .016) * 10)
        F.idleRest[key] = rest
        if I.active and rest > .002 then
            local dx, dy, dr, sc = I.off((u.uid or lane) * 1.37, 2.2)
            ib, ir, ix, isc = dy * rest, dr * rest * .8, dx * rest, 1 + (sc - 1) * rest
        end
    end
    local usc = 0
    if side == "p" and un and un.lane == lane then
        -- se puede devolver a la mano: respira y cada poco se sacude, con halo azul
        local ph = (app.t * 1.6 + (u.uid or 0) * .37) % 1.6
        ir = ir + (ph < .38 and math.sin(ph * 70) * (1 - ph / .38) or 0) * .035
        usc = math.sin(app.t * 3.2) * .012
        V.sparkles(cx0, cy0 + drop, UH * V.CW / V.CH, UH, 0, T.blue, .9, lane)
    end
    -- misma carta completa que en la mano, con ATK/VIDA actuales y los indicadores de estado encima
    local hovered = not app.modal and T.inside(cx0 - UW / 2 - 4, cy0 - UH / 2 - 4, UW + 8, UH + 8, app.mx, app.my)
    local en = F.land[u.uid] and (app.t - F.land[u.uid]) or 9
    local ea, eb = 1, 0
    if en < .3 and app.data.options.motion then local k = en / .3; ea = k * k * (3 - 2 * k); eb = (1 - k) * (1 - k) * -14 end
    local canAtk = side == "p" and not u.stun and (not u.sick or u.kw.haste) and false
    V.unitCard(u, atk or u.atk, cx0 + ox + ix, cy0 + oy + drop + ib + eb, UH * V.CW / V.CH,
        {rot = ir, alpha = ea, flash = F.fl[u.uid], glow = glow, prio = true,
        outline = F.pin == u.uid and T.gold or nil, outlineAlpha = .9, hover = hovered, key = u.uid or (side .. lane),
        glowPulse = math.sin(app.t * 6) * .3 + .7, showSick = side == "p", scale = (1 + usc) * isc, squash = Dg.squash(land), dim = dimmed or nil,
        cos = cosOf(S, side), foil = (cosOf(S, side) == nil and side == "p" and V.variant(u.id) or false) or nil})
end

local function drawHero(S, app, side, sv, tb)
    local F = S.f
    local h = HERO[side]
    local fl = F.heroFlash[side] or 0
    local ox = fl > 0 and math.sin(app.t * 80) * fl * 5 or 0
    local fight = S.view.fight
    local enemy = K.enemyById[fight.enemy.id] or {}
    I.sway("hero" .. side, h.x, h.y, 1.1, side == "e" and 6.5 or 8)   -- balanceo lento y sutil del retrato
    if side == "e" then
        local path = enemy.portrait
        if not path and not enemy.mod then path = "art/retratos/" .. (enemy.face or enemy.id or "farolera") .. ".png" end
        local border = {.72,.26,.26}
        V.roundPortrait(h.x + ox, h.y, h.r, fight.kind == "boss" and {.80,.62,.20} or border, path, enemy.art, 1,
            fight.kind == "boss" and "boss" or fight.kind == "elite" and "elite" or nil)
        if fl > 0 then T.color({1,.3,.25}, fl * .5); V.pixelDisc(h.x + ox, h.y, h.r - 6, 3) end
    else
        local tm = teamOf(S, tb.user_id)
        local deck = tm and K.deckById[tm.deck]
        local ix, iy, is
        if tb.user_id == S.view.you then
            ix, iy, is = V.playerPortrait(h.x + ox, h.y, h.r, deck and deck.art or nil, 1, app.data.options.portraitRes)
        else
            -- compañero: su foto y su marco de perfil equipado (si lo tiene)
            local who = CU.who(tb.user_id)
            local frame = V.cosImage("frame", who)
            if frame then
                local r = CU.roster[tb.user_id]
                ix, iy, is = V.framedPortrait(h.x + ox, h.y, h.r, frame, (r and r.img) or "art/retratos/jugador.png", deck and deck.art or nil, 1)
            else
                V.roundPortrait(h.x + ox, h.y, h.r, {.30,.58,.66}, "art/retratos/jugador.png", deck and deck.art or nil, 1)
            end
        end
        if fl > 0 and ix then T.color({1,.3,.25}, fl * .5); g.rectangle("fill", ix, iy, is, is) end
    end
    if sv.shield > 0 then
        local P3, half = 3, h.r + 15
        local x0, y0 = math.floor((h.x - half) / P3) * P3, math.floor((h.y - half) / P3) * P3
        local sz = math.floor(half * 2 / P3) * P3
        T.color(T.blue, .45 + .15 * math.sin(app.t * 3))
        g.rectangle("fill", x0 + 2 * P3, y0, sz - 4 * P3, P3); g.rectangle("fill", x0 + 2 * P3, y0 + sz - P3, sz - 4 * P3, P3)
        g.rectangle("fill", x0, y0 + 2 * P3, P3, sz - 4 * P3); g.rectangle("fill", x0 + sz - P3, y0 + 2 * P3, P3, sz - 4 * P3)
        -- el jefe lleva el marco pintado (corona, velas, paño): la chapa del escudo va fuera del aro, abajo a la derecha
        local bossH = side == "e" and fight.kind == "boss"
        local sbx, sby = h.x + h.r * (bossH and 1.3 or .8), h.y + h.r * (bossH and 1.0 or .75)
        T.icon("shield", sbx, sby, 16, {.25,.5,.85})
        T.shadowText(tostring(sv.shield), sbx - 16, sby - 11, "bold", 18, {1,1,1}, 32, "center")
    end
    g.pop()
end

-- Vida común del enemigo, con las marcas de las fases del jefe.
local function drawEnemyBar(S, app)
    local F = S.f
    local fight = S.view.fight
    local en = fight.enemy
    local pool = fight.pool
    local ns = 25
    while T.width(en.name, "display", ns) > 225 and ns > 16 do ns = ns - 1 end
    T.shadowText(en.name, 290, 14 + (25 - ns) * .6, "display", ns, T.paper, 230, "right")
    T.text(en.title or "", 290, 42, "ui", 13, T.muted, 230, "right")
    local bx, by, bw = 290, 66, 230
    T.bar(bx, by, bw, 14, pool.hp, pool.max, {.85,.25,.25}, F.lagPool)
    for _, ph in ipairs(fight.phases or {}) do
        local x = bx + bw * ph.at
        T.color(ph.done and {.5,.5,.55} or T.gold, ph.done and .5 or .9)
        g.rectangle("fill", math.floor(x) - 1, by - 3, 2, 20)
    end
    T.text(math.max(0, pool.hp) .. " / " .. pool.max, bx, 82, "bold", 16, T.paper, bw, "right")
    if T.inside(bx - 4, 60, bw + 8, 40, app.mx, app.my) then
        T.tooltip(app, "Vida común", "Todas las mesas golpean al mismo enemigo: su vida es una sola y se reparte según el número de jugadores." ..
            (#(fight.phases or {}) > 0 and "\n\nLas marcas doradas son las fases del jefe: al cruzarlas cambia de habilidades." or ""))
    end
end

local function chips(split, x, y, size, w)
    local items = {}
    local names = {"daño", "escudo", "vida", "maná"}
    for s = 1, 4 do if (split[s] or 0) > 0 then items[#items + 1] = {s = s, n = split[s]} end end
    local widths, total = {}, 0
    local short = false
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
    local cx = x + (w - total) / 2
    for i, it in ipairs(items) do
        local col = suitCol(it.s)
        local Q = 2
        local px, py = math.floor(cx / Q) * Q, math.floor(y / Q) * Q
        local pw, ph = math.floor((widths[i] - 8) / Q) * Q, math.floor((size + 12) / Q) * Q
        local function pill(xx, yy, ww, hh, c, a)
            local r2 = hh / 2
            T.color(c, a)
            V.pixelDisc(xx + r2, yy + r2, r2, Q); V.pixelDisc(xx + ww - r2, yy + r2, r2, Q)
            g.rectangle("fill", xx + r2, yy, ww - 2 * r2, hh)
        end
        pill(px - Q, py - Q, pw + 2 * Q, ph + 2 * Q, T.mix(col, {0,0,0}, .25), .9)
        pill(px, py, pw, ph, C.suits[it.s].dark, .95)
        T.suitIcon(it.s, cx + size * .7, y + (size + 12) / 2, size * .45, col)
        T.text(short and tostring(it.n) or (it.n .. " " .. names[it.s]), cx + size * 1.25, y + 5, "bold", size, T.paper)
        cx = cx + widths[i]
    end
end

-- Baza de póker (abajo a la derecha).
local function drawPoker(S, app, tb, mine, canAct)
    local F = S.f
    local p = tb.p.poker
    local px, py, pw, ph = COLX, 412, COLW, 300
    T.panel(px, py, pw, ph, {fill = {.07,.05,.10}, gold = true})
    T.text(mine and "Tu baza de póker" or ("Baza de " .. nm(S, tb.user_id)), px + 16, py + 9, "display", 20, T.gold, pw - 150)
    T.text(p.used and "Usada" or ("Cambios: " .. (p.swapsLeft or 0)), px + pw - 136, py + 14, "ui", 13, T.muted, 120, "right")
    local res = mine and p.result or nil
    local scoring = {}
    if res and res.scoring then for _, i in ipairs(res.scoring) do scoring[i] = true end end
    local cw = 58
    local ctrl = canAct and not p.used and (p.swapsLeft or 0) > 0
    for i = 1, 5 do
        local c = (p.hand or {})[i]
        local x = px + 34 + (i - 1) * 72
        local y = py + 80
        if c then
            local over = T.inside(x - cw / 2, y - 42, cw, 84, app.mx, app.my) and not app.modal
            local sel = F.swapSel[i]
            local deal = math.max(0, math.min(1, (app.t - F.pokerDeal - (i - 1) * .07) / .25))
            local flip = deal * 2 - 1
            local lift = (sel and 14 or 0) + (over and ctrl and 4 or 0)
            local dy, dx, dr, dsc = 0, 0, 0, 1
            if not sel and not over and flip > .6 then
                local w = math.max(0, (flip - .6) / .4)
                local by, br = I.dance(app, "pkd" .. i, 1.5, 1.5)
                dy, dr = by * w, br * w
            end
            V.poker(c, x + dx, y - lift + dy, cw * dsc, {rot = dr, flip = flip, dim = sel, gray = (tb.down or tb.ended or S.view.fight.options == nil) or nil,
                owner = (not mine) and CU.who(tb.user_id) or nil})
            if scoring[i] and not sel and flip > 0 then T.rrect(x - 16, y + 46 - lift + dy, 32, 4, 2, T.gold, .9) end
            if sel then
                T.rrect(x - 28, y - lift - 54, 56, 18, 6, {.05,.03,.08}, .9)
                T.text("Cambiar", x - 28, y - lift - 52, "ui", 12, T.gold, 56, "center")
            end
            if over and c.mod then
                local m = P.mods[c.mod]
                T.tooltip(app, "Carta " .. m.name, m.text, {color = m.color})
            end
            if ctrl then
                T.hit(app, x - cw / 2, y - 42 - lift, cw, 84, function() F.swapSel[i] = not F.swapSel[i] or nil; app:play("flip") end)
            end
        else
            T.rrect(x - cw / 2, y - 42, cw, 84, 8, {0,0,0}, .25)
            T.rrect(x - cw / 2 + .5, y - 41.5, cw - 1, 83, 8, T.line, .5, "line")
        end
    end
    local ry = py + 130
    if res and not p.used then
        local bad = (res.order or 9) <= 1
        T.text(res.name or "", px + 16, ry, "display", 23, bad and T.red or T.paper, pw - 32, "center")
        local line = "Potencia " .. (res.total or 0)
        if (res.bonus or 0) > 0 then line = line .. "  (+" .. res.bonus .. ")" elseif (res.bonus or 0) < 0 then line = line .. "  (" .. res.bonus .. ")" end
        local ls = 14
        while T.width(line, "ui", ls) > pw - 32 and ls > 10 do ls = ls - 1 end
        T.text(line, px + 16, ry + 28, "ui", ls, T.muted, pw - 32, "center")
        if res.split then chips(res.split, px + 10, ry + 50, 14, pw - 20) end
    elseif p.used then
        T.text("Vuelve a tener cartas el próximo turno.", px + 20, ry + 16, "ui", 14, T.muted, pw - 40, "center")
    elseif not mine then
        T.text("La mano de tu compañero es abierta: puedes ayudarle con tus cartas.", px + 20, ry + 8, "ui", 13, T.muted, pw - 40, "center")
    end
    if mine then
        local nsel = 0
        for _ in pairs(F.swapSel) do nsel = nsel + 1 end
        local by = py + ph - 62
        T.button(app, "pk_swap", nsel > 0 and ("Cambiar " .. nsel) or "Cambiar", px + 14, by, 100, 42,
            (ctrl and nsel > 0) and function()
                local idx = {}
                for i = 1, 5 do if F.swapSel[i] then idx[#idx + 1] = i end end
                S.act({type = "poker_swap", idx = idx})
            end or nil, {size = 15})
        if p.canRevert and not p.used then
            T.button(app, "pk_revert", "Volver", px + 120, by, 92, 42, canAct and function() S.act({type = "poker_revert"}) end or nil, {style = "danger", size = 15})
        else
            T.button(app, "pk_suggest", "Sugerir", px + 120, by, 92, 42, ctrl and function()
                F.swapSel = {}
                local tm = teamOf(S, S.view.you)
                local list = P.suggestSwap(p.hand, tm and K.deckById[tm.deck] and K.deckById[tm.deck].suit or nil)
                for _, i in ipairs(list) do F.swapSel[i] = true end
                if #list == 0 then app:notify("Tu jugada ya es buena: úsala.") end
            end or nil, {style = "ghost", size = 15})
        end
        T.button(app, "pk_play", "Usar baza", px + 218, by, pw - 232, 42,
            (canAct and not p.used and (p.handCount or #(p.hand or {})) > 0) and function() F.swapSel = {}; S.act({type = "poker_play"}) end or nil,
            {style = "gold", size = 16})
    end
    if T.inside(px, py, pw, 44, app.mx, app.my) then
        T.tooltip(app, "Cómo funciona el póker", "Cada turno recibes 5 cartas. La jugada da la potencia y el palo de cada carta decide el efecto: " ..
            "llama = daño, gota = escudo, hoja = vida, luna = maná. En la expedición conjunta el daño va a la vida común del enemigo.", {w = 340})
    end
end

-- Columna de compañeros (arriba a la derecha).
local function drawTeam(S, app, tb, opts)
    local F = S.f
    local fight = S.view.fight
    local y = 60
    local PLATE_H = plateH(S)
    local passTargets = {}
    if fight.options then for _, u in ipairs(fight.options.pass or {}) do passTargets[u] = true end end
    for _, tm in ipairs(S.view.team) do
        local t2 = fight.tables[tm.user_id]
        local mine = tm.user_id == S.view.you
        local st, sc
        if tm.abandoned then st, sc = "Se fue", T.faint
        elseif t2 and t2.down then st, sc = "Caído", T.red
        elseif tm.away then st, sc = "Piloto auto.", T.faint
        elseif t2 and t2.ended then st, sc = "Turno listo", T.green
        else st, sc = "Jugando", T.muted end
        local canPass = (F.passMode or F.drag) and passTargets[tm.user_id]
        local over = CU.plate(app, COLX, y, COLW, PLATE_H, {user_id = tm.user_id, seat = tm.seat, hp = t2 and t2.p.hp or tm.hp, max = t2 and t2.p.max or tm.max,
            down = t2 and t2.down, abandoned = tm.abandoned},
            {mine = mine, focus = S.focus == tm.user_id, mini = true, statusText = st, statusColor = sc, pulse = canPass})
        -- carriles de ese jugador (en pequeño)
        local mx0 = COLX + COLW - 10 - (4 * 34 + 3 * 3)
        local sv = t2 and t2.p
        for l = 1, LANES do
            local cx = mx0 + (l - 1) * 37 + 17
            local cy = y + PLATE_H / 2
            T.rrect(cx - 17, cy - 22, 34, 44, 5, {0,0,0}, .35)
            local u = sv and sv.lanes[l]
            if u and not (t2 and t2.down) then V.unit(u, (sv.atk and sv.atk[l]) or u.atk, cx, cy, 34, {cos = cosOf(S, "p", tm.user_id)}) end
        end
        if canPass then
            local p = math.sin(app.t * 6) * .5 + .5
            g.setLineWidth(2)
            T.rrect(COLX + .5, y + .5, COLW - 1, PLATE_H - 1, 10, T.gold, .5 + .4 * p, "line")
            g.setLineWidth(1)
        end
        T.hit(app, COLX, y, COLW, PLATE_H, function()
            if F.passMode and F.sel and passTargets[tm.user_id] then
                local inst = tb.p.hand[F.sel]
                S.act({type = "pass", index = F.sel, to = tm.user_id, uid = inst and inst.uid})
                F.sel, F.passMode = nil, false
            elseif t2 then
                S.focus = tm.user_id
                F.sel, F.passMode = nil, false
                app:play("tap")
            end
        end)
        -- su foto abre su ficha (con sus cosméticos), salvo al pasar una carta
        if not (F.passMode or F.drag) then
            require("online.profileview").hit(app, CU.who(tm.user_id), COLX + 6, y + 5, PLATE_H - 10, PLATE_H - 10, {tip = false})
        end
        if over then
            T.tooltip(app, CU.name(tm.user_id, tm.seat), (mine and "Eres tú. " or "Pulsa para ver su mesa; su foto, su perfil. ") .. "Vida " .. math.max(0, tm.hp or 0) .. "/" .. (tm.max or 0) ..
                ((t2 and t2.dmg and t2.dmg > 0) and ("\nDaño al enemigo este combate: " .. t2.dmg) or ""))
        end
        y = y + PLATE_H + PLATE_GAP
    end
    return y
end

-- Diario de la partida (entre los compañeros y el botón de turno).
local function drawLog(S, app, y0, y1)
    local F = S.f
    if y1 - y0 < 24 or #F.log == 0 then return end
    local y = y0 + 4
    for i, l in ipairs(F.log) do
        if y + 18 > y1 then break end
        local age = app.t - l.t
        local a = i == 1 and math.min(1, age * 4) or math.max(.35, 1 - (i - 1) * .14)
        T.text(UI.fit(l.text, "ui", 13, COLW - 12), COLX + 6, y, "ui", 13, l.c, COLW - 12, "left", a)
        y = y + 19
    end
end

local function drawLeft(S, app, tb, hovCard)
    local F = S.f
    local fight = S.view.fight
    local kindName = fight.kind == "boss" and "Guardián" or fight.kind == "elite" and "Élite" or "Duelo"
    local rem = S.client and S.client:remaining()
    T.rrect(14, 16, 246, 30, 8, {.04,.03,.06}, .8)
    T.waveText(kindName .. " · Ronda " .. fight.round, 24, 22, "ui", 15, T.paper, nil, nil, nil, {seed = 8})
    if rem then T.text(CU.clock(rem), 170, 20, "num", 18, rem <= 10 and T.red or T.paper, 80, "right") end
    if hovCard then
        I.push("leftcard", 133, 207, 2.4)   -- leve tilt de la carta del panel
        U.preview(app, hovCard.id, hovCard.up, 28, 60, 210, nil, 560, (hovCard.stun or hovCard.cos) and {stun = hovCard.stun, cos = hovCard.cos} or nil)
        g.pop()
        return
    end
    local y = 60
    local en = K.enemyById[fight.enemy.id]
    local phases = fight.phases or {}
    if #phases > 0 then
        local h = 34 + #phases * 40
        T.panel(18, y, 238, h, {r = 10, fill = {.10,.05,.07}, border = {.55,.25,.25}})
        T.text("Fases del guardián", 30, y + 8, "ui", 13, T.red)
        for i, ph in ipairs(phases) do
            local yy = y + 30 + (i - 1) * 40
            T.text(ph.name or ("Fase " .. i), 30, yy, "display", 15, ph.done and T.faint or T.paper, 214)
            T.text(ph.done and "Superada" or ("Al llegar al " .. math.floor(ph.at * 100 + .5) .. "% de vida"), 30, yy + 19, "ui", 12, ph.done and T.faint or T.muted, 214)
            if T.inside(18, yy - 3, 238, 40, app.mx, app.my) then T.tooltip(app, ph.name or "Fase", ph.text or "", {w = 300}) end
        end
        y = y + h + 10
    end
    if en and en.passive then
        local n, lh = T.lines(en.passive, "body", 14, 214)
        local h = 34 + n * lh
        T.panel(18, y, 238, h, {r = 10, fill = {.10,.05,.07}, border = {.55,.25,.25}})
        T.text("Habilidad del rival", 30, y + 8, "ui", 13, T.red)
        T.text(en.passive, 30, y + 27, "body", 14, T.paper, 214)
        y = y + h + 10
    end
    if fight.double then
        T.panel(18, y, 238, 50, {r = 10, fill = {.08,.05,.10}, border = T.line})
        T.text("Doble línea: la fila de atrás refuerza a la de delante.", 30, y + 8, "body", 13, T.muted, 214)
        y = y + 60
    end
    -- aviso de ayuda
    local hint
    local opts = fight.options
    local mine = S.focus == S.view.you
    if F.msg and app.t - F.msg.t < 2.4 then hint = {F.msg.text, true}
    elseif tb.down then hint = {"Has caído. Mira a tus compañeros: si ganan, te levantas.", false}
    elseif not mine then hint = {"Estás mirando la mesa de " .. nm(S, tb.user_id) .. ". Vuelve a la tuya con tu placa.", false}
    elseif tb.ended then hint = {"Turno terminado. Esperando a los demás...", false}
    elseif F.passMode then hint = {"Elige a qué compañero le pasas la carta (una por turno).", false}
    elseif (F.dragI or F.sel) and opts and opts.hand[F.dragI or F.sel] then
        local ai = F.dragI or F.sel
        local inst = tb.p.hand[ai]
        local c = inst and C.byId[inst.id]
        local o = opts.hand[ai]
        local verb = F.dragI and "Suelta" or "Pulsa"
        if c and not o.playable then
            hint = {(opts.pass and #opts.pass > 0) and "Esta carta no se puede jugar ahora: puedes pasársela a un compañero (suéltala sobre su placa)." or "Esta carta no se puede jugar ahora.", false}
        elseif c then
            if c.type == "unit" then hint = {verb .. " la criatura en uno de tus carriles libres (fila de abajo).", false}
            elseif c.type == "reinforce" then hint = {verb .. " sobre una criatura tuya: irá detrás como refuerzo.", false}
            elseif c.target == "none" then hint = {verb .. " sobre el tablero para lanzar el hechizo.", false}
            else hint = {F.dragI and "Suéltala sobre un objetivo resaltado en dorado." or "Elige el objetivo.", false} end
            if F.dragI and opts.pass and #opts.pass > 0 then hint[1] = hint[1] .. " O sobre la placa de un compañero para pasársela." end
        end
    end
    if app.data.options.hints == false and not (F.msg and app.t - F.msg.t < 2.4) then hint = nil end
    if hint then
        local hy = math.max(y + 4, 300)
        local n, lh = T.lines(hint[1], "body", 15, 206)
        local h = n * lh + 24
        T.panel(18, hy, 238, h, {r = 10, fill = hint[2] and {.16,.06,.07} or {.07,.06,.11}, border = hint[2] and T.red or T.goldDk})
        T.text(hint[1], 32, hy + 12, "body", 15, T.paper, 210)
        y = hy + h + 8
    end
    -- pasar carta
    if mine and opts and F.sel and opts.pass and #opts.pass > 0 and not F.passMode then
        T.button(app, "pass_go", "Pasar esta carta", 18, math.max(y + 2, 380), 238, 40, function() F.passMode = true; app:play("tap") end, {style = "ghost", size = 15})
    elseif F.passMode then
        T.button(app, "pass_cancel", "Cancelar", 18, math.max(y + 2, 380), 238, 40, function() F.passMode = false end, {style = "ghost", size = 15})
    end
end

-- Mano propia (abajo, siempre). Las posiciones las lleva M.updateHand; aquí solo se pinta.
local function drawHand(S, app, canAct, down)
    local F = S.f
    local fight = S.view.fight
    local tb = myTable(S)
    if not tb then return nil end
    -- fuera de tu turno (turno del enemigo, ya has terminado o has caído) tu mano se ve en gris
    local gray = tb.down or tb.ended or fight.options == nil
    local hand = myHand(S)
    local opts = fight.options
    local lay = handLayout(#hand, HAND_W)
    local hovered
    local top = F.dragI or F.hover
    local function one(i)
        local inst = hand[i]
        local v = F.hv[inst.uid]
        if not v then return end
        local o = opts and opts.hand[i]
        local can = o and o.playable and canAct
        local sel = F.sel == i
        local fl = math.min(1, (app.t - (v.born or app.t)) / .45) * 2 - 1
        local dy, dx, dr, dsc = 0, 0, 0, 1
        do
            F.idleRest = F.idleRest or {}
            local tgt = (F.dragI ~= i and not sel and fl >= 1 and math.abs(v.x - lay[i].x) + math.abs(v.y - lay[i].y) < 12) and 1 or 0
            local k = F.idleRest["h" .. tostring(inst.uid or i)] or tgt
            k = k + (tgt - k) * math.min(1, (app.dt or .016) * 10)
            F.idleRest["h" .. tostring(inst.uid or i)] = k
            if k > .002 then
                local ox2, oy2, or2 = I.off(tonumber(inst.uid) or i, 2.4)
                dx, dy, dr = ox2 * k, oy2 * k, or2 * k
            end
        end
        local glow = sel and T.gold or nil
        if F.dragI == i then glow = (not (o and o.playable)) and T.red or nil end
        local sdx, sdy, sda = Dg.shadow(v)
        V.card(inst.id, inst.up, v.x + dx, v.y + dy, HAND_W * v.s * dsc, {rot = v.r + dr, flip = fl, hover = (F.hover == i and not F.drag and F.dragI ~= i) or false, hkey = "hand" .. tostring(inst.uid or i), glow = glow, shadowDX = sdx, shadowDY = sdy, shadowA = sda, glowPulse = .7 + .3 * math.sin(app.t * 5),
            outline = can and not sel and F.dragI ~= i and fl > 0 and {.45,.9,1} or nil, outlineAlpha = .65 + .35 * math.sin(app.t * 4),
            dim = (down or not can) and not sel and F.dragI ~= i and not gray, prio = top == i or nil,
            gray = (gray or (o and o.cost and o.cost > ((myTable(S) or {p = {}}).p.mana or 0))) or nil})
    end
    for i = 1, #hand do if i ~= top then one(i) end end
    if top and hand[top] then one(top) end
    if F.hover and hand[F.hover] then hovered = {i = F.hover, inst = hand[F.hover]} end
    return hovered
end

-- Mano de un compañero (abierta en el cooperativo), en pequeño en la columna izquierda al mirar su mesa.
local function drawMateHand(S, app, tb)
    local hand = (tb and tb.p and tb.p.hand) or {}
    local n = #hand
    if n == 0 then return nil end
    local w = 44
    local spacing = n > 1 and math.min(w + 4, (238 - w) / (n - 1)) or 0
    local x0, y = 18 + w / 2, 470
    T.text("Mano de " .. UI.fit(nm(S, tb.user_id), "ui", 13, 170), 18, y - 52, "ui", 13, T.muted, 238)
    local hov
    for i, inst in ipairs(hand) do
        local x = x0 + (i - 1) * spacing
        V.card(inst.id, inst.up, x, y, w, {shadow = false, cos = cosOf(S, "p", tb.user_id)})
        if T.inside(x - w / 2, y - w * .7, math.max(spacing, 1), w * 1.4, app.mx, app.my) and not app.modal then hov = inst end
    end
    return hov
end

-- Mazo y usadas (abajo a la izquierda, como en el combate del juego): pulsa para ver las cartas.
local function drawPiles(S, app)
    local F = S.f
    local tb = myTable(S)
    if not tb then return end
    local p = tb.p
    g.push()   -- caja estática
    T.panel(PILE.x, PILE.y, PILE.w, PILE.h, {r = 10, fill = {.06,.045,.09}, alpha = .92})
    local function pile(id, cx, n, label, list, title, body, dim)
        local cw = 38
        local ch = cw * V.CH / V.CW
        local cy = PILE.y + 38
        local st = F.pile[id] or {h = 0}
        F.pile[id] = st
        if id == "deck" then I.sway("pdeck", cx, cy, 0) else I.sway("pdisc", cx, cy, .8, 9) end   -- mazo: destello ocasional; usadas: balanceo lento
        local active = n > 0 and type(list) == "table"
        local free = not app.modal and not F.drag and not app.blockHover
        local over = T.inside(cx - 26, PILE.y + 2, 52, PILE.h - 4, app.mx, app.my) and free
        if active then
            T.hit(app, cx - 26, PILE.y + 2, 52, PILE.h - 4, function()
                U.openDeck(app, {title = title, subtitle = body, cards = list, cos = cosOf(S, "p")})
            end, "pile_" .. id)
        end
        st.h = st.h + (((over and active) and 1 or 0) - st.h) * math.min(1, (app.dt or 0) * 14)
        if over then T.tooltip(app, label .. ": " .. n .. (n == 1 and " carta" or " cartas") .. (active and " · pulsa para verlas" or ""), body, {w = 300}) end
        if n <= 0 then
            T.rrect(cx - cw / 2, cy - ch / 2, cw, ch, 6, {0,0,0}, .3)
            T.rrect(cx - cw / 2 + .5, cy - ch / 2 + .5, cw - 1, ch - 1, 6, T.line, .6, "line")
        else
            local layers = math.min(5, math.ceil(n / 4))
            for j = layers - 1, 1, -1 do T.rrect(cx - cw / 2, cy - ch / 2 - j * 1.5, cw, ch, 6, j % 2 == 0 and {.07,.045,.11} or T.goldDk, .9) end
            local sh = id == "deck" and I.shimmer("deckshim", 7, 1) or 0
            local faceUp = id == "disc" and type(list) == "table" and #list > 0   -- usadas boca arriba, la última encima
            local topO = {cos = cosOf(S, "p"), shadow = false, dim = dim, rot = -.08 * st.h + math.sin(sh * 12) * .05 * sh,
                outline = st.h > .01 and T.gold or nil, outlineAlpha = st.h * .8}
            if faceUp then
                local prev = #list >= 2 and layers >= 2 and list[#list - 1]
                if prev then V.card(prev.id, prev.up, cx, cy - layers * 1.5 + 1.5, cw, {shadow = false, rot = .05, cos = cosOf(S, "p")}) end
                local tc = list[#list]
                topO.dim = false
                V.card(tc.id, tc.up, cx, cy - layers * 1.5 - st.h * 6, cw, topO)
            else
                V.back(cx, cy - layers * 1.5 - st.h * 6, cw, topO)
            end
        end
        local pw, ph, py = 46, 28, PILE.y + PILE.h - 32
        T.rrect(cx - pw / 2, py, pw, ph, 6, {.05,.035,.08}, .97)
        T.rrect(cx - pw / 2 + .5, py + .5, pw - 1, ph - 1, 6, st.h > .3 and T.gold or T.goldDk, .8, "line")
        T.spaced(label, cx - pw / 2, py + 2, "ui", 9, st.h > .3 and T.gold or T.muted, pw, "center", .12, nil, .9)
        T.waveText(tostring(n), cx - pw / 2, py + 12, "num", 15, n > 0 and T.paper or T.faint, pw, "center", nil, {amp = 1.2, seed = id == "deck" and 1 or 4})
        g.pop()
    end
    local nd, nu = p.deckCount or #(p.deck or {}), p.discardCount or #(p.discard or {})
    pile("deck", PILE.x + 28, nd, "Mazo", p.deck, "Cartas por robar", nd .. " cartas en tu mazo (el orden es secreto)", false)
    pile("disc", PILE.x + PILE.w - 28, nu, "Usadas", p.discard, "Cartas usadas", "Se vuelven a barajar cuando se acaba tu mazo.", true)
    g.pop()
end

local function drawBody(S, app)
    local F = S.f
    local v = S.view
    local fight = v.fight
    local me = v.you
    if not F or not fight then return end
    local tb = tableOf(S)
    if not tb then S.focus = me; tb = tableOf(S) end
    if not tb then return end
    local mine = tb.user_id == me
    local canAct = mine and not tb.down and not tb.ended and not S.client:busy() and fight.options ~= nil and not app.modal
    local opts = fight.options
    S.cur = {sides = {p = tb.p, e = tb.e}}

    B.draw(app, "combat", .35)
    local ox, oy = X.offset(F.fx)
    g.push()
    g.translate(ox, oy)
    -- mesa
    T.rrect(TABLE.x, TABLE.y, TABLE.w, TABLE.h, 26, {.02,.015,.035}, .55)
    T.rrect(TABLE.x + .5, TABLE.y + .5, TABLE.w - 1, TABLE.h - 1, 26, T.goldDk, .35 + (I.beat("mesa", .9) - .5) * .16, "line")   -- el borde de la mesa late
    T.color(T.gold, .18); g.rectangle("fill", 280, 304, 604, 1)
    I.push("lblr", 295, 122, 1.2, {noRot = true})
    T.text("ENEMIGO", 276, 116, "ui", 11, {.85,.45,.45}, nil, nil, .7)
    g.pop()
    I.push("lblp", 300, 492, 1.2, {noRot = true})
    T.text(mine and "TU LADO" or ("LADO DE " .. UI.fit(string.upper(nm(S, tb.user_id)), "ui", 11, 300)), 276, 486, "ui", 11, {.45,.8,.85}, nil, nil, .7)
    g.pop()
    -- objetivos
    -- carta activa: la que se arrastra o la seleccionada (los objetivos válidos se resaltan en dorado)
    local active = F.dragI or F.sel
    local targets = {}
    if mine and active and not F.passMode and opts and opts.hand[active] then targets = opts.hand[active].targets or {} end
    local function isTarget(kind, side, lane)
        for _, t in ipairs(targets) do
            if kind == "lane" and t.lane == lane and not t.side and not t.hero then return true end
            if kind == "unit" and t.side == side and t.lane == lane then return true end
            if kind == "hero" and t.hero == side then return true end
            if kind == "none" and t.none then return true end
        end
        return false
    end
    local function play(target)
        local o = opts and opts.hand[F.sel]
        local inst = tb.p.hand[F.sel]
        if not o or not inst then return end
        S.act({type = "play", index = F.sel, uid = inst.uid, target = target})
        F.sel = nil
    end
    local laneMode, unitMode = false, false
    for _, t in ipairs(targets) do
        if t.lane and not t.side then laneMode = true elseif t.side or t.hero then unitMode = true end
    end
    for l = 1, LANES do
        drawSlot(app, "e", l, false)
        drawSlot(app, "p", l, isTarget("lane", "p", l) or (F.dragI and laneMode and "dim") or false)
    end
    if isTarget("none") then
        local p = math.sin(app.t * 5) * .5 + .5
        T.rrect(TABLE.x + 2, TABLE.y + 2, TABLE.w - 4, TABLE.h - 4, 26, T.gold, .05 + .05 * p)
        g.setLineWidth(2); T.rrect(TABLE.x + 2.5, TABLE.y + 2.5, TABLE.w - 5, TABLE.h - 5, 26, T.gold, .5 + .3 * p, "line"); g.setLineWidth(1)
        if canAct then T.hit(app, TABLE.x, TABLE.y, TABLE.w, TABLE.h, function() play({none = true}) end) end
    end
    local hoverUnit, hoverSide
    local un = undoInfo(S, app)
    for _, side in ipairs({"e", "p"}) do
        local sv = tb[side]
        for l = 1, LANES do
            local u = sv.lanes[l]
            local x, y, w, h = slotRect(side, l)
            if u and not F.pend[u.uid] then
                local ut = isTarget("unit", side, l)
                drawUnit(S, app, side, l, u, sv.atk and sv.atk[l], ut and T.gold or nil, un, F.dragI and unitMode and not ut)
                if T.inside(x, y, w, h, app.mx, app.my) and not app.modal then
                    hoverUnit = u; hoverSide = side
                    if side == "p" and un and un.lane == l then F.undoHover = l end
                end
            end
            if canAct and F.sel then
                if side == "p" and isTarget("lane", "p", l) and not u then
                    T.hit(app, x, y, w, h, function() play({lane = l}) end)
                elseif u and isTarget("unit", side, l) then
                    T.hit(app, x, y, w, h, function() play({side = side, lane = l}) end)
                end
            end
        end
    end
    if un and F.undoHover == un.lane and hoverUnit then
        require("scenes.combat").undoChip(LANE_X[un.lane], ROW_Y.p + UH / 2 + 6)
    end
    F.undoHover = nil
    for _, gh in ipairs(F.ghosts) do
        local sv = tb[gh.side]
        local cur = sv and sv.lanes[gh.lane]
        if not (cur and cur.uid == gh.unit.uid) then
            local k = gh.t0 and math.min(1, (app.t - gh.t0) / .7) or 0
            V.unitCard(gh.unit, gh.unit.atk, gh.x, gh.y + k * 20, UH * V.CW / V.CH, {alpha = 1 - k, rot = k * .3, flash = k > 0 and 1 - k or nil,
                scale = 1 - k * .3, prio = true, cos = cosOf(S, gh.side)})
        end
    end
    -- héroes
    if isTarget("hero", "e") then
        V.pixelRing(HERO.e.x, HERO.e.y, HERO.e.r + 14, T.gold, 1, 4)
        if canAct then T.hit(app, HERO.e.x - HERO.e.r, HERO.e.y - HERO.e.r, HERO.e.r * 2, HERO.e.r * 2, function() play({hero = "e"}) end) end
    end
    if isTarget("hero", "p") then
        V.pixelRing(HERO.p.x, HERO.p.y, HERO.p.r + 14, T.gold, 1, 4)
        if canAct then T.hit(app, HERO.p.x - HERO.p.r, HERO.p.y - HERO.p.r, HERO.p.r * 2, HERO.p.r * 2, function() play({hero = "p"}) end) end
    end
    drawHero(S, app, "e", tb.e, tb)
    drawHero(S, app, "p", tb.p, tb)
    I.push("einfo", 410, 50, 1.6, {noRot = true})
    drawEnemyBar(S, app)
    -- maná y mazo del enemigo
    T.icon("mana", 646, 50, 9, T.violet)
    T.waveText(tb.e.mana .. "/" .. tb.e.cap, 660, 40, "num", 15, T.paper, nil, nil, nil, {seed = 3})
    T.icon("deck", 646, 78, 9, T.muted)
    T.waveText(tostring(tb.e.deckCount or 0), 660, 68, "num", 15, T.muted, nil, nil, nil, {seed = 5})
    g.pop()
    -- mano oculta del enemigo (solo cantidad)
    for i = 1, tb.e.handCount or 0 do
        local n = tb.e.handCount
        local spacing = math.min(26, 150 / math.max(1, n))
        V.back(800 + (i - 1) * spacing, 34, 46, {rot = (i - (n + 1) / 2) * .06, owner = false})
    end
    g.pop()

    -- panel de mi héroe
    do
        local sv = tb.p
        local IX = 142
        I.push("pinfo", IX + 59, 627, 1.6, {noRot = true})
        T.rrect(IX - 10, 544, 138, 166, 10, {.04,.03,.06}, .78)
        T.text(mine and "Tú" or UI.fit(nm(S, tb.user_id), "display", 20, 120), IX, 550, "display", 22, T.paper, 118)
        T.bar(IX, 580, 116, 12, sv.hp, sv.max, {.30,.80,.45})
        T.waveText(math.max(0, sv.hp) .. " / " .. sv.max, IX, 594, "num", 16, T.paper, nil, nil, nil, {seed = 6})
        local total = math.max(sv.cap, sv.mana)
        T.icon("mana", IX + 7, 631, 8, T.violet)
        T.waveText("Maná " .. sv.mana .. "/" .. sv.cap, IX + 20, 622, "ui", 15, T.violet, nil, nil, nil, {seed = 7})
        for i = 1, total do
            local col = (i - 1) % 5
            local row = math.floor((i - 1) / 5)
            local x = IX + 10 + col * 22
            local gy = 652 + row * 22
            local full = i <= sv.mana
            local extra = i > sv.cap
            T.icon("mana", x, gy, 9, full and (extra and T.violet or {.66,.50,.95}) or {.2,.2,.3}, full and 1 or .22)
        end
        g.pop()
    end
    drawPiles(S, app)

    -- compañeros, diario, turno y póker
    I.push("team", COLX + COLW / 2, 200, 1.2, {noRot = true, noScale = true})
    local ty = drawTeam(S, app, tb)
    T.noWave = true; drawLog(S, app, ty + 2, 342); T.noWave = false
    g.pop()
    local label, enabled
    if tb.down or not tableOf(S, me) or tableOf(S, me).down then label = "Has caído"
    elseif tableOf(S, me).ended then
        local waiting = 0
        for _, tm in ipairs(v.team) do
            local t2 = fight.tables[tm.user_id]
            if t2 and not t2.down and not t2.ended and not tm.away and not tm.abandoned then waiting = waiting + 1 end
        end
        label = waiting > 0 and ("Esperando a " .. waiting) or "Resolviendo..."
    else label, enabled = "Terminar turno", true end
    local myTb = tableOf(S, me)
    local myCan = enabled and not S.client:busy() and not app.modal
    local p = myTb and myTb.p and myTb.p.poker
    T.button(app, "end_turn", label, COLX + 14, 350, COLW - 28, 52, myCan and function() F.sel = nil; F.passMode = false; S.act({type = "end_turn"}) end or nil,
        {style = "gold", gems = true, size = 22, font = "display", pulse = myCan and opts and not F.msg and opts.hand and (function()
            for _, o in ipairs(opts.hand) do if o.playable then return false end end
            return p and (p.used or #(p.hand or {}) == 0) or false
        end)()})
    I.push("pokerpanel", COLX + COLW / 2, 562, 1.2, {noRot = true, noScale = true})
    drawPoker(S, app, tb, mine, canAct)
    g.pop()

    -- reliquias y menú
    T.button(app, "cb_menu", "", 1222, 12, 44, 40, function()
        CU.pauseMenu(app, function() CU.confirmLeave(app, function() S.leave() end) end)
    end, {style = "ghost", content = function(bx, by, bw, bh) T.icon("gear", bx + bw / 2, by + bh / 2 - 2, 15) end})
    local rx = 1196
    for i = #(v.me.relics or {}), 1, -1 do
        local r = K.relicById[v.me.relics[i]]
        rx = rx - 36
        if r and rx > 920 then
            I.push("rel" .. i, rx, 32, 2); T.relicIcon(r.icon, rx, 32, 14, nil, r.id); g.pop()
            if T.inside(rx - 15, 17, 30, 30, app.mx, app.my) then T.relicTip(app, r) end
        end
    end

    -- mano: la TUYA siempre abajo (aunque mires la mesa de un compañero o hayas caído)
    local myTb = tableOf(S, me)
    local meDown = myTb and myTb.down
    local myCanAct = canActNow(S, app)
    local hov = drawHand(S, app, myCanAct, meDown)
    for _, fl in ipairs(F.fly) do
        local k = math.min(1, (app.t - fl.t0) / .38)
        local e = ease(k)
        local fs = (fl.s0 or 1) + (.62 - (fl.s0 or 1)) * e
        V.card(fl.inst.id, fl.inst.up, fl.x0 + (fl.x1 - fl.x0) * e, fl.y0 + (fl.y1 - fl.y0) * e - math.sin(k * math.pi) * 40, HAND_W * fs,
            {rot = (fl.r0 or 0) * (1 - e), alpha = k < .7 and 1 or math.max(0, 1 - (k - .7) / .3), shadow = true, prio = true, cos = cosOf(S, "p")})
    end
    if meDown then
        T.rrect(278, 512, 600, 62, 14, {.10,.04,.05}, .9)
        T.text("Has caído. Tus compañeros siguen luchando.", 278, 520, "display", 22, T.red, 600, "center")
        T.text("Si ganan, te levantas con un tercio de vida.", 278, 548, "ui", 15, T.muted, 600, "center")
    elseif myTb and myTb.ended then
        T.rrect(278, 520, 600, 30, 10, {.04,.03,.06}, .85)
        WS.block(app, {x = 278 + 300, y = 525, compact = true, text = "Esperando a los compañeros", logo = WS.logo("coop"),
            secs = WS.elapsed(app, "coop_turn"), size = 15, maxw = 596, onCancel = function() S.cancelWait() end, cancelId = "cf_cancel"})
    end
    if not mine then
        local mh = drawMateHand(S, app, tb)
        if mh and not hov then hov = {inst = {id = mh.id, up = mh.up, cos = cosOf(S, "p", tb.user_id)}} end
    end

    -- columna izquierda (vista previa de una carta si se pasa el ratón por ella)
    local hovCard
    if hov then hovCard = hov.inst elseif hoverUnit then hovCard = {id = hoverUnit.id, up = hoverUnit.up, stun = hoverUnit.stun, cos = cosOf(S, hoverSide)}
    elseif F.pin then
        local pu
        local psd
        for _, sd in ipairs({"e", "p"}) do for l = 1, LANES do local u2 = tb[sd].lanes[l]; if u2 and u2.uid == F.pin then pu = u2; psd = sd end end end
        if pu then hovCard = {id = pu.id, up = pu.up, stun = pu.stun, cos = cosOf(S, psd)} else F.pin = nil end
    end
    I.push("leftcol", 137, 200, 1.4, {noRot = true, noScale = true})
    drawLeft(S, app, tb, hovCard)
    g.pop()

    -- cartas que viajan entre compañeros
    do
        local plateY = {}
        local y = 60
        local PLATE_H = plateH(S)
        for _, tm in ipairs(v.team) do plateY[tm.user_id] = y + PLATE_H / 2; y = y + PLATE_H + PLATE_GAP end
        for _, fl in ipairs(F.flights) do
            local k = ease((app.t - fl.t0) / .6)
            local x1, y1 = COLX + 60, plateY[fl.from] or 100
            local x2, y2 = COLX + 60, plateY[fl.to] or 100
            local cx = x1 - math.sin(k * math.pi) * 90
            local cy = y1 + (y2 - y1) * k
            V.back(cx, cy, 42, {alpha = 1 - math.max(0, k - .8) * 5, rot = k * .6, owner = CU.who(fl.from)})
        end
    end

    g.push(); g.translate(ox, oy)
    X.draw(F.fx)
    g.pop()
    -- carta jugada en grande
    if F.showcase then
        local sc = F.showcase
        local k = (app.t - sc.t0) / sc.dur
        local appear = math.min(1, k * 5)
        local flip = sc.side == "e" and (math.min(1, k * 4) * 2 - 1) or 1
        if sc.hold then k = math.min(k, .2) end   -- termina de girarse y se queda entera hasta quemarse
        local sx, sy, sr, ssc = I.off("showcase", 2)
        V.card(sc.inst.id, sc.inst.up, 577 + sx, 300 + sy, (190 + appear * 20) * ssc, {rot = sr, flip = flip, alpha = math.min(1, (1 - k) * 6), glow = suitCol(C.byId[sc.inst.id].suit),
            owner = sc.side == "e" and false or nil, cos = cosOf(S, sc.side)})
    end
    Burn.drawList(F.burns, app.t, F.fx, 577, 300, 210)
    X.drawBanners(F.fx)
end

-- los halos de selección del combate se dibujan en pixel art (ui/cardview.lua: V.pixelHalo)
-- cursor del ratón (ui/cursor.lua): agarrar / apuntar al arrastrar, mano abierta o prohibido sobre la mano
local function cursorHints(S, app)
    local F = S.f
    local opts = S.view and S.view.fight and S.view.fight.options
    if not F or app.modal then return end
    local hi = F.dragI or F.sel
    local o = hi and opts and opts.hand and opts.hand[hi]
    local aim = false
    if o then for _, t in ipairs(o.targets or {}) do if t.side or t.hero then aim = true end end end
    local oh = F.hover and opts and opts.hand and opts.hand[F.hover]
    require("ui.cursor").hand(app, {drag = F.dragI ~= nil, sel = F.sel ~= nil, aim = aim, hover = F.hover ~= nil,
        can = (oh and oh.playable and canActNow(S, app)) and true or false})
end

function M.draw(S, app)
    V.pixelHalo = true
    local F = S.f
    I.begin(app, F ~= nil and (F.dragI ~= nil or F.sel ~= nil))   -- micro-movimiento (ui/idle.lua); quieto al arrastrar o elegir objetivo
    local ok, err = xpcall(drawBody, debug.traceback, S, app)
    I.finish()
    V.pixelHalo = false
    pcall(cursorHints, S, app)
    if not ok then error(err, 0) end
end

function M.keypressed(S, app, key)
    local F = S.f
    if not F then return false end
    local tb = tableOf(S, S.view.you)
    if key == "space" and tb and not tb.ended and not tb.down and not S.client:busy() and not app.modal then
        F.sel = nil; F.passMode = false
        S.act({type = "end_turn"})
        return true
    elseif key == "escape" then
        if F.passMode or F.sel or F.drag then F.sel, F.passMode, F.drag, F.press = nil, false, nil, nil; return true end
        if S.focus ~= S.view.you then S.focus = S.view.you; return true end
    end
    return false
end

return M
