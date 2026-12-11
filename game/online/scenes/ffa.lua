-- Partida «todos contra todos» (3-8 jugadores). El servidor manda; esta escena solo pinta la vista y envía acciones.
--
--   app:go("ffa", {match_id = "...", room_id = "...", members = {...}, back = "menu"})
--
-- Disposición (1280 x 720, todo reutiliza el aspecto del combate):
--   * Arriba, una ficha por rival (retrato, nombre, vida, mano y sus 4 carriles resumidos). Pulsa una para elegir A QUIÉN
--     apuntas (Tab y las flechas también); la elegida se ve con marco turquesa y su mesa sale en la parte de arriba.
--   * Centro: la mesa del rival elegido y la tuya, con los mismos carriles, cartas y objetivos que el duelo normal.
--   * Izquierda: el rival elegido (retrato = objetivo de hechizos al héroe), el aviso de guardia y el registro de la partida.
--   * Derecha: ronda, turno, plazo y bote; botón de turno y baza de póker.
--   * Abajo: tu retrato, maná, y tu mano.
-- Al caer un jugador su ficha se apaga con una animación; al terminar sale la clasificación con el reparto del bote.
local T = require("ui.theme")
local VW = require("ui.ventana")
local W = require("online.waitscreen")
local V = require("ui.cardview")
local Burn = require("ui.burn")
local SD = require("ui.suddendeath")
local I = require("ui.idle")
local Dg = require("ui.dragfx")
local X = require("ui.fx")
local B = require("ui.backdrop")
local U = require("ui.common")
local C = require("data.cards")
local P = require("data.poker")
local F = require("logic.fight")
local UI = require("online.ui")
local Api = require("online.api")
local Client = require("online.ffa_client")
local Lang = require("idioma")
local g = love.graphics
local VS = require("online.versus")
local S = {}

-- Geometría (la mesa y la mano son las del combate) ---------------------------------------------------
local LANE_X = {336, 500, 664, 828}
local ROW_Y = {e = 209, p = 399}
local UW = 132
local UH = UW * V.TH / V.TW
local TABLE = {x = 262, y = 106, w = 640, h = 400}
local HAND_W, HAND_Y = 128, 598   -- la mano entera dentro de los 720 px (antes 640: se cortaba por abajo en ventanas 16:9)
local PANEL = {x = 912, y = 318, w = 356, h = 394}
local HERO_P = {x = 66, y = 556, r = 40}
local FOE = {x = 24, y = 138, size = 64}          -- retrato del rival elegido (cuadrado con marco)
local STRIP = {x = 14, y = 8, w = 1196, h = 92, gap = 8, maxw = 166}
local BLUE = {.45, .90, 1.00}                       -- marco del objetivo elegido

local app, st

-- Presencia (lo que ven los amigos)
local PRESENCE = "En una partida todos contra todos"
pcall(function() require("online.presence").registerScene("ffa", "match", PRESENCE) end)

local function suitCol(s) return C.suits[s].color end
local function slotRect(side, lane)
    return LANE_X[lane] - UW / 2 - 4, ROW_Y[side] - UH / 2 - 4, UW + 8, UH + 8
end
local function ease(k) k = math.max(0, math.min(1, k)); return k * k * (3 - 2 * k) end
local function speed() return app.data.options.speed == "Rápida" and .55 or 1 end

-- Datos de la partida -----------------------------------------------------------------------------------
local function view() return st.client.view end
local function me() local v = view(); return v and v.you end
-- Acabados (foil con estilo, full art) de las cartas del jugador i: los que manda el servidor (view.players[i].cos). Tuyos: nil
-- (V.card usa tu perfil); de otro sin datos (servidor viejo): {} (nunca se le pintan TUS foils).
local function cosOf(i)
    if i == nil or i == me() then return nil end
    local v = view()
    local pl = v and v.players and v.players[i]
    return pl and type(pl.cos) == "table" and pl.cos or {}
end
local function sideOf(i) local v = view(); return v and v.sides[i] end
local function playerOf(i) local v = view(); return v and v.players[i] end
local function alive(i) local p = playerOf(i); return p and p.alive end
local function myTurn() local v = view(); return v and not v.over and me() and v.active == me() and alive(me()) end
local function busy() return st.acting or st.waitingAct end

local function member(i)
    local p = playerOf(i)
    return p and st.members[p.user_id] or nil
end
local function nameOf(i)
    local m = member(i)
    if m then
        local n = m.display_name
        if type(n) ~= "string" or n == "" then n = m.username end
        if type(n) == "string" and n ~= "" then return n, true end
    end
    return "Jugador " .. tostring(i), false
end
-- Los nombres de usuario nunca se traducen; el texto de respaldo («Jugador 3») sí.
local function drawName(i, x, y, kind, size, col, w, align, a)
    local n, real = nameOf(i)
    if real then UI.userText(UI.fit(n, kind, size, w or 9999), x, y, kind, size, col, w, align, a)
    else T.text(n, x, y, kind, size, col, w, align, a) end
end
local function fitName(i, kind, size, w)
    local n, real = nameOf(i)
    if real then return UI.fit(n, kind, size, w) end
    return n
end
local function nameWidth(i, kind, size)
    local n, real = nameOf(i)
    if real then return UI.userWidth(n, kind, size) end
    return T.width(n, kind, size)
end

