-- Sucesos de la Vigilia: escenas de diálogo por pasos (guion en data/sucesos.lua).
-- El perfil guarda un registro (app.data.lore: f = marcas de secretos, n = visitas por suceso)
-- para que los personajes recuerden y digan cosas distintas en partidas siguientes.
local utf8 = require("utf8")
local T = require("ui.theme")
local V = require("ui.cardview")
local B = require("ui.backdrop")
local U = require("ui.common")
local X = require("ui.fx")
local CP = require("ui.cardpick")
local K = require("data.content")
local C = require("data.cards")
local R = require("logic.run")
local P = require("data.poker")
local Lang = require("idioma")
local g = love.graphics
local S = {}

local BX, BY, BW, BH = 520, 138, 700, 250
local FALLBACK = {say="Sigues tu camino.", fin=true}

-- Registro del perfil -----------------------------------------------------
local function lore(app)
    local l = app.data.lore
    if type(l) ~= "table" then l = {}; app.data.lore = l end
    if type(l.f) ~= "table" then l.f = {} end
    if type(l.n) ~= "table" then l.n = {} end
    return l
end

local function context(app)
    local run, l = app.data.run, lore(app)
    local n = l.n[run.event] or 1
    return {run=run, hp=run.hp, max=run.max, fichas=run.fichas, act=run.act,
        boss=R.enemyAct(run), n=n, v=(n - 1) % 3 + 1,
        f=function(k) return l.f[k] == true end,
        won=run.betHand ~= nil and P.evaluate(run.betHand).order >= 2}
end

local function setFlags(app, list)
    if not list then return end
    local l = lore(app)
    for _, k in ipairs(list) do l.f[k] = true end
end

local function curEvent(app)
    local run = app.data.run
    return run and K.eventById[run.event]
end

local function curNode(app)
    local ev, run = curEvent(app), app.data.run
    if not ev then return FALLBACK end
    return ev.nodes[run.evNode] or FALLBACK
end

local function enterNode(app, id)
    local run = app.data.run
    local ev = curEvent(app)
    if not (ev and ev.nodes[id]) then id = "_fin" end
    run.evNode = id
    local nd = ev.nodes[id] or FALLBACK
    setFlags(app, nd.set)
    S.t0 = app.t
    S.doneT = nil
    S.skip = false
    app:save()
end

local function leave(app)
    local run = app.data.run
    run.stopResult = nil
    run.event = nil
    run.evNode, run.evResult, run.evCardId, run.evPick, run.evSub = nil, nil, nil, nil, nil
    run.betHand = nil
    run.screen = "map"; app:save(); app:go("map")
end

-- Texto, retratos y requisitos ----------------------------------------------
local function textOf(nd, c)
    local s = nd.say
    if type(s) == "function" then s = s(c) end
    return s or ""
end

local function reqOk(run, opt)
    if opt.fichas and run.fichas < opt.fichas then return false, "Te faltan fichas." end
    if opt.cards and #run.cards < opt.cards then return false, "Tu mazo es demasiado pequeño." end
    if opt.hp and run.hp < opt.hp then return false, "Tu vida es demasiado baja." end
    if opt.noRelic and R.hasRelic(run, opt.noRelic) then return false, "Ya lo llevas contigo." end
    if opt.upg and #R.upgradeable(run) == 0 then return false, "No hay cartas que mejorar." end
    return true
end

local function visible(opt, c)
    if opt.ifFlag and not c.f(opt.ifFlag) then return false end
    if opt.ifNot and c.f(opt.ifNot) then return false end
    return true
end

