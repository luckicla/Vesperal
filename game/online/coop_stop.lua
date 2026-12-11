-- Paradas de la expedición conjunta: botín, hoguera, mercader, sucesos y final.
-- Cada jugador elige lo suyo a la vez (cartas, tienda) y los turnos de reliquia se reparten por orden.
-- Reutiliza las composiciones del juego: reward.lua, rest.lua, shop.lua, event.lua y ui/cardpick.lua.
local T = require("ui.theme")
local WS = require("online.waitscreen")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local CP = require("ui.cardpick")
local K = require("data.content")
local C = require("data.cards")
local P = require("data.poker")
local CU = require("online.coop_ui")
local UI = require("online.ui")
local g = love.graphics

local M = {}

local function nm(S, uid)
    for _, tm in ipairs(S.view.team) do if tm.user_id == uid then return CU.name(uid, tm.seat) end end
    return CU.name(uid)
end

local function ready(S, map)
    local r = {}
    for _, tm in ipairs(S.view.team) do r[tm.user_id] = map and map[tm.user_id] and true or false end
    return r
end

local function price(app, fichas, x, y, n)
    local ok = fichas >= n
    T.rrect(x - 40, y, 80, 28, 14, {.05,.03,.07}, .95)
    T.rrect(x - 39.5, y + .5, 79, 27, 14, ok and T.gold or T.red, .7, "line")
    T.icon("chip", x - 20, y + 14, 8, T.gold)
    if n <= 0 then T.text("Gratis", x - 14, y + 4, "bold", 15, T.green, 52, "center")
    else T.text(tostring(n), x - 10, y + 4, "bold", 17, ok and T.gold or T.red, 40, "center") end
end

local function relicPanel(app, S, x, y, w, h, id, o)
    local r = K.relicById[id]
    if not r then return false end
    local rar = K.relicRar(r)
    local special = rar.key ~= "common"
    local over = o.enabled and T.inside(x, y, w, h, app.mx, app.my) and not app.modal
    local dim = o.taken ~= nil
    T.panel(x, y, w, h, {r = 12, fill = over and {.20,.14,.22} or {.09,.07,.12}, border = over and T.gold or (special and rar.color or T.goldDk), alpha = dim and .6 or 1})
    if rar.key == "legendary" and not dim then T.glow(x + w / 2, y + h / 2, w * .55, rar.color, .08 + .04 * math.sin(app.t * 2.4)) end
    local a = dim and .45 or 1
    T.relicIcon(r.icon, x + 40, y + h / 2, 24, a, r.id)
    T.text(r.name, x + 74, y + 6, "ui", 17, special and rar.color or T.gold, w - 90 - (o.taken and 36 or 0), "left", a)
    T.text(rar.name, x + 74, y + 25, "ui", 11, rar.color, w - 90, "left", a)
    T.text(r.text, x + 74, y + 40, "body", 13, T.paper, w - 86, "left", a)
    if o.taken then
        CU.avatar(app, o.taken, x + w - 40, y + 8, 30, 1, 1, o.taken == S.view.you)
    end
    return over
end

