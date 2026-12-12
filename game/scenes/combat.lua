-- Pantalla de duelo.
local T = require("ui.theme")
local VW = require("ui.ventana")
local V = require("ui.cardview")
local X = require("ui.fx")
local Burn = require("ui.burn")
local Pf = require("ui.packfx")
local B = require("ui.backdrop")
local U = require("ui.common")
local C = require("data.cards")
local P = require("data.poker")
local K = require("data.content")
local F = require("logic.fight")
local R = require("logic.run")
local Gd = require("ui.guide")
local I = require("ui.idle")
local Dg = require("ui.dragfx")
local SD = require("ui.suddendeath")
local g = love.graphics
local S = {}

local LANE_X = {336, 500, 664, 828}
local ROW_Y = {e=209, p=399}
local UW = 132
local UH = UW * V.TH / V.TW
local HERO = {e={x=582, y=58, r=30}, p={x=66, y=556, r=40}}
local HAND_W, HAND_Y = 128, 598   -- la mano entera dentro de los 720 px (antes 640: se cortaba por abajo en ventanas 16:9)
local BTN_SPEED = {x=1150, y=150, w=72, h=36}
local PANEL = {x=912, y=318, w=356, h=394}
local suitCol = function(s) return C.suits[s].color end

local app, run, f, view
-- Sketch: progreso 0..1 de la animación de copiar (nil cuando acaba) y orbe de lápiz entre las dos cartas
local SKA = {}
function SKA.k(a)
    local k = (app.t - a.t0) / a.dur
    if k >= 1 then return nil end
    return k
end
function SKA.orbs()
    if not view.sketchAnim then return end
    local bf = math.floor(app.t * 8) % 3
    for key, a in pairs(view.sketchAnim) do
        local k = SKA.k(a)
        if not k then view.sketchAnim[key] = nil
        elseif not a.full and k < .5 then
            local foe = a.side == "p" and "e" or "p"
            local x0, y0, y1 = LANE_X[a.lane], ROW_Y[a.side], ROW_Y[foe]
            local t = k / .5
            local cx, cy, r
            if t < .55 then   -- vuela hasta la carta de enfrente
                local e = t / .55; e = e * e * (3 - 2 * e)
                cx, cy, r = x0 + math.sin(e * math.pi) * 60, y0 + (y1 - y0) * e, 16 + e * 10
            else              -- la escanea de arriba abajo
                local e = (t - .55) / .45
                cx, cy, r = x0 + math.sin(e * 12) * 50, y1 - 70 + e * 140, 26
                T.rrect(x0 - 70, cy - 2, 140, 4, 2, {1, 1, 1}, .35)
            end
            local SK = require("ui.sketchcard")
            local orb = SK.img("lupa/orbe_" .. (math.floor(app.t * 8) % 4 + 1))
            local est = SK.img("lupa/estela_lapiz")
            if est and t < .55 then   -- estela detrás mientras vuela
                local ang = math.atan2(y1 - y0, 0) + math.pi
                T.color({1, 1, 1}, .8)
                g.draw(est, cx, cy, ang, r * 3 / est:getWidth(), r * 1.2 / est:getHeight(), est:getWidth(), est:getHeight() / 2)
            end
            if orb then
                T.color({1, 1, 1}, 1)
                g.draw(orb, cx, cy, math.sin(app.t * 3) * .2, r * 2.4 / orb:getWidth(), r * 2.4 / orb:getHeight(), orb:getWidth() / 2, orb:getHeight() / 2)
            else
                g.setLineWidth(2)
                for i = 1, 8 do
                    local h = math.sin(i * 12.9 + bf * 78.2) * 43758.5; h = h - math.floor(h)
                    T.color({.2, .2, .23}, .9)
                    g.arc("line", "open", cx, cy, r * (.55 + h * .45), h * 6.28, h * 6.28 + 2.2 + h * 2, 10)
                end
                g.setLineWidth(1)
            end
            local ch = SK.img("lupa/chispas_lapiz")
            if ch and t > .5 and t < .7 then   -- chispas al llegar
                local e = (t - .5) / .2
                T.color({1, 1, 1}, 1 - e)
                g.draw(ch, x0, y1, e, (60 + e * 90) / ch:getWidth(), (60 + e * 90) / ch:getHeight(), ch:getWidth() / 2, ch:getHeight() / 2)
            end
        end
    end
end
-- Conductor online (game/online/scenes/match_duel.lua). En el juego normal es nil y todo funciona como siempre.
-- Con conductor, el estado `f` lo manda el servidor y las acciones se envían en vez de ejecutarse aquí:
--   D.foe                       ficha del rival (nombre, título, retrato) en lugar de K.enemyById[f.enemyId]
--   D.play(hi, target), D.swap(idx), D.revert(), D.pokerPlay(), D.endTurn(), D.pass()   acciones del jugador
--   D.busy()                    hay una acción en vuelo o eventos por reproducir
--   D.pause()                   menú de la partida (rendirse, opciones)
--   D.pre(kind, d)              adapta un evento antes de animarlo (true = ya está tratado)
--   D.kindName()                texto de la cabecera (Duelo, Clasificatoria...)
local D
local function foeOf() return D and D.foe or K.enemyById[f.enemyId] end
-- Acabados (foil con su estilo, full art) de las cartas de un lado. Partida online: las del rival son las que manda el servidor
-- (D.foe.cos = view.players[..].cos); sin ellas (servidor viejo) se dibujan normales, nunca con TUS foils. Contra la IA: {} (el
-- enemigo no lleva foils del jugador). Tuyas: nil (V.card usa tu perfil, como siempre).
local function cosOfSide(side)
    if side == "e" then return D and D.foe and D.foe.cos or {} end
    return nil
end
local function sideOfUnit(u)
    if u and u.side then return u.side end
    if u then for _, x in pairs(f.e.lanes) do if x == u then return "e" end end end
    return "p"
end
-- Dueño de los cosméticos del rival (dorso, marco): en línea, su ficha de la partida; contra la máquina, ninguno (false).
local function foeOwner()
    local foe = D and D.foe
    return foe and foe.user or false
end

-- Posiciones ---------------------------------------------------------------
local function slotRect(side, lane)
    return LANE_X[lane] - UW/2 - 4, ROW_Y[side] - UH/2 - 4, UW + 8, UH + 8
end

local function posOf(ref)
    if not ref then return 577, 300 end
    if ref.hero then return HERO[ref.hero].x, HERO[ref.hero].y end
    if ref.side and ref.lane then return LANE_X[ref.lane], ROW_Y[ref.side] end
    if ref.hand then return ref.hand == "p" and 577 or 820, ref.hand == "p" and 560 or 40 end
    if ref.poker then return ref.poker == "p" and PANEL.x + PANEL.w/2 or 577, ref.poker == "p" and PANEL.y + 110 or 300 end
    return 577, 300
end

-- Mano máxima del jugador (F.handMax(side) si las reglas nuevas existen; si no, el 7 de siempre).
local function handMaxOf(side)
    if F.handMax then
        local ok, v = pcall(F.handMax, side)
        if ok and type(v) == "number" then return v end
    end
    return F.HAND or 7
end

-- Mano grande: hasta HAND_VIS cartas visibles (las cartas se aprietan y solapan más); si hay más se enseña un "+N" a cada lado y
-- la ventana se mueve con la rueda o con los botones. Las ocultas no se dibujan (lay[i].hidden) y siguen en su sitio de la ventana.
local HAND_VIS = 14
local function handWindow(n)
    local vis = math.min(n, HAND_VIS)
    local off = math.max(0, math.min(n - vis, view and view.handOff or 0))
    return vis, off
end
local function handLayout(n)
    local list = {}
    if n == 0 then return list end
    local vis, off = handWindow(n)
    local span = math.min(520, 470 + math.max(0, vis - 7) * 10)
    local spacing = math.min(112, span / math.max(1, vis - 1))
    if vis == 1 then spacing = 0 end
    local total = spacing * (vis - 1)
    for i = 1, n do
        local j = math.max(1, math.min(vis, i - off))
        local k = vis == 1 and 0 or (j - 1) / (vis - 1) * 2 - 1
        list[i] = {x=577 - total/2 + (j - 1) * spacing, y=HAND_Y + k * k * 14, r=k * .09, hidden=(i <= off or i > off + vis) or nil}
    end
    return list
end

local function enemyHandPos(i, n)
    local spacing = math.min(26, 150 / math.max(1, n))
    return 800 + (i - 1) * spacing, 34, (i - (n + 1) / 2) * .06
end

-- Coste real de una carta en la mano (F.costOf): Colosos, descuentos de equipo (Fragua sin fin, Escudero forjado,
-- Grebas del yunque con Templado), Desborde (Contracorriente de memoria), Grumete... Si coincide con el de la carta, nil.
local function handCost(inst)
    local cd = C.byId[inst.id]
    if cd and f and f.p then
        local ok, v = pcall(F.costOf, f, f.p, inst)
        if ok and type(v) == "number" and v ~= C.cost(inst.id, inst.up) then return v end
    end
    return nil
end

-- BlackCard (Jester): cara con la que se pinta (V.card o.face). Un aviso del combate (seducir, desdén, golpe) la fuerza unos
-- segundos; si no, feliz o triste según la vida propia frente a la del rival. Solo se calcula para las cartas black.
local JESTER = "s4_jester"
local function setFace(id, side, st, secs)
    if view and view.faces then view.faces[id .. "|" .. (side or "p")] = {st = st, t1 = app.t + (secs or 3)} end
end
local function faceOf(id, side)
    local cd = C.byId[id]
    if not (cd and cd.black) then return nil end
    side = side or "p"
    local fc = view.faces and view.faces[id .. "|" .. side]
    if fc and app.t < fc.t1 then return fc.st end
    local own, foe = f[side], f[side == "p" and "e" or "p"]
    if own and foe and own.hp and foe.hp then
        -- vida propia muy baja: asustada (si no hay figura de miedo, la más parecida)
        if own.max and own.hp > 0 and own.hp <= math.max(6, own.max * .25) and own.hp < foe.hp then return "asustada" end
        if own.hp > foe.hp then return "feliz" elseif own.hp < foe.hp then return "triste" end
    end
    return "neutra"
end
-- Primera carta black en la mesa de un lado (para situar sus frases): devuelve unidad, carril.
local function blackOnBoard(side)
    local s = f[side]
    for l = 1, F.LANES do
        local u = s and s.lanes[l]
        if u and C.byId[u.id] and C.byId[u.id].black then return u, l end
    end
end
-- Reacción corta del Jester (sin texto) a lo que pasa en la mesa: no pisa una cara forzada que siga activa. Si no hay carta
-- negra en la mesa, vale para la de la mano del jugador (bando p). Las caras que falten en art/blackcard se sustituyen solas.
local function jesterMood(side, face, secs)
    local u = blackOnBoard(side)
    if not u and side ~= "p" then return end
    local id = u and u.id or JESTER
    local fc = view.faces and view.faces[id .. "|" .. side]
    if fc and app.t < fc.t1 then return end
    setFace(id, side, face, secs)
end
-- Bando del Jester al que se refiere un aviso (d.side, o el primero que tenga un Jester en la mesa).
local function jesterSide(d)
    local sd = d and d.side
    if (sd == "p" or sd == "e") and blackOnBoard(sd) then return sd end
    if blackOnBoard("p") then return "p" elseif blackOnBoard("e") then return "e" end
end
-- Frase corta del Jester (texto flotante sobre su carta) con su cara; side = bando del Jester.
local function jesterSays(side, text, face, lane)
    local u, l = blackOnBoard(side)
    l = lane or l
    if not l then return end
    setFace(u and u.id or JESTER, side, face, 3.2)
    X.float(view.fx, LANE_X[l], ROW_Y[side] - 96, text, {1, .55, .8}, 20, {font="display", life=2.2, rise=34})
end

-- Animación de visuales -------------------------------------------------------
local function visOf(uid, x, y, s)
    local v = view.vis[uid]
    if not v then
        v = {x=x or 577, y=y or 360, s=s or .3, r=0, a=1, flash=0}
        view.vis[uid] = v
    end
    return v
end

local function approach(v, tx, ty, ts, tr, dt, k)
    k = math.min(1, dt * (k or 12))
    v.x = v.x + (tx - v.x) * k
    v.y = v.y + (ty - v.y) * k
    v.s = v.s + (ts - v.s) * k
    v.r = v.r + ((tr or 0) - v.r) * k
    v.flash = math.max(0, (v.flash or 0) - dt * 3)
end

-- Movimiento en reposo (idle) ------------------------------------------------
-- Pequeño vaivén con desfase por carta. Solo se suma a la posición base cuando la carta está
-- quieta en su sitio (rest 0..1) y se apaga con la opción "Temblor y movimiento".
local function phaseOf(k)
    if type(k) == "number" then return (k * 2.399) % 6.2832 end
    local h = 0
    for c in tostring(k):gmatch(".") do h = (h * 31 + c:byte()) % 9973 end
    return h * .0063
end

local function idleOf(key, amp, rest)
    if not I.active or not rest or rest <= 0 then return 0, 0, 0, 1 end
    local dx, dy, dr, sc = I.off(key, amp)
    return dy * rest, dr * rest, dx * rest, 1 + (sc - 1) * rest
end

-- 1 si la carta ya está en su sitio, bajando hasta 0 mientras viaja
local function restNear(v, tx, ty)
    local d = math.abs(v.x - tx) + math.abs(v.y - ty)
    return math.max(0, math.min(1, 1 - (d - 3) / 21))
end

-- peso suavizado (para encender/apagar el reposo sin saltos)
local function restEase(key, target)
    view.idleRest = view.idleRest or {}
    local r = view.idleRest[key] or target
    r = r + (target - r) * math.min(1, app.dt * 10)
    view.idleRest[key] = r
    return r
end

local function lungeOffset(v)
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

-- Eventos de la lógica -------------------------------------------------------
local function speed() return app.data.options.speed == "Rápida" and .55 or 1 end

-- Velocidad de batalla (solo duelo offline): x1, x1.5, x2, x3. Acelera el reloj de las animaciones (ver S.update al final);
-- no toca la lógica, los clics, la música ni los sonidos. En línea (conductor D, partida de prueba o app.mode online) no existe.
local BATTLE_SPEEDS = {1, 1.5, 2, 3}
local function battleSpeedOn() return not D and not (view and view.practice) and app.mode ~= "online" end
local function battleMult()
    if not battleSpeedOn() then return 1 end
    local m = tonumber(app.data.options.battleSpeed)
    for _, v in ipairs(BATTLE_SPEEDS) do if v == m then return m end end
    return 1