-- Escritura letra a letra con pausas en la puntuación. Se envuelve el texto completo y se
-- revela por líneas, así las palabras no saltan de renglón mientras aparecen.
local function prepare(app, nd, c, sp)
    local run = app.data.run
    local raw = Lang.tr(textOf(nd, c))
    if sp then raw = "«" .. raw .. "»" end
    local key = run.evNode .. "|" .. Lang.lang .. "|" .. raw
    if S.cache and S.cache.key == key then return S.cache end
    local w = sp and (BW - 190) or (BW - 96)
    local avail = BH - (sp and 100 or 56)
    local kind = sp and "body" or "italic"
    local chosen
    for _, size in ipairs({19, 17, 15}) do
        local f = T.font(kind, size)
        local _, lines = f:getWrap(raw, w)
        local lh = f:getHeight() * 1.12
        chosen = {size=size, lines=lines, lh=lh}
        if #lines * lh <= avail then break end
    end
    local cum, t, idx = {}, 0, 0
    for _, line in ipairs(chosen.lines) do
        for _, cp in utf8.codes(line) do
            local ch = utf8.char(cp)
            idx = idx + 1
            t = t + 1 / 58
            if ch == "." or ch == "?" or ch == "!" then t = t + .24
            elseif ch == "," or ch == ";" or ch == ":" then t = t + .09 end
            cum[idx] = t
        end
    end
    chosen.cum, chosen.total, chosen.key, chosen.w, chosen.kind = cum, idx, key, w, kind
    S.cache = chosen
    return chosen
end

local function revealed(app, tx)
    if S.skip then return tx.total end
    local el = app.t - (S.t0 or app.t)
    local n = 0
    for i = 1, tx.total do
        if tx.cum[i] <= el then n = i else break end
    end
    return n
end

-- Dibuja texto ya traducido sin volver a traducirlo (T.text traduce lo que recibe).
local function rawText(s, x, y, kind, size, c, a)
    local old = Lang.lang
    Lang.lang = "es"
    T.text(s, x, y, kind, size, c, nil, nil, a)
    Lang.lang = old
end