-- Botín -----------------------------------------------------------------------------------
function M.loot(S, app)
    local v = S.view
    local l = v.loot
    local ps = S.ps
    B.draw(app, "reward", .3)
    CU.topBar(app, S, {leave = function() CU.confirmLeave(app, function() S.leave() end) end})
    if not l then return end
    ps.fx = ps.fx or X.new(app)
    local k = math.min(1, (app.t - ps.t0) / .5)
    local title = l.treasure and "Un cofre olvidado" or l.kind == "boss" and "El guardián ha caído" or "Victoria"
    T.shadowText(title, 40, 66 - (1 - k) * 18, "display", 38, T.gold, 700, "left", k)
    local mine = (l.fichas or {})[v.you] or 0
    local fichas = math.floor(mine * math.min(1, (app.t - ps.t0) / .8))
    T.icon("chip", 780, 90, 12, T.gold)
    T.text("+" .. fichas .. " fichas", 800, 78, "bold", 22, T.gold, 200)
    local y0 = 128
    local relicStage = (l.picks or 0) > 0
    local myTurn = relicStage and l.order and l.order[l.turn] == v.you and l.turn <= l.picks
    if relicStage then
        -- orden de elección
        T.text("Reliquias del equipo: cada uno elige una, por orden", 40, y0, "ui", 15, T.muted)
        local x = 40
        for i, uid in ipairs(l.order or {}) do
            local cur = i == l.turn
            local took = l.taken and l.taken[uid]
            local ax = x
            if cur then T.glow(ax + 18, y0 + 44, 36, T.gold, .3 + .15 * math.sin(app.t * 4)) end
            CU.avatar(app, uid, ax, y0 + 26, 36, i < l.turn and .55 or 1, cur and 1 or 0, uid == v.you)
            T.text(tostring(i), ax - 2, y0 + 24, "num", 13, cur and T.gold or T.faint, 14, "center")
            x = x + 52
        end
        if l.turn <= l.picks then
            local who = l.order[l.turn]
            T.text(who == v.you and "Te toca elegir" or ("Elige " .. nm(S, who)), x + 8, y0 + 34, "ui", 16, who == v.you and T.gold or T.muted, 300)
        else
            T.text("Reliquias repartidas", x + 8, y0 + 34, "ui", 16, T.muted, 300)
        end
        -- reliquias disponibles
        local takenBy = {}
        for uid, id in pairs(l.taken or {}) do takenBy[id] = uid end
        local pw, ph = 300, 88
        local gx = math.floor((T.W - (3 * pw + 2 * 14)) / 2)
        local gy = y0 + 70
        for i, id in ipairs(l.pool or {}) do
            local col = (i - 1) % 3
            local row = math.floor((i - 1) / 3)
            local x2, y2 = gx + col * (pw + 14), gy + row * (ph + 8)
            local can = myTurn and not takenBy[id] and not S.client:busy()
            relicPanel(app, S, x2, y2, pw, ph, id, {enabled = can, taken = takenBy[id]})
            if can then
                T.hit(app, x2, y2, pw, ph, function()
                    S.act({type = "loot_relic", id = id})
                    X.burst(ps.fx, x2 + 40, y2 + ph / 2, T.gold, 30, 220, .8, 6)
                    app:play("rare")
                end)
            end
        end
        if myTurn then
            T.button(app, "lr_skip", "Dejar pasar", 1090, y0 + 20, 150, 40, (not S.client:busy()) and function() S.act({type = "loot_relic"}) end or nil, {style = "ghost", size = 15})
        end
    end
    -- cartas propias (a la vez que se reparten las reliquias)
    local cardsY = relicStage and 390 or 250
    if l.cards and #l.cards > 0 then
        local done = l.cardDone and l.cardDone[v.you]
        ps.pk = ps.pk or CP.new(app)
        if done and not ps.pk.picked and not ps.pk.skipT then ps.pk.skipT = -99 end
        CP.draw(app, ps.pk, {cards = l.cards, y = cardsY, dy = relicStage and 150 or 190, cw = relicStage and 150 or 214, gap = relicStage and 210 or 270,
            taken = ps.takenIdx, skipped = ps.skipped or (done and not ps.takenIdx), fx = ps.fx, helpX = 1066, helpY = cardsY + 40,
            pickText = "Elige una carta para tu mazo", skipLabel = "No coger ninguna",
            take = function(i, c)
                ps.takenIdx = i
                S.act({type = "loot_card", index = i}, function(ok)
                    if not ok then ps.takenIdx = nil; ps.pk.picked = nil end
                end)
                return false
            end,
            skip = function()
                ps.skipped = true
                S.act({type = "loot_card", index = 0})
            end})
    end
    -- estado de los demás
    local rd = {}
    for _, tm in ipairs(v.team) do
        rd[tm.user_id] = (not l.cards or #l.cards == 0 or (l.cardDone and l.cardDone[tm.user_id])) and (l.turn > (l.picks or 0))
    end
    CU.readyRow(app, S, 40, 664, 34, rd)
    T.text(l.turn > (l.picks or 0) and "Quien falte, elige sus cartas..." or "Reliquias en curso", 40 + #v.team * 44 + 8, 674, "ui", 14, T.muted, 320)
    X.update(ps.fx, app.dt or 0)
    X.draw(ps.fx)
end

-- Hoguera -----------------------------------------------------------------------------------
local REST = {
    rest = {title = "Descansar", tag = "Curación", color = {1,.45,.42}, icon = "heart",
        desc = function(me)
            local n = math.floor((me.max or 0) * .35 + .5)
            n = math.min(n, (me.max or 0) - (me.hp or 0))
            if n <= 0 then return "Tu vida ya está llena (" .. me.hp .. " / " .. me.max .. "). Puedes dormir igual, pero no te curará nada." end
            return "Recuperas " .. n .. " de vida (según tus reliquias) y quedas cerca de " .. math.min(me.max, me.hp + n) .. " / " .. me.max .. "."
        end},
    templar = {title = "Templar", tag = "Mejora", color = {1,.66,.28}, icon = "yunque",
        desc = function() return "Elige una carta de tu mazo y mejórala: las criaturas ganan +1/+1; los hechizos, más efecto o menos coste." end},
    meditar = {title = "Meditar", tag = "Aligerar el mazo", color = {.62,.70,1}, icon = "book",
        desc = function() return "Cierras los ojos y dejas ir una carta. Elige una de tu mazo: se desvanece para siempre." end},
    sonar = {title = "Soñar", tag = "Carta nueva", color = {.78,.62,1}, icon = "luna",
        desc = function() return "Duermes bajo las estrellas y sueñas con tres cartas. Al despertar te llevas la que elijas." end},
    entrenar = {title = "Entrenar", tag = "Vida máxima", color = {.55,.92,.55}, icon = "sword",
        desc = function() return "Practicas junto a las brasas hasta el amanecer: +4 de vida máxima y recuperas 4 de vida." end},
    cenizas = {title = "Rebuscar en las cenizas", tag = "Fichas", color = {1,.82,.40}, icon = "chip",
        desc = function() return "Entre las cenizas brillan monedas de otros viajeros: ganas de 50 a 70 fichas. A veces te quemas los dedos (−3 de vida)." end},
    ofrenda = {title = "Ofrenda a la llama", tag = "Reliquia", color = {1,.40,.30}, icon = "fire",
        desc = function() return "Entregas un poco de ti al fuego: pierdes 8 de vida y las llamas te dan una reliquia al azar." end},
    brasas = {title = "Brasas vivas", tag = "Mejora doble", color = {1,.55,.20}, icon = "mana",
        desc = function() return "Las brasas prenden en tu mazo: dos cartas al azar se mejoran, pero pierdes 5 de vida." end},
    naipe = {title = "Naipe de las brasas", tag = "Carta de póker", color = {.86,.46,1}, icon = "deck",
        desc = function() return "Barajas tu baraja de póker junto a las llamas y una carta se tiñe de magia: recibes una carta de póker especial." end},
}
M.REST = REST

local SX, PW, PH, PY = 88, 352, 196, 424
local PXL = {SX, SX + 376, SX + 752}

local function upgradeable(me)
    local n = 0
    for _, c in ipairs(me.deck or {}) do if not c.up and C.canUpgrade(c.id) then n = n + 1 end end
    return n
end
local function restOk(me, id)
    if id == "templar" then return upgradeable(me) > 0
    elseif id == "meditar" then return #(me.deck or {}) > 12
    elseif id == "brasas" then return upgradeable(me) >= 2 and (me.hp or 0) > 8
    elseif id == "ofrenda" then return (me.hp or 0) > 16
    end
    return true
end

local function medallion(cx, cy, r, accent, hv, t, enabled)
    if enabled then T.glow(cx, cy, r * 2.2, accent, .16 + .24 * hv + .04 * math.sin(t * 2.2)) end
    T.color({.04,.025,.06}); g.circle("fill", cx, cy, r, 28)
    g.setLineWidth(3); T.color(enabled and accent or T.faint, enabled and .95 or .5); g.circle("line", cx, cy, r, 28)
    g.setLineWidth(1); T.color(T.goldDk, enabled and .8 or .3); g.circle("line", cx, cy, r - 6, 28)
    for i = 0, 3 do
        local a = i * math.pi / 2 + math.pi / 4 + hv * t * .7
        T.color(enabled and T.gold or T.faint, enabled and .9 or .4)
        g.rectangle("fill", math.floor(cx + math.cos(a) * (r + 6)) - 2, math.floor(cy + math.sin(a) * (r + 6)) - 2, 4, 4)
    end
end

local function restPanel(app, S, slot, id)
    local d = REST[id]
    local me = S.view.me
    local ps = S.ps
    local x = PXL[slot]
    local ok = restOk(me, id)
    local busy = S.client:busy()
    local over = ok and not busy and T.inside(x, PY - 10, PW, PH + 10, app.mx, app.my) and not app.blockHover and not app.modal
    ps.hv = ps.hv or {}
    local hv = ps.hv[slot] or 0
    hv = hv + ((over and 1 or 0) - hv) * math.min(1, app.dt * 14)
    ps.hv[slot] = hv
    local e = math.max(0, math.min(1, (app.t - ps.t0 - .10 * slot) * 3))
    e = 1 - (1 - e) ^ 3
    local y = PY - 8 * hv + (1 - e) * 28
    local accent = ok and d.color or T.faint
    local oldA = T.gAlpha
    T.gAlpha = oldA * e
    T.panel(x, y, PW, PH, {fill = T.mix({.085,.062,.115}, {.17,.105,.13}, hv), border = ok and T.mix(T.goldDk, T.gold, hv) or {.24,.20,.30}, gold = ok})
    T.vgrad(x + 3, y + 3, PW - 6, 100, accent, ok and (.13 + .17 * hv) or .04)
    for _, c in ipairs({{x + 10, y + 10}, {x + PW - 10, y + 10}, {x + 10, y + PH - 10}, {x + PW - 10, y + PH - 10}}) do
        T.color(ok and T.mix(T.goldDk, T.gold, hv) or T.faint, ok and .9 or .4)
        g.polygon("fill", c[1], c[2] - 4, c[1] + 4, c[2], c[1], c[2] + 4, c[1] - 4, c[2])
    end
    if T.emblem("hoguera_" .. id) then
        if ok then T.glow(x + 54, y + 52, 32 * 2.2, accent, .16 + .24 * hv + .04 * math.sin(app.t * 2.2)) end
        T.drawEmblem("hoguera_" .. id, x + 54, y + 52, 32 * 1.2, ok and 1 or .4, hv)
    else
        medallion(x + 54, y + 52, 32, accent, hv, app.t, ok)
        T.icon(d.icon, x + 54, y + 52, 19, nil, ok and 1 or .4)
    end
    local tw = PW - 112
    local size = 24
    local n, lh = T.lines(d.title, "display", size, tw)
    if n > 2 then size = 21; n, lh = T.lines(d.title, "display", size, tw) end
    local ty = y + 52 - (n * lh + 18) / 2
    T.text(d.title, x + 100, ty, "display", size, ok and T.mix(T.paper, T.gold, hv) or T.faint, tw)
    T.text(d.tag, x + 100, ty + n * lh + 3, "ui", 14, accent, tw)
    T.rule(x + 22, y + 90, PW - 44, T.goldDk, ok and .7 or .3)
    T.text(ok and d.desc(me) or "Ahora mismo no puedes hacer esto.", x + 24, y + 99, "body", 16, ok and T.paper or T.faint, PW - 48, "left", .94)
    T.divider(x + 50, y + PH - 13, PW - 100, accent, ok and (.5 + .5 * hv) or .3)
    T.gAlpha = oldA
    if ok and not busy then
        T.hit(app, x, PY - 8, PW, PH + 8, function() M.restAct(S, app, id) end)
    end
end

function M.restAct(S, app, id)
    local me = S.view.me
    S.ps.chosen = id
    if id == "templar" then
        U.openDeck(app, {title = "Templar una carta", subtitle = "Elige la carta que quieres mejorar.", forced = true, cancel = function() end, cards = me.deck,
            filter = function(c) return not c.up and C.canUpgrade(c.id) end, pickLabel = "Las cartas mejoradas llevan «+» en el nombre.",
            onPick = function(i) app.modal = nil; S.act({type = "rest_do", option = id, card = i}) end})
    elseif id == "meditar" then
        U.openDeck(app, {title = "Meditar una carta", subtitle = "Elige la carta que dejas ir. No volverá.", forced = true, cancel = function() end, cards = me.deck,
            pickLabel = "Haz clic en la carta que quieras quitar.",
            onPick = function(i) app.modal = nil; S.act({type = "rest_do", option = id, card = i}) end})
    else
        S.act({type = "rest_do", option = id})
    end
end

function M.rest(S, app)
    local v = S.view
    local r = v.rest
    local ps = S.ps
    local B2 = require("ui.backdrop")
    B2.draw(app, "rest", .3)
    CU.topBar(app, S, {leave = function() CU.confirmLeave(app, function() S.leave() end) end})
    if not r then return end
    ps.fx = ps.fx or X.new(app)
    -- el paisaje de la hoguera es el de la escena del juego (se pinta con una copia de app que trae una expedición vacía)
    local Rest = require("scenes.rest")
    ps.proxy = ps.proxy or setmetatable({data = setmetatable({run = {restAmb = 1 + (v.phase_n or 0) % 8}}, {__index = app.data})}, {__index = app})
    ps.proxy.t, ps.proxy.dt, ps.proxy.mx, ps.proxy.my = app.t, app.dt, app.mx, app.my
    local okd = CU.safeDraw(Rest.drawScene, ps.proxy)
    if not okd then T.fill({.05,.03,.08}, .8) end
    if r.done then
        -- resultado de lo elegido
        local x, y, w, h = SX, PY, 1104, 170
        local opt = REST[ps.chosen or "rest"] or REST.rest
        T.panel(x, y, w, h, {fill = {.09,.065,.115}, border = T.goldDk, gold = true})
        T.vgrad(x + 3, y + 3, w - 6, 90, opt.color, .18)
        local eid = "hoguera_" .. (ps.chosen or "rest")
        if T.emblem(eid) then
            T.glow(x + 70, y + 66, 38 * 2.2, opt.color, .16 + .24 + .04 * math.sin(app.t * 2.2))
            T.drawEmblem(eid, x + 70, y + 66, 38 * 1.2, 1, 1)
        else
            medallion(x + 70, y + 66, 38, opt.color, 1, app.t, true)
            T.icon(opt.icon, x + 70, y + 66, 23)
        end
        local gift = r.gift
        local tw = gift and 560 or 880
        T.text(opt.title, x + 140, y + 22, "display", 30, T.gold, tw)
        T.text(opt.tag, x + 140, y + 62, "ui", 14, opt.color, tw)
        T.rule(x + 140, y + 88, tw, T.goldDk, .6)
        T.text(r.text or "", x + 140, y + 100, "body", 19, T.paper, tw)
        if gift then
            local gx = x + w - 110
            if gift.cards then
                for i, c in ipairs(gift.cards) do V.card(c.id, c.up, gx - (#gift.cards - i) * 120, y + 85, 104, {glow = opt.color}) end
            elseif gift.relic then
                local rr = K.relicById[gift.relic]
                if rr then
                    local rar = K.relicRar(rr)
                    T.relicIcon(rr.icon, x + w - 330, y + 70, 36, nil, rr.id)
                    T.text(rr.name, x + w - 280, y + 30, "ui", 18, rar.key == "common" and T.gold or rar.color, 250)
                    T.text(rar.name, x + w - 280, y + 50, "ui", 12, rar.color, 250)
                    T.text(rr.text, x + w - 280, y + 70, "body", 14, T.paper, 250)
                end
            elseif gift.poker then
                local m = P.mods[gift.poker.mod]
                if m then
                    V.poker(gift.poker, x + w - 330, y + 86, 76, {glow = m.color})
                    T.text(m.name, x + w - 280, y + 38, "ui", 18, m.color, 250)
                    T.text(m.text, x + w - 280, y + 66, "body", 14, T.paper, 250)
                end
            end
        end
        local who = ready(S, r.ready)
        local wx = math.floor(T.W / 2 - (#v.team * 44 - 10) / 2)
        CU.readyRow(app, S, wx, 612, 36, who)
        local pend = 0
        for _, tm in ipairs(v.team) do if not who[tm.user_id] and not tm.away and not tm.abandoned then pend = pend + 1 end end
        if pend > 0 then
            WS.block(app, {x = T.W / 2, y = 676, compact = true, text = "Esperando a los compañeros", logo = WS.logo("coop"),
                secs = WS.elapsed(app, "coop_fire"), size = 15, onCancel = function() S.cancelWait() end, cancelId = "cs_cancel"})
        else
            T.text("Todos listos", 0, 676, "ui", 15, T.muted, T.W, "center")
        end
    elseif r.dream then
        ps.dreamPk = ps.dreamPk or CP.new(app)
        CP.draw(app, ps.dreamPk, {cards = r.dream, y = 402, dy = 146, cw = 168, gap = 230, noSkip = true, fx = ps.fx, taken = ps.dreamTaken,
            helpX = 1066, helpY = 430, pickText = "Entre las llamas se dibujan tres cartas. Elige la que te llevas.", takenText = "Te la llevas a tu mazo",
            take = function(i, c)
                ps.dreamTaken = i
                S.act({type = "rest_pick", index = i}, function(ok) if not ok then ps.dreamTaken = nil; ps.dreamPk.picked = nil end end)
                return false
            end})
    else
        local ids = {}
        for _, id in ipairs(r.opts or {}) do if REST[id] then ids[#ids + 1] = id end end
        for i, id in ipairs(ids) do
            if i <= 3 then restPanel(app, S, i, id) end
        end
        T.text("Junto al fuego solo puedes hacer una cosa.", 0, 636, "ui", 16, T.muted, T.W, "center")
        local who = ready(S, r.ready)
        local wx = math.floor(T.W / 2 - (#v.team * 44 - 10) / 2)
        CU.readyRow(app, S, wx, 664, 30, who)
    end
    X.update(ps.fx, app.dt or 0)
    X.draw(ps.fx)
end

-- Mercader ---------------------------------------------------------------------------------
function M.shop(S, app)
    local v = S.view
    local st = v.shop
    local ps = S.ps
    B.draw(app, "shop", .3)
    CU.topBar(app, S, {leave = function() CU.confirmLeave(app, function() S.leave() end) end})
    if not st then return end
    ps.fx = ps.fx or X.new(app)
    local fichas = v.me.fichas or 0
    local busy = S.client:busy()
    local hasPic = T.image("art/retratos/mercader.png")
    local tx = hasPic and 160 or 56
    if hasPic then
        V.portraitImage("art/retratos/mercader.png", 100, 130, 40)
        g.setLineWidth(3); T.color(T.gold); g.circle("line", 100, 130, 42, 40); g.setLineWidth(1)
    end
    T.text("El mercader", tx, 70, "display", 32, T.gold, 400)
    T.text("«Todo tiene precio, viajero. Hasta el olvido.»", tx + 2, 112, "italic", 19, T.muted, 560)
    -- quién ha terminado
    local who = ready(S, st.ready)
    CU.readyRow(app, S, 700, 70, 36, who)
    T.button(app, "sh_leave", st.done and "Esperando..." or "Listo", 1040, 76, 200, 48,
        (not st.done and not busy) and function() S.act({type = "shop_done"}) end or nil, {style = "gold", size = 18})
    local hovered
    local stock = st.stock or {}
    for i, it in ipairs(stock.cards or {}) do
        local x, y, w = 130 + (i - 1) * 200, 320, 170
        if it.sold then
            T.rrect(x - w / 2, y - w * .7, w, w * 1.4, 14, {0,0,0}, .3)
            T.text("Vendida", x - w / 2, y - 10, "ui", 18, T.faint, w, "center")
        else
            local over = T.inside(x - w / 2, y - w * .7, w, w * 1.4, app.mx, app.my) and not app.modal
            local afford = fichas >= it.price
            V.card(it.id, it.up, x, y - (over and 8 or 0), w * (over and 1.05 or 1), {glow = over and afford and T.gold or nil, dim = not afford})
            price(app, fichas, x, y + w * .7 + 10, it.price)
            if over then hovered = it end
            if not st.done and not busy then
                T.hit(app, x - w / 2, y - w * .7, w, w * 1.4, function()
                    if fichas < it.price then app:notify("No tienes fichas suficientes."); app:play("error"); return end
                    app:confirmBuy(C.byId[it.id].name, it.price .. " fichas", function()
                        S.act({type = "buy", kind = "card", index = i})
                        X.burst(ps.fx, x, y, C.suits[C.byId[it.id].suit].color, 36, 240, .8, 6)
                        app:play("buy")
                    end)
                end)
            end
        end
    end
    if hovered then V.keywordHelp(hovered.id, 1010, 170, 230) end
    T.text("Reliquias", 56, 474, "ui", 16, T.muted)
    for i, it in ipairs(stock.relics or {}) do
        local r = K.relicById[it.id]
        local x, y = 56 + (i - 1) * 300, 500
        if r then
            if it.sold then
                T.panel(x, y, 284, 112, {r = 12, fill = {.05,.04,.07}})
                T.text("Vendida", x, y + 46, "ui", 17, T.faint, 284, "center")
            else
                local over = not st.done and T.inside(x, y, 284, 112, app.mx, app.my) and not app.modal
                local rar = K.relicRar(r)
                local special = rar.key ~= "common"
                T.panel(x, y, 284, 112, {r = 12, fill = over and {.18,.13,.20} or {.09,.07,.12}, border = over and T.gold or (special and rar.color or T.goldDk)})
                T.relicIcon(r.icon, x + 40, y + 56, 24, nil, r.id)
                T.text(r.name, x + 74, y + 8, "ui", 17, special and rar.color or T.gold, 204)
                T.text(r.text, x + 74, y + 30, "body", 13, T.paper, 200)
                T.text(rar.name, x + 74, y + 88, "ui", 12, rar.color, 100)
                price(app, fichas, x + 240, y + 80, it.price)
                if not st.done and not busy then
                    T.hit(app, x, y, 284, 112, function()
                        if fichas < it.price then app:notify("No tienes fichas suficientes."); app:play("error"); return end
                        app:confirmBuy(r.name, it.price .. " fichas", function()
                            S.act({type = "buy", kind = "relic", index = i})
                            X.burst(ps.fx, x + 40, y + 56, T.gold, 30, 200, .8, 6)
                            app:play("buy")
                        end)
                    end)
                end
            end
        end
    end
    -- servicios
    T.text("Servicios", 960, 474, "ui", 16, T.muted)
    local me = v.me
    local canRemove = not st.removed and #(me.deck or {}) > 10
    T.panel(960, 500, 290, 88, {r = 12, fill = {.09,.07,.12}, border = T.goldDk})
    T.icon("x", 992, 544, 14, T.red)
    T.text("Quitar una carta", 1020, 510, "ui", 17, st.removed and T.faint or T.paper, 160)
    T.text(st.removed and "Ya usado" or "Mazo más pequeño = robas tus mejores cartas más a menudo.", 1020, 532, "body", 12, T.muted, 146)
    if not st.removed then price(app, fichas, 1214, 554, stock.removePrice or 0) end
    if canRemove and not st.done and not busy then
        T.hit(app, 960, 500, 290, 88, function()
            if fichas < (stock.removePrice or 0) then app:notify("No tienes fichas suficientes."); app:play("error"); return end
            U.openDeck(app, {title = "Quitar una carta", subtitle = "Elige la carta que quieres sacar de tu mazo para siempre.", forced = true,
                cards = me.deck, cancel = function() end, pickLabel = "Haz clic en la carta que quieras quitar.",
                onPick = function(i) app.modal = nil; S.act({type = "buy", kind = "remove", card = i}); app:play("buy") end})
        end)
    end
    local healCost = (me.relics and (function() for _, id in ipairs(me.relics) do if id == "balanza" then return true end end end)()) and 28 or 35
    local canHeal = not st.healed and (me.hp or 0) < (me.max or 0)
    T.panel(960, 598, 290, 88, {r = 12, fill = {.09,.07,.12}, border = T.goldDk})
    T.icon("heart", 992, 642, 14, T.red)
    T.text("Vendas y té", 1020, 608, "ui", 17, canHeal and T.paper or T.faint, 160)
    T.text(st.healed and "Ya usado" or "Recuperas 15 de vida.", 1020, 630, "body", 13, T.muted, 146)
    if not st.healed then price(app, fichas, 1214, 652, healCost) end
    if canHeal and not st.done and not busy then
        T.hit(app, 960, 598, 290, 88, function()
            if fichas < healCost then app:notify("No tienes fichas suficientes."); app:play("error"); return end
            app:confirmBuy("Vendas y té", healCost .. " fichas", function() S.act({type = "buy", kind = "heal"}); app:play("heal") end)
        end)
    end
    -- cartas de póker
    if stock.poker and #stock.poker > 0 then
        T.text("Cartas de póker especiales (se añaden a tu baraja de póker)", 56, 622, "ui", 15, T.muted, 560)
        for i, it in ipairs(stock.poker) do
            local x, y = 90 + (i - 1) * 270, 676
            local m = P.mods[it.mod]
            if m then
                if it.sold then
                    T.text("Vendida", x - 30, y - 8, "ui", 15, T.faint)
                else
                    local over = not st.done and T.inside(x - 30, y - 34, 240, 68, app.mx, app.my) and not app.modal
                    V.poker(it, x, y - (over and 4 or 0), 46, {glow = over and m.color or nil})
                    T.text(m.name, x + 34, y - 26, "ui", 16, m.color, 120)
                    price(app, fichas, x + 100, y - 2, it.price)
                    if over then T.tooltip(app, "Carta " .. m.name, m.text) end
                    if not st.done and not busy then
                        T.hit(app, x - 30, y - 34, 240, 68, function()
                            if fichas < it.price then app:notify("No tienes fichas suficientes."); app:play("error"); return end
                            app:confirmBuy("Carta " .. m.name, it.price .. " fichas", function() S.act({type = "buy", kind = "poker", index = i}); app:play("buy") end)
                        end)
                    end
                end
            end
        end
    end
    X.update(ps.fx, app.dt or 0)
    X.draw(ps.fx)
end

-- Sucesos ----------------------------------------------------------------------------------
local BX, BY, BW, BH = 520, 138, 700, 250

local function drawPicture(app, ev)
    T.color({0,0,0}, .5); g.rectangle("fill", 66, 106, 420, 540, 16, 16)
    local pic = T.pixelCover("art/eventos/" .. ev.id .. ".png", 140, 180)
    if pic then T.color({1,1,1}); g.draw(pic, 60, 96, 0, 3, 3)
    elseif ev.art then V.art(ev.art, 60, 96, 420, 540, .4) end
    T.vgrad(60, 96, 420, 90, {0,0,0}, .45)
    T.vgrad(60, 456, 420, 180, {0,0,0}, .85, true)
    local fl = .5 + .5 * math.sin(app.t * 2.3) * math.sin(app.t * 1.1)
    T.glow(270, 600, 190, T.gold, .08 + .06 * fl)
    g.setLineWidth(3); T.rrect(52, 88, 436, 556, 16, T.goldDk, .95, "line")
    g.setLineWidth(1); T.rrect(60.5, 96.5, 419, 539, 12, T.gold, .8, "line")
    for _, p in ipairs({{52, 88}, {488, 88}, {52, 644}, {488, 644}}) do T.star(p[1], p[2], 10, T.gold, 1) end
    if ev.kicker then
        T.panel(110, 596, 320, 40, {r = 8, fill = {.06,.04,.09}, border = T.goldDk, alpha = .94})
        T.spaced(ev.kicker, 120, 608, "ui", 13, T.gold, 300, "center", .18)
    end
end

local function dialogueBox(app, S, ev, text, fin)
    local sp = ev.who and K.speakers[ev.who]
    T.panel(BX, BY, BW, BH, {r = 14, fill = {.07,.05,.10}, border = T.goldDk, gold = true})
    if sp then
        V.roundPortrait(BX + 84, BY + 110, 38, T.goldDk, sp.path, sp.art, 1)
        T.text(sp.name, BX + 160, BY + 16, "display", 24, T.gold)
        T.text(sp.tag, BX + 162, BY + 48, "ui", 14, T.muted)
        T.rule(BX + 160, BY + 76, BW - 190, T.goldDk, .8)
        T.text("«" .. (text or "") .. "»", BX + 160, BY + 88, "body", 17, T.paper, BW - 190)
    else
        T.divider(BX + 40, BY + 24, BW - 80, T.gold, .8)
        local n, lh = T.lines(text or "", "italic", 18, BW - 96)
        T.text(text or "", BX + 48, BY + 40 + math.max(0, (BH - 56 - n * lh) / 2), "italic", 18, {.84,.80,.90}, BW - 96)
    end
end

function M.event(S, app)
    local v = S.view
    local ev = v.event
    local ps = S.ps
    B.draw(app, "event", .3)
    CU.topBar(app, S, {leave = function() CU.confirmLeave(app, function() S.leave() end) end})
    if not ev then return end
    ps.fx = ps.fx or X.new(app)
    local busy = S.client:busy()
    local sub = ev.sub
    local needPick = ev.stage == "result" and sub and not sub.done
    -- elección de carta del suceso (misma animación que el botín)
    if needPick and sub.mode == "pick" then
        T.shadowText(ev.title, 0, 70, "display", 40, T.gold, T.W, "center")
        ps.pk = ps.pk or CP.new(app)
        CP.draw(app, ps.pk, {cards = sub.choices, y = 250, taken = ps.takenIdx, noSkip = true, fx = ps.fx, helpX = 1066, helpY = 300,
            pickText = "Elige una carta para tu mazo",
            take = function(i, cd)
                ps.takenIdx = i
                S.act({type = "event_sub", index = i}, function(ok) if not ok then ps.takenIdx = nil; ps.pk.picked = nil end end)
                return false
            end})
        X.update(ps.fx, app.dt or 0); X.draw(ps.fx)
        return
    end
    if needPick and not app.modal and not ps.opened then
        ps.opened = true
        local cards = v.me.deck or {}
        U.openDeck(app, {title = sub.mode == "dup" and "Duplicar una carta" or "Quitar una carta",
            subtitle = sub.mode == "dup" and "Elige la carta que quieres copiar." or "Elige la carta que quieres sacar de tu mazo.",
            forced = true, cancel = function() ps.opened = false end, cards = cards,
            pickLabel = "Haz clic en una carta.",
            onPick = function(i) app.modal = nil; S.act({type = "event_sub", index = i}) end})
    end
    drawPicture(app, ev)
    T.shadowText(ev.title or "Misterio", BX, 66, "display", 38, T.gold, 690)
    T.divider(BX, 124, BW, T.gold, .9)
    if ev.stage == "vote" then
        dialogueBox(app, S, ev, ev.say, false)
        local counts = {}
        for uid, idx in pairs(ev.votes or {}) do counts[idx] = counts[idx] or {}; counts[idx][#counts[idx] + 1] = uid end
        local mineIdx = (ev.votes or {})[v.you]
        T.text("Votad una opción: gana la más votada y el empate lo decide el azar.", BX, 396, "ui", 14, T.muted, BW)
        for i, opt in ipairs(ev.opts or {}) do
            local yy = 416 + (i - 1) * 56
            local list = counts[i] or {}
            table.sort(list)
            T.button(app, "ev_opt" .. i, opt.label, BX, yy, 400, 48, (not busy) and function() S.act({type = "event_vote", index = i}) end or nil,
                {size = 17, selected = mineIdx == i})
            CU.voteBubbles(app, S, list, BX + 400 + 14 + (#list * 30) / 2, yy + 24, 26, S.voteT)
            if opt.hint and opt.hint ~= "" then
                T.text(opt.hint, BX + 410 + 124, yy + 6, "ui", 14, T.muted, 186)
            end
        end
        local rdv = {}
        for uid in pairs(ev.votes or {}) do rdv[uid] = true end
        CU.readyRow(app, S, BX, 650, 34, rdv)
    else
        dialogueBox(app, S, ev, ev.outcome or "", true)
        local res = ev.result or {}
        if res.text and res.text ~= "" then
            T.panel(BX, 404, BW, 56, {r = 10, fill = {.10,.07,.12}, border = res.failed and T.red or T.gold, alpha = .97})
            T.text(res.text, BX + 20, 416, "body", 17, res.failed and T.red or T.gold, BW - 40)
        end
        if res.card then V.card(res.card, false, 1130, 560, 150, {}) end
        local rd = ready(S, nil)
        local pend = 0
        for _, tm in ipairs(v.team) do
            rd[tm.user_id] = tm.ready and true or false
            if not rd[tm.user_id] and not tm.away and not tm.abandoned then pend = pend + 1 end
        end
        CU.readyRow(app, S, BX + 260, 604, 36, rd)
        local mineReady = false
        for _, tm in ipairs(v.team) do if tm.user_id == v.you then mineReady = tm.ready end end
        T.button(app, "ev_go", mineReady and "Esperando..." or "Seguir camino", BX, 600, 240, 50,
            (not mineReady and not busy and not needPick) and function() S.act({type = "event_continue"}) end or nil, {style = "gold", size = 19, pulse = not mineReady})
    end
    X.update(ps.fx, app.dt or 0)
    X.draw(ps.fx)
end

-- Final ------------------------------------------------------------------------------------
function M.finish(S, app)
    local v = S.view
    local res = v.result or {}
    local ps = S.ps
    B.draw(app, "summary", .3)
    ps.fx = ps.fx or X.new(app)
    local victory = res.victory
    local abandoned = res.reason == "abandoned"
    -- primero, la misma animación de final que el combate sin conexión (gran título, efectos y música); después, el resumen de la expedición
    local E = require("ui.endtitle")
    if not ps.endChecked then
        ps.endChecked = true
        if not abandoned then
            ps.endfx = E.new(app, {win = victory and true or false, dur = 2.8,
                sub = victory and "Lo habéis hecho juntos." or "Habéis caído. Conserváis parte del oro ganado."})
        end
    end
    if ps.endfx then
        if E.active(app, ps.endfx) then E.draw(app, ps.endfx); return end
        ps.endfx = nil
        ps.t0 = app.t
    end
    local k = math.min(1, (app.t - ps.t0) / .7)
    local title = victory and "Expedición cumplida" or abandoned and "Expedición abandonada" or "La expedición termina aquí"
    local col = victory and T.gold or (abandoned and T.muted or T.red)
    T.glow(T.W / 2, 150, 380, col, .22 * k)
    T.shadowText(title, 0, 60 - (1 - k) * 24, "display", 54, col, T.W, "center", k)
    local sub = victory and "Lo habéis hecho juntos." or abandoned and "Nadie recibe recompensa y las apuestas se devuelven." or "Habéis caído. Conserváis parte del oro ganado."
    T.text(sub, 0, 130, "ui", 19, T.paper, T.W, "center", k)
    -- jugadores y oro
    local n = #v.team
    local pw, ph, gap = 330, 150, 16
    local gx = math.floor((T.W - (n * pw + (n - 1) * gap)) / 2)
    for i, tm in ipairs(v.team) do
        local e = math.max(0, math.min(1, (app.t - ps.t0 - .3 - i * .15) * 3))
        e = 1 - (1 - e) ^ 3
        local x, y = gx + (i - 1) * (pw + gap), 190 + (1 - e) * 30
        local oldA = T.gAlpha
        T.gAlpha = oldA * e
        T.panel(x, y, pw, ph, {r = 12, fill = {.08,.06,.11}, border = (victory and not tm.abandoned) and T.gold or T.line, gold = victory and not tm.abandoned, dark = .15})
        CU.avatar(app, tm.user_id, x + 16, y + 16, 64, 1, 0, tm.user_id == v.you)
        UI.userText(UI.fit(CU.name(tm.user_id, tm.seat), "display", 22, pw - 112), x + 94, y + 18, "display", 22, T.paper, pw - 112)
        T.text(tm.abandoned and "Se fue" or (victory and "Ganador" or "Caído"), x + 94, y + 52, "ui", 14, tm.abandoned and T.faint or (victory and T.green or T.muted))
        local gold = ((res.rewards or {})[tm.user_id] or {}).gold or 0
        local shown = math.floor(gold * math.min(1, math.max(0, (app.t - ps.t0 - .8) / 1.2)))
        T.rule(x + 16, y + 100, pw - 32, T.goldDk, .6)
        T.icon("coin", x + 34, y + 124, 12, T.gold)
        T.text("+" .. shown .. " de oro", x + 56, y + 112, "bold", 22, T.gold, pw - 70)
        T.gAlpha = oldA
    end
    -- resumen
    local st = res.stats or v.stats or {}
    local y = 190 + ph + 40
    T.panel(T.W / 2 - 360, y, 720, 150, {r = 12, fill = {.07,.05,.10}, border = T.goldDk, dark = .15})
    T.text("Vuestro viaje", T.W / 2 - 360, y + 14, "display", 24, T.gold, 720, "center")
    local items = {{"Duelos", st.duels or 0, "swords"}, {"Élites", st.elites or 0, "skull"}, {"Guardianes", st.bosses or 0, "crown"}, {"Lugares", st.floors or 0, "chest"}}
    for i, it in ipairs(items) do
        local cx = T.W / 2 - 360 + (i - .5) * 180
        T.icon(it[3], cx, y + 80, 18)
        T.text(tostring(it[2]), cx - 60, y + 98, "num", 22, T.paper, 120, "center")
        T.text(it[1], cx - 60, y + 124, "ui", 13, T.muted, 120, "center")
    end
    -- sin botón: clic / toque en cualquier sitio (no antes de que termine de entrar el resumen)
    T.tapAnywhere(app, "volver al menú online", (app.t - ps.t0 > .8) and function() S.exit() end or nil, 612, k)
    X.update(ps.fx, app.dt or 0)
    X.draw(ps.fx)
end

return M