end
local function battleLabel() local m = battleMult(); return "x" .. (m == 1.5 and "1.5" or tostring(math.floor(m))) end
local function cycleBattleSpeed()
    local m = battleMult()
    local nxt = 1
    for i, v in ipairs(BATTLE_SPEEDS) do if v == m then nxt = BATTLE_SPEEDS[i % #BATTLE_SPEEDS + 1] end end
    app.data.options.battleSpeed = nxt
    app:save()
end

local function onEvent(kind, d)
    local fx = view.fx
    if D and D.pre and D.pre(kind, d) then return end
    if kind == "turn" then
        view.turnSide = d.side
        -- el Jester comenta cómo va el duelo (una vez cada dos turnos suyos)
        if blackOnBoard(d.side) and f[d.side] then
            view.jt = (view.jt or 0) + 1
            local own, foe = f[d.side], f[d.side == "p" and "e" or "p"]
            if view.jt % 2 == 1 and own.hp and foe.hp and own.hp ~= foe.hp then
                if own.hp > foe.hp then jesterSays(d.side, "¿Ves? Juntos somos imparables, cariño.", "feliz")
                else jesterSays(d.side, "No me dejes así... que aún te quiero.", "triste") end
            end
        end
        X.banner(fx, d.side == "p" and "Tu turno" or "Turno rival", d.side == "p" and ("Ronda " .. f.round) or foeOf().name,
            d.side == "p" and T.gold or T.red, .95 * speed() + .2)
        app:play("turn")
        if d.side == "p" then view.swapSel = {} end
        view.combo = nil
    elseif kind == "draw" then
        local inst = d.inst
        if d.side == "p" then local v = visOf(inst.uid, 62, 680, .36); v.r = 0; v.drawn = app.t
        else visOf(inst.uid, 900, -40, .2) end
        app:play("draw")
    elseif kind == "play" then
        local inst = d.inst
        if d.side == "e" then
            local x, y = enemyHandPos(#f.e.hand + 1, #f.e.hand + 1)
            local v = visOf(inst.uid, x, y, .15)
            v.x, v.y = x, y
            view.showcase = {inst=inst, t0=app.t, side="e", dur=1.0 * speed(), hold=C.byId[inst.id].type == "spell" or nil}
            view.extra = .55
        else
            local c = C.byId[inst.id]
            if c.type == "spell" then view.showcase = {inst=inst, t0=app.t, side="p", dur=.6 * speed(), hold=true} end
        end
        app:play("place")
    elseif kind == "summon" then
        local u = d.unit
        local x, y = LANE_X[d.lane], ROW_Y[d.side]
        local v = view.vis[u.uid]
        if view.showcase and view.showcase.inst.uid == u.uid then
            v = visOf(u.uid, x, y, 1.35)
            v.x, v.y, v.s = x, y - 30, 1.35
            view.showcase = nil
        elseif not v then v = visOf(u.uid, x, y - 40, 1.3) end
        v.landing = app.t
        -- entrada: Arcano (rareza 4) y Mítica (3) con destello, rayos, aro, sacudida y el sonido de rareza alta del Bazar;
        -- el resto, aparición suave con un pequeño estallido
        local rar = C.byId[u.id].rarity or 1
        local rcol = C.rarities[rar] and C.rarities[rar].color or T.gold
        v.enter = {t0 = app.t, big = rar >= 3, col = rcol, rar = rar}
        X.burst(fx, x, y + UH/2 - 10, {.85,.75,.6}, 16, 160, .5, 4)
        X.burst(fx, x, y, suitCol(C.byId[u.id].suit), 12, 120, .6, 5)
        if rar >= 3 then
            X.flashScreen(fx, rcol, rar == 4 and .3 or .2)
            X.ring(fx, x, y, 90, rcol, .6)
            X.ring(fx, x, y, 140, rcol, .8)
            X.burst(fx, x, y, rcol, rar == 4 and 36 or 24, 240, .8, 6)
            X.shake(fx, rar == 4 and 9 or 6)
            if rar == 4 then app:play("reveal_boom"); app:play("reveal_jingle") else app:play("rare") end
        else
            X.shake(fx, 3)
        end
        if d.side == "p" then view.placed = true end
    elseif kind == "attack" then
        local u = (d.side == "p" and f.p or f.e).lanes[d.lane]
        if u then
            local v = visOf(u.uid, LANE_X[d.lane], ROW_Y[d.side], 1)
            local tx, ty = posOf(d.to)
            local sx, sy = LANE_X[d.lane], ROW_Y[d.side]
            local dx, dy = tx - sx, ty - sy
            local len = math.sqrt(dx*dx + dy*dy)
            local reach = math.min(len - 60, 120)
            v.lunge = {t0=app.t, dx=dx / len * reach, dy=dy / len * reach}
        end
        app:play("hit")
    elseif kind == "damage" then
        local x, y = LANE_X[d.lane], ROW_Y[d.side]
        local v = view.vis[d.unit.uid]
        if v then v.flash = 1 end
        if C.byId[d.unit.id] and C.byId[d.unit.id].black and d.n > 0 then jesterMood(d.side, love.math.random() < .5 and "avergonzada" or "enfado", 1.8) end
        X.float(fx, x, y - 10, "-" .. d.n, T.red, 40 + math.min(24, d.n * 3))
        X.burst(fx, x, y, {1,.55,.35}, 10 + d.n * 3, 220, .5, 5)
        X.ring(fx, x, y, 60 + d.n * 8, {1,.7,.4}, .35)
        X.shake(fx, 3 + d.n * 1.2)
        if d.n >= 4 then view.hitstop = app.t + .07 end
        app:play("hit", .9 + love.math.random() * .25)
    elseif kind == "hero_damage" then
        local h = HERO[d.side]
        if d.n > 0 then jesterMood(d.side, love.math.random() < .5 and "avergonzada" or "enfado", 1.8) end
        if d.soak > 0 then X.float(fx, h.x + 40, h.y - 10, "-" .. d.soak, T.blue, 26, {font="bold"}) end
        if d.n > 0 then
            if d.side == "e" and f.active == "p" then
                local c = view.combo
                if not c or app.t - c.t > 2.5 then c = {hits=0, dmg=0} end
                c.hits, c.dmg, c.t = c.hits + 1, c.dmg + d.n, app.t
                view.combo = c
                app:play("ding", 1 + math.min(8, c.hits) * .09)
            end
            if d.n >= 4 then view.hitstop = app.t + .09 end
            X.float(fx, h.x, h.y, "-" .. d.n, T.red, 48 + math.min(30, d.n * 3))
            X.burst(fx, h.x, h.y, {1,.4,.3}, 14 + d.n * 3, 260, .6, 6)
            X.shake(fx, 4 + d.n * 1.5)
            view.heroFlash[d.side] = 1
            app:play(d.n >= 5 and "bighit" or "hit")
            if d.side == "p" and d.n >= 5 then X.flashScreen(fx, {1,.2,.15}, .18) end
        else app:play("shield") end
    elseif kind == "heal" then
        local h = HERO[d.side]
        X.float(fx, h.x, h.y - 20, "+" .. d.n, T.green, 36)
        X.burst(fx, h.x, h.y, T.green, 18, 150, .8, 5)
        app:play("heal")
    elseif kind == "shield" then
        local h = HERO[d.side]
        X.float(fx, h.x, h.y - 20, "+" .. d.n .. " escudo", T.blue, 26, {font="ui"})
        X.ring(fx, h.x, h.y, h.r + 30, T.blue, .6)
        app:play("shield")
    elseif kind == "mana" then
        local x, y = d.side == "p" and 210 or 700, d.side == "p" and 650 or 80
        X.float(fx, x, y, "+" .. d.n .. " maná", T.violet, 26, {font="ui"})
        X.burst(fx, x, y, T.violet, 16, 140, .6, 5)
        app:play("mana")
    elseif kind == "buff" then
        local x, y = LANE_X[d.lane], ROW_Y[d.side]
        X.float(fx, x, y - 30, "+" .. d.a .. "/+" .. d.h, T.gold, 28)
        X.embers(fx, x - UW/2, y - UH/2, UW, UH, T.gold, 14)
    elseif kind == "death" then
        local u = d.unit
        local v = view.vis[u.uid]
        if not (v and v.x and v.y) then v = {x=LANE_X[d.lane] or 582, y=ROW_Y[d.side] or 300, s=1, r=0} end
        view.ghosts[#view.ghosts+1] = {unit=u, atk=0, x=v.x, y=v.y, t0=app.t, side=d.side}
        X.burst(fx, v.x, v.y, suitCol(C.byId[u.id].suit), 40, 280, .9, 6)
        X.ring(fx, v.x, v.y, 110, suitCol(C.byId[u.id].suit), .5)
        X.float(fx, v.x, v.y - 50, d.side == "e" and "¡Derribada!" or "Caída", d.side == "e" and T.gold or T.muted, 26, {font="display", life=1.2})
        view.vis[u.uid] = nil
        view.hitstop = app.t + .08
        -- el Jester de enfrente se ríe cuando cae una criatura del bando contrario
        if d.side == "e" or d.side == "p" then jesterMood(d.side == "e" and "p" or "e", "risa", 2.2) end
        app:play("death")
        if d.side == "e" then app:play("ding", 1.3) end
    elseif kind == "bounce" then
        if d.silent then
            X.float(fx, LANE_X[d.lane], ROW_Y[d.side], "¡Robada!", T.violet, 26, {font="display"})
            X.burst(fx, LANE_X[d.lane], ROW_Y[d.side], T.violet, 24, 200, .7, 6)
            if d.unit then view.vis[d.unit.uid] = nil end
        else
            X.float(fx, LANE_X[d.lane], ROW_Y[d.side], "A la mano", T.blue, 22, {font="ui"})
            X.burst(fx, LANE_X[d.lane], ROW_Y[d.side], T.blue, 16, 160, .6, 5)
        end
    elseif kind == "reinforce" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] + 40, "Refuerzo", T.gold, 22, {font="ui"})
        app:play("thud", 1.1)
    elseif kind == "sketch_copy" then
        -- Sketch copia la de enfrente: orbe de lápiz de una a otra y la copia se dibuja (o se arruga y reabre si es Full Art)
        view.sketchAnim = view.sketchAnim or {}
        view.sketchAnim[d.side .. d.lane] = {t0 = app.t, dur = 1.1 * speed(), full = d.full, side = d.side, lane = d.lane}
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 40, "¡Impresión!", {.85, .85, .9}, 28, {font="display"})
        app:play("draw")
    elseif kind == "reinforce_in" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 40, "¡Refuerzo!", T.gold, 28, {font="display"})
        X.burst(fx, LANE_X[d.lane], ROW_Y[d.side], T.gold, 24, 200, .7, 6)
    elseif kind == "brutal" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] + 30, "Arrollar " .. d.n, {1,.4,.3}, 24, {font="display"})
    elseif kind == "echo" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] + 20, "¡Regresa!", {.6,.85,1}, 24, {font="display"})
    elseif kind == "reveal" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 20, "Sigilo", T.muted, 18, {font="ui"})
    elseif kind == "tag" then
        -- texto corto de un efecto (Augurio, Silenciada, -1/-1, ¡Combo!...) sobre una criatura o un retrato
        if d.lane then
            X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 30, d.text, T.violet, 22, {font="ui"})
        else
            local h = HERO[d.side]
            if h then X.float(fx, h.x, h.y - 46, d.text, T.violet, 22, {font="ui"}) end
        end
    elseif kind == "vengeance" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 40, "¡Venganza!", T.violet, 26, {font="display"})
    elseif kind == "stun" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 20, "Aturdida", {1,.82,.2}, 22, {font="ui"})
    elseif kind == "stun_end" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 20, "Se recupera", T.muted, 18, {font="ui"})
    elseif kind == "aegis" then
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 20, "Protección", T.gold, 24, {font="ui"})
        X.ring(fx, LANE_X[d.lane], ROW_Y[d.side], 80, T.gold, .5)
        app:play("shield")
    elseif kind == "bolt" then
        local x1, y1 = posOf(d.from)
        if d.from.hand == "p" and view.showcase then x1, y1 = 577, 300 end
        if d.from.hand == "e" then x1, y1 = 577, 300 end
        local x2, y2 = posOf(d.to)
        X.bolt(fx, x1, y1, x2, y2, suitCol(d.suit or 1), .3 * speed(), d.big)
    elseif kind == "wave" then
        local y = d.side == "all" and 300 or ROW_Y[d.side]
        for l = 1, F.LANES do X.burst(fx, LANE_X[l], y, suitCol(d.suit), 20, 220, .7, 6) end
        X.shake(fx, 6)
        X.flashScreen(fx, suitCol(d.suit), .15)
    elseif kind == "overflow" then
        local x = LANE_X[d.lane]
        local tx, ty = posOf(d.to)
        X.bolt(fx, LANE_X[d.lane], ROW_Y[d.to.hero], tx, ty, {1,.6,.3}, .22 * speed())
        X.float(fx, x, ROW_Y[d.to.hero] - 70, "Sobra " .. d.n, T.gold, 20, {font="ui"})
    elseif kind == "poker_new" then
        if d.side == "p" then view.pokerDeal = app.t; view.swapSel = {} end
    elseif kind == "poker_swap" then
        if d.side == "p" then
            for _, i in ipairs(d.idx) do view.pokerFlip[i] = app.t end
            view.swapSel = {}
        end
        app:play("flip")
    elseif kind == "poker_play" then
        for i = 1, math.min(5, d.res.order) do app:play("ding", .8 + i * .12) end
        local side = d.side == "p" and f.p or f.e
        local cards = {}
        for i, c in ipairs(side.poker.hand) do cards[i] = c end
        view.pokerShow = {cards=cards, res=d.res, side=d.side, t0=app.t, dur=1.5 * speed()}
        view.extra = d.side == "e" and .35 or 0
        app:play("poker")
        app:play("chips")
        if d.res.order >= 5 then X.flashScreen(fx, T.gold, .2) end
    elseif kind == "glass_break" then
        local x, y = d.side == "p" and PANEL.x + 40 + (d.index - 1) * 70 or 577, d.side == "p" and PANEL.y + 100 or 300
        X.burst(fx, x, y, {.7,.9,1}, 40, 260, .8, 5)
        X.float(fx, x, y - 40, "¡Cristal roto!", {.7,.9,1}, 22, {font="display"})
        app:play("death", 1.6)
    elseif kind == "burn" then
        view.burns = view.burns or {}
        view.burns[#view.burns+1] = {inst=d.inst, t0=app.t, dur=1.3, side=d.side}
        view.burnedUid = d.inst.uid
        view.showcase = nil
        app:play("burn", .8)
    elseif kind == "spell_done" then
        -- todo hechizo resuelto se quema (los de un solo uso ya lo hicieron con el evento "burn")
        local inst = d.inst
        local c = inst and C.byId[inst.id]
        if inst and c and c.type == "spell" and view.burnedUid ~= inst.uid then
            view.burns = view.burns or {}
            view.burns[#view.burns+1] = {inst=inst, t0=app.t, dur=1.0, side=d.side}
            app:play("burn", .8)
        end
        if view.showcase and view.showcase.hold then view.showcase = nil end
    elseif kind == "hand_swap" then
        local v = visOf(d.inst.uid, 62, 680, .36); v.r = 0; v.drawn = app.t
        app:play("flip"); app:play("draw")
    elseif kind == "artifact" then
        view.artPulse = view.artPulse or {}
        view.artPulse[d.side .. d.slot] = app.t
        local x, y = d.side == "p" and 136 + (d.slot - 1) * 40 or 340 + (d.slot - 1) * 40, d.side == "p" and 518 or 108
        X.burst(fx, x, y, T.gold, 30, 200, .7, 4)
        app:play("place"); app:play("ding", 1.3)
    elseif kind == "artifact_pulse" then
        local s = f[d.side]
        for i, ar in ipairs(s.artifacts) do
            if ar.id == d.id then view.artPulse = view.artPulse or {}; view.artPulse[d.side .. i] = app.t end
        end
    elseif kind == "equip" then
        X.burst(fx, LANE_X[d.lane], ROW_Y[d.side], T.gold, 28, 220, .6, 4)
        X.float(fx, LANE_X[d.lane], ROW_Y[d.side] - 70, "Equipada", T.gold, 18, {font="display"})
        app:play("thud", 1.2)
    elseif kind == "poker_charged" then
        X.banner(fx, "Baza cargada", "Tu próxima baza de este turno x" .. d.n, T.gold, .9)
        app:play("chord")
    elseif kind == "bad_luck" then
        if d.side == "p" then
            X.float(fx, PANEL.x + PANEL.w / 2, PANEL.y + 40, "Mala suerte: +1 cambio el próximo turno", {1,.7,.5}, 16, {font="ui"})
            app:play("error", .8)
        end
    elseif kind == "luck_bonus" then
        if d.side == "p" then X.float(fx, PANEL.x + PANEL.w / 2, PANEL.y + 40, "La suerte vuelve: +" .. d.n .. " cambio", T.gold, 18, {font="ui"}) end
    elseif kind == "poker_revert" then
        if d.side == "p" then view.pokerDeal = app.t end
        app:play("whoosh")
    elseif kind == "bad_hand" then
        local foeKey = d.side == "p" and "e" or "p"
        local h = HERO[foeKey]
        X.float(fx, h.x, h.y - 60, "+" .. d.n .. " escudo", {.5,.8,1}, 22, {font="display"})
        if d.side == "p" then
            X.banner(fx, "Mala baza", "Solo carta alta: el rival gana " .. d.n .. " de escudo y pierdes tu racha", T.red, 1.0)
            app:play("error")
        else
            app:play("shield")
        end
    elseif kind == "idle_baza" then
        X.banner(fx, "Baza sin usar", "El rival gana +" .. d.n .. " de potencia en su próxima baza", T.red, 1.0)
        app:play("error")
    elseif kind == "curse_add" then
        if d.side == "p" then
            X.banner(fx, "¡Carta Maldita!", "El rival ha metido una carta Maldita en tu baraja de póker", {.7,.45,.85}, 1.2)
            X.burst(fx, PANEL.x + PANEL.w / 2, PANEL.y + 100, {.6,.3,.8}, 40, 240, .9, 5)
            app:play("death", .7)
        end
    elseif kind == "poker_done" then
        if d.side == "e" then view.enemyLast = view.pokerShow and view.pokerShow.res end
    elseif kind == "fatigue" then
                -- el cartel central y el indicador de la esquina los pinta SD.draw (ui/suddendeath.lua)
        local first = not SD.active(view.sd)
        SD.on(view.sd, app, d.n)
        if first then X.shake(fx, 6); X.flashScreen(fx, T.red, .2); app:play("error", .7) end
    elseif kind == "seduce" or kind == "disdain" or kind == "jester_hit" or kind == "enamored_end" then
        -- Jester (BlackCard): frase corta y cara según lo que pasa (d.side = bando del Jester si la lógica lo manda)
        local side = jesterSide(d)
        if side then
            local now = app.t
            view.jsay = view.jsay or {}
            if kind == "enamored_end" then
                view.faces[JESTER .. "|" .. side] = nil
            elseif now - (view.jsay[kind] or -9) > 1.5 then
                view.jsay[kind] = now
                if kind == "seduce" then
                    jesterSays(side, "Ven aquí, guapo... uy, tú no, que el mío es mi jugador.", love.math.random() < .5 and "enamorada" or "beso")
                    local _, l = blackOnBoard(side)
                    if l then X.burst(fx, LANE_X[l], ROW_Y[side], {1, .5, .75}, 14, 140, .8, 5) end
                elseif kind == "disdain" then jesterSays(side, "Uy, no, cielo. Esto para ti.", "asco")
                else jesterSays(side, "¡Oye! Solo me toca mi jugador.", "enfado") end
            end
        end
    elseif kind == "relic" then
        -- aviso de una reliquia (d.id, d.msg, d.sub; con d.banner un banner, si no un texto flotante)
        local r = K.relicById[d.id]
        local col = r and K.relicRar(r).color or T.gold
        local hp = d.hero and HERO[d.side or "p"]
        if d.banner then
            X.banner(fx, d.msg, d.sub or (r and r.name) or "", col, 1.2)
            X.burst(fx, HERO.p.x, HERO.p.y, col, 40, 260, .9, 6)
        elseif d.lane then
            X.float(fx, LANE_X[d.lane], ROW_Y[d.side or "p"] - 56, d.msg, col, 22, {font="display", life=1.2})
            X.burst(fx, LANE_X[d.lane], ROW_Y[d.side or "p"], col, 24, 200, .6, 4)
        elseif hp then
            X.float(fx, hp.x + 70, hp.y - 50, d.msg, col, 22, {font="display", life=1.2})
        else
            X.float(fx, PANEL.x + PANEL.w / 2, PANEL.y + 40, d.msg, col, 20, {font="display", life=1.2})
        end
        app:play("ding", 1.1)
    elseif kind == "phoenix" then
        X.banner(fx, "Pluma de fénix", "Te salvas con 12 de vida", T.gold, 1.3)
        X.burst(fx, HERO.p.x, HERO.p.y, {1,.6,.3}, 60, 320, 1.2, 7)
    elseif kind == "outcome" then
        view.outcomeAt = app.t
        if d.result == "win" then
            jesterMood("p", love.math.random() < .6 and "orgullosa" or "euforica", 30)
            app:play("win")
        elseif view.practice then app:play("lose")      -- partida de prueba: sin pantalla roja ni música de muerte
        else X.defeat(app, fx) end
        if d.result == "win" then
            X.shockwave(app, 640, 360, 1.5)
            app:play("chord")
            X.flashScreen(fx, T.gold, .35)
            app.pulseTime = app.t
        end
    elseif kind == "undo" then
        -- una carta jugada este turno vuelve a la mano (deshacer): sale de la mesa con un destello azul
        local x, y = 577, 300
        if d.lane then x, y = LANE_X[d.lane], ROW_Y[d.side] end
        if d.kind == "artifact" then
            x, y = d.side == "p" and 152 or 340, d.side == "p" and 518 or 108
            for i, ar in ipairs(view.undoArts or {}) do if ar == d.inst.uid then x = x + (i - 1) * 40 end end
        end
        if d.kind == "equip" or d.kind == "reinforce" then y = y - 30 end
        X.burst(fx, x, y, T.blue, 18, 170, .55, 5)
        X.ring(fx, x, y, 70, T.blue, .4)
        X.float(fx, x, y - 40, "A la mano", T.blue, 22, {font="ui"})
        if (d.mana or 0) > 0 then
            local mx, my = d.side == "p" and 210 or 700, d.side == "p" and 650 or 80
            X.float(fx, mx, my, "+" .. d.mana .. " maná", T.violet, 24, {font="ui"})
        end
        if d.side == "p" then
            view.undos = (view.undos or 0) + 1
            local v = visOf(d.inst.uid, x, y, 1)
            v.x, v.y, v.s, v.flash = x, y, 1, .8
        else
            view.undoFly = view.undoFly or {}
            view.undoFly[#view.undoFly + 1] = {inst=d.inst, x=x, y=y, t0=app.t}
        end
        app:play("whoosh")
    elseif kind == "reshuffle" then
        if d.side == "p" then X.float(fx, 60, 660, "Barajas", T.muted, 18, {font="ui"}) end
    end
end

local env = {
    emit = function(kind, d) onEvent(kind, d) end,
    wait = function(t)
        if view and view.co and coroutine.running() == view.co then
            view.wait = t * speed() + (view.extra or 0)
            view.extra = 0
            coroutine.yield()
        end
    end,
    -- ventana de respuesta: el turno del rival se detiene hasta que lances un instantáneo o pases
    react = function(fight)
        if not (view and view.co and coroutine.running() == view.co) then return end
        view.reacting = true
        view.reactQueue = nil
        view.msg = {text="Turno rival: puedes lanzar un instantáneo antes de que ataquen.", t=app.t}
        while view.reacting and not fight.outcome do
            if view.reactQueue then
                local q = view.reactQueue
                view.reactQueue = nil
                F.play(fight, fight.p, q.hi, q.target)
                if not F.hasInstant(fight, fight.p) then view.reacting = false end
            else
                view.wait = .03
                coroutine.yield()
            end
        end
        view.reacting = false
    end,
}

local function busy() return view.co ~= nil or (D ~= nil and D.busy()) end

local function runAction(fn)
    if busy() or f.outcome then return end
    view.sel = nil
    view.co = coroutine.create(fn)
    view.wait = 0
end

-- Acciones del jugador. En el juego normal se ejecutan aquí con las reglas locales (una corrutina que espera entre
-- efectos); en línea las envía el conductor al servidor, que manda el estado y los eventos que se animan después.
local function doPlay(hi, target)
    if D then view.sel = nil; D.play(hi, target); return end
    runAction(function() F.play(f, f.p, hi, target) end)
end
local function doSwap(idx)
    if D then D.swap(idx); return end
    runAction(function() F.pokerSwap(f, f.p, idx) end)
end
local function doRevert()
    if D then D.revert(); return end
    runAction(function() F.pokerRevert(f, f.p) end)
end
local function doPokerPlay()
    view.swapSel = {}
    if D then D.pokerPlay(); return end
    runAction(function() F.pokerPlay(f, f.p) end)
end
-- Deshacer: devuelve a la mano la última carta jugada este turno (doble clic sobre ella en la mesa)
local function doUndo(uid)
    view.sel = nil
    if D then if D.undo then D.undo(uid) end; return end
    runAction(function()
        local ok, why = F.undo(f, f.p, uid)
        if not ok then view.msg = {text=why, t=app.t}; app:play("error") end
    end)
end
local function doEndTurn()
    view.sel = nil
    if D then D.endTurn(); return end
    runAction(function() F.endTurn(f) end)
end
local function openMenu()
    if D then D.pause() else S.pause() end
end

-- Diálogo de un rival de mod: ventana sencilla con su retrato, su nombre y lo que dice.
function S.dialogueModal(enemy, line)
    local function close() app.modal = nil end
    return {
        outside = close,
        draw = function()
            VW.dim(app, .7)
            local w, x0 = 700, T.W / 2 - 350
            local text = "«" .. line .. "»"
            local nb, lb = T.lines(text, "body", 20, w - 190)
            local h = math.max(190, 70 + 28 + nb * lb + 76)
            local y0 = math.floor(T.H / 2 - h / 2)
            VW.begin(app, x0, y0, w, h)
            local path = enemy.portrait
            if not path and not enemy.mod then path = "art/retratos/" .. (enemy.face or enemy.id) .. ".png" end
            V.roundPortrait(x0 + 80, y0 + 90, 40, {.80,.62,.20}, path, enemy.art, 1, enemy.kind == "boss" and "boss" or enemy.kind == "elite" and "elite" or "frame", true)
            T.text(enemy.name, x0 + 150, y0 + 22, "display", 28, T.gold, w - 180)
            T.text(enemy.title or "", x0 + 150, y0 + 58, "ui", 15, T.muted, w - 180)
            T.text(text, x0 + 150, y0 + 88, "body", 20, T.paper, w - 190)
            VW.button(app, "dlg_ok", "Continuar", x0 + w - 190, y0 + h - 62, 160, 44, close, {style="gold", size=17})
        end,
    }
end

-- Escena ------------------------------------------------------------------
local function newView()
    return {vis={}, fx=X.new(app), ghosts={}, swapSel={}, pokerFlip={}, pokerDeal=app.t, heroFlash={p=0, e=0},
        lag={p=f.p.hp, e=f.e.hp}, sel=nil, drag=nil, press=nil, msg=nil, wait=0, extra=0,
        colL={{key="col", kind="col", p=1}}, hintL={}, lastL={}, faces={}, handOff=0, sd=SD.new()}
end

-- Partida en línea: el conductor (match_duel.lua) trae `run` (mazo y héroe), `f` (estado que manda el servidor) y las
-- acciones. Se dibuja y se juega con exactamente el mismo código del combate. Devuelve el `view` interno.
function S.enterOnline(a, driver)
    app = a
    D = driver
    run = driver.run
    f = driver.f
    view = newView()
    if f.round and f.round >= 12 then SD.on(view.sd, app, f.round - 11, true) end
    Burn.release()
    F.setEnv(env)
    return view
end
function S.leaveOnline()
    D = nil
    if view then view.co = nil end
end
-- Reproducción de eventos recibidos: corre como cualquier acción local (view.co) con las pausas de `env.wait`.
function S._replay(fn)
    if not view then return end
    view.co = coroutine.create(fn)
    view.wait = 0
end
-- Jugada online en espera (no se pudo predecir: roba, azar...): la carta de la mano `uid` va ya hacia su destino y espera
-- ahí; los eventos del servidor la recogen desde ese sitio (o vuelve sola a la mano si se quita la marca).
function S._pending(uid, target, inst)
    if not view then return end
    view.pending = view.pending or {}
    if uid == nil then view.pending = {}; return end
    if target == false then view.pending[uid] = nil; return end
    local x, y = 577, 300
    local c = inst and C.byId[inst.id]
    if type(target) == "table" and target.lane and not target.side and not target.hero then
        x, y = LANE_X[target.lane] or x, ROW_Y.p
    elseif type(target) == "table" and (target.side or target.hero) then
        x, y = posOf(target)
    elseif c and c.type == "artifact" then
        x, y = 152 + #f.p.artifacts * 40, 518
    end
    view.pending[uid] = {x = x, y = y - 24, s = c and c.type == "unit" and .95 or .8}
end
S._env = env
S.HERO = HERO          -- retratos de los dos lados (la presentación «VS» online lleva allí las fichas)
S._onEvent = onEvent

function S.enter(a, args)
    app = a
    D = nil
    -- partida de prueba (online/practice.lua): su propio `run` y su guion; la expedición guardada no se toca
    local practice = type(args) == "table" and args.practice or nil
    if practice then
        run = practice.run
    else
        run = app.data.run
        require("logic.run").restoreEnemy(run)
    end
    f = run.fight
    view = newView()
    if f.round >= 12 then SD.on(view.sd, app, f.round - 11, true) end   -- duelo retomado en muerte súbita: sin cartel
    view.practice = practice
    Burn.release()
    F.setEnv(env)
    -- rivales de mods: diálogo de entrada (una sola vez por combate)
    local foe = K.enemyById[f.enemyId]
    if foe and foe.dialogue and foe.dialogue.intro and not f.introShown then
        f.introShown = true
        app.modal = S.dialogueModal(foe, foe.dialogue.intro)
    end
    -- Posiciones iniciales de la mano.
    local lay = handLayout(#f.p.hand)
    for i, inst in ipairs(f.p.hand) do
        local v = visOf(inst.uid, 60, 720, .2)
        v.x, v.y = 60 + i * 10, 720
    end
    for _, side in ipairs({"p", "e"}) do
        for l = 1, F.LANES do
            local u = f[side].lanes[l]
            if u then local v = visOf(u.uid, LANE_X[l], ROW_Y[side], 1); v.s = 1 end
        end
    end
    if f.p.turns == 0 then
        runAction(function() F.begin(f) end)
    end
end

local function message(text) view.msg = {text=text, t=app.t}; app:play("error") end

local function playCard(hi, target)
    local ok, why = F.canPlay(f, f.p, hi, target)
    if not ok then message(why); return false end
    if why == "needs_target" then return false end
    if view.reacting then
        if not F.isInstant(f.p.hand[hi]) then message("En el turno rival solo puedes lanzar instantáneos."); return false end
        view.sel = nil
        if D then D.play(hi, target); return true end
        view.reactQueue = {hi=hi, target=target}
        return true
    end
    doPlay(hi, target)
    return true
end
-- ¿Se puede tocar la mano ahora? (tu turno, o la ventana de instantáneos del rival)
local function canInteract() return (not busy() and f.active == "p") or (view.reacting and not view.reactQueue) end

local function targetsFor(hi)
    local list = F.targets(f, f.p, hi)
    return list
end
-- ¿No es tu turno? (turno del rival, también su ventana de instantáneos): tu mano y tu baza se ven en gris.
local function notMyTurn() return f.active ~= "p" and not f.outcome end
-- En la ventana de instantáneos del rival: ¿se puede lanzar ahora esta carta? (esas quedan en color)
local function reactPlayable(inst, hi)
    if not (view.reacting and not view.reactQueue and inst and hi) then return false end
    if not F.isInstant(inst) then return false end
    return F.costOf(f, f.p, inst) <= f.p.mana and #targetsFor(hi) > 0
end

local function targetAt(hi, mx, my)
    for _, t in ipairs(targetsFor(hi)) do
        if t.none then
            if my < 500 and mx > 250 and mx < 905 then return t end
        elseif t.hero then
            local h = HERO[t.hero]
            local dx, dy = mx - h.x, my - h.y
            if dx*dx + dy*dy < (h.r + 16) ^ 2 then return t end
        elseif t.side then
            local x, y, w, h = slotRect(t.side, t.lane)
            if T.inside(x, y, w, h, mx, my) then return t end
        elseif t.lane then
            local x, y, w, h = slotRect("p", t.lane)
            if T.inside(x, y, w, h, mx, my) then return t end
        elseif t.handUid then
            local lay = handLayout(#f.p.hand)
            for i, inst in ipairs(f.p.hand) do
                if inst.uid == t.handUid and T.inside(lay[i].x - HAND_W / 2, lay[i].y - HAND_W * .7, HAND_W, HAND_W * 1.4, mx, my) then return t end
            end
        end
    end
    return nil
end

-- Refuerzo arrastrado: el coste real es lo suyo + lo de la criatura a la que lo pones. Mientras lo llevas encima de una,
-- el número de la gema sube contando hasta el total y la carta resalta (dorado si te llega el maná, rojo si no).
local rcAnim = {uid = nil, shown = 0, lane = nil, t = 0}
local RC = {}   -- (en una tabla: la función de dibujo del combate va justa de upvalues)
function RC.show(inst, hi, v)
    local tg = targetAt(hi, app.mx or -1, app.my or -1)
    local own = C.cost(inst.id, inst.up)
    local lane = tg and tg.lane or nil
    local total = lane and F.costOf(f, f.p, inst, tg) or own
    if rcAnim.uid ~= inst.uid then rcAnim.uid, rcAnim.shown = inst.uid, own end
    if lane ~= rcAnim.lane then rcAnim.lane, rcAnim.t = lane, app.t end
    local dt = math.min(.05, love.timer.getDelta())
    local d = total - rcAnim.shown
    if math.abs(d) < .05 then rcAnim.shown = total else rcAnim.shown = rcAnim.shown + d * math.min(1, dt * 9) + (d > 0 and .02 or -.02) end
    if not lane then return nil end
    local u = f.p.lanes[lane]
    return {shown = math.floor(rcAnim.shown + .5), total = total, own = own, extra = total - own, ok = total <= f.p.mana,
        name = u and C.byId[u.id] and C.byId[u.id].name or "", t = app.t - rcAnim.t}
end
-- Rótulo encima de la carta: «3 + 2 = 5 de maná» (lo suyo + lo de la criatura)
function RC.draw(rc, v)
    local k = math.min(1, rc.t / .25)
    local sc = .8 + .2 * k + (rc.t < .5 and math.sin(rc.t * 20) * .04 * (1 - rc.t * 2) or 0)
    local txt = (rc.extra > 0) and string.format(require("idioma").tr("%d + %d = %d de maná"), rc.own, rc.extra, rc.total) or string.format(require("idioma").tr("%d de maná"), rc.total)
    local w = 250
    local x, y = v.x - w / 2, v.y - HAND_W * v.s * .78 - 46
    g.push(); g.translate(v.x, y + 18); g.scale(sc); g.translate(-v.x, -(y + 18))
    T.rrect(x, y, w, 36, 10, {0, 0, 0}, .72 * k)
    T.text(txt, x, y + 7, "bold", 20, rc.ok and T.gold or T.red, w, "center", k)
    g.pop()
end

local function handIndexAt(mx, my)
    local lay = handLayout(#f.p.hand)
    local found
    for i, inst in ipairs(f.p.hand) do
        local v = view.vis[inst.uid]
        local x, y = lay[i].x, lay[i].y
        local w = HAND_W
        if lay[i].hidden then w = 0 end
        if view.hoverHand == i then x, y, w = lay[i].x, 520, 216 end
        local h = w * 1.4
        if w > 0 and T.inside(x - w/2, y - h/2, w, h, mx, my) then found = i end
    end
    return found
end

local function finishFight()
    if view.practice then view.practice.finish(f.outcome); return end
    R.fightOver(run, app.data)
    app.data.run = run
    app:save()
    if run.screen == "summary" then app:go("summary") else app:go("reward") end
end

function S.update(a, dt)
    if view.hitstop and app.t < view.hitstop then return end
    X.update(view.fx, dt)
    -- Corrutina de acciones.
    if view.co then
        view.wait = view.wait - dt
        local guard = 0
        while view.co and view.wait <= 0 and guard < 50 do
            guard = guard + 1
            local co = view.co
            local ok, err = coroutine.resume(co)
            if not ok then
                view.co = nil
                error(tostring(err) .. "\n" .. debug.traceback(co), 0)
            end
            if coroutine.status(view.co) == "dead" then
                view.co = nil
                if not D and not view.practice and not f.outcome and f.active == "p" then app:save() end
            end
        end
    end
    -- Deshacer: la carta de la mesa que aún se puede devolver (tiembla y admite doble clic)
    view.undo = nil
    if f.active == "p" and not f.outcome and not view.reacting and not busy() then
        if D then
            local u = f.p.undoInfo
            if type(u) == "table" and u.uid then view.undo = u end
        else
            local e = F.undoTop(f, f.p)
            if e then view.undo = {uid=e.uid, kind=e.kind, lane=e.lane} end
        end
    end
    -- Mano: hover.
    if not view.drag then
        view.hoverHand = nil
        if (not busy() or view.reacting) and not app.modal then view.hoverHand = handIndexAt(app.mx, app.my) end
        if view.press and view.hoverHand ~= view.press.hi then view.hoverHand = view.press.hi end
    end
    -- Visuales de la mano.
    local lay = handLayout(#f.p.hand)
    for i, inst in ipairs(f.p.hand) do
        local v = visOf(inst.uid, 60, 720, .2)
        local tx, ty, ts, tr = lay[i].x, lay[i].y, 1, lay[i].r
        local dragging = view.drag and view.drag.hi == i
        local pend = view.pending and view.pending[inst.uid]
        if pend then
            -- en línea: jugada enviada que no se pudo predecir; la carta espera junto a su destino a que responda el servidor
            tx, ty, ts, tr = pend.x, pend.y, pend.s, 0
        elseif dragging then
            tx, ty, ts, tr = app.mx, app.my, 1, 0
        elseif view.hoverHand == i then
            tx, ty, ts, tr = lay[i].x, 520, 216 / HAND_W, 0
        elseif view.sel == i then
            ty, ts, tr = lay[i].y - 40, 1.08, 0
        end
        if dragging then Dg.step(v, tx, ty, dt, ts)
        else Dg.release(v, dt); approach(v, tx, ty, ts, tr, dt, 14) end
    end
    for i, inst in ipairs(f.e.hand) do
        local v = visOf(inst.uid, 900, -40, .2)
        local x, y, r = enemyHandPos(i, #f.e.hand)
        approach(v, x, y, 1, r, dt, 10)
    end
    for _, side in ipairs({"p", "e"}) do
        for l = 1, F.LANES do
            local u = f[side].lanes[l]
            if u then
                local v = visOf(u.uid, LANE_X[l], ROW_Y[side], 1)
                approach(v, LANE_X[l], ROW_Y[side], 1, 0, dt, 11)
            end
        end
    end
    for i = #view.ghosts, 1, -1 do
        if app.t - view.ghosts[i].t0 > .7 then table.remove(view.ghosts, i) end
    end
    for _, side in ipairs({"p", "e"}) do
        local hp = f[side].hp
        if view.lag[side] < hp then view.lag[side] = hp
        else view.lag[side] = view.lag[side] + (hp - view.lag[side]) * math.min(1, dt * 2.2) end
        view.heroFlash[side] = math.max(0, view.heroFlash[side] - dt * 3)
    end
    if view.pokerShow and app.t - view.pokerShow.t0 > view.pokerShow.dur then view.pokerShow = nil end
    if view.showcase and app.t - view.showcase.t0 > (view.showcase.hold and 8 or view.showcase.dur) then view.showcase = nil end
end

-- Dibujo ------------------------------------------------------------------
-- Hueco del tablero: fondo estático (no se mueve). highlight = true: lugar válido para la carta que arrastras
-- (borde encendido, relleno suave, brillitos); "dim": no válido mientras arrastras (se apaga).
local function drawSlot(side, lane, highlight)
    local x, y, w, h = slotRect(side, lane)
    local c = side == "p" and {.30,.55,.62} or {.62,.32,.34}
    T.rrect(x, y, w, h, 14, {.02,.015,.04}, .45)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 14, c, .28, "line")
    T.suitIcon(4, x + w/2, y + h/2, 14, c, .14)
    if highlight == true then Dg.slotMark(x, y, w, h, 14, T.gold, side == "p" and lane or lane + 5)
    elseif highlight == "dim" then Dg.slotDim(x, y, w, h, 14) end
end

local function drawUnit(side, lane, u, glow, dimmed)
    local v = view.vis[u.uid] or {x=LANE_X[lane], y=ROW_Y[side], s=1, r=0, flash=0}
    local ox, oy = lungeOffset(v)
    local land = v.landing and math.max(0, 1 - (app.t - v.landing) / .25) or 0
    local canAttack = side == "p" and f.active == "p" and not u.stun and (not u.sick or u.kw.haste)
    -- cartas puestas debajo (refuerzo y equipos): asoman por detrás. Al pasar el ratón por la criatura,
    -- las de detrás suben y la de delante baja; al quitarlo vuelven a su sitio.
    local att = {}
    -- todos los Refuerzos de la fila (con Formación puede haber varios), en orden: el primero es el que sale antes
    for _, b in ipairs(F.backupList and F.backupList(u) or (u.backup and {u.backup} or {})) do
        att[#att+1] = {id=b.id, up=b.up, kind="reinforce", side=side, sketch=b.sketch, pair=C.byId[b.id] and C.byId[b.id].pair == u.id and not u.mute}
    end
    for _, id in ipairs(u.equips or {}) do att[#att+1] = {id=id, kind="equip", side=side} end
    local cx0, cy0 = v.x + ox, v.y + oy
    local cw = UW * v.s * .9
    local r = 0
    if #att > 0 then
        view.attRise = view.attRise or {}
        r = view.attRise[u.uid] or 0
        local free = not busy() and not view.drag
        local hover = free and T.inside(cx0 - UW / 2 - 4, cy0 - UH / 2 - 4, UW + 30, UH + 8, app.mx, app.my)
        -- con las cartas ya levantadas, el ratón puede subir hasta ellas sin que se escondan;
        -- la que tengas debajo se lee en la columna izquierda
        local e0 = r * r * (3 - 2 * r)
        if free and e0 > .3 then
            for k = 1, #att do
                local px = cx0 + 10 * k + e0 * (8 + 18 * (k - 1))
                local py = cy0 - 8 * k - e0 * (UH * .42 + 22 * (k - 1))
                if T.inside(px - cw / 2, py - cw * .7, cw, cw * 1.4, app.mx, app.my) then
                    hover = true
                    if e0 > .5 and not view.hoverAtt then view.hoverAtt = att[k] end
                    break
                end
            end
        end
        r = r + ((hover and 1 or 0) - r) * math.min(1, app.dt * 10)
        view.attRise[u.uid] = r
        local e = r * r * (3 - 2 * r)
        for k = #att, 1, -1 do
            local at = att[k]
            -- en reposo asoman un poco por arriba a la derecha; al subir se abren en abanico
            local px = cx0 + 10 * k + e * (8 + 18 * (k - 1))
            local py = cy0 - 8 * k - e * (UH * .42 + 22 * (k - 1))
            V.card(at.id, at.up, px, py, cw, {cos=cosOfSide(side), shadow=e > .1, rot=e * .05 * k, dim=e < .5, glow=(e > .6 or at.pair) and T.gold or nil, glowPulse=.4, sketch=at.sketch})
            if e > .6 then
                local bc = C.byId[at.id]
                local tag = at.kind == "reinforce" and "Refuerzo" or "Equipo"
                local tw = T.width(tag, "ui", 12) + 14
                T.rrect(px - tw / 2, py - cw * .7 - 18, tw, 16, 4, {.08,.05,.03}, .95)
                T.text(tag, px - tw / 2, py - cw * .7 - 17, "ui", 12, T.gold, tw, "center")
            end
        end
    end
    local drop = r > 0 and (r * r * (3 - 2 * r)) * 14 or 0
    -- vida en reposo: un balanceo mínimo (menos de 1 px y una décima de grado), solo con la criatura quieta
    local ib, ir, ix, isc = 0, 0, 0, 1
    do
        local calm = I.active and ox == 0 and oy == 0 and land == 0 and (v.flash or 0) < .01
        local rest = restEase("unit" .. tostring(u.uid or lane), calm and 1 or 0)
        if I.active and rest > .002 then
            local dx, dy, dr, sc = I.off((u.uid or lane) * 1.37, 2.2)
            ib, ir, ix, isc = dy * rest, dr * rest * .8, dx * rest, 1 + (sc - 1) * rest
        end
    end
    -- carta que aún se puede devolver a la mano: respira (escala) y cada poco se sacude un instante, con un halo azul
    local usc = 0
    local un = view.undo
    if side == "p" and un and un.lane == lane and un.kind ~= "artifact" then
        local ph = (app.t * 1.6 + (u.uid or 0) * .37) % 1.6
        local itch = ph < .38 and math.sin(ph * 70) * (1 - ph / .38) or 0
        ir = ir + itch * .035
        usc = math.sin(app.t * 3.2) * .012
        V.sparkles(v.x, v.y + drop, UH * V.CW / V.CH, UH, 0, T.blue, .9, lane)
    end
    -- misma carta completa que en la mano (V.card con texto, coste y ATK/VIDA actuales), escalada al hueco
    local hovered = not view.drag and not view.hoverHand and not app.modal
        and T.inside(LANE_X[lane] - UW / 2 - 4, ROW_Y[side] - UH / 2 - 4, UW + 8, UH + 8, app.mx, app.my)
    local pinned = view.pin and view.pin.uid == u.uid
    local en = v.enter and (app.t - v.enter.t0) or 99
    local ek = math.min(1, en / (v.enter and v.enter.big and .55 or .3))
    if v.enter and ek >= 1 and en > 1.2 then v.enter = nil end
    local ea, eb = 1, 0
    if v.enter and ek < 1 then
        local m = app.data.options.motion
        ea = m and ek * ek * (3 - 2 * ek) or 1
        if m and v.enter.big then
            -- rayos del color de la rareza detrás de la carta (los del Bazar)
            Pf.rays(v.x, v.y, UW * 1.9, {prog = ek, power = v.enter.rar == 4 and .6 or .4, color = v.enter.col, cnt = 12,
                seed = (u.uid or lane) * 5.3, t = app.t})
            eb = (1 - ek) * (1 - ek) * -10
        elseif m then eb = (1 - ek) * (1 - ek) * -14 end
    end
    local canAtk = side == "p" and f.active == "p" and not u.stun and not u.enamored and (not u.sick or (F.has and F.has(f, f.p, u, "haste")) or u.kw.haste) and not busy() and not f.outcome
    -- números en vivo (Atesorar, Bote, Tahúr, Sanguinario, Templado): F.liveStats(f, side, inst) -> ataque, vida[, vida máxima]
    local lAtk, lHp, lMax
    if F.liveStats then
        local okl, la, lh, lm = pcall(F.liveStats, f, f[side], u)
        if okl and type(la) == "number" and type(lh) == "number" then lAtk, lHp, lMax = la, lh, type(lm) == "number" and lm or nil end
    end
        V.unitCard(u, lAtk or F.attackOf(f, f[side], lane), v.x + ox + ix, v.y + oy + drop + ib + eb, UH * V.CW / V.CH * v.s * 1.0, {rot = ir,
        alpha=ea, ready=canAtk, outline=pinned and T.gold or nil, outlineAlpha=.9, hover=hovered, key=u.uid or (side .. lane),
        flash=v.flash, glow=glow, glowPulse=math.sin(app.t * 6) * .3 + .7, showSick=side == "p", liveHp=lHp, liveMax=lMax, face=faceOf(u.id, side),
        scale=(1 + usc) * isc, prio=true, squash=Dg.squash(land), dim=dimmed or nil,
        -- foil: online, el rival lleva los suyos (cos, del servidor); tuyas y contra la IA, los de tu perfil como siempre.
        cos=cosOfSide(side), foil=(not cosOfSide(side)) and ((not D or side == "p") and V.variant(u.id) or false) or nil,
        sketchAnim=view.sketchAnim and view.sketchAnim[side .. lane] and SKA.k(view.sketchAnim[side .. lane]) or nil})
    -- Enamorada (frente al Jester): capa rosa y corazones, con fundido al empezar y al acabar
    view.loveK = view.loveK or {}
    local lk = view.loveK[u.uid or (side .. lane)] or 0
    local inLove = u.enamored or (F.isEnamored and F.isEnamored(f, f[side], lane)) or false
    lk = lk + ((inLove and 1 or 0) - lk) * math.min(1, (app.dt or .016) * 6)
    view.loveK[u.uid or (side .. lane)] = lk > .005 and lk or nil
    if lk > .01 then
        local uw = UH * V.CW / V.CH * v.s
        V.enamoredFx(v.x + ox + ix, v.y + oy + drop + ib + eb, uw, UH * v.s, ir, lk, (u.uid or lane) * .37)
    end
end

-- Artefactos: fila discreta de huecos junto a tu retrato (y el del rival si tiene).
local function drawArtifacts(side)
    local s = f[side]
    local n = F.ARTIFACTS
    local x0, y0 = side == "p" and 152 or 340, side == "p" and 518 or 108
    if side == "e" and #s.artifacts == 0 then return end
    -- cajitas suaves (borde de línea redondeada, sin escalones) con la ilustración a resolución completa
    local function frame(cx, cy, size, fill, border)
        return T.smoothBox(cx, cy, size, fill, border)
    end
    if side == "p" then
        view.undoArts = {}
        for i, ar in ipairs(s.artifacts) do view.undoArts[i] = ar.uid end
    end
    for i = 1, n do
        local x, y = x0 + (i - 1) * 40, y0
        local ar = s.artifacts[i]
        g.push()
        if ar then
            local card = C.byId[ar.id]
            local pulse = view.artPulse and view.artPulse[side .. i] and math.max(0, 1 - (app.t - view.artPulse[side .. i]) / .5) or 0
            if pulse > 0 then V.sparkles(x, y, 36, 36, 0, C.suits[card.suit].color, pulse, i) end
            local un = view.undo
            if side == "p" and un and un.kind == "artifact" and un.uid == ar.uid then
                local ph = (app.t * 1.6) % 1.6
                local itch = ph < .38 and math.sin(ph * 70) * (1 - ph / .38) or 0
                x = x + itch * 2.2
                V.sparkles(x, y, 36, 36, 0, T.blue, .9, i)
            end
            local ix, iy, is = frame(x, y, 36, {.06,.04,.09}, C.rarities[card.rarity].color)
            V.artFull(ar.id, ix, iy, is, is, .4)
            if T.inside(x - 18, y - 18, 36, 36, app.mx, app.my) then
                local desc = C.describe(ar.id, ar.up)
                if side == "p" and un and un.kind == "artifact" and un.uid == ar.uid then desc = desc .. "\n\nDoble clic: devolver a la mano." end
                T.tooltip(app, card.name .. " · Artefacto", desc, {color=C.suits[card.suit].color, rich=true})
            end
        else
            frame(x, y, 36, {.05,.04,.08}, {.22, .18, .28})
        end
        g.pop()
    end
end

-- Mazo y usadas (abajo a la izquierda, bajo tu héroe) -----------------------------
-- El mazo es el botón que abre las cartas por robar. Grosor según las cartas que quedan.
local PILE = {x=16, y=614, w=108, h=96, cw=40, cy=656}

local function pileState(id)
    view.pile = view.pile or {}
    view.pile[id] = view.pile[id] or {h=0, p=0}
    return view.pile[id]
end

local function drawPile(id, cx, n, o)
    local cw = PILE.cw
    local ch = cw * V.CH / V.CW
    local cy = PILE.cy
    local st = pileState(id)
    local layers = n <= 0 and 0 or math.min(8, math.ceil(n / 4))
    local t = math.max(0, layers - 1)
    -- zona pulsable y estado del ratón
    local free = not app.modal and not view.drag and not view.hoverHand and not view.press
    local active = n > 0 and o.onClick ~= nil
    local over = false
    if active then
        over = T.hit(app, cx - 25, PILE.y + 2, 50, PILE.h - 4, o.onClick) and free
    elseif T.inside(cx - 25, PILE.y + 2, 50, PILE.h - 4, app.mx, app.my) and free and not app.blockHover then
        over = true
    end
    if over then T.tooltip(app, o.title, o.body, {w=300}) end
    local pressed = over and active and love.mouse.isDown(1)
    local k = math.min(1, app.dt * 14)
    st.h = st.h + (((over and active) and 1 or 0) - st.h) * k
    st.p = st.p + ((pressed and 1 or 0) - st.p) * math.min(1, app.dt * 30)
    local hv, pr = st.h, st.p
    -- sombra de contacto
    T.rrect(cx - cw / 2 + 3, cy - ch / 2 + 6, cw, ch, 6, {0,0,0}, .42)
    if layers == 0 then
        T.rrect(cx - cw / 2, cy - ch / 2, cw, ch, 6, {0,0,0}, .3)
        T.rrect(cx - cw / 2 + .5, cy - ch / 2 + .5, cw - 1, ch - 1, 6, T.line, .6, "line")
        T.icon("deck", cx, cy, 11, T.faint, .35)
    else
        -- canto de las cartas de debajo (bandas oscuras y doradas)
        for j = 0, layers - 3 do
            T.rrect(cx - cw / 2, cy - ch / 2 - j, cw, ch, 6, j % 2 == 0 and {.07,.045,.11} or T.goldDk, j % 2 == 0 and 1 or .75)
        end
        -- alturas de las dos cartas de arriba; la de arriba reacciona al ratón
        local topY = cy - t - hv * 7 * (1 - pr) + pr * (t * .6 + 1)
        local faceUp = o.cards and #o.cards > 0   -- las usadas se ven boca arriba (la última, encima)
        if layers >= 2 then
            local prev = faceUp and #o.cards >= 2 and o.cards[#o.cards - 1]
            if prev then V.card(prev.id, prev.up, cx, cy - math.max(0, t - 1) + pr * t * .4, cw, {shadow=false, rot=.05})
            else V.back(cx, cy - math.max(0, t - 1) + pr * t * .4, cw, {shadow=false, dim=o.dim}) end
        end
        local ol = hv > .01 and T.gold or nil
        local sh = id == "deck" and I.shimmer("deckshim", 7, 1) or 0   -- destello ocasional: la carta de arriba se menea
        local topO = {shadow=false, dim=o.dim, rot=-.09 * hv * (1 - pr) + math.sin(sh * 12) * .05 * sh, outline=ol,
            outlineAlpha=hv * (.6 + .25 * math.sin(app.t * 5))}
        if faceUp then
            local tc = o.cards[#o.cards]
            topO.dim = false
            V.card(tc.id, tc.up, cx, topY, cw, topO)
        else V.back(cx, topY, cw, topO) end
    end
    -- placa con el nombre y el número de cartas
    local pw, ph, py = 42, 28, PILE.y + PILE.h - 32
    local px = cx - pw / 2
    T.rrect(px, py + 2, pw, ph, 6, {0,0,0}, .45)
    T.rrect(px, py, pw, ph, 6, {.05,.035,.08}, .97)
    T.rrect(px + .5, py + .5, pw - 1, ph - 1, 6, hv > .3 and T.gold or T.goldDk, hv > .3 and .9 or .75, "line")
    T.spaced(o.label, px, py + 3, "ui", 9, hv > .3 and T.gold or T.muted, pw, "center", .18, nil, .9)
    T.waveText(tostring(n), px, py + 12, "num", 15, n > 0 and T.paper or T.faint, pw, "center", nil, {amp = 1.2, seed = id == "deck" and 1 or 4})
end

local function drawPiles()
    local s = f.p
    T.panel(PILE.x, PILE.y, PILE.w, PILE.h, {r=10, fill={.06,.045,.09}, alpha=.92})
    local nd, nu = s.deckN or #s.deck, s.discN or #s.discard   -- en línea los contadores llegan del servidor
    g.push()   -- caja estática
    I.sway("pdeck", PILE.x + 26, PILE.cy, 0)   -- el mazo solo destella de vez en cuando (drawPile)
    drawPile("deck", PILE.x + 26, nd, {label="Mazo", dim=false,
        title="Tu mazo: " .. nd .. (nd == 1 and " carta" or " cartas") .. " · pulsa para verlas",
        body="Robas una al empezar cada turno. El orden es secreto.",
        onClick=function()
            local list = {}
            for _, c in ipairs(f.p.deck) do list[#list+1] = c end
            U.openDeck(app, {title="Cartas por robar", subtitle=#list .. " cartas en tu mazo (el orden es secreto)", cards=list})
        end})
    g.pop()
    I.sway("pdisc", PILE.x + PILE.w - 26, PILE.cy, .8, 9)   -- las usadas: balanceo lento
    drawPile("disc", PILE.x + PILE.w - 26, nu, {label="Usadas", dim=true, cards=f.p.discard,
        title="Usadas: " .. nu .. (nu == 1 and " carta" or " cartas") .. " · pulsa para verlas",
        body="Se vuelven a barajar cuando se acaba tu mazo.",
        onClick=function()
            U.openDeck(app, {title="Cartas usadas", subtitle="Se vuelven a barajar cuando se acaba tu mazo.", cards=f.p.discard})
        end})
    g.pop()
    g.pop()
end

local function drawHero(side)
    local h = HERO[side]
    local s = f[side]
    local enemy = foeOf()
    local art = side == "e" and enemy.art or K.deckById[run.deck].art
    local fl = view.heroFlash[side]
    local ox, oy = 0, 0
    if fl > 0 then ox = math.sin(app.t * 80) * fl * 5 end
    -- los rivales de mods traen su retrato en la ruta de su mod (o usan la ilustración de una carta)
    local path
    if side == "e" then
        path = enemy.portrait
        if not path and not enemy.mod then path = "art/retratos/" .. (enemy.face or enemy.id) .. ".png" end
    else
        path = V.hasProfile() and V.PROFILE or "art/retratos/jugador.png"
    end
    local border = side == "e" and {.72,.26,.26} or {.30,.58,.66}
    I.sway("hero" .. side, h.x, h.y, 1.1, side == "e" and 6.5 or 8)   -- balanceo lento y sutil del retrato
    -- marco de perfil cosmético: el tuyo (V.playerPortrait) y, en línea, el que tenga equipado el rival
    local foeFrame = side == "e" and V.cosImage("frame", foeOwner()) or nil
    if foeFrame then
        local ix, iy, is = V.framedPortrait(h.x + ox, h.y + oy, h.r, foeFrame, path, art, 1)
        if fl > 0 then T.color({1,.3,.25}, fl * .5); g.rectangle("fill", ix, iy, is, is) end
    elseif side == "e" then
        local kind = run and run.fightKind
        -- mismo retrato que en el mapa: marco pintado y arte a resolución completa (nada de pixel art)
        V.roundPortrait(h.x + ox, h.y + oy, h.r, kind == "boss" and {.80,.62,.20} or border, path, art, 1,
            kind == "boss" and "boss" or kind == "elite" and "elite" or "frame", true)
        if fl > 0 then T.color({1,.3,.25}, fl * .5); V.pixelDisc(h.x + ox, h.y + oy, h.r - 6, 3) end
    else
        local ix, iy, is = V.playerPortrait(h.x + ox, h.y + oy, h.r, art, 1, app.data.options.portraitRes)
        if fl > 0 then T.color({1,.3,.25}, fl * .5); g.rectangle("fill", ix, iy, is, is) end
    end
    if s.shield > 0 then
        -- escudo: marco azul pixelado que late alrededor del retrato
        if side == "e" then
            T.color(T.blue, .45 + .15 * math.sin(app.t * 3))
            V.pixelRingTh(math.floor(h.x / 3 + .5) * 3, math.floor(h.y / 3 + .5) * 3, h.r + 18, 4, 3)
        end
        -- con marco de perfil cosmético el escudo es un halo azul detrás (el anillo cuadrado chocaba con el marco)
        local framed = (side == "e" and foeFrame) or (side ~= "e" and V.cosImage("frame", nil))
        if framed then
            V.pixelRing(h.x, h.y, h.r + 12, T.blue, .6, 3)
        else
            local P, half = 3, h.r + 15
            local x0, y0 = math.floor((h.x - half) / P) * P, math.floor((h.y - half) / P) * P
            local sz = math.floor(half * 2 / P) * P
            T.color(T.blue, side == "e" and 0 or (.45 + .15 * math.sin(app.t * 3)))
            g.rectangle("fill", x0 + 2 * P, y0, sz - 4 * P, P); g.rectangle("fill", x0 + 2 * P, y0 + sz - P, sz - 4 * P, P)
            g.rectangle("fill", x0, y0 + 2 * P, P, sz - 4 * P); g.rectangle("fill", x0 + sz - P, y0 + 2 * P, P, sz - 4 * P)
        end
        -- el jefe lleva el marco pintado (corona, velas, paño): la chapa del escudo va fuera del aro, abajo a la derecha
        local bossH = side == "e" and not foeFrame and run and run.fightKind == "boss"
        local sbx, sby = h.x + h.r * (bossH and 1.3 or .8), h.y + h.r * (bossH and 1.0 or .75)
        T.icon("shield", sbx, sby, 16, {.25,.5,.85})
        T.shadowText(tostring(s.shield), sbx - 16, sby - 11, "bold", 18, {1,1,1}, 32, "center")
    end
    g.pop()
    -- vida
    if side == "e" then
        I.push("einfo", 410, 50, 1.6, {noRot = true})
        local ns = 25
        while T.width(enemy.name, "display", ns) > 225 and ns > 16 do ns = ns - 1 end
        T.shadowText(enemy.name, 290, 14 + (25 - ns) * .6, "display", ns, T.paper, 230, "right")
        T.text(enemy.title, 290, 42, "ui", 13, T.muted, 230, "right")
        T.bar(330, 66, 190, 14, s.hp, s.max, {.85,.25,.25}, view.lag.e)
        T.waveText(math.max(0, s.hp) .. " / " .. s.max, 330, 82, "bold", 16, T.paper, 190, "right", nil, {seed = 2})
        -- maná y mano del rival
        T.icon("mana", 646, 50, 9, T.violet)
        T.waveText(s.mana .. "/" .. s.cap, 660, 40, "num", 15, T.paper, nil, nil, nil, {seed = 3})
        T.icon("deck", 646, 78, 9, T.muted)
        T.waveText(tostring(s.deckN or #s.deck), 660, 68, "num", 15, T.muted, nil, nil, nil, {seed = 5})
        g.pop()
        if T.inside(h.x - h.r, h.y - h.r, h.r * 2, h.r * 2, app.mx, app.my) or T.inside(300, 10, 220, 90, app.mx, app.my) then
            T.tooltip(app, enemy.name, (enemy.passive and ("Habilidad: " .. enemy.passive .. "\n\n") or "") ..
                "Vida " .. math.max(0, s.hp) .. "/" .. s.max .. " · Escudo " .. s.shield .. " · Maná " .. s.mana .. "/" .. s.cap ..
                "\nCartas en mano: " .. #s.hand .. " · En el mazo: " .. (s.deckN or #s.deck) ..
                ((D and D.profile) and "\n\nClic derecho en el retrato: ver su perfil" or ""))
        end
    else
        local IX = 142
        I.push("pinfo", IX + 59, 627, 1.6, {noRot = true})
        T.rrect(IX - 10, 544, 138, 166, 10, {.04,.03,.06}, .78)
        T.text("Tú", IX, 550, "display", 22, T.paper)
        T.bar(IX, 580, 116, 12, s.hp, s.max, {.30,.80,.45}, view.lag.p)
        T.waveText(math.max(0, s.hp) .. " / " .. s.max, IX, 594, "num", 16, T.paper, nil, nil, nil, {seed = 6})
        -- gemas de maná
        local total = math.max(s.cap, s.mana)
        T.icon("mana", IX + 7, 631, 8, T.violet)
        T.waveText("Maná " .. s.mana .. "/" .. s.cap, IX + 20, 622, "ui", 15, T.violet, nil, nil, nil, {seed = 7})
        for i = 1, total do
            local col = (i - 1) % 5
            local row = math.floor((i - 1) / 5)
            local x = IX + 10 + col * 22
            local gy = 652 + row * 22
            local full = i <= s.mana
            local extra = i > s.cap
            T.icon("mana", x, gy, 9, full and (extra and T.violet or {.66,.50,.95}) or {.2,.2,.3}, full and 1 or .22)
        end
        g.pop()
        drawPiles()
        if T.inside(h.x - h.r, h.y - h.r, h.r * 2, h.r * 2, app.mx, app.my) then
            T.tooltip(app, "Tu héroe", "Vida " .. math.max(0, s.hp) .. "/" .. s.max .. ". El escudo absorbe daño y se pierde al empezar tu siguiente turno." ..
                ((D and D.profile) and "\n\nClic derecho en el retrato: ver tu perfil" or ""))
        end
    end
end

local function chips(split, x, y, size, center, w)
    local items = {}
    local names = {"daño", "escudo", "vida", "maná"}
    for s = 1, 4 do if split[s] > 0 then items[#items+1] = {s=s, n=split[s]} end end
    -- se ajusta para que nunca se salga: primero se encoge y, si no basta, quita las palabras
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
        -- pastilla redondeada en pixel art (píxeles de 2)
        do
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
        end
        T.suitIcon(it.s, cx + size * .7, y + (size + 12) / 2, size * .45, col)
        T.text(short and tostring(it.n) or (it.n .. " " .. names[it.s]), cx + size * 1.25, y + 5, "bold", size, T.paper)
        cx = cx + widths[i]
    end
    return #items
end

local drawPokerPanelBody
-- Móvil (de momento solo offline): columna derecha más grande y clara (botón de turno que ocupa todo el ancho, botones de la baza grandes)
local function bigRight() return app.mobile and not D end
-- la baza de póker, un pelín más pequeña (escala desde su esquina de abajo a la derecha; el ratón y las zonas de clic se ajustan)
local PK_SCALE = 1   -- el panel a tamaño normal (las que se han hecho más pequeñas son las cartas de dentro)
local function drawPokerPanel()
    local ax, ay = PANEL.x + PANEL.w, PANEL.y + PANEL.h
    local n0 = #app.hits
    local mx, my = app.mx, app.my
    app.mx, app.my = ax + (mx - ax) / PK_SCALE, ay + (my - ay) / PK_SCALE
    g.push(); g.translate(ax, ay); g.scale(PK_SCALE); g.translate(-ax, -ay)
    local ok, err = pcall(drawPokerPanelBody)
    g.pop()
    app.mx, app.my = mx, my
    for i = n0 + 1, #app.hits do
        local h = app.hits[i]
        h.x, h.y, h.w, h.h = ax + (h.x - ax) * PK_SCALE, ay + (h.y - ay) * PK_SCALE, h.w * PK_SCALE, h.h * PK_SCALE
    end
    if not ok then error(err, 0) end
end
function drawPokerPanelBody()
    local p = f.p.poker
    local px, py, pw, ph = PANEL.x, PANEL.y, PANEL.w, PANEL.h
    T.panel(px, py, pw, ph, {fill={.07,.05,.10}, gold=true})
    local big = bigRight()
    T.text("Baza de póker", px + 16, py + (big and 8 or 10), "display", big and 26 or 22, T.gold)
    local info = p.used and "Usada este turno" or ("Cambios: " .. p.swapsLeft)
    T.text(info, px + pw - 176, py + (big and 15 or 16), "ui", big and 16 or 13, big and T.paper or T.muted, 160, "right")
    local res = (#p.hand > 0) and F.pokerResult(f, f.p) or nil
    local scoring = {}
    if res then for _, i in ipairs(res.scoring) do scoring[i] = true end end
    -- cartas
    local cw = big and 56 or 52         -- cartas un poco más pequeñas (el panel sigue igual de grande): no tocan el borde
    local ch = math.floor(cw * 92 / 58 + .5)
    local hh = ch / 2
    local myTurn = f.active == "p" and not busy() and not f.outcome
    local step = (pw - 52) / 5          -- las 5 cartas centradas dentro del marco (sin pisar el borde dorado)
    for i = 1, 5 do
        local c = p.hand[i]
        local x = px + 26 + (i - .5) * step
        local y = py + 100
        if c then
            local over = T.inside(x - cw/2, y - hh, cw, ch, app.mx, app.my) and not view.drag
            local sel = view.swapSel[i]
            local deal = math.max(0, math.min(1, (app.t - view.pokerDeal - (i - 1) * .07) / .25))
            local flipT = view.pokerFlip[i] and math.min(1, (app.t - view.pokerFlip[i]) / .35) or 1
            local flip = math.min(deal, flipT) * 2 - 1
            local lift = (sel and 16 or 0) + (over and myTurn and not p.used and 5 or 0)
            local glow = (scoring[i] and not sel) and T.gold or nil
            local rest = restEase("pk" .. i, (sel or (over and myTurn and not p.used)) and 0 or 1)
            local dy, dr, dx, dsc = 0, 0, 0, 1
            do
                local w = math.min(rest, math.max(0, (flip - .6) / .4))
                local by, br = I.dance(app, "pkd" .. i, 1.5, 1.5)
                dy, dr = by * w, br * w
            end
            V.poker(c, x + dx, y - lift + dy, cw * dsc, {flip=flip, glow=glow and nil, dim=sel, rot=dr, gray=notMyTurn()})
            if scoring[i] and not sel and flip > 0 then
                T.rrect(x - 18, y + 50 - lift + dy, 36, 4, 2, T.gold, .9)
            end
            if sel then
                T.rrect(x - 30, y - lift - 12, 60, 22, 6, {.05,.03,.08}, .9)
                T.text("Cambiar", x - 30, y - lift - 9, "ui", 12, T.gold, 60, "center")
            end
            if over and c.mod then
                local m = P.mods[c.mod]
                local extra = ""
                if c.mod == "wild" and res and res.cards and res.cards[i] then
                    extra = "\nAhora cuenta como " .. P.rankName[res.cards[i].r] .. " de " .. C.suits[res.cards[i].s].name .. "."
                end
                T.tooltip(app, "Carta " .. m.name, m.text .. extra, {color=m.color})
            end
            if myTurn and not p.used and p.swapsLeft > 0 then
                T.hit(app, x - cw/2, y - hh - lift, cw, ch, function()
                    view.swapSel[i] = not view.swapSel[i] or nil
                    app:play("flip")
                end)
            end
        else
            T.rrect(x - cw/2, y - hh, cw, ch, 8, {0,0,0}, .25)
            T.rrect(x - cw/2 + .5, y - hh + .5, cw - 1, ch - 1, 8, T.line, .5, "line")
        end
    end
    -- resultado
    local ry = py + 162
    if res and not p.used then
        local bad = res.order <= 1
        T.text(res.name, px + 16, ry - 4, "display", 26, bad and T.red or T.paper, pw - 32, "center")
        local line = "Potencia " .. res.total .. (res.bonus > 0 and ("  (+" .. res.bonus .. ")") or res.bonus < 0 and ("  (" .. res.bonus .. ")") or "")
        if (res.mult or 1) > 1.001 then
            local parts = {}
            for _, pt in ipairs(res.multParts) do parts[#parts+1] = pt[1] end
            line = line .. "   x" .. string.format("%.2f", res.mult):gsub("0+$", ""):gsub("%.$", "") .. " " .. table.concat(parts, "·")
        end
        local ls = 14
        while T.width(line, "ui", ls) > pw - 32 and ls > 10 do ls = ls - 1 end   -- que quepa en una línea
        T.text(line, px + 16, ry + 26 + (14 - ls) / 2, "ui", ls, (res.mult or 1) > 1.001 and T.gold or T.muted, pw - 32, "center")
        if bad then
            T.text("¡Cuidado! Carta alta da 2 de escudo al rival", px + 16, ry + 44, "ui", 12, T.red, pw - 32, "center")
        elseif (p.streak or 0) > 0 then
            T.text("Racha de " .. p.streak .. (p.streak == 1 and " baza" or " bazas"), px + 16, ry + 44, "ui", 12, T.gold, pw - 32, "center")
        end
        chips(res.split, px + 10, ry + 60, 16, true, pw - 20)
    elseif p.used then
        T.text("Vuelve a tener cartas en tu próximo turno.", px + 20, ry + 22, "ui", big and 18 or 15, big and T.paper or T.muted, pw - 40, "center")
    end
    -- botones
    local nsel = 0
    for _ in pairs(view.swapSel) do nsel = nsel + 1 end
    local by = py + ph - 108
    -- posiciones: [cambiar, sugerir / volver, usar baza] (en móvil: dos grandes arriba y «Usar baza» a todo el ancho debajo)
    local half = (pw - 40) / 2
    local B = big and {{px + 16, by - 22, half, 52}, {px + 24 + half, by - 22, half, 52}, {px + 16, by + 38, pw - 32, 60}, 19, 24}
        or {{px + 16, by, 104, 42}, {px + 126, by, 92, 42}, {px + 224, by, 120, 42}, 15, 16}
    T.button(app, "pk_swap", nsel > 0 and ("Cambiar " .. nsel) or "Cambiar", B[1][1], B[1][2], B[1][3], B[1][4],
        (myTurn and not p.used and p.swapsLeft > 0 and nsel > 0) and function()
            local idx = {}
            for i = 1, 5 do if view.swapSel[i] then idx[#idx+1] = i end end
            doSwap(idx)
        end or nil, {size=B[4]})
    if p.canRevert and not p.used then
        T.button(app, "pk_revert", "Volver", B[2][1], B[2][2], B[2][3], B[2][4], myTurn and function()
            doRevert()
        end or nil, {style="danger", size=B[4]})
        if T.inside(B[2][1], B[2][2], B[2][3], B[2][4], app.mx, app.my) then
            T.tooltip(app, "Volver a la mano anterior", "Recuperas la mano de antes del cambio, pero tú y el rival recuperáis " ..
                F.REVERT_HEAL .. " de vida cada uno. Si te quedas con la nueva, tendrás un cambio extra el próximo turno.", {w=300})
        end
    else
    T.button(app, "pk_suggest", "Sugerir", B[2][1], B[2][2], B[2][3], B[2][4],
        (myTurn and not p.used and p.swapsLeft > 0) and function()
            view.swapSel = {}
            local list = P.suggestSwap(p.hand, K.deckById[run.deck].suit)
            for _, i in ipairs(list) do view.swapSel[i] = true end
            if #list == 0 then app:notify("Tu jugada ya es buena: úsala.") end
        end or nil, {style="ghost", size=B[4]})
    end
    T.button(app, "pk_play", "Usar baza", B[3][1], B[3][2], B[3][3], B[3][4],
        (myTurn and not p.used and #p.hand > 0) and function()
            doPokerPlay()
        end or nil, {style="gold", size=B[5]})
    -- leyenda (en móvil no cabe con los botones grandes: el tooltip del título lo explica)
    local ly = py + ph - 50
    if not big then
    T.divider(px + 16, ly - 6, pw - 32, T.goldDk, .6)
    local names = {"Daño", "Escudo", "Vida", "Maná"}
    for s = 1, 4 do
        local x = px + 22 + (s - 1) * 84
        T.suitIcon(s, x + 8, ly + 18, 9, suitCol(s))
        T.text(names[s], x + 22, ly + 9, "ui", 14, T.paper)
    end
    end
    if T.inside(px, py, pw, 60, app.mx, app.my) then
        T.tooltip(app, "Cómo funciona el póker", "Cada turno recibes 5 cartas. La jugada (pareja, trío, escalera…) da la potencia. " ..
            "Las cartas que forman la jugada reparten esa potencia según su palo: llama = daño al rival, gota = escudo, hoja = vida, luna = maná. " ..
            "Puedes marcar cartas y cambiarlas antes de usar la baza.", {w=340})
    end
end

local function drawPokerShow()
    local ps = view.pokerShow
    if not ps then return end
    local k = (app.t - ps.t0) / ps.dur
    local a = math.min(1, k * 6, (1 - k) * 5)
    local cx, cy = 577, 300
    T.rrect(250, cy - 96, 655, 192, 18, {.03,.02,.05}, .82 * a)
    T.rrect(250.5, cy - 95.5, 654, 191, 18, ps.side == "p" and T.gold or T.red, .6 * a, "line")
    local scoring = {}
    for _, i in ipairs(ps.res.scoring) do scoring[i] = true end
    for i, c in ipairs(ps.cards) do
        local x = cx - 150 + (i - 1) * 75
        local appear = math.max(0, math.min(1, (app.t - ps.t0 - i * .04) / .18))
        local jump = scoring[i] and math.max(0, math.sin(math.min(1, (app.t - ps.t0 - .35) / .3) * math.pi)) * 14 or 0
        local sx, sy, sr, ssc = I.off("pshow" .. i, 2)
        V.poker(c, x + sx, cy - 30 - jump + sy, 62 * ssc, {rot=sr, alpha=a * appear, dim=not scoring[i], glow=scoring[i] and T.gold or nil})
    end
    T.shadowText((ps.side == "p" and "" or (foeOf().name .. ": ")) .. ps.res.name, 250, cy + 24, "display", 28,
        ps.side == "p" and T.gold or T.red, 655, "center", a)
    local items = 0
    if a > .3 then chips(ps.res.split, 250, cy + 60, 15, true, 655) end
    if (ps.res.mult or 1) > 1.001 and k > .25 then
        local pop = math.min(1, (k - .25) * 8)
        local sc = 1 + (1 - pop) * .8
        local txt = "x" .. string.format("%.2f", ps.res.mult):gsub("0+$", ""):gsub("%.$", "")
        g.push(); g.translate(860, cy - 70); g.scale(sc); g.rotate(-.12)
        T.rrect(-56, -26, 112, 52, 10, {.6,.08,.15}, .95 * a)
        T.text(txt, -56, -20, "display", 32, {1,.9,.6}, 112, "center", a)
        g.pop()
    end
end

-- Carta de un solo uso: se quema desde varios puntos al azar; los agujeros crecen con un
-- borde incandescente y un halo chamuscado hasta que no queda nada (sin llamas).
local function burnHole(b, i, cx, cy, k)
    local h = b.holes[i]
    local t = math.max(0, (k - h.d) / (1 - h.d))
    if t <= 0 then return nil end
    local r = (t ^ 1.25) * b.reach
    local pts = {}
    for j = 0, 17 do
        local an = j / 18 * math.pi * 2
        local rr = r * (1 + .22 * math.sin(an * 3 + h.ph) + .12 * math.sin(an * 7 + h.ph * 2))
        pts[#pts+1] = cx + h.x + math.cos(an) * rr
        pts[#pts+1] = cy + h.y + math.sin(an) * rr
    end
    return pts, r
end

-- Animación antigua (polígonos y stencil): se usa si el shader de ui/burn.lua no está disponible.
local function drawBurnOld(b, k, w, h, cx, cy)
    if not b.holes then
        b.holes = {}
        b.reach = math.sqrt(w * w + h * h) * .62
        for i = 1, 6 do
            b.holes[i] = {x=(love.math.random() - .5) * w * .8, y=(love.math.random() - .5) * h * .8,
                d=i == 1 and 0 or love.math.random() * .45, ph=love.math.random() * 6}
        end
    end
    local polys = {}
    for i = 1, #b.holes do
        local pts, r = burnHole(b, i, cx, cy, k)
        if pts then polys[#polys+1] = {pts=pts, r=r, h=b.holes[i]} end
    end
    local ok = pcall(function()
        g.stencil(function()
            -- en triángulos desde el centro: el contorno irregular puede ser cóncavo
            for _, p in ipairs(polys) do
                local pts, n = p.pts, #p.pts
                local hx, hy = cx + p.h.x, cy + p.h.y
                for j = 1, n, 2 do
                    local j2 = j + 2 > n and 1 or j + 2
                    g.polygon("fill", hx, hy, pts[j], pts[j + 1], pts[j2], pts[j2 + 1])
                end
            end
        end, "replace", 1)
        g.setStencilTest("equal", 0)
        V.card(b.inst.id, b.inst.up, cx, cy, w, {shadow=false, cos=cosOfSide(b.side)})
        -- la zona que rodea cada quemadura se oscurece poco a poco (papel tostado):
        -- capas cada vez más anchas y más suaves, solo sobre lo que queda de carta
        for _, p in ipairs(polys) do
            local hx, hy = cx + p.h.x, cy + p.h.y
            local pts, n = p.pts, #p.pts
            for _, layer in ipairs({{1.9, .10}, {1.55, .16}, {1.3, .24}, {1.12, .38}}) do
                local sc, al = layer[1], layer[2]
                T.color({.13,.06,.02}, al)
                for j = 1, n, 2 do
                    local j2 = j + 2 > n and 1 or j + 2
                    g.polygon("fill", hx, hy,
                        hx + (pts[j] - hx) * sc, hy + (pts[j + 1] - hy) * sc,
                        hx + (pts[j2] - hx) * sc, hy + (pts[j2 + 1] - hy) * sc)
                end
            end
            g.setLineWidth(8); T.color({.08,.03,.01}, .9); g.polygon("line", p.pts)
        end
        g.setLineWidth(1)
        g.setStencilTest()
    end)
    if not ok then g.setStencilTest(); V.card(b.inst.id, b.inst.up, cx, cy, w, {shadow=false, alpha=math.max(0, 1 - k), cos=cosOfSide(b.side)}) end
    -- borde incandescente
    local mode = g.getBlendMode()
    g.setBlendMode("add")
    for _, p in ipairs(polys) do
        g.setLineWidth(4); T.color({1,.42,.1}, .5 * (1 - k * .5)); g.polygon("line", p.pts)
        g.setLineWidth(1.5); T.color({1,.85,.5}, .85 * (1 - k * .5)); g.polygon("line", p.pts)
    end
    g.setLineWidth(1)
    g.setBlendMode(mode)
    -- ceniza que se desprende de los bordes
    for _, p in ipairs(polys) do
        if love.math.random() < .35 then
            local an = love.math.random() * math.pi * 2
            local ex = cx + p.h.x + math.cos(an) * p.r
            local ey = cy + p.h.y + math.sin(an) * p.r
            if math.abs(ex - cx) < w / 2 and math.abs(ey - cy) < h / 2 then
                X.burst(view.fx, ex, ey, ({{.35,.32,.3}, {1,.55,.2}, {.2,.18,.18}})[love.math.random(3)], 1, 60, .9, 2)
            end
        end
    end
end

local function drawBurns()
    SKA.orbs()   -- Sketch: orbe de lápiz (va aquí, encima de la mesa)
    if not view.burns then return end
    for bi = #view.burns, 1, -1 do
        local b = view.burns[bi]
        local k = (app.t - b.t0) / b.dur
        local w = 210
        local h = w * 1.4
        local cx, cy = 577, 300
        if k >= 1.05 then table.remove(view.burns, bi)
        else
            -- con shader (ui/burn.lua); si no compila o falla, la animación antigua
            local done = false
            if not b.old then
                local ok, res = pcall(function()
                    b.st = b.st or Burn.new()
                    return Burn.draw(b.st, {id=b.inst.id, up=b.inst.up, x=cx, y=cy, w=w, rot=0, k=k, t=app.t, fx=view.fx, cos=cosOfSide(b.side)})
                end)
                done = ok and res == true
                if not done then b.old = true; b.st = nil end
            end
            if not done then drawBurnOld(b, k, w, h, cx, cy) end
        end
    end
    if #view.burns == 0 then Burn.release() end
end

local function drawShowcase()
    local sc = view.showcase
    if not sc then return end
    local k = (app.t - sc.t0) / sc.dur
    -- hechizo: termina su entrada (aparecer y girarse) y se queda quieto y entero hasta que se resuelve y se quema
    local appear = math.min(1, k * 5)
    local flip = sc.side == "e" and (math.min(1, k * 4) * 2 - 1) or 1
    if sc.hold then k = math.min(k, .2) end
    local w = 190 + appear * 20
    local x, y = 577, 300
    if sc.side == "e" then
        local sx, sy = enemyHandPos(#f.e.hand + 1, #f.e.hand + 1)
        x = sx + (577 - sx) * appear
        y = sy + (300 - sy) * appear
    end
    local sx, sy, sr, ssc = I.off("showcase", 2)
    V.card(sc.inst.id, sc.inst.up, x + sx, y + sy, w * ssc, {rot=sr, flip=flip, alpha=math.min(1, (1 - k) * 6), glow=suitCol(C.byId[sc.inst.id].suit),
        owner=sc.side == "e" and foeOwner() or nil, cos=cosOfSide(sc.side)})
end

local function hintText()
    local p = f.p
    if D and D.quiet and D.quiet() then return nil end       -- en línea: durante la presentación «VS», sin avisos
    if view.drag or view.sel then
        local hi = view.drag and view.drag.hi or view.sel
        local inst = p.hand[hi]
        if not inst then return nil end
        local c = C.byId[inst.id]
        if F.costOf(f, p, inst) > p.mana then return C.byId[inst.id].type == "reinforce" and "Refuerzo: cuesta su maná + el de la criatura que proteges." or "No tienes maná suficiente para esta carta." end
        if c.type == "unit" then return "Suelta la criatura en uno de tus carriles libres (fila de abajo)." end
        if c.type == "reinforce" then return "Suéltalo sobre una criatura tuya: irá detrás como refuerzo (coste: el suyo + el de ella)." end
        if c.target == "none" then return "Suelta el hechizo sobre el tablero para lanzarlo." end
        if c.target == "enemy_any" then return "Elige objetivo: una criatura enemiga o el retrato del rival." end
        if c.target == "ally_unit" then return "Elige una de tus criaturas." end
        return "Elige una criatura como objetivo."
    end
    if f.active ~= "p" then return "Turno del rival…" end
    if not F.hasMoves(f) then return "No te queda nada útil por hacer: termina el turno." end
    return nil
end

-- Capas que entran y salen con suavidad en la columna izquierda (carta, avisos, mensajes).
-- Cada capa guarda su último contenido, así que sigue visible mientras se desvanece.
local function fadeStep(list, key, kind, data, startFull)
    local k = math.min(app.dt or 0, .05) / (app.data.options.motion and .28 or .14)
    local found
    for i = #list, 1, -1 do
        local l = list[i]
        if key ~= nil and l.key == key then
            found = l; l.data = data; l.p = math.min(1, l.p + k)
        else
            l.p = l.p - k
            if l.p <= 0 then table.remove(list, i) end
        end
    end
    if key ~= nil and not found then
        list[#list+1] = {key=key, kind=kind, data=data, p=startFull and 1 or k}
    end
end

-- Devuelve opacidad y desplazamiento horizontal de una capa. Si una capa del mismo tipo entra
-- a la vez, la que sale se queda debajo hasta que la nueva la cubre (sin huecos ni parpadeos).
local function fadeVis(list, l, key, dist)
    local s = l.p * l.p * (3 - 2 * l.p)
    local move = app.data.options.motion and dist or 0
    if key ~= nil and l.key == key then return s, -(1 - s) * move end
    local under = 0
    for _, o in ipairs(list) do
        if key ~= nil and o.key == key and o.kind == l.kind then under = o.p * o.p * (3 - 2 * o.p) end
    end
    return s + (1 - s) * under * math.min(1, l.p * 6), -(1 - s) * move * (1 - under)
end

-- dibuja el contenido de una capa con su opacidad y desplazamiento
local function fadeDraw(a, dx, fn)
    if a <= .004 then return end
    local oa = T.gAlpha
    T.gAlpha = oa * math.min(1, a)
    g.push(); g.translate(dx, 0)
    fn()
    g.pop()
    T.gAlpha = oa
end

local function drawLeftColumn()
    local enemy = foeOf()
    local kindName = D and D.kindName() or (run.fightKind == "boss" and "Guardián" or run.fightKind == "elite" and "Élite" or "Duelo")
    -- a la altura del nombre del rival, para que la vista previa de una carta no lo tape
    T.rrect(14, 16, 246, 30, 8, {.04,.03,.06}, .8)
    T.waveText(kindName .. " · Ronda " .. f.round, 24, 22, "ui", 15, T.paper, nil, nil, nil, {seed = 8})
    if f.round >= 10 and not SD.active(view.sd) then T.text("La muerte súbita se acerca (ronda 12)", 22, 50, "ui", 13, T.faint, 250) end
    local y = 118
    if enemy.passive then
        -- la caja crece con el texto (en inglés ocupa más líneas)
        local pn, plh = T.lines(enemy.passive, "body", 14, 210)
        local ph = math.max(70, 27 + pn * plh + 12)
        T.panel(18, y, 238, ph, {r=10, fill={.10,.05,.07}, border={.55,.25,.25}})
        T.text("Habilidad del rival", 30, y + 8, "ui", 13, T.red)
        T.text(enemy.passive, 30, y + 27, "body", 14, T.paper, 210)
        y = y + ph + 12
    end
    local ed = (not D) and P.enemyDecks[f.e.pokerDeckId or "vulgar"] or nil
    if ed then
        local danger = f.e.pokerDeckId ~= "vulgar"
        T.panel(18, y, 238, 30, {r=8, fill={.08,.05,.10}, border=danger and {.55,.25,.35} or T.line})
        T.text(ed.name, 30, y + 7, "ui", 14, danger and {1,.6,.65} or T.muted, 214)
        if T.inside(18, y, 238, 30, app.mx, app.my) then
            T.tooltip(app, "Su baraja de póker: " .. ed.name, ed.text ..
                "\n\nSi juegas solo carta alta, el rival gana 2 de escudo. Si no usas tu baza, gana +2 de potencia.", {w=320})
        end
        y = y + 38
    end
    local startFull = view.colEntering
    local lastKey = view.enemyLast and view.enemyLast.name or nil
    fadeStep(view.lastL, lastKey, "last", lastKey, startFull)
    for _, l in ipairs(view.lastL) do
        local a, dx = fadeVis(view.lastL, l, lastKey, 8)
        fadeDraw(a, dx, function()
            T.text("Su última baza", 22, y, "ui", 13, T.muted)
            T.text(l.data, 22, y + 17, "display", 18, T.paper)
        end)
    end
    if view.enemyLast then y = y + 48 end
    local hint = hintText()
    local warn = view.msg and app.t - view.msg.t < 2.2
    if warn then hint = view.msg.text end
    if app.data.options.hints == false then hint = nil end
    local hkey = hint and ((warn and "!" or "") .. hint) or nil
    fadeStep(view.hintL, hkey, "hint", hint and {text=hint, warn=warn and true or false} or nil, startFull)
    local hy = math.max(y + 6, 300)
    for _, l in ipairs(view.hintL) do
        local a, dx = fadeVis(view.hintL, l, hkey, 10)
        fadeDraw(a, dx, function()
            local n, lh = T.lines(l.data.text, "body", 16, 206)
            local h = n * lh + 30
            T.panel(18, hy, 238, h, {r=10, fill=l.data.warn and {.16,.06,.07} or {.07,.06,.11}, border=l.data.warn and T.red or T.goldDk})
            T.text(l.data.text, 32, hy + 15, "body", 16, T.paper, 206)
        end)
    end
end

-- (fuera de drawCombatBody: LuaJIT no admite más de 60 variables de fuera en una función)
local function drawSpeedButton()
    if battleSpeedOn() and not f.outcome then
        T.button(app, "cb_speed", battleLabel(), BTN_SPEED.x, BTN_SPEED.y, BTN_SPEED.w, BTN_SPEED.h, cycleBattleSpeed, {style="ghost", size=16})
    end
end
-- contador de la mano (cartas / máximo) y, con una mano enorme, los «+N» de las cartas que no se dibujan
local function drawHandCounter()
        local n, mxh = #f.p.hand, handMaxOf(f.p)
        local col = n >= mxh and T.red or (n > 7 and T.gold or T.muted)
        T.rrect(577 - 80, 699, 160, 20, 8, {.04,.03,.06}, .72)
        T.text("Cartas en mano " .. n .. "/" .. mxh, 577 - 80, 701, "ui", 13, col, 160, "center")
        if n > HAND_VIS then
            local vis, off = handWindow(n)
            local left, right = off, n - vis - off
            if left > 0 then
                T.button(app, "hand_left", "< +" .. left, 577 - 80 - 92, 696, 84, 26, function() view.handOff = math.max(0, off - 3) end, {size=13, style="ghost"})
            end
            if right > 0 then
                T.button(app, "hand_right", "+" .. right .. " >", 577 + 80 + 8, 696, 84, 26, function() view.handOff = math.min(n - vis, off + 3) end, {size=13, style="ghost"})
            end
        end
end

local function drawCombatBody(a)
    local notMine = notMyTurn()
    SD.backdrop(app, view.sd)
    B.draw(app, "combat", .35)
    local ox, oy = X.offset(view.fx)
    g.push()
    g.translate(ox, oy)
    -- mesa
    T.rrect(262, 106, 640, 400, 26, {.02,.015,.035}, .55)
    T.rrect(262.5, 106.5, 639, 399, 26, T.goldDk, .35 + (I.beat("mesa", .9) - .5) * .16, "line")   -- el borde de la mesa late
    T.color(T.gold, .18); g.rectangle("fill", 280, 304, 604, 1)
    I.push("lblr", 290, 122, 1.2, {noRot = true}); T.text("RIVAL", 276, 116, "ui", 11, {.85,.45,.45}, nil, nil, .7); g.pop()
    I.push("lblp", 296, 492, 1.2, {noRot = true}); T.text("TU LADO", 276, 486, "ui", 11, {.45,.8,.85}, nil, nil, .7); g.pop()
    -- objetivos
    local activeHi = view.drag and view.drag.hi or view.sel
    local targets = {}
    if activeHi and f.p.hand[activeHi] and F.costOf(f, f.p, f.p.hand[activeHi]) <= f.p.mana then
        for _, t in ipairs(targetsFor(activeHi)) do targets[#targets+1] = t end
    end
    local function isTarget(kind, side, lane)
        for _, t in ipairs(targets) do
            if kind == "lane" and t.lane == lane and not t.side and not t.hero then return true end
            if kind == "unit" and t.side == side and t.lane == lane then return true end
            if kind == "hero" and t.hero == side then return true end
            if kind == "none" and t.none then return true end
        end
        return false
    end
    -- al arrastrar: lo válido se enciende y lo demás se apaga (carriles si es una criatura; criaturas/héroes si es un hechizo con objetivo)
    local laneMode, unitMode = false, false
    for _, t in ipairs(targets) do
        if t.lane and not t.side then laneMode = true elseif t.side or t.hero then unitMode = true end
    end
    local dragging = view.drag ~= nil
    for l = 1, F.LANES do
        drawSlot("e", l, false)
        local on = isTarget("lane", "p", l)
        drawSlot("p", l, on or (dragging and laneMode and "dim") or false)
    end
    if isTarget("none") then
        local p = math.sin(app.t * 5) * .5 + .5
        T.rrect(264, 108, 636, 396, 26, T.gold, .05 + .05 * p)
        g.setLineWidth(2); T.rrect(264.5, 108.5, 635, 395, 26, T.gold, .5 + .3 * p, "line"); g.setLineWidth(1)
    end
    -- criaturas
    local hoverUnit
    view.hoverAtt = nil
    for _, side in ipairs({"e", "p"}) do
        for l = 1, F.LANES do
            local u = f[side].lanes[l]
            if u then
                local ut = isTarget("unit", side, l)
                drawUnit(side, l, u, ut and T.gold or nil, dragging and unitMode and not ut)
                local x, y, w, h = slotRect(side, l)
                if T.inside(x, y, w, h, app.mx, app.my) and not view.drag and not view.hoverHand then hoverUnit = {u=u, side=side, lane=l} end
            end
        end
    end
    -- aviso sobre la carta que se puede devolver (al pasar el ratón)
    if hoverUnit and hoverUnit.side == "p" and view.undo and view.undo.lane == hoverUnit.lane and view.undo.kind ~= "artifact" then
        S.undoChip(LANE_X[hoverUnit.lane], ROW_Y.p + UH / 2 + 6)
    end
    for _, gh in ipairs(view.ghosts) do
        local k = (app.t - gh.t0) / .7
        if gh.x and gh.y then V.unitCard(gh.unit, gh.unit.atk, gh.x, gh.y + k * 20, UH * V.CW / V.CH * (1 - k * .3), {alpha=1 - k, rot=k * .3, flash=1 - k, foil=false, cos=cosOfSide(gh.side)}) end
    end
    -- héroes
    if isTarget("hero", "e") then
        V.pixelRing(HERO.e.x, HERO.e.y, HERO.e.r + 14, T.gold, 1, 4)
    end
    drawHero("e")
    drawHero("p")
    drawArtifacts("p")
    drawArtifacts("e")
    -- mano rival
    for i, inst in ipairs(f.e.hand) do
        local v = view.vis[inst.uid]
        if v then
            local tx, ty = enemyHandPos(i, #f.e.hand)
            local dy, dr, dx, dsc = idleOf(inst.uid, 2, restNear(v, tx, ty))
            V.back(v.x + dx, v.y + dy, 46 * v.s * dsc, {rot=v.r + dr, owner=foeOwner()})
        end
    end
    -- cartas del rival que vuelven a su mano (deshacer)
    for i = #(view.undoFly or {}), 1, -1 do
        local fl = view.undoFly[i]
        local k = (app.t - fl.t0) / .5
        if k >= 1 then table.remove(view.undoFly, i)
        else
            local e = k * k * (3 - 2 * k)
            local tx, ty = enemyHandPos(#f.e.hand, math.max(1, #f.e.hand))
            V.card(fl.inst.id, fl.inst.up, fl.x + (tx - fl.x) * e, fl.y + (ty - fl.y) * e, UW * (1 - .6 * e), {alpha=1 - e * .6, rot=e * .2, cos=cosOfSide("e")})
        end
    end
    g.pop()
    -- columna izquierda
    -- al mirar una criatura, su carta ocupa la columna izquierda y los avisos se ocultan un momento;
    -- cada cambio se hace con fundido y un pequeño deslizamiento
    local hov = view.hoverAtt or (hoverUnit and hoverUnit.u)
    -- margen de gracia: al pasar de una criatura a otra por el hueco entre ellas no se vuelve
    -- a los avisos durante un instante, así el cambio de carta es continuo y sin parpadeos
    if hov then view.lastHov, view.lastHovT = hov, app.t
    elseif view.lastHov and app.t - (view.lastHovT or 0) < .22 then hov = view.lastHov end
    -- criatura fijada con un clic: se queda en la columna hasta clicar otra o fuera (desaparece si la criatura cae)
    if view.pin then
        local pu = f[view.pin.side].lanes[view.pin.lane]
        if pu and pu.uid == view.pin.uid then
            if not hov then hov = pu end
        else view.pin = nil end
    end
    -- carta de la mano bajo el ratón (no al arrastrar): su ficha también va en la columna izquierda
    local hh = not view.drag and view.hoverHand and f.p.hand[view.hoverHand]
    if hh then hov = {id=hh.id, up=hh.up}; view.lastHov, view.lastHovT = hov, app.t end
    local colKey = hov and (tostring(hov.id) .. "|" .. tostring(hov.up) .. (hov.stun and "|aturdida" or "")) or "col"
    local colOn
    for _, l in ipairs(view.colL) do if l.key == "col" then colOn = l end end
    if not colOn then view.hintL, view.lastL = {}, {} end   -- columna fuera de pantalla: sin restos
    view.colEntering = not colOn or colOn.p < 1   -- si la columna aún entra, sus avisos no se retrasan
    fadeStep(view.colL, colKey, hov and "card" or "col", hov and {id=hov.id, up=hov.up, stun=hov.stun and true or nil, cos=cosOfSide(sideOfUnit(hov))} or nil, false)
    for _, l in ipairs(view.colL) do
        local a, dx = fadeVis(view.colL, l, colKey, 12)
        fadeDraw(a, dx, function()
            if l.kind == "card" then
                I.push("leftcard", 133, 207, 2.4)   -- leve tilt de la carta del panel
                U.preview(app, l.data.id, l.data.up, 28, 60, 210, nil, 560, (l.data.stun or l.data.cos) and {stun=l.data.stun, cos=l.data.cos} or nil)
                g.pop()
            else
                I.push("leftcol", 137, 200, 1.4, {noRot = true, noScale = true})
                drawLeftColumn()
                g.pop()
            end
        end)
    end
    -- botón de turno
    local myTurn = f.active == "p" and not busy() and not f.outcome
    local label = myTurn and "Terminar turno" or (f.active == "p" and not f.outcome and "Espera…" or (f.outcome and "Duelo terminado" or "Turno rival"))
    if view.reacting then
        -- ventana de instantáneos: el botón sirve para dejar que ataquen
        T.button(app, "end_turn", "No responder", 950, 226, 272, 64, (not view.reactQueue and not busy()) and function()
            view.sel = nil
            if D then D.pass() else view.reacting = false end
        end or nil, {style="danger", size=22, font="display", pulse=true})
        local pul = .6 + .4 * math.sin(app.t * 5)
        I.push("st1", 1086, 300, 1.2, {noRot = true}); T.text("¡Instantáneo! Lanza uno antes de que ataquen", 950, 294, "ui", 12, T.gold, 272, "center", pul); g.pop()
    else
    local bigT = bigRight()
    local ex, ey, ew, eh = 950, 226, 272, 64
    if bigT then ex, ey, ew, eh = PANEL.x, 196, PANEL.w, 100 end   -- móvil: ocupa todo el ancho de la columna
    T.button(app, "end_turn", label, ex, ey, ew, eh,
        myTurn and function()
            doEndTurn()
        end or nil, {style="gold", size=bigT and 32 or 22, font="display", pulse=myTurn and not F.hasMoves(f), gems=true})
    if myTurn and not f.p.poker.used and #f.p.poker.hand > 0 then
        local pul = .6 + .4 * math.sin(app.t * 5)
        I.push("st2", 1086, 300, 1.2, {noRot = true}); T.text("Baza sin usar: el rival ganará +2 de potencia", bigT and PANEL.x or 950, bigT and 300 or 294, "ui", bigT and 14 or 12, T.red, bigT and PANEL.w or 272, "center", pul); g.pop()
    else
        if not bigT then   -- en móvil no hay tecla Espacio
        I.push("st3", 1086, 300, 1.2, {noRot = true}); T.text("Espacio", 950, 294, "ui", 12, T.faint, 272, "center", 1 - (I.beat("st3", 1.1) - .5) * .5); g.pop()
        end
    end
    end
    -- velocidad de batalla (solo offline)
    drawSpeedButton()
    -- reliquias y menú
    T.button(app, "cb_menu", "", 1222, 12, 44, 40, (D or not busy()) and function() openMenu() end or nil, {style="ghost", content=function(bx, by, bw, bh, txt)
        -- icono de ajustes del juego (ruedecita)
        T.icon("gear", bx + bw / 2, by + bh / 2 - 2, 15)
    end})
    local rx = 1196
    for i = #run.relics, 1, -1 do
        local r = K.relicById[run.relics[i]]
        rx = rx - 36
        if rx > 920 then
            I.push("rel" .. i, rx, 32, 2); T.relicIcon(r.icon, rx, 32, 14, nil, r.id); g.pop()
            if T.inside(rx - 15, 17, 30, 30, app.mx, app.my) then T.relicTip(app, r) end
        end
    end
    I.push("pokerpanel", PANEL.x + PANEL.w / 2, PANEL.y + PANEL.h / 2, 1.2, {noRot = true, noScale = true})
    drawPokerPanel()
    g.pop()
    -- mano (fuera de tu turno, en gris: solo quedan en color los instantáneos que puedes lanzar ahora)
    local lay = handLayout(#f.p.hand)
    local order = {}
    for i = 1, #f.p.hand do order[#order+1] = i end
    local top = view.drag and view.drag.hi or view.hoverHand
    local dense = #f.p.hand > 9
    for _, i in ipairs(order) do
        if i ~= top and not lay[i].hidden then
            local inst = f.p.hand[i]
            local v = view.vis[inst.uid]
            if v then
                local can = f.active == "p" and F.costOf(f, f.p, inst) <= f.p.mana and #targetsFor(i) > 0
                local ready = can and not busy()
                local fl = v.drawn and math.min(1, (app.t - v.drawn) / .45) * 2 - 1 or 1
                local dy, dr, dx, dsc = idleOf(inst.uid, 2.4, fl >= 1 and restNear(v, lay[i].x, lay[i].y) or 0)
                local reactOk = reactPlayable(inst, i)
                V.card(inst.id, inst.up, v.x + dx, v.y + dy, HAND_W * v.s * dsc, {rot=v.r + dr, flip=fl, hover=false, hkey="hand" .. inst.uid, cost=handCost(inst), face=faceOf(inst.id), noTilt=dense or nil,
                    outline=((ready or reactOk) and fl > 0) and {.45,.9,1} or nil,
                    outlineAlpha=.65 + .35 * math.sin(app.t * 4), dim=f.active == "p" and not can, gray=(notMine or F.costOf(f, f.p, inst) > f.p.mana) and not reactOk})
            end
        end
    end
    g.push(); g.translate(ox, oy)
    X.draw(view.fx)
    g.pop()
    drawShowcase()
    drawBurns()
    drawPokerShow()
    if top and f.p.hand[top] then
        local inst = f.p.hand[top]
        local v = view.vis[inst.uid]
        if v then
            local can = F.costOf(f, f.p, inst) <= f.p.mana
            local sdx, sdy, sda = Dg.shadow(v)
            local shownCost, rglow = handCost(inst), nil
            -- Refuerzo arrastrado sobre una criatura: su coste sube (contando) hasta lo suyo + lo de esa criatura, y resalta
            local rc = view.drag and view.drag.hi == top and C.byId[inst.id].type == "reinforce" and RC.show(inst, top, v)
            if rc then
                shownCost = rc.shown
                rglow = rc.ok and T.gold or T.red
            end
            V.card(inst.id, inst.up, v.x, v.y, HAND_W * v.s, {rot=v.r, hover=(not view.drag and view.hoverHand == top) or false, hkey="hand" .. inst.uid, cost=shownCost, face=faceOf(inst.id), glow=rglow or ((view.drag and not can) and T.red or nil),
                glowPulse=rglow and (.75 + .25 * math.sin(app.t * 8)) or nil,
                shadowDX=sdx, shadowDY=sdy, shadowA=sda, dim=f.active == "p" and not can and not view.drag, gray=(notMine or not can) and not reactPlayable(inst, top)})
            if rc then RC.draw(rc, v) end
            if not view.drag and view.hoverHand == top then
                V.keywordHelp(inst.id, v.x + HAND_W * v.s / 2 + 12, 400, 220, nil, 700)
            end
        end
    end
    drawHandCounter()
    if view.combo and app.t - view.combo.t < 2.2 and view.combo.hits >= 2 then
        local c = view.combo
        local k = app.t - c.t
        local a = math.min(1, (2.2 - k) * 2)
        local pop = 1 + math.max(0, .3 - k) * 1.5
        local size = (28 + math.min(16, c.hits * 3)) * pop
        T.shadowText("x" .. c.hits .. "  ·  " .. c.dmg .. " daño", 640, 104, "display", size, T.gold, 360, "left", a)
    end
    X.drawBanners(view.fx)
    SD.draw(app, view.sd, {x=14, y=50, w=240, h=38})
    -- resultado
    if not D and f.outcome and not busy() and view.outcomeAt and app.t - view.outcomeAt > .6 then
        local k = math.min(1, (app.t - view.outcomeAt - .6) / .4)
        T.fill({.02,.01,.03}, .6 * k)
        local win = f.outcome == "win"
        T.glow(T.W/2, 300, 380, win and T.gold or T.red, .3 * k)
        T.shadowText(win and "Victoria" or "Derrota", 0, 220 - (1 - k) * 30, "display", 84, win and T.gold or T.red, T.W, "center", k)
        T.text(win and "El rival cae. Elige tu recompensa." or "Tu expedición termina aquí. Conservas el oro ganado.",
            0, 330, "ui", 20, T.paper, T.W, "center", k)
        -- rivales de mods: su frase de victoria o derrota (si la tienen)
        local foe = foeOf()
        local line = foe and foe.dialogue and (win and foe.dialogue.lose or foe.dialogue.win)
        local by = 400
        if line then
            T.text(foe.name .. ":", 240, 362, "ui", 15, T.gold, 800, "center", k)
            T.text("«" .. line .. "»", 240, 384, "body", 18, T.paper, 800, "center", k)
            local nl, lh = T.lines("«" .. line .. "»", "body", 18, 800)
            by = math.max(400, 384 + nl * lh + 16)
        end
        -- sin botón: clic / toque en cualquier sitio (o Espacio / Intro); se ignora mientras entra el cartel, para que el último
        -- ataque o el clic que soltó la carta no lo salten sin querer
        view.tapAt = view.tapAt or app.t
        view.tapReady = app.t - view.tapAt > .6
        T.tapAnywhere(app, view.practice and "volver al menú" or (win and "ver las recompensas" or "continuar"),
            view.tapReady and finishFight or nil, by + 14, k)
    end
end

-- cursor del ratón (ui/cursor.lua): agarrar al arrastrar, apuntar al elegir objetivo, mano abierta / prohibido sobre la mano
local function cursorHints()
    if not (view and f and f.p) or app.modal then return end
    local hi = view.drag and view.drag.hi or view.sel
    local aim = false
    if hi and f.p.hand[hi] then
        for _, t in ipairs(targetsFor(hi)) do if t.side or t.hero then aim = true end end
    end
    local h = view.hoverHand
    local can = false
    if h and f.p.hand[h] then
        can = (f.active == "p" and F.costOf(f, f.p, f.p.hand[h]) <= f.p.mana and #targetsFor(h) > 0) or (reactPlayable(f.p.hand[h], h) and true or false)
    end
    require("ui.cursor").hand(app, {drag = view.drag ~= nil, sel = view.sel ~= nil, aim = aim, hover = h ~= nil, can = can})
end

-- los halos de selección del combate se dibujan en pixel art (ui/cardview.lua: V.pixelHalo)
function S.draw(a)
    V.pixelHalo = true
    I.begin(app, view and (view.drag ~= nil or view.sel ~= nil))   -- micro-movimiento (ui/idle.lua); quieto al arrastrar o elegir objetivo
    local ok, err = xpcall(drawCombatBody, debug.traceback, a)
    I.finish()
    V.pixelHalo = false
    pcall(cursorHints)
    if not ok then error(err, 0) end
end

function S.pause()
    if view.practice then
        -- partida de prueba: seguir o salir (sin mapa, guardado ni rendición)
        app.modal = {
            outside = function() app.modal = nil end,
            draw = function()
                VW.dim(app, .75)
                local x0, w = T.W/2 - 200, 400
                VW.begin(app, x0, 200, w, 250)
                T.text("Partida de prueba", x0, 224, "display", 32, T.gold, w, "center")
                T.text("No cuenta para nada: sal cuando quieras.", x0, 270, "ui", 16, T.muted, w, "center")
                local bx, bw = T.W/2 - 150, 300
                VW.button(app, "pz_go", "Continuar", bx, 306, bw, 50, function() app.modal = nil end, {style="gold"})
                VW.button(app, "pz_quit", "Salir de la prueba", bx, 370, bw, 46, function()
                    app.modal = nil
                    view.practice.finish(nil)
                end, {style="danger", size=16})
            end,
        }
        return
    end
    app.modal = {
        outside = function() app.modal = nil end,
        draw = function()
            VW.dim(app, .75)
            local x0, w = T.W/2 - 200, 400
            VW.begin(app, x0, 150, w, 420)
            T.text("Pausa", x0, 176, "display", 36, T.gold, w, "center")
            local bx, bw = T.W/2 - 150, 300
            VW.button(app, "pz_go", "Continuar", bx, 240, bw, 50, function() app.modal = nil end, {style="gold"})
            VW.button(app, "pz_help", "Cómo se juega", bx, 300, 145, 48, function() app.modal = nil; app:go("help", {back="combat"}) end, {size=15})
            VW.button(app, "pz_opts", "Opciones", bx + 155, 300, 145, 48, function() app.modal = nil; app:go("options", {back="combat"}) end, {size=15, icon="gear"})
            VW.button(app, "pz_map", "Ver el mapa", bx, 358, 145, 48, function() app.modal = nil; app:go("map", {peek=true, back="combat"}) end, {size=15})
            VW.button(app, "pz_save", "Guardar y salir", bx + 155, 358, 145, 48, function() app.modal = nil; app:save(); app:go("menu") end, {size=15})
            U.seedChip(app, T.W / 2, 424, app.data.run, "pz_seed", "center")
            VW.button(app, "pz_quit", "Rendirse", bx, 490, bw, 46, function()
                app.modal = nil
                f.p.hp = 0
                f.outcome = "lose"
                view.outcomeAt = app.t - 1
            end, {style="danger", size=16})
        end,
    }
end

function S.mousepressed(a, x, y, b)
    -- en línea: clic derecho en un retrato abre la ficha de perfil de ese jugador (sus cosméticos) sin salir de la partida;
    -- el clic izquierdo queda para las cartas que lo tienen como objetivo
    if b == 2 and D and D.profile and not view.drag and not view.sel then
        for _, side in ipairs({"e", "p"}) do
            local h = HERO[side]
            local dx, dy = x - h.x, y - h.y
            if dx * dx + dy * dy < (h.r + 14) ^ 2 then D.profile(side); return true end
        end
    end
    if b == 2 then view.sel = nil; view.drag = nil; view.press = nil; view.swapSel = {}; return true end
    if b ~= 1 then return false end
    if f.outcome then return false end
    -- objetivo para carta seleccionada
    if view.sel and (not busy() or view.reacting) then
        local t = targetAt(view.sel, x, y)
        if t then
            playCard(view.sel, (not t.none) and t or nil)
            return true
        end
    end
    -- doble clic sobre la carta que jugaste este turno: vuelve a la mano
    if view.undo and not view.drag and not busy() then
        local un, hit = view.undo, false
        if un.kind == "artifact" then
            for i, uid in ipairs(view.undoArts or {}) do
                if uid == un.uid and T.inside(152 + (i - 1) * 40 - 20, 498, 40, 40, x, y) then hit = true end
            end
        elseif un.lane then
            local rx, ry, rw, rh = slotRect("p", un.lane)
            hit = T.inside(rx, ry, rw, rh, x, y)
        end
        if hit then
            local lc = view.lastUndoClick
            if lc and lc.uid == un.uid and app.t - lc.t < .45 then
                view.lastUndoClick = nil
                doUndo(un.uid)
            else
                view.lastUndoClick = {uid=un.uid, t=app.t}
            end
            return true
        end
    end
    -- fijar la criatura bajo el ratón en el panel izquierdo (solo si el clic no tiene otro uso: sin carta elegida ni en la mano)
    if not view.sel and not view.drag and not app.modal and not handIndexAt(x, y) then
        local hit
        for _, side in ipairs({"e", "p"}) do
            for l = 1, F.LANES do
                local u = f[side].lanes[l]
                if u then
                    local rx, ry, rw, rh = slotRect(side, l)
                    if T.inside(rx, ry, rw, rh, x, y) then hit = {uid = u.uid, side = side, lane = l} end
                end
            end
        end
        if hit then
            view.pin = hit
            app:play("tap")
            return true
        elseif view.pin then
            local onBtn = false
            for i = #app.hits, 1, -1 do
                local h = app.hits[i]
                if T.inside(h.x, h.y, h.w, h.h, x, y) then onBtn = true; break end
            end
            if not onBtn then view.pin = nil end
        end
    end
    if canInteract() then
        local hi = handIndexAt(x, y)
        if hi and view.reacting and not F.isInstant(f.p.hand[hi]) then
            message("En el turno rival solo puedes lanzar instantáneos.")
            return true
        end
        if hi then
            view.press = {hi=hi, x=x, y=y}
            return true
        end
    end
    if view.sel then
        -- clic fuera: si no es un botón, deselecciona
        for i = #app.hits, 1, -1 do
            local h = app.hits[i]
            if T.inside(h.x, h.y, h.w, h.h, x, y) then return false end
        end
        view.sel = nil
        return true
    end
    return false
end

function S.mousereleased(a, x, y, b)
    if b ~= 1 then return end
    if view.drag then
        local hi = view.drag.hi
        view.drag = nil
        view.press = nil
        local t = targetAt(hi, x, y)
        if t then playCard(hi, (not t.none) and t or nil)
        elseif y < 520 then
            local ok, why = F.canPlay(f, f.p, hi, nil)
            if not ok then message(why) else message("Suéltala sobre un objetivo válido (resaltado en dorado).") end
        end
        return
    end
    if view.press then
        local hi = view.press.hi
        view.press = nil
        if view.sel == hi then
            -- segundo clic: si no necesita objetivo, se lanza
            local inst = f.p.hand[hi]
            if inst and not F.needsTarget(f, f.p, hi) and C.byId[inst.id].type ~= "unit" then playCard(hi, nil)
            else view.sel = nil end
        else
            view.sel = hi
            local ok, why = F.canPlay(f, f.p, hi, nil)
            if not ok then message(why) end
        end
    end
end

function S.mousemoved() end
-- Cartelito «Doble clic: devolver a la mano» (también lo usan el cooperativo y todos contra todos)
function S.undoChip(cx, cy, a)
    local text = "Doble clic: devolver a la mano"
    local w = T.width(text, "ui", 13) + 22
    local x = math.floor(cx - w / 2)
    T.rrect(x + 2, cy + 3, w, 22, 6, {0,0,0}, .45 * (a or 1))
    T.rrect(x, cy, w, 22, 6, {.05,.07,.12}, .94 * (a or 1))
    T.rrect(x + .5, cy + .5, w - 1, 21, 6, T.blue, .8 * (a or 1), "line")
    T.text(text, x, cy + 3, "ui", 13, {.75,.9,1}, w, "center", a)
end
S._undo = function(uid) doUndo(uid) end
-- Zonas de la pantalla de duelo (para que los tutoriales las señalen)
S.RECTS = {hand = {x=262, y=520, w=640, h=200}, row = {x=262, y=306, w=640, h=200}, table = {x=262, y=306, w=640, h=414},
    panel = PANEL, endTurn = {x=946, y=222, w=280, h=72}, mana = {x=132, y=616, w=140, h=54}, foe = {x=530, y=8, w=104, h=100}}
S._play = function(hi, t) return playCard(hi, t) end
S._run = function(fn) runAction(fn) end
S._busy = function() return busy() end
S._view = function() return view end

function S.keypressed(a, key)
    if key == "escape" then
        if view.sel or view.drag then view.sel = nil; view.drag = nil
        elseif D or not busy() then openMenu() end
        return true
    end
    if f.outcome then
        if not D and (key == "return" or key == "space") and not busy() and view.outcomeAt and view.tapReady then finishFight() end
        return true
    end
    if key == "space" and f.active == "p" and not busy() then
        doEndTurn()
        return true
    end
    local n = tonumber(key)
    if n and n >= 1 and n <= 5 and f.active == "p" and not busy() and not f.p.poker.used and f.p.poker.swapsLeft > 0 then
        view.swapSel[n] = not view.swapSel[n] or nil
        return true
    end
    if key == "return" and f.active == "p" and not busy() and not f.p.poker.used then
        doPokerPlay()
        return true
    end
    return false
end

-- Arrastre: se activa al mover con el botón pulsado.
local baseUpdate = S.update
function S.update(a, dt)
    if view.practice and view.practice.update then view.practice.update(app, f, view, busy()) end
    if view.press and not view.drag and love.mouse.isDown(1) then
        local dx, dy = app.mx - view.press.x, app.my - view.press.y
        if dx*dx + dy*dy > 64 then
            view.drag = {hi=view.press.hi}
            view.sel = nil
        end
    end
    -- el Jester, al pasarle el ratón, dice de vez en cuando su frase (la decide ui/cardview.lua; aquí solo se pinta)
    local hv = V.blackHovered
    if hv then
        V.blackHovered = nil
        local cd = C.byId[hv.id]
        if cd and cd.black and love.timer.getTime() - hv.t < .5 and app.t - (view.hoverSayT or -9) > 8 then
            view.hoverSayT = app.t
            -- tsundere: se hace el ofendido aunque le encanta que le miren
            local LINES = {"¿Q-qué miras?", "¿Q-qué miras? ¡Hmph!", "¡N-no me mires tanto!", "¿Qué? ¡No es que me guste que me mires!"}
            X.float(view.fx, math.max(220, math.min(900, hv.x)), math.max(70, hv.y - 110), LINES[love.math.random(#LINES)], {1, .55, .8}, 20, {font="display", life=2.2, rise=30})
        end
    end
    baseUpdate(a, dt)
end

-- Reloj de batalla: con velocidad distinta de x1, update/draw/ratón/teclas de este escenario corren con app.t y app.dt
-- escalados (view.clk). Todo lo que se anima por app.t, app.dt, dt o E.wait va a la vez; al salir se restauran los reales.
-- Mientras la velocidad sea x1 y nunca se haya cambiado, se llama directo (idéntico al comportamiento anterior).
local function clocked(name, isUpdate)
    local fn = S[name]
    S[name] = function(a, ...)
        if not view then return fn(a, ...) end
        local m = battleMult()
        if m == 1 and not view.clk then return fn(a, ...) end
        local rt, rdt = app.t, app.dt
        view.clk = view.clk or rt
        local args = {...}
        if isUpdate then
            view.cdt = (args[1] or rdt or 0) * m
            view.clk = view.clk + view.cdt
            args[1] = view.cdt
        end
        local ct = view.clk
        app.t, app.dt = ct, view.cdt or rdt
        local pt, sdt = app.pulseTime, app.sudden and app.sudden.t
        -- (LuaJIT de LÖVE no tiene table.pack ni table.unpack: se usa unpack y select)
        local up = table.unpack or unpack
        local nargs = select("#", ...)
        local function pack(...) return {n = select("#", ...), ...} end
        local res = pack(pcall(fn, a, up(args, 1, nargs)))
        app.t, app.dt = rt, rdt
        if app.pulseTime ~= pt and app.pulseTime == ct then app.pulseTime = rt end
        if app.sudden and app.sudden.t ~= sdt and app.sudden.t == ct then app.sudden.t = rt end
        if not res[1] then error(res[2], 0) end
        return up(res, 2, res.n)
    end
end
clocked("update", true)
clocked("draw")
clocked("mousepressed")
clocked("mousereleased")
clocked("keypressed")

return S