-- Rivales en orden de turno empezando por el siguiente a mí
local function rivalOrder()
    local v = view()
    local out = {}
    if not v then return out end
    local order, m = v.order, me()
    local start = 1
    for k, i in ipairs(order) do if i == m then start = k end end
    for k = 1, #order do
        local i = order[(start + k - 1) % #order + 1]
        if i ~= m then out[#out + 1] = i end
    end
    return out
end
local function ringNext(i)
    local v = view()
    local order = v.order
    local at = 1
    for k, j in ipairs(order) do if j == i then at = k end end
    for k = 1, #order do
        local j = order[(at + k - 1) % #order + 1]
        if j ~= i and alive(j) then return j end
    end
end
local function aliveRivals()
    local out = {}
    for _, i in ipairs(rivalOrder()) do if alive(i) then out[#out + 1] = i end end
    return out
end
local function ringMode() local v = view(); return v and v.rules and v.rules.target == "ring" end

local function setAim(i, quiet)
    if not i or i == st.aim then return end
    st.aim = i
    st.aimT = app.t
    st.sel, st.drag, st.press = nil, nil, nil
    if not quiet then app:play("tap") end
end
local function fixAim()
    local v = view()
    if not v or not me() then return end
    local m = me()
    if alive(m) and ringMode() then
        local r = ringNext(m)
        if r and st.aim ~= r then setAim(r, true) end
        return
    end
    if st.aim and st.aim ~= m and alive(st.aim) then return end
    local pick
    local mp = playerOf(m)
    if mp and mp.focus and mp.focus ~= m and alive(mp.focus) then pick = mp.focus end
    if not pick and v.options and v.options.focus and alive(v.options.focus) then pick = v.options.focus end
    if not pick then pick = aliveRivals()[1] end
    if pick then setAim(pick, true) end
end

-- Fichas de rivales -----------------------------------------------------------------------------------
local function layoutTiles()
    local list = rivalOrder()
    local n = #list
    st.tiles = {}
    if n == 0 then return end
    local w = math.min(STRIP.maxw, math.floor((STRIP.w - (n - 1) * STRIP.gap) / n))
    local total = n * w + (n - 1) * STRIP.gap
    local x0 = STRIP.x + math.floor((STRIP.w - total) / 2)
    for k, i in ipairs(list) do
        st.tiles[i] = {x = x0 + (k - 1) * (w + STRIP.gap), y = STRIP.y, w = w, h = STRIP.h}
    end
end
local function tileCenter(i)
    local t = st.tiles and st.tiles[i]
    if not t then return 640, 56 end
    return t.x + t.w / 2, t.y + t.h / 2
end
-- ¿Se ve la mesa de este jugador ahora mismo? (la mía y la del rival elegido)
local function visible(i) return i == me() or i == st.aim end
local function rowOf(i) return i == me() and "p" or "e" end
local function lanePos(i, lane)
    if visible(i) then return LANE_X[lane], ROW_Y[rowOf(i)], true end
    local x, y = tileCenter(i)
    return x, y, false
end
local function heroPos(i)
    if i == me() then return HERO_P.x, HERO_P.y, true end
    if i == st.aim then return FOE.x + FOE.size / 2, FOE.y + FOE.size / 2, true end
    local x, y = tileCenter(i)
    return x, y, false
end

-- Retratos -----------------------------------------------------------------------------------------------
local function imageFromBytes(bytes)
    local ok, img = pcall(function()
        local fd = love.filesystem.newFileData(bytes, "avatar.png")
        local id = love.image.newImageData(fd)
        local im = g.newImage(id)
        im:setFilter("nearest", "nearest")
        return im
    end)
    return ok and img or nil
end
local function loadAvatars()
    for uid, m in pairs(st.members) do
        if uid ~= require("online.auth").userId() and type(m.avatar_path) == "string" and m.avatar_path ~= "" and st.avatars[uid] == nil then
            st.avatars[uid] = false
            Api.avatar_download(m.avatar_path, function(ok, bytes)
                if ok and bytes then st.avatars[uid] = imageFromBytes(bytes) or false end
            end)
        end
    end
end
-- Cuadrado con marco de píxeles; para mí, mi foto o el retrato por defecto del juego.
local function avatarBox(i, x, y, size, a, border, gray)
    a = a or 1
    local p = playerOf(i)
    local img
    if i == me() then
        if V.hasProfile() then img = V.pixelated(V.PROFILE, 32) end
    elseif p and st.avatars[p.user_id] then
        img = st.avatars[p.user_id]
    end
    if not img then img = T.image("art/retratos/jugador.png") end
    border = border or T.goldDk
    T.rrect(x - 4, y - 4, size + 8, size + 8, 6, {.04, .02, .06}, a)
    T.rrect(x - 3, y - 3, size + 6, size + 6, 6, border, a)
    T.rrect(x - 1, y - 1, size + 2, size + 2, 4, {.04, .02, .06}, a)
    if img then T.drawCover(img, x, y, size, size, a) else T.rrect(x, y, size, size, 3, T.panel2 or {.15, .1, .2}, a) end
    if gray and gray > 0 then T.rrect(x, y, size, size, 3, {.03, .02, .04}, .72 * gray * a) end
    -- su marco de perfil equipado (el tuyo, el de la Tienda)
    if size >= 28 then
        local frame = V.cosImage("frame", i ~= me() and (p or false) or nil)
        if frame then
            local full = size / V.frameInner(frame)
            local fw, fh = frame:getDimensions()
            T.color({1, 1, 1}, a)
            g.draw(frame, x + size / 2, y + size / 2, 0, full / fw, full / fh, fw / 2, fh / 2)
        end
    end
end

-- Mensajes --------------------------------------------------------------------------------------------------
local function message(text, col)
    st.msg = {text = text, t = app.t, col = col}
    app:play("error")
end
local ERR = {
    not_your_turn = "No es tu turno.",
    invalid_foe = "Ese rival ya no está en la partida.",
    stale_action = "La mesa ha cambiado: inténtalo otra vez.",
    version_mismatch = "La mesa ha cambiado: inténtalo otra vez.",
    invalid_card = "Esa carta ya no está en tu mano.",
    eliminated = "Ya estás eliminado.",
    match_over = "La partida ha terminado.",
    match_finished = "La partida ha terminado.",
    network = "Sin conexión con el servidor.",
    unavailable = "Sin conexión con el servidor.",
    no_session = "Tu sesión ha caducado: vuelve a iniciar sesión.",
    busy = "Un momento...",
}
local function errText(code, msg)
    code = tostring(code or "")
    if code:sub(1, 8) == "illegal:" then return code:sub(9) end
    return ERR[code] or msg or "El servidor no ha aceptado esa acción."
end

-- Registro de la partida (columna izquierda) ----------------------------------------------------------
local function feed(text, col, who)
    local list = st.feed
    list[#list + 1] = {text = text, col = col or T.paper, t = app.t, who = who}
    while #list > 6 do table.remove(list, 1) end
end

-- Acciones -----------------------------------------------------------------------------------------------
local function send(action, onOk)
    if busy() or not myTurn() then return false end
    action.foe = st.aim
    st.acting = true
    st.client:send(action, function(ok, code, msg)
        st.acting = false
        if ok then
            if onOk then onOk() end
        else
            st.hidden = {}
            st.flights = {}
            message(errText(code, msg))
            if code == "version_mismatch" or code == "stale_action" then st.sel = nil end
        end
    end)
    return true
end

local function optHand(hi)
    local v = view()
    local o = v and v.options
    if not o then return nil end
    for _, e in ipairs(o.hand or {}) do if e.index == hi then return e end end
end
local function targetsFor(hi)
    local e = optHand(hi)
    if not e then return {} end
    if e.by_foe then
        for _, b in ipairs(e.by_foe) do if b.foe == st.aim then return b.targets or {} end end
        return {}
    end
    return e.targets or {}
end
local function canAffordHand(hi)
    local e = optHand(hi)
    local s = sideOf(me())
    return e and s and e.cost <= s.mana
end
local function hand() local s = sideOf(me()); return s and s.hand or {} end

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

local function targetPoint(t)
    if t and t.hero then local x, y = heroPos(t.hero == "p" and me() or st.aim); return x, y end
    if t and t.side and t.lane then return LANE_X[t.lane], ROW_Y[t.side] end
    if t and t.lane then return LANE_X[t.lane], ROW_Y.p end
    return 577, 300
end

local function playCard(hi, t)
    local list = hand()
    local inst = list[hi]
    if not inst then return end
    if not myTurn() then message("No es tu turno."); return end
    local e = optHand(hi)
    if not e or e.cost > (sideOf(me()).mana or 0) then message("No tienes maná suficiente."); return end
    if t == nil and #targetsFor(hi) > 0 and not targetsFor(hi)[1].none then message("Elige un objetivo resaltado en dorado."); return end
    local v = st.vis["h" .. inst.uid]
    local tx, ty = targetPoint(t)
    local action = {type = "play", index = hi, uid = inst.uid, target = t}
    if send(action) then
        st.hidden[inst.uid] = true
        if v then st.flights[#st.flights + 1] = {inst = inst, x = v.x, y = v.y, s = v.s, tx = tx, ty = ty, t0 = app.t} end
        app:play("place")
        st.sel, st.drag, st.press = nil, nil, nil
    end
end

local function endTurn()
    if not myTurn() or busy() then return end
    st.sel = nil
    send({type = "end_turn"})
end

local function targetAt(hi, mx, my)
    for _, t in ipairs(targetsFor(hi)) do
        if t.none then
            if my < 506 and my > 106 and mx > 262 and mx < 902 then return t end
        elseif t.hero then
            local px, py = heroPos(t.hero == "p" and me() or st.aim)
            local half = (t.hero == "p" and HERO_P.r or FOE.size / 2) + 14
            if math.abs(mx - px) < half and math.abs(my - py) < half then return t end
        elseif t.side then
            local x, y, w, h = slotRect(t.side, t.lane)
            if T.inside(x, y, w, h, mx, my) then return t end
        elseif t.lane then
            local x, y, w, h = slotRect("p", t.lane)
            if T.inside(x, y, w, h, mx, my) then return t end
        elseif t.handUid then
            local lay = handLayout(#hand())
            for k, inst in ipairs(hand()) do
                if inst.uid == t.handUid and T.inside(lay[k].x - HAND_W / 2, lay[k].y - HAND_W * .7, HAND_W, HAND_W * 1.4, mx, my) then return t end
            end
        end
    end
end

local function handIndexAt(mx, my)
    local lay = handLayout(#hand())
    local found
    for i, inst in ipairs(hand()) do
        if not st.hidden[inst.uid] then
            local x, y, w = lay[i].x, lay[i].y, HAND_W
            if st.hoverHand == i then x, y, w = lay[i].x, 520, 216 end
            if T.inside(x - w / 2, y - w * .7, w, w * 1.4, mx, my) then found = i end
        end
    end
    return found
end

-- Efectos de los eventos -----------------------------------------------------------------------------
local function tileFlash(i, kind)
    st.tfx[i] = st.tfx[i] or {}
    st.tfx[i][kind] = app.t
end

-- Los textos flotantes sobre las fichas se mantienen dentro de la pantalla
local function clampX(x) return math.max(70, math.min(1210, x)) end
local function onEvent(ev)
    local kind, d = ev.kind, ev.data or {}
    local fx = st.fx
    local m = me()
    -- últimas cartas usadas (el servidor solo manda el contador): la última queda encima en la pila de usadas
    if kind == "play" and d.side == m and d.inst and C.byId[d.inst.id] and not d.inst.ghost then
        local c = C.byId[d.inst.id]
        if (c.type == "spell" and not c.once) or c.type == "equip" then
            st.usedTop = st.usedTop or {}
            st.usedTop[#st.usedTop + 1] = {id = d.inst.id, up = d.inst.up}
            if #st.usedTop > 2 then table.remove(st.usedTop, 1) end
        end
    elseif kind == "death" and d.side == m and d.unit and C.byId[d.unit.id] and C.byId[d.unit.id].token ~= true and not d.unit.ghost then
        st.usedTop = st.usedTop or {}
        st.usedTop[#st.usedTop + 1] = {id = d.unit.id, up = d.unit.up}
        if #st.usedTop > 2 then table.remove(st.usedTop, 1) end
    end
    if kind == "turn_info" then
        st.actor = d.player
        if d.player == m then
            st.lastGuardNote = nil
        end
    elseif kind == "round" then
        if d.sudden then
            -- cartel central + fondo rojo (ui/suddendeath.lua); el indicador fijo es el de la mesa (v.sudden)
            if not SD.active(st.sd) then
                st.sd = st.sd or SD.new()
                SD.on(st.sd, app, d.n or 2)
                X.flashScreen(fx, T.red, .16)
                app:play("error", .7)
            end
        else
            X.float(fx, TABLE.x + 110, TABLE.y + 26, "Ronda " .. tostring(d.round), T.muted, 22, {font = "display", life = 1.4, rise = 20})
        end
    elseif kind == "sudden" then
        st.sd = st.sd or SD.new()
        SD.on(st.sd, app, d.n)
        feed("Muerte súbita: -" .. tostring(d.n) .. " a todos", T.red)
        X.shake(fx, 5)
    elseif kind == "undo" then
        -- una carta jugada este turno vuelve a la mano de su dueño
        local x, y = lanePos(d.side, d.lane or 1)
        if d.kind == "artifact" or not d.lane then x, y = heroPos(d.side) end
        X.burst(fx, x, y, T.blue, 18, 170, .55, 5)
        X.float(fx, x, y - 40, "A la mano", T.blue, 22, {font = "ui"})
        if d.side ~= m and d.inst then feed(nameOf(d.side) .. " devuelve " .. (C.byId[d.inst.id] and C.byId[d.inst.id].name or "una carta") .. " a su mano", T.blue) end
        app:play("whoosh")
    elseif kind == "aim" then
        st.aimOf = st.aimOf or {}
        st.aimOf[d.player] = d.foe
        if d.foe == m and d.player ~= m then tileFlash(d.player, "aim") end
    elseif kind == "attack" then
        local x1, y1, vis1 = lanePos(d.side, d.lane)
        local tx, ty, vis2
        if d.to and d.to.hero then tx, ty, vis2 = heroPos(d.to.hero)
        elseif d.to and d.to.side then tx, ty, vis2 = lanePos(d.to.side, d.to.lane) end
        if vis1 then
            local u = sideOf(d.side) and sideOf(d.side).lanes[d.lane]
            local v = u and st.vis[u.uid]
            if v then
                tx, ty = tx or x1, ty or (d.side == m and 100 or 300)
                if not vis2 then ty = d.side == m and 40 or 600 end
                local dx, dy = tx - x1, ty - y1
                local len = math.max(1, math.sqrt(dx * dx + dy * dy))
                local reach = math.min(len - 60, 110)
                v.lunge = {t0 = app.t, dx = dx / len * reach, dy = dy / len * reach}
            end
        elseif d.to then
            -- ataque entre fichas que no se ven: un destello de una ficha a otra
            local a, b = tileCenter(d.side), (d.to.hero and tileCenter(d.to.hero)) or nil
            local ax, ay = tileCenter(d.side)
            local bx, by = tx or ax, ty or ay
            X.bolt(fx, ax, ay, bx, by, T.muted, .22 * speed())
        end
        app:play("hit", .95)
    elseif kind == "damage" then
        local x, y, vis = lanePos(d.side, d.lane)
        if vis then
            local v = d.unit and st.vis[d.unit.uid]
            if v then v.flash = 1 end
            X.float(fx, x, y - 10, "-" .. tostring(d.n), T.red, 36 + math.min(22, d.n * 3))
            X.burst(fx, x, y, {1, .55, .35}, 8 + d.n * 2, 200, .5, 5)
            X.shake(fx, 2 + d.n)
            app:play("hit", .9 + love.math.random() * .25)
        end
    elseif kind == "hero_damage" then
        local x, y, vis = heroPos(d.side)
        local big = d.n >= 5
        if (d.soak or 0) > 0 then X.float(fx, x + 36, y - 10, "-" .. tostring(d.soak), T.blue, 22, {font = "bold"}) end
        if d.n > 0 then
            X.float(fx, clampX(x), y, "-" .. tostring(d.n), T.red, vis and (40 + math.min(26, d.n * 3)) or 22, {rise = vis and 60 or 26})
            X.burst(fx, x, y, {1, .4, .3}, vis and 12 + d.n * 2 or 8, 220, .55, 5)
            tileFlash(d.side, "hit")
            if vis then
                X.shake(fx, 3 + d.n)
                st.heroFlash[d.side] = 1
            end
            if d.side == m then
                if big then X.flashScreen(fx, {1, .2, .15}, .15) end
                if st.actor and st.actor ~= m and not d.sudden then
                    st.hitBy = st.hitBy or {}
                    st.hitBy[st.actor] = (st.hitBy[st.actor] or 0) + d.n
                end
            elseif st.actor == m and not d.sudden then
                st.combo = st.combo or {hits = 0, dmg = 0}
                if app.t - (st.combo.t or 0) > 2.5 then st.combo = {hits = 0, dmg = 0} end
                st.combo.hits, st.combo.dmg, st.combo.t = st.combo.hits + 1, st.combo.dmg + d.n, app.t
                app:play("ding", 1 + math.min(8, st.combo.hits) * .09)
            end
            app:play(big and "bighit" or "hit")
        else
            app:play("shield")
        end
    elseif kind == "guard" then
        local x, y, vis = heroPos(d.player)
        X.float(fx, clampX(x), y - 30, "Guardia: -" .. tostring(d.n) .. (vis and " evitados" or ""), T.blue, vis and 18 or 15, {font = "display", life = 1.4, rise = vis and 60 or 24})
        X.ring(fx, x, y, 50, T.blue, .5)
        tileFlash(d.player, "guard")
        app:play("shield", 1.1)
    elseif kind == "heal" then
        local x, y, vis = heroPos(d.side)
        X.float(fx, clampX(x), y - 16, "+" .. tostring(d.n), T.green, vis and 34 or 20, {rise = vis and 60 or 26})
        X.burst(fx, x, y, T.green, vis and 14 or 6, 140, .7, 5)
        app:play("heal")
    elseif kind == "shield" then
        local x, y, vis = heroPos(d.side)
        X.float(fx, x, y - 16, "+" .. tostring(d.n), T.blue, vis and 28 or 20, {font = "ui"})
        X.ring(fx, x, y, 40, T.blue, .5)
    elseif kind == "mana" then
        if d.side == m then
            X.float(fx, 210, 650, "+" .. tostring(d.n), T.violet, 24, {font = "ui"})
            X.burst(fx, 210, 650, T.violet, 12, 120, .6, 5)
            app:play("mana")
        end
    elseif kind == "bolt" then
        local function at(r)
            if not r then return 577, 300 end
            if r.hero then return heroPos(r.hero) end
            if r.side and r.lane then local x, y = lanePos(r.side, r.lane); return x, y end
            if r.hand then
                if r.hand == m then return 577, 560 end
                return tileCenter(r.hand)
            end
            if r.poker then
                if r.poker == m then return PANEL.x + PANEL.w / 2, PANEL.y + 110 end
                return tileCenter(r.poker)
            end
            return 577, 300
        end
        local x1, y1 = at(d.from)
        local x2, y2 = at(d.to)
        X.bolt(fx, x1, y1, x2, y2, suitCol(d.suit or 1), .3 * speed(), d.big)
    elseif kind == "wave" then
        local y = ROW_Y.e
        if d.side == m then y = ROW_Y.p end
        if d.side == "all" then y = 300 end
        for l = 1, F.LANES do X.burst(fx, LANE_X[l], y, suitCol(d.suit or 1), 14, 200, .6, 6) end
        X.shake(fx, 5)
    elseif kind == "play" then
        if d.side and d.side ~= m and d.inst then
            local c = C.byId[d.inst.id]
            if c and (d.side == st.aim or (d.target and (d.target.hero == m or d.target.side == m))) then
                st.showcase = {inst = d.inst, t0 = app.t, dur = .8 * speed(), who = d.side, hold = c.type == "spell" or nil}
            end
        end
    elseif kind == "burn" then
        -- carta de un solo uso (o copia fugaz): se quema (el evento spell_done de después no la repite)
        if d.inst and (d.side == m or (st.showcase and st.showcase.inst.uid == d.inst.uid)) then
            st.burnedUid = d.inst.uid
            st.showcase = nil
            st.burns = st.burns or {}
            Burn.add(st.burns, d.inst, app.t, 1.3, cosOf(d.side))
            app:play("burn", .8)
        end
    elseif kind == "spell_done" then
        local inst = d.inst
        local c = inst and C.byId[inst.id]
        local seen = d.side == m or (st.showcase and inst and st.showcase.inst.uid == inst.uid)
        if inst and c and c.type == "spell" and seen and st.burnedUid ~= inst.uid then
            st.burns = st.burns or {}
            Burn.add(st.burns, inst, app.t, 1.0, cosOf(d.side))
            app:play("burn", .8)
        end
        if st.showcase and st.showcase.hold then st.showcase = nil end
    elseif kind == "poker_play" then
        local res = d.res
        if res then
            if d.side == m then
                for i = 1, math.min(5, res.order or 1) do app:play("ding", .8 + i * .12) end
                app:play("poker")
            else
                tileFlash(d.side, "poker")
                st.tfx[d.side].pokerName = res.name or ""
            end
        end
    elseif kind == "bad_hand" then
        app:play("shield")
    elseif kind == "idle_baza" then
        if d.side == m then
            X.banner(fx, "Baza sin usar", "El rival al que apuntabas gana +" .. tostring(d.n) .. " de potencia en su próxima baza", T.red, 1.0)
        end
    elseif kind == "timeout" then
        if d.player == m then
            X.banner(fx, "Tiempo agotado", "Pierdes el turno (" .. tostring(d.count) .. " de 3)", T.red, 1.3)
            app:play("error")
        else
            feed({"idle", d.player}, T.muted, d.player)
        end
    elseif kind == "bounty" then
        local x, y = heroPos(d.player)
        X.float(fx, clampX(x), y - 36, "Botín +" .. tostring(d.heal), T.gold, 18, {font = "display", life = 1.4, rise = 30})
        X.burst(fx, x, y, T.gold, 20, 200, .8, 5)
    elseif kind == "eliminated" then
        local i = d.player
        tileFlash(i, "die")
        local x, y = tileCenter(i)
        if i == st.aim then x, y = FOE.x + FOE.size / 2, FOE.y + FOE.size / 2 end
        if i == m then x, y = HERO_P.x, HERO_P.y end
        X.burst(fx, x, y, {1, .35, .3}, 50, 300, 1.0, 7)
        X.ring(fx, x, y, 90, T.red, .7)
        X.shake(fx, 8)
        app:play("death")
        local by = d.by
        if i == m then
            X.banner(fx, "Has caído", "Puesto " .. tostring(d.place), T.red, 1.8)
        else
            X.banner(fx, nameOf(i) .. " cae", nil, T.gold, 1.2)
        end
        if by and by ~= i then
            feed({"elim", i, by}, T.gold, i)
        else
            feed({"fall", i, d.reason}, T.muted, i)
        end
    elseif kind == "game_end" then
        st.endAt = app.t
        X.flashScreen(fx, T.gold, .25)
    end
end

local EVENT_WAIT = {attack = .2, bolt = .2, hero_damage = .12, damage = .08, eliminated = .7, round = .25, sudden = .5,
    play = .15, poker_play = .35, game_end = .4, turn_info = .05}

local function pumpEvents(dt)
    if st.evWait and st.evWait > 0 then st.evWait = st.evWait - dt end
    local n = #st.evq
    local guard = 0
    while n > 0 and (st.evWait or 0) <= 0 and guard < 80 do
        guard = guard + 1
        local ev = table.remove(st.evq, 1)
        n = n - 1
        local ok, err = pcall(onEvent, ev)
        if not ok then st.lastErr = tostring(err) end
        local w = (EVENT_WAIT[ev.kind] or 0) * speed()
        if n > 40 then w = w * .25 end
        if n > 140 then w = 0 end
        st.evWait = w
    end
end

-- Cambios de la vista (mesa, turnos, eliminaciones) ----------------------------------------------------
local function visOf(uid, x, y, s)
    local v = st.vis[uid]
    if not v then v = {x = x, y = y, s = s or 1, r = 0, flash = 0}; st.vis[uid] = v end
    return v
end

local function uidSet(side)
    local set = {}
    if side then for _, u in ipairs(side.laneList or {}) do set[u.uid] = u end end
    return set
end

local function onView(old, new)
    local m = new.you
    layoutTiles()
    -- mesas: criaturas nuevas y caídas
    for i = 1, new.n do
        local so, sn = old and old.sides[i], new.sides[i]
        local before, after = uidSet(so), uidSet(sn)
        if old then
            for uid, u in pairs(after) do
                if not before[uid] and visible(i) then
                    local x, y = LANE_X[u.lane], ROW_Y[rowOf(i)]
                    local v = visOf(uid, x, y - 40, 1.25)
                    v.landing = app.t
                    X.burst(st.fx, x, y + UH / 2 - 10, {.85, .75, .6}, 14, 150, .5, 4)
                    X.burst(st.fx, x, y, suitCol(C.byId[u.id].suit), 10, 110, .6, 5)
                    app:play("place", .9)
                end
            end
            for uid, u in pairs(before) do
                if not after[uid] then
                    local v = st.vis[uid]
                    if v and visible(i) then
                        st.ghosts[#st.ghosts + 1] = {unit = u, x = v.x, y = v.y, t0 = app.t, owner = i}
                        X.burst(st.fx, v.x, v.y, suitCol(C.byId[u.id].suit), 30, 260, .8, 6)
                        X.ring(st.fx, v.x, v.y, 100, suitCol(C.byId[u.id].suit), .45)
                        app:play("death", 1.1)
                    end
                    st.vis[uid] = nil
                end
            end
        end
        local po, pn = old and old.players[i], new.players[i]
        if pn and (not po or po.alive) and not pn.alive then
            st.dying[i] = app.t
            if i == m then st.myDeath = app.t end
        end
    end
    -- cambio de turno
    if not old or old.active ~= new.active then
        st.turnT = app.t
        if new.active == m and not new.over and alive(m) then
            X.banner(st.fx, "Tu turno", "Ronda " .. tostring(new.round), T.gold, .95 * speed() + .2)
            app:play("turn")
            st.swapSel = {}
            st.combo = nil
            st.pokerDeal = app.t
            st.hitBy = nil
        end
    end
    -- cartas de póker nuevas
    local sm = new.sides[m]
    local hs = ""
    if sm and sm.poker and sm.poker.hand then
        for _, c in ipairs(sm.poker.hand) do hs = hs .. tostring(c.r) .. ":" .. tostring(c.s) .. tostring(c.mod) .. "," end
    end
    if hs ~= st.pokerSig then
        if st.pokerSig ~= nil and hs ~= "" then st.pokerDeal = app.t end
        st.pokerSig = hs
    end
    -- la mano sustituye a las cartas ocultas por el vuelo de una carta jugada
    local uids = {}
    for _, inst in ipairs(sm and sm.hand or {}) do uids[inst.uid] = true end
    for uid in pairs(st.hidden) do if not uids[uid] then st.hidden[uid] = nil end end
    if new.over and not (old and old.over) then st.endAt = st.endAt or app.t end
    fixAim()
end

-- Entrada ------------------------------------------------------------------------------------------------
function S.enter(a, params)
    app = a
    params = params or {}
    st = {
        client = params.client or Client.new(params.match_id),
        back = params.back or "menu",
        room_id = params.room_id,
        members = {}, avatars = {},
        aim = nil, aimT = -10, sel = nil, drag = nil, press = nil, swapSel = {},
        vis = {}, ghosts = {}, flights = {}, hidden = {}, fx = X.new(a), tfx = {}, dying = {}, heroFlash = {},
        lag = {}, feed = {}, evq = {}, msg = nil, t0 = a.t, rev = -1, turnT = a.t, pokerDeal = a.t, pokerFlip = {},
        hoverHand = nil, tiles = {}, standT = nil, showStand = true, scrollY = 0,
    }
    for _, m in ipairs(params.members or {}) do
        if m.user_id then st.members[m.user_id] = m end
    end
    if params.room_id and not params.members then
        Api.room_state(params.room_id, function(ok, data)
            if ok and type(data) == "table" then
                local d = data[1] or data
                for _, m in ipairs(d.members or {}) do if m.user_id then st.members[m.user_id] = m end end
                loadAvatars()
            end
        end)
    else
        loadAvatars()
    end
    pcall(function() require("online.presence").set("match", PRESENCE, params.room_id) end)
    -- escena preparada con una vista ya cargada (pruebas)
    if params.view then
        st.client.view = Client.normalize(params.view)
        st.client.rev = 1
    end
end

-- Presentación «VS» (online/versus.lua) ------------------------------------------------------------------
-- Caja del retrato de cada jugador en la mesa: el tuyo abajo, el rival elegido en grande y el resto en su ficha de arriba.
local function portraitBox(i)
    if i == me() then return HERO_P.x - HERO_P.r, HERO_P.y - HERO_P.r, HERO_P.r * 2 end
    if i == st.aim then return FOE.x, FOE.y, FOE.size end
    local t = st.tiles and st.tiles[i]
    if t then return t.x + 9, t.y + 9, 40 end
    return nil
end
local function maybeVersus(v)
    if st.vsTried or not v or not me() then return end
    st.vsTried = true
    local key = st.client.match_id
    if VS.seen(key) or v.over or (tonumber(v.round) or 1) > 1 then return end
    local entries = {}
    for i = 1, v.n do
        local p = v.players[i]
        if p then
            local m = member(i) or {}
            local who = {}
            for k, val in pairs(m) do who[k] = val end
            who.user_id = p.user_id or who.user_id
            if not who.display_name and not who.username then who.display_name = nameOf(i) end
            entries[#entries + 1] = {who = who, me = i == me(), order = (i - me()) % v.n, side = i == me() and 1 or 2,
                target = function() return portraitBox(i) end}
        end
    end
    VS.begin(app, {key = key, mode = "ffa", label = "Todos contra todos", layout = "ring", cx = 582, cy = 300, entries = entries})
end

-- Actualización -----------------------------------------------------------------------------------------
function S.update(a, dt)
    if not st then return end
    st.client:update(dt)
    local c = st.client
    if c.rev ~= st.rev then
        local old = st.lastView
        st.rev = c.rev
        local new = c.view
        if new then
            if not old then
                for i = 1, new.n do st.lag[i] = new.sides[i].hp; st.heroFlash[i] = 0 end
                layoutTiles()
                st.pokerSig = nil
            end
            local ok, err = pcall(onView, old, new)
            if not ok then st.lastErr = tostring(err) end
            st.lastView = new
        end
    end
    for _, ev in ipairs(c:takeEvents()) do st.evq[#st.evq + 1] = ev end
    if st.lastView then maybeVersus(st.lastView) end
    VS.update(dt)
    if not VS.active() then pumpEvents(dt) end       -- mientras se presenta, los eventos esperan
    X.update(st.fx, dt)
    local v = view()
    if not v then return end
    -- vida con retardo (la barra baja despacio)
    for i = 1, v.n do
        local hp = v.sides[i].hp
        local lag = st.lag[i] or hp
        if lag < hp then lag = hp else lag = lag + (hp - lag) * math.min(1, dt * 2.2) end
        st.lag[i] = lag
        st.heroFlash[i] = math.max(0, (st.heroFlash[i] or 0) - dt * 3)
    end
    -- mano: sitio de cada carta
    st.hoverHand = nil
    if not st.drag and myTurn() and not busy() and not app.modal and not st.standOpen then st.hoverHand = handIndexAt(app.mx, app.my) end
    if st.press and not st.drag then
        local dx, dy = app.mx - st.press.x, app.my - st.press.y
        if dx * dx + dy * dy > 14 * 14 then st.drag = {hi = st.press.hi}; st.sel = st.press.hi end
        if not st.drag then st.hoverHand = st.press.hi end
    end
    local list = hand()
    local lay = handLayout(#list)
    for i, inst in ipairs(list) do
        local key = "h" .. inst.uid
        local hv = st.vis[key]
        if not hv then
            hv = {x = 60, y = 720, s = .2, r = 0, flash = 0, drawn = app.t}
            st.vis[key] = hv
            if st.lastView and app.t - st.t0 > 1 then app:play("draw") end
        end
        local tx, ty, ts, tr = lay[i].x, lay[i].y, 1, lay[i].r
        local dragging = st.drag and st.drag.hi == i
        if dragging then tx, ty, ts, tr = app.mx, app.my, 1, 0
        elseif st.hoverHand == i then tx, ty, ts, tr = lay[i].x, 520, 216 / HAND_W, 0
        elseif st.sel == i then ty, ts, tr = lay[i].y - 40, 1.08, 0 end
        if dragging then Dg.step(hv, tx, ty, dt, ts)
        else
            Dg.release(hv, dt)
            local k = math.min(1, dt * 14)
            hv.x, hv.y, hv.s, hv.r = hv.x + (tx - hv.x) * k, hv.y + (ty - hv.y) * k, hv.s + (ts - hv.s) * k, hv.r + (tr - hv.r) * k
        end
    end
    local live = {}
    for _, inst in ipairs(list) do live["h" .. inst.uid] = true end
    for key in pairs(st.vis) do
        if type(key) == "string" and not live[key] then st.vis[key] = nil end
    end
    -- criaturas visibles: hacia su carril
    for _, i in ipairs({me(), st.aim}) do
        local s = i and sideOf(i)
        if s then
            for _, u in ipairs(s.laneList or {}) do
                local x, y = LANE_X[u.lane], ROW_Y[rowOf(i)]
                local cv = visOf(u.uid, x, y, 1)
                local k = math.min(1, dt * 11)
                cv.x, cv.y, cv.s = cv.x + (x - cv.x) * k, cv.y + (y - cv.y) * k, cv.s + (1 - cv.s) * k
                cv.flash = math.max(0, (cv.flash or 0) - dt * 3)
            end
        end
    end
    for k = #st.ghosts, 1, -1 do if app.t - st.ghosts[k].t0 > .7 then table.remove(st.ghosts, k) end end
    for k = #st.flights, 1, -1 do if app.t - st.flights[k].t0 > .45 then table.remove(st.flights, k) end end
    if st.showcase and app.t - st.showcase.t0 > (st.showcase.hold and 8 or st.showcase.dur) then st.showcase = nil end
    -- avisos de tiempo
    local rem = c:remaining()
    if rem and myTurn() and rem <= 10 then
        local sec = math.ceil(rem)
        if st.lastSec ~= sec and sec > 0 and sec <= 5 then app:play("tap", 1.4 - sec * .05) end
        st.lastSec = sec
    end
    -- clasificación: unos instantes después de terminar, para que se vea el último golpe
    if v.over and st.endAt and not st.standT and app.t - st.endAt > 1.6 then
        -- primero la misma animación de final que el combate sin conexión (gran título, efectos y música); la clasificación entra después
        local won = v.result and v.result.winner == me()
        st.endfx = require("ui.endtitle").new(app, {win = won and true or false, fx = st.fx, dur = 2.6})
        st.standT = app.t + st.endfx.dur
        st.standOpen = true
        if won then X.confetti(st.fx, 140, T.X0, T.X1, T.Y0 - 20) end
    end
end

-- Dibujo --------------------------------------------------------------------------------------------------
local function drawSlot(side, lane, highlight)
    local x, y, w, h = slotRect(side, lane)
    local c = side == "p" and {.30, .55, .62} or {.62, .32, .34}
    T.rrect(x, y, w, h, 14, {.02, .015, .04}, .45)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 14, c, .28, "line")
    T.suitIcon(4, x + w / 2, y + h / 2, 14, c, .14)
    if highlight == true then Dg.slotMark(x, y, w, h, 14, T.gold, lane + (side == "p" and 0 or 5))
    elseif highlight == "dim" then Dg.slotDim(x, y, w, h, 14) end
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

-- «Side» a medida para el motor (F.attackOf necesita carriles por número y artefactos)
local function fightSide(s) return {lanes = s.lanes, artifacts = s.artifacts or {}} end

-- Deshacer: la carta que puedes devolver a la mano ahora ({uid, kind, lane} de la vista) o nil
local function undoInfo()
    local s = me() and sideOf(me())
    local un = s and s.undo
    if type(un) ~= "table" or not myTurn() or busy() then return nil end
    return un
end
-- temblor «puedes devolverla»: cada poco una sacudida corta (rotación) y una respiración de escala
local function undoItch(seed)
    local ph = (app.t * 1.6 + (seed or 0) * .37) % 1.6
    local itch = ph < .38 and math.sin(ph * 70) * (1 - ph / .38) or 0
    return itch, math.sin(app.t * 3.2)
end

local function drawUnit(i, u, glow, dimmed)
    local row = rowOf(i)
    local v = st.vis[u.uid] or {x = LANE_X[u.lane], y = ROW_Y[row], s = 1, r = 0, flash = 0}
    local ox, oy = lungeOffset(v)
    local land = v.landing and math.max(0, 1 - (app.t - v.landing) / .25) or 0
    local s = sideOf(i)
    local atk = F.attackOf({}, fightSide(s), u.lane)
    local att = {}
    for _, b in ipairs(u.backups or (u.backup and {u.backup} or {})) do att[#att + 1] = {id = b.id, up = b.up} end   -- todos los Refuerzos
    for _, id in ipairs(u.equips or {}) do att[#att + 1] = {id = id} end
    local cw = UW * v.s * .9
    for k = #att, 1, -1 do
        V.card(att[k].id, att[k].up, v.x + ox + 10 * k, v.y + oy - 8 * k, cw, {dim = true, cos = cosOf(i)})
    end
    local ib, ir = 0, 0
    local mine = i == me()
    local un = mine and undoInfo()
    local usc = 0
    if un and un.lane == u.lane and un.kind ~= "artifact" then
        local itch, br = undoItch(u.uid)
        ir = ir + itch * .035
        usc = br * .012
        V.sparkles(v.x, v.y, UH * V.CW / V.CH, UH, 0, T.blue, .9, u.lane)
    end
    local sx, sy, sw, sh = slotRect(row, u.lane)
    local hov = not st.drag and not st.hoverHand and not app.modal and T.inside(sx, sy, sw, sh, app.mx, app.my)
    V.unit(u, atk, v.x + ox, v.y + oy + ib, UW * v.s * (1 + usc), {rot = ir, flash = v.flash, glow = glow,
        glowPulse = math.sin(app.t * 6) * .3 + .7, showSick = mine, squash = Dg.squash(land), dim = dimmed or nil, prio = true,
        hover = hov, key = u.uid or (i .. ":" .. u.lane),
        cos = cosOf(i), foil = (mine and V.variant(u.id)) or nil})
    if u.enamored and V.enamoredFx then   -- Enamorada (frente al Jester): capa rosa y corazones
        local uw = UW * v.s
        V.enamoredFx(v.x + ox, v.y + oy + ib, uw, uw * V.CH / V.CW, ir, 1, (u.uid or u.lane) * .37)
    end
end

-- Una ficha de rival ---------------------------------------------------------------------------------------
local function drawTile(i)
    local t = st.tiles[i]
    local v = view()
    local p, s = v.players[i], v.sides[i]
    local m = me()
    local isAim = i == st.aim
    local active = v.active == i and not v.over
    local dead = not p.alive
    local over = T.inside(t.x, t.y, t.w, t.h, app.mx, app.my) and not app.modal and not st.standOpen
    st.tileHover = over and i or st.tileHover
    local fxs = st.tfx[i] or {}
    local hit = fxs.hit and math.max(0, 1 - (app.t - fxs.hit) / .4) or 0
    local die = st.dying[i] and (app.t - st.dying[i]) or nil
    local lift = (active and 3 or 0) + (over and not dead and 2 or 0)
    local x, y, w, h = t.x, t.y - lift, t.w, t.h
    if hit > 0 and app.data.options.motion then x = x + math.sin(app.t * 70) * hit * 3 end
    if die and die < .5 and app.data.options.motion then x = x + math.sin(app.t * 60) * (1 - die / .5) * 5 end
    local a = dead and (die and die < 1 and 1 - ease(die) * .45 or .55) or 1
    local old = T.gAlpha
    T.gAlpha = old * a
    -- marco
    local border = T.line
    if dead then border = {.25, .2, .3}
    elseif isAim then border = BLUE
    elseif active then border = T.gold end
    T.rrect(x - (isAim and 3 or 2), y - (isAim and 3 or 2), w + (isAim and 6 or 4), h + (isAim and 6 or 4), 10, border, dead and .6 or 1)
    T.rrect(x, y, w, h, 8, active and {.12, .09, .06} or {.07, .05, .10}, .98)
    if hit > 0 then T.rrect(x, y, w, h, 8, {1, .25, .2}, hit * .35) end
    T.color({1, 1, 1}, .05); g.rectangle("fill", x + 6, y + 3, w - 12, 2)
    -- retrato, con la insignia de escudo
    avatarBox(i, x + 9, y + 9, 40, 1, isAim and BLUE or (active and T.gold or T.goldDk), dead and 1 or 0)
    if not dead and s.shield > 0 then
        T.rrect(x + 10, y + 34, 34, 14, 4, {.04, .03, .08}, .95)
        T.icon("shield", x + 17, y + 41, 6, {.35, .6, 1})
        T.text(tostring(s.shield), x + 25, y + 35, "num", 11, T.paper, 18)
    end
    -- nombre, vida
    local tx, tw = x + 58, w - 58 - 8
    if p.focus == m and not dead and alive(m) then tw = tw - 18 end
    drawName(i, tx, y + 6, "ui", 14, dead and T.faint or T.paper, tw)
    if p.focus == m and not dead and alive(m) then
        local pulse = app.data.options.motion and (.75 + .25 * math.sin(app.t * 5)) or 1
        T.icon("swords", x + w - 17, y + 15, 8, {1, .45, .4}, pulse)
    end
    if not dead then
        T.bar(tx, y + 28, w - 58 - 8, 10, s.hp, s.max, {.85, .25, .25}, st.lag[i])
        T.text(tostring(math.max(0, s.hp)) .. "/" .. tostring(s.max), tx, y + 39, "num", 12, T.paper, 60)
        local rx = x + w - 8
        local hc = tostring(s.handCount)
        local hw = T.width(hc, "num", 12)
        T.text(hc, rx - hw, y + 39, "num", 12, T.muted)
        T.icon("card", rx - hw - 9, y + 46, 6, T.muted)
        if p.kills > 0 then
            local kc = tostring(p.kills)
            local kw = T.width(kc, "num", 12)
            local kx = rx - hw - 20 - kw
            T.text(kc, kx, y + 39, "num", 12, T.gold)
            T.icon("skull", kx - 8, y + 46, 6, T.gold)
        end
    else
        T.icon("skull", tx + 10, y + 44, 12, T.red)
        T.text("Puesto " .. tostring(p.place or "?"), tx + 26, y + 36, "ui", 14, T.red, tw - 26)
    end
    -- carriles resumidos
    local cy = y + 55
    local cw = math.floor((w - 16 - 3 * 4) / 4)
    for l = 1, F.LANES do
        local cx = x + 8 + (l - 1) * (cw + 4)
        T.rrect(cx, cy, cw, 30, 5, {.02, .015, .04}, .8)
        T.rrect(cx + .5, cy + .5, cw - 1, 29, 5, T.line, .5, "line")
        local u = s.lanes and s.lanes[l]
        if u and not dead then
            local c = C.byId[u.id]
            V.art(u.id, cx + 1, cy + 1, cw - 2, 28, .3, .95)
            T.rrect(cx + 1, cy + 17, cw - 2, 12, 3, {0, 0, 0}, .55)
            local atk = F.attackOf({}, fightSide(s), l)
            T.text(tostring(atk), cx + 3, cy + 17, "num", 11, {1, .55, .5}, cw / 2 - 3)
            T.text(tostring(math.max(0, u.hp)), cx + cw / 2, cy + 17, "num", 11, {.55, 1, .55}, cw / 2 - 3, "right")
            if u.stun then
                -- aturdida: algo más oscura, cinta de peligro alrededor e icono
                T.rrect(cx + 1, cy + 1, cw - 2, 28, 4, {0, 0, 0}, .25)
                V.hazardTape(cx, cy, cw, 30, 4, 3, function(x0, y0, w0, h0) T.rrect(x0, y0, w0, h0, 5, {1, 1, 1}) end, V.animTime())
                V.stunIcon(cx + cw - 6, cy + 4, 14, V.animTime())
            end
            if u.aegis then T.rrect(cx + .5, cy + .5, cw - 1, 29, 5, T.gold, .9, "line") end
            if c and over then end
        end
    end
    -- jugada de póker de este rival: sustituye un momento a sus carriles resumidos
    if fxs.poker and not dead then
        local k = (app.t - fxs.poker) / 1.8
        if k < 1 then
            local pa = math.min(1, k * 8, (1 - k) * 5)
            T.rrect(x + 8, cy - 1, w - 16, 32, 6, {.10, .07, .04}, .96 * pa)
            T.rrect(x + 8.5, cy - .5, w - 17, 31, 6, T.gold, .8 * pa, "line")
            T.text(fxs.pokerName or "", x + 12, cy + 7, "ui", 14, T.gold, w - 24, "center", pa)
        end
    end
    -- «apagada» al caer
    if dead then
        T.rrect(x, y, w, h, 8, {.02, .01, .03}, .35)
        if die and die < .9 then
            local k = ease(die / .6)
            T.glow(x + w / 2, y + h / 2, w * .8, T.red, .4 * (1 - k))
            T.icon("skull", x + w / 2, y + h / 2, 12 + 26 * k * (1 - k) * 2 + 8, {1, .4, .35}, 1 - k * .5)
        end
    end
    -- «aim» destello al apuntarme
    if fxs.aim and not dead then
        local k = 1 - (app.t - fxs.aim) / .8
        if k > 0 then T.rrect(x - 3, y - 3, w + 6, h + 6, 10, T.red, k * .7, "line") end
    end
    if fxs.guard then
        local k = 1 - (app.t - fxs.guard) / .6
        if k > 0 then T.rrect(x - 3, y - 3, w + 6, h + 6, 10, T.blue, k * .8, "line") end
    end
    T.gAlpha = old
    -- ayuda emergente y pulsación
    if over then
        local lines = {}
        local pg = p
        local tip = tostring(math.max(0, s.hp)) .. "/" .. tostring(s.max)
        if dead then
            T.tooltip(app, fitName(i, "ui", 17, 260), "Eliminado en el puesto " .. tostring(p.place or "?") .. ". Bajas: " .. tostring(p.kills), {w = 290})
        else
            local body = "Vida " .. tip .. " · Escudo " .. tostring(s.shield) .. "\nManá " .. tostring(s.mana) .. "/" .. tostring(s.cap) ..
                " · Cartas en mano " .. tostring(s.handCount) .. "\nBajas " .. tostring(p.kills)
            if (pg.guard_cap or 0) > 0 and pg.guard_left < 100000 then
                body = body .. "\nGuardia: puede perder " .. tostring(pg.guard_left) .. " de vida más antes de su turno"
            end
            if p.focus == m then body = body .. "\nTe apunta en su turno." end
            body = body .. (ringMode() and "" or "\nPulsa para apuntarle.")
            T.tooltip(app, fitName(i, "ui", 17, 260), body, {w = 300, x = math.min(t.x, T.W - 316), y = t.y + t.h + 12})
        end
    end
    if not dead then
        T.hit(app, t.x, t.y, t.w, t.h, function()
            if st.standOpen or app.modal then return end
            if ringMode() then message("En esta partida solo atacas al siguiente jugador."); return end
            if i ~= m and alive(i) then setAim(i) end
        end)
    end
end

local function drawStrip()
    local v = view()
    st.tileHover = nil
    for _, i in ipairs(rivalOrder()) do if st.tiles[i] then drawTile(i) end end
end

-- Columna izquierda: rival elegido ------------------------------------------------------------------------
local function drawArtifacts(s, x0, y0, size, un)
    local function frame(cx, cy, sz, fill, border) return T.smoothBox(cx, cy, sz, fill, border) end
    for k = 1, F.ARTIFACTS do
        local x, y = x0 + (k - 1) * (size + 4), y0
        local ar = s.artifacts[k]
        if ar then
            local card = C.byId[ar.id]
            local undoable = un and un.kind == "artifact" and un.uid == ar.uid
            if undoable then
                local itch, br = undoItch(0)
                x = x + itch * 2.2
                V.sparkles(x, y, size, size, 0, T.blue, .9, k)
            end
            local ix, iy, is = frame(x, y, size, {.06, .04, .09}, C.rarities[card.rarity].color)
            V.artFull(ar.id, ix, iy, is, is, .4)
            if T.inside(x - size / 2, y - size / 2, size, size, app.mx, app.my) then
                local desc = C.describe(ar.id, ar.up)
                if undoable then desc = desc .. "\n\nDoble clic: devolver a la mano." end
                T.tooltip(app, card.name .. " · Artefacto", desc, {color = C.suits[card.suit].color, rich = true})
            end
        else
            frame(x, y, size, {.05, .04, .08}, {.22, .18, .28})
        end
    end
end

local function drawFoePanel()
    local v = view()
    local i = st.aim
    if not i or not v.sides[i] then return end
    local s, p = v.sides[i], v.players[i]
    local px, py, pw, ph = 14, 112, 242, 190
    local k = ease((app.t - st.aimT) / .25)
    local old = T.gAlpha
    T.gAlpha = old * (.35 + .65 * k)
    T.panel(px, py, pw, ph, {r = 10, fill = {.07, .06, .11}, border = BLUE})
    T.text("OBJETIVO", px + 12, py + 6, "ui", 11, BLUE)
    -- retrato = objetivo de hechizos al héroe
    local isTarget = false
    if st.sel or st.drag then
        for _, t in ipairs(targetsFor((st.drag and st.drag.hi) or st.sel)) do if t.hero == "e" then isTarget = true end end
    end
    if isTarget then
        V.sparkles(FOE.x + FOE.size / 2, FOE.y + FOE.size / 2, FOE.size, FOE.size, 0, T.gold, 1, i)
    end
    local fl = st.heroFlash[i] or 0
    local ox = fl > 0 and math.sin(app.t * 80) * fl * 4 or 0
    avatarBox(i, FOE.x + ox, FOE.y, FOE.size, 1, isTarget and T.gold or BLUE)
    if fl > 0 then T.rrect(FOE.x + ox, FOE.y, FOE.size, FOE.size, 3, {1, .3, .25}, fl * .5) end
    if s.shield > 0 then
        T.rrect(FOE.x + FOE.size - 26, FOE.y + FOE.size - 20, 30, 22, 6, {.04, .03, .08}, .95)
        T.icon("shield", FOE.x + FOE.size - 18, FOE.y + FOE.size - 9, 8, {.35, .6, 1})
        T.text(tostring(s.shield), FOE.x + FOE.size - 12, FOE.y + FOE.size - 20, "num", 13, T.paper, 14, "center")
    end
    local nx = FOE.x + FOE.size + 14
    drawName(i, nx, py + 28, "display", 20, T.paper, pw - (nx - px) - 12)
    -- su nombre abre su ficha con sus cosméticos (el retrato no: es el objetivo de los hechizos)
    if member(i) and not (st.sel or st.drag) then
        require("online.profileview").hit(app, member(i), nx - 2, py + 26, pw - (nx - px) - 10, 28, {tip = false})
    end
    T.bar(nx, py + 60, pw - (nx - px) - 14, 12, s.hp, s.max, {.85, .25, .25}, st.lag[i])
    T.waveText(tostring(math.max(0, s.hp)) .. " / " .. tostring(s.max), nx, py + 76, "num", 15, T.paper, nil, nil, nil, {seed = 2})
    -- maná, mano, mazo
    local ry = py + 98
    T.icon("mana", px + 20, ry + 10, 8, T.violet)
    T.waveText(tostring(s.mana) .. "/" .. tostring(s.cap), px + 32, ry, "num", 15, T.paper, nil, nil, nil, {seed = 3})
    T.icon("card", px + 94, ry + 10, 8, T.muted)
    T.waveText(tostring(s.handCount), px + 106, ry, "num", 15, T.muted, nil, nil, nil, {seed = 4})
    T.icon("deck", px + 152, ry + 10, 8, T.muted)
    T.waveText(tostring(s.deckCount), px + 164, ry, "num", 15, T.muted, nil, nil, nil, {seed = 5})
    -- guardia
    local gy = py + 124
    local capv, left = p.guard_cap or 0, p.guard_left or 0
    if left >= 100000 then
        T.icon("shield", px + 20, gy + 9, 8, T.muted)
        T.text("Sin guardia: es un duelo", px + 34, gy, "ui", 13, T.muted, pw - 46)
    elseif left <= 0 then
        T.icon("shield", px + 20, gy + 9, 8, {.35, .6, 1})
        T.text("Guardia: no se le puede dañar", px + 34, gy, "ui", 13, BLUE, pw - 46)
    else
        T.icon("shield", px + 20, gy + 9, 8, {.35, .6, 1})
        T.text("Guardia: aguanta " .. tostring(left) .. " más", px + 34, gy, "ui", 13, BLUE, pw - 46)
    end
    if T.inside(px, gy - 4, pw, 22, app.mx, app.my) then
        T.tooltip(app, "Guardia", "Entre dos turnos suyos, los rivales no pueden quitarle más de " .. tostring(capv) ..
            " de vida con golpes al héroe: lo que pasa de ahí se pierde. Así nadie cae por culpa de que todos le ataquen a la vez. " ..
            "Las criaturas sí se pueden matar sin límite.", {w = 320, x = 270, y = gy - 40})
    end
    -- artefactos
    drawArtifacts(s, px + 26, py + 162, 34)
    local rule = s.rule
    T.gAlpha = old
end

local function feedText(l)
    local d = l.text
    if type(d) == "string" then return d end
    return nil
end

local function drawFeed()
    local px, py, pw, ph = 14, 310, 242, 168     -- termina antes del marco del héroe (y = 488)
    T.panel(px, py, pw, ph, {r = 10, fill = {.06, .05, .09}})
    T.text("Registro", px + 12, py + 8, "ui", 11, T.muted)
    local y = py + 28
    local list = st.feed
    local n = #list
    local rows = math.min(n, 6)
    for k = n - rows + 1, n do
        local l = list[k]
        local age = app.t - l.t
        local a = math.max(.35, 1 - math.max(0, age - 14) / 10)
        local d = l.text
        local slide = (1 - ease(age / .25)) * 14
        if type(d) == "table" then
            if d[1] == "elim" then
                -- «A elimina a B»
                local x = px + 12 + slide
                T.icon("skull", x + 6, y + 9, 6, T.gold, a)
                local w1 = nameWidth(d[3], "ui", 13)
                drawName(d[3], x + 18, y, "ui", 13, T.paper, 78, nil, a)
                local nw = math.min(w1, 78)
                T.text("elimina a", x + 22 + nw, y, "ui", 13, T.muted, 60, nil, a)
                drawName(d[2], x + 22 + nw + T.width("elimina a", "ui", 13) + 4, y, "ui", 13, T.red, px + pw - 10 - (x + 22 + nw + T.width("elimina a", "ui", 13) + 4), nil, a)
            elseif d[1] == "idle" then
                local x = px + 12 + slide
                T.icon("swap", x + 6, y + 9, 6, T.muted, a)
                local w1 = math.min(nameWidth(d[2], "ui", 13), 100)
                drawName(d[2], x + 18, y, "ui", 13, T.paper, 100, nil, a)
                T.text("no jugó a tiempo", x + 22 + w1, y, "ui", 13, T.muted, px + pw - 10 - (x + 22 + w1), nil, a)
            else
                local x = px + 12 + slide
                T.icon("skull", x + 6, y + 9, 6, T.muted, a)
                local w1 = math.min(nameWidth(d[2], "ui", 13), 100)
                drawName(d[2], x + 18, y, "ui", 13, T.paper, 100, nil, a)
                local why = d[3] == "surrender" and "se rinde" or d[3] == "timeout" and "se desconecta" or "cae"
                T.text(why, x + 22 + w1, y, "ui", 13, T.muted, px + pw - 10 - (x + 22 + w1), nil, a)
            end
        else
            T.text(d, px + 12 + slide, y, "ui", 13, l.col, pw - 24, nil, a)
        end
        y = y + 22
    end
    if n == 0 then T.text("Aquí verás quién cae y quién te ataca.", px + 12, py + 30, "ui", 13, T.faint, pw - 24) end
end

-- Mi retrato y maná (abajo a la izquierda) ------------------------------------------------------------
local function drawMyHero()
    local v = view()
    local m = me()
    local s = v.sides[m]
    local fl = st.heroFlash[m] or 0
    local ox = fl > 0 and math.sin(app.t * 80) * fl * 5 or 0
    I.sway("heroP", HERO_P.x, HERO_P.y, 1.1, 8)   -- balanceo lento y sutil del retrato
    local ix, iy, is = V.playerPortrait(HERO_P.x + ox, HERO_P.y, HERO_P.r, nil, 1, app.data.options.portraitRes)
    if fl > 0 then T.color({1, .3, .25}, fl * .5); g.rectangle("fill", ix, iy, is, is) end
    g.pop()
    if s.shield > 0 then
        local P3, half = 3, HERO_P.r + 15
        local x0, y0 = math.floor((HERO_P.x - half) / P3) * P3, math.floor((HERO_P.y - half) / P3) * P3
        local sz = math.floor(half * 2 / P3) * P3
        T.color(T.blue, .45 + .15 * math.sin(app.t * 3))
        g.rectangle("fill", x0 + 2 * P3, y0, sz - 4 * P3, P3); g.rectangle("fill", x0 + 2 * P3, y0 + sz - P3, sz - 4 * P3, P3)
        g.rectangle("fill", x0, y0 + 2 * P3, P3, sz - 4 * P3); g.rectangle("fill", x0 + sz - P3, y0 + 2 * P3, P3, sz - 4 * P3)
        T.icon("shield", HERO_P.x + HERO_P.r * .8, HERO_P.y + HERO_P.r * .75, 16, {.25, .5, .85})
        T.shadowText(tostring(s.shield), HERO_P.x + HERO_P.r * .8 - 16, HERO_P.y + HERO_P.r * .75 - 11, "bold", 18, {1, 1, 1}, 32, "center")
    end
    local IX = 142
    T.rrect(IX - 10, 544, 138, 166, 10, {.04, .03, .06}, .78)
    T.text("Tú", IX, 550, "display", 22, T.paper)
    T.bar(IX, 580, 116, 12, s.hp, s.max, {.30, .80, .45}, st.lag[m])
    T.waveText(tostring(math.max(0, s.hp)) .. " / " .. tostring(s.max), IX, 594, "num", 16, T.paper, nil, nil, nil, {seed = 6})
    local total = math.max(s.cap, s.mana)
    T.icon("mana", IX + 7, 631, 8, T.violet)
    T.waveText("Maná " .. tostring(s.mana) .. "/" .. tostring(s.cap), IX + 20, 622, "ui", 15, T.violet, nil, nil, nil, {seed = 7})
    for i = 1, total do
        local col = (i - 1) % 5
        local row = math.floor((i - 1) / 5)
        local gx = IX + 10 + col * 22
        local gy = 652 + row * 22
        local full = i <= s.mana
        local extra = i > s.cap
        T.icon("mana", gx, gy, 9, full and (extra and T.violet or {.66,.50,.95}) or {.2, .2, .3}, full and 1 or .22)
    end
    -- mazo y usadas
    T.rrect(16, 614, 108, 96, 10, {.04, .03, .06}, .78)
    T.icon("deck", 36, 640, 12, T.muted)
    T.waveText(tostring(s.deckCount), 54, 628, "num", 18, T.paper, nil, nil, nil, {seed = 1})
    T.waveText("Mazo", 54, 652, "ui", 12, T.faint, nil, nil, nil, {seed = 9})
    -- usadas: las últimas cartas boca arriba (la última, encima)
    local ut = st.usedTop
    if (s.discardCount or 0) <= 0 then st.usedTop, ut = nil, nil end
    if ut and #ut > (s.discardCount or 0) then while #ut > s.discardCount do table.remove(ut, 1) end end
    if ut and #ut > 0 then
        if #ut >= 2 then V.card(ut[#ut - 1].id, ut[#ut - 1].up, 35, 681, 28, {shadow = false, rot = .05}) end
        V.card(ut[#ut].id, ut[#ut].up, 35, 679, 28, {shadow = false})
    else
        T.icon("card", 36, 680, 11, T.muted)
    end
    T.waveText(tostring(s.discardCount), 54, 668, "num", 18, T.paper, nil, nil, nil, {seed = 4})
    T.waveText("Usadas", 54, 692, "ui", 12, T.faint, nil, nil, nil, {seed = 11})
    if T.inside(HERO_P.x - HERO_P.r, HERO_P.y - HERO_P.r, HERO_P.r * 2, HERO_P.r * 2, app.mx, app.my) then
        T.tooltip(app, "Tu héroe", "Vida " .. tostring(math.max(0, s.hp)) .. "/" .. tostring(s.max) ..
            ". El escudo absorbe daño y se pierde al empezar tu siguiente turno.")
    end
    drawArtifacts(s, 166, 518, 32, undoInfo())
end

-- Panel de la partida (arriba a la derecha) ------------------------------------------------------------
local function fmtTime(sec)
    sec = math.max(0, math.ceil(sec))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function drawInfo()
    local v = view()
    local px, py, pw, ph = 912, 106, 356, 112
    T.panel(px, py, pw, ph, {r = 12, fill = {.07, .05, .10}, gold = true})
    T.waveText("Ronda " .. tostring(v.round), px + 18, py + 10, "display", 26, T.gold, nil, nil, nil, {seed = 8})
    local nalive = 0
    for _, p in ipairs(v.players) do if p.alive then nalive = nalive + 1 end end
    local alive_txt = tostring(nalive) .. " de " .. tostring(v.n) .. " en pie"
    local aw = T.width(alive_txt, "ui", 15)
    T.text(alive_txt, px + pw - 18 - aw, py + 17, "ui", 15, T.muted, aw + 4, "right")
    T.icon("swords", px + pw - 18 - aw - 16, py + 26, 9, T.muted)
    -- turno y plazo
    local m = me()
    local ty = py + 46
    if v.over then
        T.text("Partida terminada", px + 18, ty, "ui", 16, T.gold, pw - 36)
    elseif v.active == m then
        T.text("Es tu turno", px + 18, ty, "ui", 16, T.gold, pw - 100)
    else
        T.text("Turno de", px + 18, ty, "ui", 16, T.muted)
        local w0 = T.width("Turno de", "ui", 16)
        drawName(v.active, px + 18 + w0 + 6, ty, "ui", 16, T.paper, pw - 36 - w0 - 6 - 60)
    end
    local rem = st.client:remaining()
    if rem and not v.over then
        local total = (v.rules and v.rules.turn_seconds) or 90
        local f = math.max(0, math.min(1, rem / math.max(1, total)))
        local low = rem <= 10
        local col = low and T.red or (v.active == m and T.gold or {.55, .5, .65})
        local pul = (low and app.data.options.motion) and (.75 + .25 * math.sin(app.t * 8)) or 1
        T.text(fmtTime(rem), px + pw - 78, ty - 2, "num", 20, col, 60, "right", pul)
        T.bar(px + 18, py + 74, pw - 36, 8, rem, math.max(1, total), col)
    end
    -- bote y muerte súbita
    local by = py + 88
    local pot = ((v.rules and v.rules.bet) or 0) * v.n
    if pot > 0 then
        T.icon("coin", px + 28, by + 8, 8, T.gold)
        T.text(tostring(pot), px + 42, by - 2, "num", 16, T.gold, 80)
        if T.inside(px + 18, by - 4, 100, 22, app.mx, app.my) then
            T.tooltip(app, "Bote", "Entre todos habéis puesto " .. tostring(pot) .. " de oro. Se reparte por puesto y por bajas al terminar.", {w = 300, x = 560, y = py + ph + 8})
        end
    end
    local sd = v.sudden
    if sd then
        local txt
        local col = T.faint
        if sd.on then txt = "Muerte súbita: -" .. tostring(sd.dmg) .. " por ronda"; col = T.red
        else txt = "Muerte súbita en la ronda " .. tostring(sd.from) end
        if sd.on and app.data.options.motion then col = T.mix(T.red, {1, .7, .6}, math.sin(app.t * 5) * .5 + .5) end
        T.text(txt, px + 130, by - 1, "ui", 13, col, pw - 148, "right")
    end
end

-- Baza de póker (derecha) ------------------------------------------------------------------------------------
local function chips(split, x, y, size, center, w)
    local items = {}
    local names = {"daño", "escudo", "vida", "maná"}
    for s = 1, 4 do if (split[s] or 0) > 0 then items[#items + 1] = {s = s, n = split[s]} end end
    local widths, total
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
        pill(px - Q, py - Q, pw + 2 * Q, ph + 2 * Q, T.mix(col, {0, 0, 0}, .25), .9)
        pill(px, py, pw, ph, C.suits[it.s].dark, .95)
        T.color({1, 1, 1}, .12); g.rectangle("fill", px + rr, py + Q, pw - 2 * rr, Q)
        T.suitIcon(it.s, cx + size * .7, y + (size + 12) / 2, size * .45, col)
        T.text(short and tostring(it.n) or (it.n .. " " .. names[it.s]), cx + size * 1.25, y + 5, "bold", size, T.paper)
        cx = cx + widths[i]
    end
end

local function drawPokerPanel()
    local v = view()
    local s = v.sides[me()]
    local p = s.poker
    local px, py, pw, ph = PANEL.x, PANEL.y, PANEL.w, PANEL.h
    T.panel(px, py, pw, ph, {fill = {.07, .05, .10}, gold = true})
    T.text("Baza de póker", px + 16, py + 10, "display", 22, T.gold)
    local info = p.used and "Usada este turno" or ("Cambios: " .. tostring(p.swapsLeft))
    T.text(info, px + pw - 176, py + 16, "ui", 13, T.muted, 160, "right")
    local cards = p.hand or {}
    local res = (#cards > 0) and p.result or nil
    local scoring = {}
    if res and res.scoring then for _, i in ipairs(res.scoring) do scoring[i] = true end end
    local cw = 52                       -- cartas un poco más pequeñas y centradas (el panel sigue igual): no tocan el borde
    local ch = math.floor(cw * 92 / 58 + .5)
    local hh = ch / 2
    local step = (pw - 52) / 5
    local can = myTurn() and not busy()
    local o = v.options
    for i = 1, 5 do
        local c = cards[i]
        local x = px + 26 + (i - .5) * step
        local y = py + 100
        if c then
            local over = T.inside(x - cw / 2, y - hh, cw, ch, app.mx, app.my) and not st.drag and not st.standOpen
            local sel = st.swapSel[i]
            local deal = math.max(0, math.min(1, (app.t - st.pokerDeal - (i - 1) * .07) / .25))
            local flip = deal * 2 - 1
            local lift = (sel and 16 or 0) + (over and can and not p.used and 5 or 0)
            local glow = (scoring[i] and not sel) and T.gold or nil
            local dy, dr = 0, 0
            if not sel and not (over and can and not p.used) and flip > .6 then
                local by, br = I.dance(app, "pkd" .. i, 1.5, 1.5)
                local w = math.max(0, (flip - .6) / .4)
                dy, dr = by * w, br * w
            end
            V.poker(c, x, y - lift + dy, cw, {flip = flip, glow = glow and nil, dim = sel, rot = dr, gray = (not myTurn()) or nil})
            if scoring[i] and not sel and flip > 0 then T.rrect(x - 18, y + 50 - lift + dy, 36, 4, 2, T.gold, .9) end
            if sel then
                T.rrect(x - 30, y - lift - 12, 60, 22, 6, {.05, .03, .08}, .9)
                T.text("Cambiar", x - 30, y - lift - 9, "ui", 12, T.gold, 60, "center")
            end
            if over and c.mod and P.mods[c.mod] then
                local mm = P.mods[c.mod]
                T.tooltip(app, "Carta " .. mm.name, mm.text, {color = mm.color})
            end
            if can and o and o.poker and o.poker.canSwap then
                T.hit(app, x - cw / 2, y - hh - lift, cw, ch, function()
                    st.swapSel[i] = not st.swapSel[i] or nil
                    app:play("flip")
                end)
            end
        else
            T.rrect(x - cw / 2, y - hh, cw, ch, 8, {0, 0, 0}, .25)
            T.rrect(x - cw / 2 + .5, y - hh + .5, cw - 1, ch - 1, 8, T.line, .5, "line")
        end
    end
    local ry = py + 162
    if res and not p.used then
        local bad = (res.order or 0) <= 1
        T.text(res.name or "", px + 16, ry - 4, "display", 26, bad and T.red or T.paper, pw - 32, "center")
        local line = "Potencia " .. tostring(res.total) .. ((res.bonus or 0) > 0 and ("  (+" .. res.bonus .. ")") or (res.bonus or 0) < 0 and ("  (" .. res.bonus .. ")") or "")
        if (res.mult or 1) > 1.001 then
            local parts = {}
            for _, pt in ipairs(res.multParts or {}) do parts[#parts + 1] = pt[1] end
            line = line .. "   x" .. (string.format("%.2f", res.mult):gsub("0+$", ""):gsub("%.$", "")) .. " " .. table.concat(parts, "·")
        end
        local ls = 14
        while T.width(line, "ui", ls) > pw - 32 and ls > 10 do ls = ls - 1 end
        T.text(line, px + 16, ry + 26 + (14 - ls) / 2, "ui", ls, (res.mult or 1) > 1.001 and T.gold or T.muted, pw - 32, "center")
        if bad then
            T.text("¡Cuidado! Carta alta da 2 de escudo al rival", px + 16, ry + 44, "ui", 12, T.red, pw - 32, "center")
        elseif (p.streak or 0) > 0 then
            T.text("Racha de " .. tostring(p.streak) .. (p.streak == 1 and " baza" or " bazas"), px + 16, ry + 44, "ui", 12, T.gold, pw - 32, "center")
        end
        if res.split then chips(res.split, px + 10, ry + 60, 16, true, pw - 20) end
    elseif p.used then
        T.text("Vuelve a tener cartas en tu próximo turno.", px + 20, ry + 22, "ui", 15, T.muted, pw - 40, "center")
    end
    -- botones
    local nsel = 0
    for _ in pairs(st.swapSel) do nsel = nsel + 1 end
    local by = py + ph - 108
    local po = o and o.poker or {}
    T.button(app, "ffa_swap", nsel > 0 and ("Cambiar " .. nsel) or "Cambiar", px + 16, by, 104, 42,
        (can and po.canSwap and nsel > 0) and function()
            local idx = {}
            for i = 1, 5 do if st.swapSel[i] then idx[#idx + 1] = i end end
            st.swapSel = {}
            send({type = "poker_swap", idx = idx}, function() st.pokerDeal = app.t end)
        end or nil, {size = 15})
    if po.canRevert then
        T.button(app, "ffa_revert", "Volver", px + 126, by, 92, 42, can and function()
            send({type = "poker_revert"})
        end or nil, {style = "danger", size = 15})
        if T.inside(px + 126, by, 92, 42, app.mx, app.my) then
            T.tooltip(app, "Volver a la mano anterior", "Recuperas la mano de antes del cambio, pero tú y tu rival recuperáis " ..
                tostring(F.REVERT_HEAL) .. " de vida cada uno. Si te quedas con la nueva, tendrás un cambio extra el próximo turno.", {w = 300})
        end
    else
        T.button(app, "ffa_suggest", "Sugerir", px + 126, by, 92, 42,
            (can and po.canSwap) and function()
                st.swapSel = {}
                local ok, list = pcall(P.suggestSwap, cards, nil)
                if ok then for _, i in ipairs(list) do st.swapSel[i] = true end end
                if ok and #list == 0 then app:notify("Tu jugada ya es buena: úsala.") end
            end or nil, {style = "ghost", size = 15})
    end
    T.button(app, "ffa_play", "Usar baza", px + 224, by, 120, 42,
        (can and po.canPlay) and function()
            st.swapSel = {}
            send({type = "poker_play"})
        end or nil, {style = "gold", size = 16})
    -- leyenda
    local ly = py + ph - 50
    T.divider(px + 16, ly - 6, pw - 32, T.goldDk, .6)
    local names = {"Daño", "Escudo", "Vida", "Maná"}
    for k = 1, 4 do
        local x = px + 22 + (k - 1) * 84
        T.suitIcon(k, x + 8, ly + 18, 9, suitCol(k))
        T.text(names[k], x + 22, ly + 9, "ui", 14, T.paper)
    end
    if T.inside(px, py, pw, 60, app.mx, app.my) then
        T.tooltip(app, "Cómo funciona el póker", "Cada turno recibes 5 cartas. La jugada da la potencia, que se reparte por palos: " ..
            "llama = daño al rival que apuntes, gota = escudo, hoja = vida, luna = maná. Puedes marcar cartas y cambiarlas antes de usar la baza.", {w = 340})
    end
end

-- Si estoy eliminado: panel de espectador en el sitio de la baza
local function drawSpectatorPanel()
    local v = view()
    local px, py, pw, ph = PANEL.x, PANEL.y, PANEL.w, PANEL.h
    T.panel(px, py, pw, ph, {fill = {.07, .05, .10}, gold = true})
    local p = playerOf(me())
    T.icon("skull", px + pw / 2, py + 70, 26, T.red)
    T.text("Has caído", px + 16, py + 108, "display", 30, T.red, pw - 32, "center")
    T.text("Puesto " .. tostring(p and p.place or "?"), px + 16, py + 150, "display", 24, T.paper, pw - 32, "center")
    T.text("Sigues viendo la partida. Pulsa en un rival para mirar su mesa.", px + 24, py + 200, "body", 16, T.muted, pw - 48, "center")
    if p and p.kills > 0 then
        T.text("Bajas: " .. tostring(p.kills), px + 16, py + 262, "ui", 16, T.gold, pw - 32, "center")
    end
    T.button(app, "ffa_leave", "Salir de la partida", px + 40, py + ph - 76, pw - 80, 48, function() S.leave() end, {style = "danger", size = 17})
end

-- Mano ---------------------------------------------------------------------------------------------------------------
local function drawHand()
    local list = hand()
    local top = st.drag and st.drag.hi or st.hoverHand
    local turn = myTurn()
    for i, inst in ipairs(list) do
        if i ~= top and not st.hidden[inst.uid] then
            local v = st.vis["h" .. inst.uid]
            if v then
                local can = turn and canAffordHand(i) and (#targetsFor(i) > 0)
                local ready = can and not busy()
                local fl = v.drawn and math.min(1, (app.t - v.drawn) / .45) * 2 - 1 or 1
                local ix, iy, ir = 0, 0, 0
                do
                    st.idleRest = st.idleRest or {}
                    local tgt = (fl >= 1 and not st.drag) and 1 or 0
                    local kk = st.idleRest[inst.uid] or tgt
                    kk = kk + (tgt - kk) * math.min(1, (app.dt or .016) * 10)
                    st.idleRest[inst.uid] = kk
                    if kk > .002 then local a, b, c = I.off(tonumber(inst.uid) or 1, 2.2); ix, iy, ir = a * kk, b * kk, c * kk end
                end
                V.card(inst.id, inst.up, v.x + ix, v.y + iy, HAND_W * v.s, {rot = v.r + ir, flip = fl, hover = false, hkey = "hand" .. tostring(inst.uid), outline = ready and fl > 0 and {.45, .9, 1} or nil,
                    outlineAlpha = .65 + .35 * math.sin(app.t * 4), dim = turn and not can, gray = (not turn) or nil})   -- fuera de tu turno, en gris
            end
        end
    end
    -- carta jugada que vuela hacia su objetivo
    for _, fl in ipairs(st.flights) do
        local k = ease((app.t - fl.t0) / .35)
        local x, y = fl.x + (fl.tx - fl.x) * k, fl.y + (fl.ty - fl.y) * k
        V.card(fl.inst.id, fl.inst.up, x, y, HAND_W * (fl.s + (.8 - fl.s) * k), {alpha = 1 - k * .85})
    end
    return top
end

local function drawTopCard(top)
    local list = hand()
    if top and list[top] and not st.hidden[list[top].uid] then
        local inst = list[top]
        local v = st.vis["h" .. inst.uid]
        if v then
            local e = optHand(top)
            local can = e and e.cost <= (sideOf(me()).mana or 0)
            local sdx, sdy, sda = Dg.shadow(v)
            V.card(inst.id, inst.up, v.x, v.y, HAND_W * v.s, {rot = v.r, hover = (not st.drag and st.hoverHand == top) or false, hkey = "hand" .. tostring(inst.uid), glow = (st.drag and not can) and T.red or nil, shadowDX = sdx, shadowDY = sdy, shadowA = sda, gray = (not myTurn()) or nil})
            if not st.drag and st.hoverHand == top then
                V.keywordHelp(inst.id, v.x + HAND_W * v.s / 2 + 12, 400, 220, nil, 700)
            end
        end
    end
end

-- Clasificación final ---------------------------------------------------------------------------------------------
local function drawStandings()
    local v = view()
    local res = v.result
    if not res or not st.standOpen or not st.standT then return end
    if st.endfx then
        local E = require("ui.endtitle")
        if app.t < st.standT and E.active(app, st.endfx) then E.draw(app, st.endfx); return end
        if app.t < st.standT then st.standT = app.t end   -- saltada con un clic
        st.endfx = nil
    end
    local k = ease((app.t - st.standT) / .4)
    T.fill({.02, .01, .03}, .72 * k)
    local n = #res.ranking
    local rowH = n > 6 and 46 or 52
    local w = 740
    local h = 150 + n * rowH + 72
    local x0 = (T.W - w) / 2
    local y0 = math.max(16, (T.H - h) / 2) - (1 - k) * 24
    local old = T.gAlpha
    T.gAlpha = old * k
    T.panel(x0, y0, w, h, {gold = true, dark = .15})
    local won = res.winner == me()
    T.glow(T.W / 2, y0 + 50, 260, won and T.gold or T.red, .18)
    T.text("Clasificación", x0, y0 + 18, "display", 40, T.gold, w, "center")
    local sub
    if res.reason == "surrender" or res.reason == "timeout" then sub = "Último en pie por abandono"
    elseif res.reason == "limit" or res.reason == "sudden" then sub = "Decidido por la muerte súbita"
    else sub = "Ronda " .. tostring(res.rounds) end
    T.text(sub, x0, y0 + 66, "ui", 16, T.muted, w, "center")
    local pot = res.pot or 0
    if pot > 0 then
        T.icon("coin", x0 + w / 2 - 70, y0 + 100, 9, T.gold)
        T.text("Bote " .. tostring(pot), x0 + w / 2 - 56, y0 + 90, "num", 18, T.gold, 140)
    end
    -- cabeceras
    local hy = y0 + 118
    T.text("Puesto", x0 + 28, hy, "ui", 12, T.faint, 60)
    T.text("Bajas", x0 + w - 270, hy, "ui", 12, T.faint, 60, "center")
    T.text("Vida", x0 + w - 200, hy, "ui", 12, T.faint, 60, "center")
    if pot > 0 then T.text("Oro", x0 + w - 130, hy, "ui", 12, T.faint, 100, "right") end
    -- filas: se descubren desde el último puesto hasta el primero
    local ry = y0 + 138
    for pos = 1, n do
        local r = res.ranking[pos]
        local order = n - pos                       -- el primero es el último en aparecer
        local show = ease((app.t - st.standT - .45 - order * .22) / .3)
        local rx = x0 + 18 + (1 - show) * 40
        local yy = ry + (pos - 1) * rowH
        local mine = r.player == me()
        local a = old * k * show
        T.gAlpha = a
        T.rrect(rx, yy, w - 36, rowH - 6, 10, pos == 1 and {.20, .15, .06} or (mine and {.08, .13, .16} or {.07, .05, .10}), .96)
        T.rrect(rx + .5, yy + .5, w - 37, rowH - 7, 10, pos == 1 and T.gold or (mine and BLUE or T.line), pos == 1 and .9 or .6, "line")
        if pos == 1 then
            T.icon("crown", rx + 28, yy + (rowH - 6) / 2, 14, T.gold)
        else
            T.text(tostring(pos), rx + 6, yy + (rowH - 6) / 2 - 13, "display", 26, pos == 2 and {.85, .86, .92} or (pos == 3 and {.85, .6, .35} or T.muted), 44, "center")
        end
        local asz = rowH - 18
        avatarBox(r.player, rx + 56, yy + 6, asz, 1, pos == 1 and T.gold or T.goldDk)
        drawName(r.player, rx + 56 + asz + 14, yy + (rowH - 6) / 2 - 11, "ui", 18, mine and BLUE or T.paper, 250)
        if show > .9 and member(r.player) then
            require("online.profileview").hit(app, member(r.player), rx + 52, yy + 2, asz + 280, rowH - 10)
        end
        if mine then T.text("tú", rx + 56 + asz + 14 + math.min(250, nameWidth(r.player, "ui", 18)) + 8, yy + (rowH - 6) / 2 - 9, "ui", 13, BLUE) end
        T.icon("skull", x0 + w - 252, yy + (rowH - 6) / 2, 8, T.gold)
        T.text(tostring(r.kills), x0 + w - 240, yy + (rowH - 6) / 2 - 10, "num", 18, T.paper, 30)
        T.text(tostring(r.hp or 0), x0 + w - 200, yy + (rowH - 6) / 2 - 10, "num", 18, r.hp and r.hp > 0 and T.green or T.faint, 60, "center")
        if pot > 0 then
            local gold = r.gold or 0
            T.icon("coin", x0 + w - 130 - 8, yy + (rowH - 6) / 2, 8, gold > 0 and T.gold or T.faint)
            T.text(tostring(gold), x0 + w - 130, yy + (rowH - 6) / 2 - 10, "num", 18, gold > 0 and T.gold or T.faint, 100, "right")
        end
    end
    T.gAlpha = old * k
    local by = y0 + h - 62
    T.button(app, "ffa_table", "Ver la mesa", x0 + 30, by, 220, 46, function() st.standOpen = false end, {style = "ghost", size = 17})
    T.button(app, "ffa_exit", "Salir", x0 + w - 250, by, 220, 46, function() S.leave() end, {style = "gold", size = 19})
    T.gAlpha = old
end

-- Dibujo principal -------------------------------------------------------------------------------------------------
-- «Cancelar» de la espera de jugadores: la partida ya existe, así que se confirma y cuenta como rendición.
function S.cancelWait()
    W.confirm(app, {title = "¿Abandonar la partida?",
        text = "La partida ya está creada: si la abandonas ahora, cuenta como rendición y pierdes tu apuesta.",
        yes = "Abandonar", no = "Seguir esperando", onYes = function()
            pcall(function() st.client:send({type = "surrender"}, function() end) end)
            S.leave()
        end})
end

local function drawLoading()
    B.draw(app, "combat", .35)
    local bh = W.block(app, {x = T.W / 2, y = 200, logo = W.logo("ffa"), text = "Esperando jugadores", secs = W.elapsed(app, "ffa"),
        t = W.elapsed(app, "ffa"), onCancel = function() S.cancelWait() end, cancelId = "ffa_cancel"})
    local c = st.client
    if c.error and c.fails >= 2 then
        T.text("Sin conexión con el servidor. Reintentando.", 0, 200 + bh + 18, "ui", 18, T.red, T.W, "center")
    end
end

local function drawScene(a)
    local v = view()
    if not v or not me() then drawLoading(); return end
    if v.sudden and v.sudden.on and not SD.active(st.sd) then st.sd = st.sd or SD.new(); SD.on(st.sd, app, v.sudden.dmg, true) end   -- partida ya en muerte súbita
    SD.backdrop(app, st.sd)
    B.draw(app, "combat", .35)
    local m = me()
    local ox, oy = X.offset(st.fx)
    g.push()
    g.translate(ox, oy)
    -- mesa
    T.rrect(TABLE.x, TABLE.y, TABLE.w, TABLE.h, 26, {.02, .015, .035}, .55)
    T.rrect(TABLE.x + .5, TABLE.y + .5, TABLE.w - 1, TABLE.h - 1, 26, T.goldDk, .35, "line")
    T.color(T.gold, .18); g.rectangle("fill", 280, 304, 604, 1)
    if st.aim and alive(st.aim) then
        drawName(st.aim, 276, 116, "ui", 11, {.85, .45, .45}, 300, nil, .8)
    end
    T.text("TU LADO", 276, 486, "ui", 11, {.45, .8, .85}, nil, nil, .7)
    -- objetivos de la carta elegida
    local activeHi = st.drag and st.drag.hi or st.sel
    local targets = {}
    if activeHi and myTurn() and canAffordHand(activeHi) then
        for _, t in ipairs(targetsFor(activeHi)) do targets[#targets + 1] = t end
    end
    local function isTarget(kind, side, lane)
        for _, t in ipairs(targets) do
            if kind == "lane" and t.lane == lane and not t.side and not t.hero then return true end
            if kind == "unit" and t.side == side and t.lane == lane then return true end
            if kind == "none" and t.none then return true end
        end
        return false
    end
    local laneMode, unitMode = false, false
    for _, t in ipairs(targets) do
        if t.lane and not t.side then laneMode = true elseif t.side or t.hero then unitMode = true end
    end
    local foeShown = st.aim and v.sides[st.aim] and alive(st.aim)
    local bk = ease((app.t - st.aimT) / .3)
    local oldA = T.gAlpha
    for l = 1, F.LANES do
        if foeShown then
            T.gAlpha = oldA * (.3 + .7 * bk)
            drawSlot("e", l, false)
        end
        T.gAlpha = oldA
        drawSlot("p", l, isTarget("lane", "p", l) or (st.drag and laneMode and "dim") or false)
    end
    if isTarget("none") then
        local p = math.sin(app.t * 5) * .5 + .5
        T.rrect(TABLE.x + 2, TABLE.y + 2, TABLE.w - 4, TABLE.h - 4, 26, T.gold, .05 + .05 * p)
        g.setLineWidth(2); T.rrect(TABLE.x + 2.5, TABLE.y + 2.5, TABLE.w - 5, TABLE.h - 5, 26, T.gold, .5 + .3 * p, "line"); g.setLineWidth(1)
    end
    -- criaturas
    st.hoverUnit, st.hoverCos = nil, nil
    for _, i in ipairs({st.aim, m}) do
        local s = i and v.sides[i]
        if s and (i == m or foeShown) then
            if i ~= m then
                g.push()
                g.translate(0, (1 - bk) * -16)
                T.gAlpha = oldA * (.2 + .8 * bk)
            end
            for _, u in ipairs(s.laneList or {}) do
                local glow
                local ut = isTarget("unit", i == m and "p" or "e", u.lane)
                if ut then glow = T.gold end
                drawUnit(i, u, glow, st.drag and unitMode and not ut)
                local x, y, w, h = slotRect(rowOf(i), u.lane)
                if T.inside(x, y, w, h, app.mx, app.my) and not st.drag and not st.hoverHand and not app.modal then st.hoverUnit = u; st.hoverCos = cosOf(i) end
            end
            if i ~= m then g.pop(); T.gAlpha = oldA end
        end
    end
    do
        local un, hu = undoInfo(), st.hoverUnit
        if un and hu and un.lane == hu.lane and un.kind ~= "artifact" and m and v.sides[m] then
            for _, u in ipairs(v.sides[m].laneList or {}) do
                if u == hu then require("scenes.combat").undoChip(LANE_X[hu.lane], ROW_Y.p + UH / 2 + 6) end
            end
        end
    end
    for _, gh in ipairs(st.ghosts) do
        local k = (app.t - gh.t0) / .7
        local atk = 0
        V.unit(gh.unit, atk, gh.x, gh.y + k * 20, UW * (1 - k * .3), {alpha = 1 - k, rot = k * .3, flash = 1 - k, cos = cosOf(gh.owner), foil = (gh.owner == me() and V.variant(gh.unit.id)) or nil})
    end
    -- carta de un rival que acaba de jugar algo
    if st.showcase then
        local sc = st.showcase
        local k = (app.t - sc.t0) / sc.dur
        if sc.hold then k = math.min(k, .2) end
        local appear = math.min(1, k * 5)
        V.card(sc.inst.id, sc.inst.up, 577, 300, 170 + appear * 20, {alpha = math.min(1, (1 - k) * 6), glow = suitCol(C.byId[sc.inst.id].suit), cos = cosOf(sc.who)})
    end
    if st.burns then Burn.drawList(st.burns, app.t, st.fx, 577, 300, 190) end
    g.pop()
    -- fichas
    drawStrip()
    -- izquierda: rival o vista previa de carta
    local hov = st.hoverUnit
    if not st.drag and st.hoverHand and hand()[st.hoverHand] then
        local hi = hand()[st.hoverHand]
        hov = {id = hi.id, up = hi.up}
    end
    local want = hov and 1 or 0
    st.prevA = (st.prevA or 0) + (want - (st.prevA or 0)) * math.min(1, app.dt * 14)
    if hov then st.prevUnit = hov; st.prevCos = (hov == st.hoverUnit) and st.hoverCos or nil end
    local pa = ease(st.prevA)
    if pa < .99 then
        local o = T.gAlpha
        T.gAlpha = o * (1 - pa)
        drawFoePanel()
        T.noWave = true; drawFeed(); T.noWave = false
        T.gAlpha = o
    end
    if pa > .01 and st.prevUnit then
        local o = T.gAlpha
        T.gAlpha = o * pa
        U.preview(app, st.prevUnit.id, st.prevUnit.up, 28, 112, 210, nil, 560, (st.prevUnit.stun or st.prevCos) and {stun = st.prevUnit.stun, cos = st.prevCos} or nil)
        T.gAlpha = o
    end
    drawMyHero()
    drawInfo()
    -- botón de turno
    local turn = myTurn() and not busy()
    local label
    if v.over then label = "Partida terminada"
    elseif not alive(m) then label = "Eliminado"
    elseif v.active == m then label = busy() and "Espera..." or "Terminar turno"
    else label = "Turno rival" end
    local o = v.options
    local lastIdle = false
    if myTurn() then
        local pk = v.sides[m].poker
        lastIdle = (not pk.used) and #(pk.hand or {}) > 0
    end
    T.button(app, "ffa_end", label, 950, 226, 272, 64, turn and function() endTurn() end or nil,
        {style = "gold", gems = true, size = 22, font = "display", pulse = turn and o and not (function()
            for _, e in ipairs(o.hand or {}) do if e.playable then return true end end
            return o.poker and (o.poker.canPlay or o.poker.canSwap)
        end)()})
    if myTurn() and lastIdle then
        T.text("Baza sin usar: el rival ganará +2 de potencia", 950, 294, "ui", 12, T.red, 272, "center", .6 + .4 * math.sin(app.t * 5))
    elseif myTurn() then
        T.text("Espacio · Tab cambia de rival", 950, 294, "ui", 12, T.faint, 272, "center")
    end
    -- menú
    T.button(app, "ffa_menu", "", 1222, 12, 44, 40, (not v.over and alive(m)) and function() S.pause() end or nil, {style = "ghost", content = function(bx, by, bw, bh)
        T.icon("gear", bx + bw / 2, by + bh / 2 - 2, 15)
    end})
    if alive(m) then drawPokerPanel() else drawSpectatorPanel() end
    -- mano
    local top = drawHand()
    g.push(); g.translate(ox, oy)
    X.draw(st.fx)
    g.pop()
    drawTopCard(top)
    -- combo de golpes
    if st.combo and app.t - st.combo.t < 2.2 and st.combo.hits >= 2 then
        local c = st.combo
        local kk = app.t - c.t
        local a2 = math.min(1, (2.2 - kk) * 2)
        local pop = 1 + math.max(0, .3 - kk) * 1.5
        local size = (26 + math.min(14, c.hits * 3)) * pop
        T.shadowText("x" .. c.hits .. "  ·  " .. c.dmg .. " daño", 640, 106, "display", size, T.gold, 250, "left", a2)
    end
    -- aviso (acción rechazada) y conexión
    local cl = st.client
    local line, lcol
    if cl.error and cl.fails >= 2 then line, lcol = "Sin conexión con el servidor. Reintentando...", T.red
    elseif st.msg and app.t - st.msg.t < 2.4 then line, lcol = st.msg.text, st.msg.col or T.gold end
    if line then
        local tw = T.width(line, "ui", 15) + 32
        T.rrect(TABLE.x + TABLE.w / 2 - tw / 2, 512, tw, 28, 8, {.06, .03, .05}, .96)
        T.rrect(TABLE.x + TABLE.w / 2 - tw / 2 + .5, 512.5, tw - 1, 27, 8, lcol, .8, "line")
        T.text(line, TABLE.x + TABLE.w / 2 - tw / 2, 517, "ui", 15, lcol, tw, "center")
    end
    X.drawBanners(st.fx)
    SD.draw(app, st.sd, nil)   -- cartel central; el indicador fijo ya lo pinta la mesa (v.sudden)
    drawStandings()
    if v.over and not st.standOpen and st.standT then
        T.button(app, "ffa_stand", "Clasificación", 950, 226, 272, 64, function() st.standOpen = true; st.standT = app.t - 2 end, {style = "gold", size = 22, font = "display"})
    end
end

-- Menú de pausa: rendirse -----------------------------------------------------------------------------------------
function S.draw(a)
    V.pixelHalo = true   -- halos de selección = brillitos (ui/cardview.lua: V.sparkles)
    I.begin(app, st ~= nil and (st.drag ~= nil or st.sel ~= nil))   -- animación por elemento (ui/idle.lua)
    local ok, err = xpcall(drawScene, debug.traceback, a)
    I.finish()
    V.pixelHalo = false
    pcall(function()   -- cursor del ratón (ui/cursor.lua)
        if not st or app.modal then return end
        local hi = st.drag and st.drag.hi or st.sel
        local aim = false
        if hi then for _, t in ipairs(targetsFor(hi)) do if t.side or t.hero then aim = true end end end
        local h = st.hoverHand
        require("ui.cursor").hand(app, {drag = st.drag ~= nil, sel = st.sel ~= nil, aim = aim, hover = h ~= nil,
            can = (h and myTurn() and canAffordHand(h) and #targetsFor(h) > 0) and true or false})
    end)
    if not ok then error(err, 0) end
    VS.draw()
end

function S.pause()
    app.modal = {
        outside = function() app.modal = nil end,
        draw = function()
            VW.dim(app, .75)
            local x0, w = T.W / 2 - 210, 420
            VW.begin(app, x0, 190, w, 360)
            T.text("Partida en curso", x0, 214, "display", 32, T.gold, w, "center")
            T.text("Si te rindes pierdes tu puesto y tu apuesta. Tus criaturas desaparecen y los demás siguen jugando.", x0 + 30, 268, "body", 15, T.muted, w - 60, "center")
            VW.button(app, "ffa_p_go", "Seguir jugando", T.W / 2 - 150, 340, 300, 50, function() app.modal = nil end, {style = "gold"})
            VW.button(app, "ffa_p_quit", "Rendirse", T.W / 2 - 150, 408, 300, 46, function()
                app.modal = nil
                st.client:send({type = "surrender"}, function(ok, code, msg) if not ok then message(errText(code, msg)) end end)
            end, {style = "danger", size = 16})
            VW.button(app, "ffa_p_opts", "Ajustes", T.W / 2 - 150, 468, 300, 46, function()
                app.modal = nil; require("scenes.options").openOverlay(app)
            end, {style = "ghost", size = 16, icon = "gear"})
        end,
    }
end

function S.leave()
    VS.stop()
    app.modal = nil
    pcall(function() require("online.presence").clear() end)
    app:go(st and st.back or "menu")
end

-- Entrada ---------------------------------------------------------------------------------------------------------------
function S.mousepressed(a, x, y, b)
    if VS.mousepressed(x, y, b) then return true end
    local v = view()
    if not v or not me() then return false end
    if st.endfx and st.standT and app.t < st.standT then require("ui.endtitle").skip(st.endfx); return true end
    if st.standOpen then return false end
    if b == 2 then
        -- clic derecho en un retrato (el del rival elegido o el tuyo): su ficha de perfil, sin salir de la partida
        if not (st.sel or st.drag) and not app.modal then
            local idx
            if st.aim and x >= FOE.x and x <= FOE.x + FOE.size and y >= FOE.y and y <= FOE.y + FOE.size then idx = st.aim
            elseif (x - HERO_P.x) ^ 2 + (y - HERO_P.y) ^ 2 < (HERO_P.r + 14) ^ 2 then idx = me() end
            local p, m = idx and playerOf(idx), idx and member(idx)
            if p and p.user_id then
                local who = {user_id = p.user_id}
                for k, v in pairs(m or {}) do if who[k] == nil then who[k] = v end end
                require("online.profileview").open(app, who)
                return true
            end
        end
        st.sel, st.drag, st.press, st.swapSel = nil, nil, nil, {}
        return true
    end
    if b ~= 1 then return false end
    if v.over or not alive(me()) then return false end
    if st.sel and not busy() then
        local t = targetAt(st.sel, x, y)
        if t then playCard(st.sel, (not t.none) and t or nil); return true end
    end
    -- doble clic sobre la carta que jugaste este turno: vuelve a la mano (lo valida el servidor)
    local un = undoInfo()
    if un and not st.drag then
        local hit = false
        if un.kind == "artifact" then
            local s = sideOf(me())
            for k, ar in ipairs(s and s.artifacts or {}) do
                if ar.uid == un.uid and T.inside(166 + (k - 1) * 36 - 18, 500, 36, 36, x, y) then hit = true end
            end
        elseif un.lane then
            local rx, ry, rw, rh = slotRect("p", un.lane)
            hit = T.inside(rx, ry, rw, rh, x, y)
        end
        if hit then
            local lc = st.lastUndoClick
            if lc and lc.uid == un.uid and app.t - lc.t < .45 then
                st.lastUndoClick = nil
                st.sel = nil
                send({type = "undo", uid = un.uid})
            else
                st.lastUndoClick = {uid = un.uid, t = app.t}
            end
            return true
        end
    end
    if myTurn() and not busy() then
        local hi = handIndexAt(x, y)
        if hi then st.press = {hi = hi, x = x, y = y}; return true end
    end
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

function S.mousereleased(a, x, y, b)
    if VS.mousereleased() then return true end
    if b ~= 1 or not st then return end
    if st.drag then
        local hi = st.drag.hi
        st.drag, st.press = nil, nil
        local t = targetAt(hi, x, y)
        if t then playCard(hi, (not t.none) and t or nil)
        elseif y < 520 then message("Suéltala sobre un objetivo resaltado en dorado.") end
        return
    end
    if st.press then
        local hi = st.press.hi
        st.press = nil
        if st.sel == hi then
            local list = targetsFor(hi)
            local inst = hand()[hi]
            if inst and #list > 0 and list[1].none and C.byId[inst.id].type ~= "unit" then playCard(hi, nil)
            elseif inst and #list == 0 then st.sel = nil
            else st.sel = nil end
        else
            st.sel = hi
            local e = optHand(hi)
            if e and e.cost > (sideOf(me()).mana or 0) then message("No tienes maná suficiente.")
            elseif e and #targetsFor(hi) == 0 then message("No hay ningún objetivo válido contra este rival.") end
        end
    end
end

function S.mousemoved() end

function S.keypressed(a, key)
    if VS.keypressed(key) then return true end
    local v = view()
    if not v or not me() then
        if key == "escape" then W.escape(a) end
        return true
    end
    if st.endfx and st.standT and app.t < st.standT then require("ui.endtitle").skip(st.endfx); return true end
    if st.standOpen then
        if key == "return" or key == "space" then S.leave(); return true end
        if key == "escape" then st.standOpen = false; return true end
        return false
    end
    if key == "escape" then
        if st.sel or st.drag then st.sel, st.drag = nil, nil
        elseif not v.over and alive(me()) then S.pause() end
        return true
    end
    if v.over then return false end
    -- cambiar de rival
    if key == "tab" or key == "right" or key == "left" then
        local list = aliveRivals()
        if #list > 0 and not ringMode() then
            local at = 1
            for k, i in ipairs(list) do if i == st.aim then at = k end end
            local step = (key == "left") and -1 or 1
            if key == "tab" and (love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")) then step = -1 end
            setAim(list[(at - 1 + step) % #list + 1])
        end
        return true
    end
    if not myTurn() or busy() then return false end
    if key == "space" then endTurn(); return true end
    local n = tonumber(key)
    local o = v.options
    if n and n >= 1 and n <= 5 and o and o.poker and o.poker.canSwap then
        st.swapSel[n] = not st.swapSel[n] or nil
        return true
    end
    if key == "return" and o and o.poker and o.poker.canPlay then
        st.swapSel = {}
        send({type = "poker_play"})
        return true
    end
    return false
end

-- Para pruebas y para otras escenas
S._state = function() return st end
S._tile = function(i) return st and st.tiles and st.tiles[i] end

return S