local function drawTyped(tx, n, x, y, color)
    local left = n
    for i, line in ipairs(tx.lines) do
        local len = utf8.len(line) or #line
        local show = math.min(len, left)
        if show > 0 then
            local part = line
            if show < len then part = line:sub(1, (utf8.offset(line, show + 1) or (#line + 1)) - 1) end
            rawText(part, x, y + (i - 1) * tx.lh, tx.kind, tx.size, color)
        end
        left = left - len
        if left <= 0 then break end
    end
end

-- Escena ---------------------------------------------------------------------
function S.enter(app)
    S.fx = X.new(app)
    S.cache, S.skip, S.pk, S.needSub, S.doneT = nil, false, nil, false, nil
    S.t0 = app.t
    local run = app.data.run
    local ev = run and K.eventById[run.event]
    if not ev then return end
    if not run.evNode then
        local l = lore(app)
        l.n[ev.id] = (l.n[ev.id] or 0) + 1
        run.evResult, run.evCardId, run.evPick, run.evSub, run.stopResult = nil, nil, nil, nil, nil
        local c = context(app)
        enterNode(app, type(ev.start) == "function" and ev.start(c) or ev.start)
    end
    if run.evPick then S.pk = CP.new(app) end
    if run.evSub then S.needSub = true end
end

function S.update(app, dt)
    X.update(S.fx, dt)
    if math.random() < .06 and app.data.options.particles then
        X.embers(S.fx, 60, 330, 420, 280, T.gold, 1)
    end
end

local function openSub(app)
    local run = app.data.run
    local sub = run.evSub
    if not sub then return end
    U.openDeck(app, {title=sub.title or "Ofrenda", subtitle=sub.subtitle or "Elige una carta de tu mazo.", forced=true,
        cancel=function() run.evSub = nil; app:save() end,
        onPick=function(idx)
            local txt = R.resolveEvent(run, app.data, sub.after, idx)
            run.evSub = nil
            run.evResult = txt
            setFlags(app, sub.set)
            app:play("confirm")
            enterNode(app, sub.go)
        end})
end

local function advance(app)
    local run, c = app.data.run, context(app)
    local nd = curNode(app)
    local nx = nd.next
    if type(nx) == "function" then nx = nx(c) end
    if nx then run.evResult = nil; enterNode(app, nx) end
end

local function choose(app, opt)
    local run = app.data.run
    run.evResult, run.evCardId = nil, nil
    if not opt.fx then setFlags(app, opt.set); enterNode(app, opt.go); return end
    local txt, sub, cardId, kind = R.resolveEvent(run, app.data, opt.fx)
    if sub == "remove" or sub == "dup" then
        run.evSub = {kind=sub, go=opt.go, set=opt.set, after=opt.after or (sub == "remove" and "offer_card" or "dup_pay"),
            title=opt.deckTitle, subtitle=opt.deckSub}
        app:save()
        openSub(app)
    elseif sub == "pick" then
        run.evPick = {cards=R.cardChoices(run, app.data, kind or "elite"), go=opt.go, pre=txt, set=opt.set}
        S.pk = CP.new(app)
        app:save()
    else
        run.evResult, run.evCardId = txt, cardId
        setFlags(app, opt.set)
        X.burst(S.fx, app.mx, app.my, T.gold, 26, 200, .8, 6)
        app:play("confirm")
        enterNode(app, opt.go)
    end
end

function S.mousepressed(app, x, y, b)
    if b ~= 1 or app.trans or S.pk or app.modal then return false end
    for _, h in ipairs(app.hits) do
        if T.inside(h.x, h.y, h.w, h.h, x, y) then return false end
    end
    local run = app.data.run
    if not (run and run.evNode and curEvent(app)) then return false end
    local tx = S.cache
    if tx and revealed(app, tx) < tx.total then S.skip = true; return true end
    local nd = curNode(app)
    if nd.next then advance(app); return true end
    return false
end

function S.keypressed(app, key)
    if key ~= "space" and key ~= "return" then return false end
    return S.mousepressed(app, -1, -1, 1)
end

-- Marco de la ilustración ---------------------------------------------------
local function drawPicture(app, ev)
    T.color({0,0,0}, .5); g.rectangle("fill", 66, 106, 420, 540, 16, 16)
    local pic = T.pixelCover(ev.pic or ("art/eventos/" .. ev.id .. ".png"), 140, 180)
    if pic then
        T.color({1,1,1})
        g.draw(pic, 60, 96, 0, 3, 3)
    else
        V.art(ev.art, 60, 96, 420, 540, .4)
    end
    T.vgrad(60, 96, 420, 90, {0,0,0}, .45)
    T.vgrad(60, 456, 420, 180, {0,0,0}, .85, true)
    local fl = .5 + .5 * math.sin(app.t * 2.3) * math.sin(app.t * 1.1)
    T.glow(270, 600, 190, T.gold, .08 + .06 * fl)
    -- doble marco dorado con adornos en las esquinas
    g.setLineWidth(3); T.rrect(52, 88, 436, 556, 16, T.goldDk, .95, "line")
    g.setLineWidth(1); T.rrect(60.5, 96.5, 419, 539, 12, T.gold, .8, "line")
    for _, p in ipairs({{52, 88}, {488, 88}, {52, 644}, {488, 644}}) do
        T.star(p[1], p[2], 10, T.gold, 1)
    end
    if ev.kicker then
        T.panel(110, 596, 320, 40, {r=8, fill={.06,.04,.09}, border=T.goldDk, alpha=.94})
        T.spaced(ev.kicker, 120, 608, "ui", 13, T.gold, 300, "center", .18)
    end
end

-- Caja de diálogo ---------------------------------------------------------------
local function drawBox(app, nd, c)
    local sp = nd.who and K.speakers[nd.who]
    T.panel(BX, BY, BW, BH, {r=14, fill={.07,.05,.10}, border=T.goldDk, gold=true})
    local tx = prepare(app, nd, c, sp ~= nil)
    local n = revealed(app, tx)
    if n >= tx.total and not S.doneT then S.doneT = app.t end
    if sp then
        V.roundPortrait(BX + 84, BY + 110, 38, T.goldDk, sp.path, sp.art, 1)
        T.text(sp.name, BX + 160, BY + 16, "display", 24, T.gold)
        T.text(sp.tag, BX + 162, BY + 48, "ui", 14, T.muted)
        T.rule(BX + 160, BY + 76, BW - 190, T.goldDk, .8)
        drawTyped(tx, n, BX + 160, BY + 88, T.paper)
    else
        T.divider(BX + 40, BY + 24, BW - 80, T.gold, .8)
        local h = #tx.lines * tx.lh
        drawTyped(tx, n, BX + 48, BY + 40 + math.max(0, (BH - 56 - h) / 2), {.84,.80,.90})
    end
    local done = n >= tx.total
    if done and nd.next then
        local p = .5 + .5 * math.sin(app.t * 4)
        T.color(T.gold, .5 + .5 * p)
        g.polygon("fill", BX + BW - 40, BY + BH - 30, BX + BW - 24, BY + BH - 30, BX + BW - 32, BY + BH - 18)
        T.text("Toca para continuar", BX + BW - 250, BY + BH - 32, "ui", 13, T.faint, 190, "right")
    end
    return done
end

local function drawResult(app, run, w)
    if not run.evResult then return 0 end
    T.panel(BX, 404, w, 50, {r=10, fill={.10,.07,.12}, border=T.gold, alpha=.97})
    T.text(run.evResult, BX + 20, 416, "body", 17, T.gold, w - 40)
    return 66
end

local function drawOptions(app, run, nd, c, k)
    local y = 408 + (run.evResult and 62 or 0)
    local list = {}
    for _, opt in ipairs(nd.opts) do if visible(opt, c) then list[#list+1] = opt end end
    T.gAlpha = k
    for i, opt in ipairs(list) do
        local ok, why = reqOk(app.data.run, opt)
        local yy = y + (1 - k) * 12
        T.button(app, "ev_opt" .. i, opt.label, BX, yy, 470, 48, (ok and k > .6) and function() choose(app, opt) end or nil, {size=18})
        local hint = (not ok) and why or opt.hint
        if hint and hint ~= "" then
            T.text(hint, BX + 486, yy + 6, "ui", 15, ok and T.muted or T.red, 214)
        end
        y = y + 58
    end
    T.gAlpha = 1
end

-- Elección de carta (misma animación que la recompensa) ----------------------------------
local function drawPick(app, run, ev)
    local pk = run.evPick
    T.shadowText(ev.title, 0, 76, "display", 44, T.gold, T.W, "center")
    CP.draw(app, S.pk, {cards=pk.cards, y=250, taken=pk.taken, noSkip=true, fx=S.fx, helpX=1066, helpY=300,
        pickText=ev.pickText or "Elige una carta para tu mazo",
        take=function(i, cd)
            local isNew = R.addCard(run, app.data, cd)
            pk.taken = i
            local name = C.byId[cd.id].name
            run.evResult = (pk.pre and (pk.pre .. " ") or "") .. "Guardas «" .. name .. "» en tu mazo." .. (isNew and " Es nueva en tu álbum." or "")
            return isNew
        end})
    if pk.taken then
        T.button(app, "ev_pickgo", "Continuar", T.W / 2 - 115, 640, 230, 52, function()
            local go = pk.go
            run.evPick = nil
            S.pk = nil
            setFlags(app, pk.set)
            enterNode(app, go)
        end, {style="gold", size=20, pulse=true})
    end
end

function S.draw(app)
    local run = app.data.run
    local ev = curEvent(app)
    B.draw(app, "event", .3)
    U.runBar(app)
    if not ev or not run.evNode then return end
    if S.needSub and not app.modal then S.needSub = false; openSub(app) end
    if run.evPick and S.pk then
        drawPick(app, run, ev)
        X.draw(S.fx)
        return
    end
    drawPicture(app, ev)
    T.shadowText(ev.title, BX, 66, "display", 38, T.gold)
    T.divider(BX, 124, BW, T.gold, .9)
    local c = context(app)
    local nd = curNode(app)
    local done = drawBox(app, nd, c)
    if nd.fin then
        local w = run.evCardId and 480 or BW
        drawResult(app, run, w)
        if run.evCardId then V.card(run.evCardId, false, 1130, 560, 150, {}) end
        if run.betHand then
            for i, cd in ipairs(run.betHand) do V.poker(cd, 560 + (i - 1) * 70, 530, 60) end
        end
        if done then
            T.button(app, "ev_go", "Seguir camino", BX, 628, 240, 50, function() leave(app) end, {style="gold", size=19, pulse=true})
        end
    elseif nd.opts then
        drawResult(app, run, BW)
        if done then
            drawOptions(app, run, nd, c, math.min(1, (app.t - (S.doneT or app.t)) / .35))
        end
    else
        drawResult(app, run, BW)
    end
    X.draw(S.fx)
end

return S
