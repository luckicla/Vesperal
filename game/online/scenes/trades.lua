-- Bandeja de trueques (escena «trades»): app:go("trades", {back = "menu", open = <id de trueque>, tab = "in"|"out"|"history"}).
--   * izquierda: pestañas Recibidos / Enviados / Historial con la lista (con quién, qué das y qué recibes, cuánto le queda);
--   * derecha: el trueque elegido en dos columnas (lo que das / lo que recibes, con las cartas y el oro) y sus botones:
--     recibido y abierto: Aceptar (con confirmación), Contraofertar y Rechazar; enviado y abierto: Cancelar;
--     cerrado: Proponer otro. Si ya no se puede hacer (a alguien le falta algo) se dice qué y Aceptar queda apagado.
-- Datos y acciones: online/trades.lua (servidor 0038). Solo arte del juego (cartas, iconos de art/iconos, paneles).
require("online.i18n")
local T = require("ui.theme")
local VW = require("ui.ventana")
local B = require("ui.backdrop")
local U = require("ui.common")
local V = require("ui.cardview")
local C = require("data.cards")
local Lang = require("idioma")
local Auth = require("online.auth")
local Social = require("online.social")
local Cos = require("online.cosmetics")
local PV = require("online.profileview")
local UI = require("online.ui")
local I = require("online.i18n")
local Tr = require("online.trades")
local g = love.graphics
local S = {}

pcall(function() require("online.presence").registerScene("trades", "online", "Mirando sus trueques") end)

local LEFT = {x = 40, y = 112, w = 430, h = 588}
local RIGHT = {x = 486, y = 112, w = 754, h = 588}
local ROW = 80
local CW = 62
local STATUS = {
    open = {"Abierto", T.gold}, accepted = {"Trato hecho", T.green}, declined = {"Rechazado", T.red},
    cancelled = {"Cancelado", T.faint}, expired = {"Caducado", T.faint}, countered = {"Contraofertado", T.violet},
    failed = {"Fallido", T.red},
}
local VAR_LABEL = {foil = "Foil", full = "Full art"}
local VAR_COLOR = {foil = T.gold, full = T.violet}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

function S.enter(app, args)
    args = args or {}
    S.back, S.backArgs = args.back or "menu", args.backArgs
    if S.back == "trades" or S.back == "trade" then S.back = "menu" end
    S.t0 = app.t
    S.tab = args.tab or "in"
    S.sel = args.open
    S.scroll, S.target, S.contentH, S.viewH = 0, 0, 0, 0
    S.busy, S.msg = false, nil
    S.hv = {}
    S.loading = true
    Tr.refresh(function(ok)
        S.loading = false
        if not ok then S.err = "No se pudieron cargar tus trueques." end
        -- abre la pestaña del trueque pedido
        local t = S.sel and Tr.find(S.sel)
        if t then S.tab = (t.status ~= "open" and "history") or (t.mine and "out") or "in" end
    end)
    Tr.refreshHistory()
end

local function say(app, text, kind) S.msg, S.msgT, S.msgKind = text, app.t, kind or "ok" end
local function leave(app) app:go(S.back or "menu", S.backArgs) end

function S.list()
    if S.tab == "in" then return Tr.incoming() elseif S.tab == "out" then return Tr.outgoing() end
    return Tr.history or {}
end

function S.current()
    if S.sel then
        local t = Tr.find(S.sel)
        if t then return t end
    end
    return S.list()[1]
end

function S.update(app, dt)
    local max = math.max(0, S.contentH - S.viewH)
    S.target = clamp(S.target, 0, max)
    S.scroll = S.scroll + (S.target - S.scroll) * math.min(1, dt * 14)
    if S.msg and app.t - S.msgT > 5 then S.msg = nil end
end

-- Texto de lo que impide un trueque abierto (desde tu lado).
local function problemText(t)
    local p = t.problem
    if not p or p == "" then return nil end
    local theyGive = (t.mine and "to") or "from"     -- quién es «el otro»
    local other = Social.nameOf(t.partner)
    if p == theyGive .. "_lacks_card" then return I.f("%s ya no tiene todas las cartas del trueque.", other) end
    if p == theyGive .. "_lacks_gold" then return I.f("%s ya no tiene el oro del trueque.", other) end
    if p:find("_lacks_card$") then return I.tr("Ya no tienes todas las cartas del trueque.") end
    if p:find("_lacks_gold$") then return I.tr("Ya no tienes el oro del trueque.") end
    return I.tr("Ahora mismo no se puede hacer.")
end
S.problemText = problemText

-- Fila de la lista
local function drawRow(app, t, x, y, w, vp)
    local over = T.inside(x, y, w, ROW - 6, app.mx, app.my) and T.inside(vp.x, vp.y, vp.w, vp.h, app.mx, app.my) and not app.blockHover and not app.modal
    local cur = S.current()
    local selected = cur and cur.id == t.id
    local hv = S.hv[t.id] or 0
    hv = hv + (((over or selected) and 1 or 0) - hv) * math.min(1, app.dt * 14)
    S.hv[t.id] = hv
    T.rrect(x, y, w, ROW - 6, 8, T.mix({.10,.07,.15}, {.17,.12,.23}, hv), .96)
    T.rrect(x + .5, y + .5, w - 1, ROW - 7, 8, selected and T.gold or T.mix(T.line, T.goldDk, hv), 1, "line")
    Cos.avatar(app, x + 10, y + 12, 46, PV.eqOf(t.partner or {}).frame, 1, hv, t.partner)
    local nameW = w - 76 - 96
    UI.userText(UI.fit(Social.nameOf(t.partner), "bold", 17, nameW), x + 68, y + 9, "bold", 17, T.paper, nameW)
    local sd = Tr.sides(t)
    T.text(I.tr("Das") .. " " .. Tr.summary(sd.give, sd.giveGold), x + 68, y + 32, "ui", 13, T.muted, w - 80)
    T.text(I.tr("Recibes") .. " " .. Tr.summary(sd.want, sd.wantGold), x + 68, y + 50, "ui", 13, T.gold, w - 80)
    local st = STATUS[t.status] or {t.status, T.muted}
    local right = t.status == "open" and (Tr.timeLeft(t) or "") or I.tr(st[1])
    T.text(right, x + w - 104, y + 10, "ui", 13, t.status == "open" and T.muted or st[2], 94, "right")
    if t.status == "open" and not t.mine then
        if t.can_accept then T.icon(Tr.icon("oferta"), x + w - 22, y + 50, 9, T.gold)
        else T.icon("lock", x + w - 22, y + 50, 8, T.faint) end
    end
    T.hit(app, x, y, w, ROW - 6, function() S.sel = t.id; pcall(function() app:play("tap") end) end, "tqs_row_" .. tostring(t.id))
end

local function drawList(app, x, y, w, h)
    local tabs = {{"in", I.tr("Recibidos") .. " " .. #Tr.incoming()}, {"out", I.tr("Enviados") .. " " .. #Tr.outgoing()}, {"history", "Historial"}}
    local tw = (w - 24 - 12) / 3
    for i, tb in ipairs(tabs) do
        T.button(app, "tqs_tab_" .. tb[1], tb[2], x + 12 + (i - 1) * (tw + 6), y + 12, tw, 36, function()
            S.tab = tb[1]; S.sel = nil; S.target = 0
            if tb[1] == "history" then Tr.refreshHistory() end
        end, {style = S.tab == tb[1] and "normal" or "ghost", size = 15, selected = S.tab == tb[1]})
    end
    local ly, lh = y + 60, h - 72
    local vp = {x = x + 10, y = ly, w = w - 20, h = lh}
    S.vp, S.viewH = vp, lh
    local items = S.list()
    S.contentH = #items * ROW
    if (S.loading and not Tr.loaded) or (S.tab == "history" and Tr.history == nil) then
        T.text(I.tr("Cargando") .. string.rep(".", math.floor(app.t * 2.5) % 4), x, ly + 60, "ui", 16, T.muted, w, "center")
        return
    end
    if #items == 0 then
        local empty = S.tab == "in" and "Nadie te ha propuesto ningún trueque todavía." or
            (S.tab == "out" and "No tienes propuestas abiertas." or "Aún no has cerrado ningún trueque.")
        T.icon(Tr.icon("trueque"), x + w / 2, ly + 70, 22, T.faint, .6)
        T.text(empty, x + 30, ly + 110, "ui", 16, T.muted, w - 60, "center")
        T.text("Abre el perfil de un jugador y pulsa «Proponer trueque».", x + 30, ly + 160, "ui", 14, T.faint, w - 60, "center")
        return
    end
    U.scissorVirtual(vp.x, vp.y, vp.w, vp.h)
    local hits0 = #app.hits
    for i, t in ipairs(items) do
        local ry = ly + (i - 1) * ROW - S.scroll
        if ry + ROW >= ly and ry <= ly + lh then drawRow(app, t, x + 12, ry, w - 24 - (S.contentH > lh and 8 or 0), vp) end
    end
    g.setScissor()
    require("online.friendspanel").clipHits(app, hits0, vp)
end

-- Cartas de un lado en una rejilla pequeña, con su oro.
local function drawSide(app, title, icon, lines, gold, x, y, w, h, accent)
    T.rrect(x, y, w, h, 8, {.04,.03,.065}, .92)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, T.line, .7, "line")
    T.icon(icon, x + 22, y + 22, 10, accent)
    T.text(title, x + 40, y + 9, "display", 22, accent, w - 50)
    local cols = math.max(1, math.floor((w - 16) / 78))
    local cellW = (w - 16) / cols
    local ch = CW * 1.4
    local gy = y + 46
    local maxRows = math.max(1, math.floor((h - 46 - 52) / (ch + 26)))
    local shown = 0
    local hovered
    for i, l in ipairs(lines) do
        local r, c = math.floor((i - 1) / cols), (i - 1) % cols
        if r < maxRows then
            shown = i
            local cx = x + 8 + c * cellW + cellW / 2
            local cy = gy + r * (ch + 26) + ch / 2
            V.card(l.card_id, false, cx, cy, CW, {shadow = false, foil = l.variant == "foil", full = l.variant == "full",
                foilStyle = type(l.attrs) == "table" and l.attrs.style or nil})
            if (tonumber(l.qty) or 1) > 1 then
                local s = "×" .. l.qty
                T.rrect(cx + CW / 2 - 24, cy - ch / 2 - 6, 28, 20, 9, {.03,.02,.05}, .95)
                T.text(s, cx + CW / 2 - 24, cy - ch / 2 - 4, "bold", 13, T.gold, 28, "center")
            end
            if VAR_LABEL[l.variant] then T.text(VAR_LABEL[l.variant], cx - cellW / 2, cy + ch / 2 + 3, "bold", 11, VAR_COLOR[l.variant], cellW, "center") end
            if T.inside(cx - CW / 2, cy - ch / 2, CW, ch, app.mx, app.my) and not app.modal then hovered = l end
        end
    end
    if shown < #lines then
        T.text(I.f("y %d más", #lines - shown), x + 10, y + h - 74, "ui", 13, T.muted, w - 20, "right")
    end
    if #lines == 0 then T.text("Ninguna carta", x + 10, gy + 40, "ui", 15, T.faint, w - 20, "center") end
    -- oro
    local oy = y + h - 46
    T.rrect(x + 10, oy, w - 20, 36, 7, {.06,.045,.09}, 1)
    T.icon("coin", x + 30, oy + 18, 9, T.gold, gold > 0 and 1 or .35)
    T.text(gold > 0 and I.f("%d de oro", gold) or I.tr("Sin oro"), x + 46, oy + 8, "bold", 17, gold > 0 and T.gold or T.faint, w - 70)
    if hovered then
        local card = C.byId[hovered.card_id]
        T.tooltip(app, Lang.tr(card and card.name or hovered.card_id),
            (VAR_LABEL[hovered.variant] and (I.tr(VAR_LABEL[hovered.variant]) .. " · ") or "") .. I.f("%d copias", tonumber(hovered.qty) or 1), {w = 220})
    end
end

local function confirmAccept(app, t)
    local prev = app.modal
    local function close() app.modal = prev end
    local sd = Tr.sides(t)
    app.modal = {
        outside = close,
        draw = function()
            VW.dim(app, .72)
            local w, h = 520, 250
            local x0, y0 = T.W / 2 - w / 2, T.H / 2 - h / 2
            VW.begin(app, x0, y0, w, h)
            T.icon(Tr.icon("trato"), x0 + w / 2, y0 + 40, 20, T.gold)
            T.text("¿Cerrar el trato?", x0 + 20, y0 + 66, "display", 28, T.gold, w - 40, "center")
            T.text(I.tr("Das") .. ": " .. Tr.summary(sd.give, sd.giveGold), x0 + 30, y0 + 110, "ui", 16, T.paper, w - 60, "center")
            T.text(I.tr("Recibes") .. ": " .. Tr.summary(sd.want, sd.wantGold), x0 + 30, y0 + 134, "ui", 16, T.gold, w - 60, "center")
            VW.button(app, "tqs_no", "Cancelar", T.W / 2 - 210, y0 + h - 70, 200, 50, close, {style = "ghost", size = 17})
            VW.button(app, "tqs_yes", "Aceptar", T.W / 2 + 10, y0 + h - 70, 200, 50, function()
                close()
                S.busy = true
                Tr.respond(t.id, true, function(ok, data, msg)
                    S.busy = false
                    if ok and type(data) == "table" and data.status == "accepted" then
                        app:notify(I.tr("¡Trato hecho! Las cartas y el oro ya son tuyos."), T.gold)
                        pcall(function() app:play("chord") end)
                        S.tab, S.sel = "history", data.id
                        Tr.refreshHistory()
                    elseif ok and type(data) == "table" then
                        say(app, I.tr("Ese trueque ha caducado."), "err"); Tr.refreshHistory()
                    else say(app, msg, "err"); Tr.refresh() end
                end)
            end, {style = "gold", size = 18, icon = Tr.icon("trato")})
        end,
    }
end
S.confirmAccept = confirmAccept

local function act(app, fn, okText)
    if S.busy then return end
    S.busy = true
    fn(function(ok, data, msg)
        S.busy = false
        if ok then say(app, okText, "ok"); Tr.refreshHistory() else say(app, msg, "err") end
    end)
end

local function drawDetail(app, x, y, w, h)
    local t = S.current()
    if not t then
        T.icon(Tr.icon("oferta"), x + w / 2, y + h / 2 - 40, 26, T.faint, .5)
        T.text("Elige un trueque de la lista.", x, y + h / 2, "ui", 18, T.muted, w, "center")
        return
    end
    local p = t.partner or {}
    Cos.avatar(app, x + 24, y + 20, 54, PV.eqOf(p).frame, 1, 0, p)
    T.text(t.mine and "Tu propuesta a" or "Propuesta de", x + 92, y + 18, "ui", 15, T.muted, 300)
    UI.userText(UI.fit(Social.nameOf(p), "display", 28, 360), x + 92, y + 36, "display", 28, T.paper, 360)
    PV.hit(app, p, x + 20, y + 16, 62, 62)
    local st = STATUS[t.status] or {t.status, T.muted}
    local stw = T.width(st[1], "bold", 15) + 28
    T.rrect(x + w - 24 - stw, y + 22, stw, 30, 15, {.03,.02,.05}, .95)
    T.rrect(x + w - 24 - stw + .5, y + 22.5, stw - 1, 29, 15, st[2], 1, "line")
    T.text(st[1], x + w - 24 - stw, y + 28, "bold", 15, st[2], stw, "center")
    if t.status == "open" then
        local left = Tr.timeLeft(t)
        if left then T.text(I.f("Caduca en %s", left), x + w - 224, y + 58, "ui", 13, T.muted, 200, "right") end
    end
    -- las dos columnas
    local sd = Tr.sides(t)
    local cy, chh = y + 94, h - 94 - 96
    local cw = (w - 48 - 16) / 2
    drawSide(app, "Lo que das", "bag", sd.give, sd.giveGold, x + 24, cy, cw, chh, T.paper)
    drawSide(app, "Lo que recibes", "chest", sd.want, sd.wantGold, x + 24 + cw + 16, cy, cw, chh, T.gold)
    local mx, my = x + w / 2, cy + 22
    T.rrect(mx - 20, my - 20, 40, 40, 20, {.03,.02,.05}, .95)
    g.setLineWidth(2); T.rrect(mx - 19, my - 19, 38, 38, 19, T.gold, 1, "line"); g.setLineWidth(1)
    T.icon(Tr.icon("trueque"), mx, my, 12, T.gold)
    -- avisos y botones
    local by = y + h - 84
    local note, ncol
    if S.msg then note, ncol = S.msg, S.msgKind == "err" and T.red or T.green
    elseif t.status == "open" then
        local pt = problemText(t)
        if pt then note, ncol = pt, T.red
        elseif t.mine then note, ncol = "Esperando su respuesta. Lo que ofreces queda reservado mientras tanto.", T.muted
        else note, ncol = "Al aceptar, el servidor comprueba que los dos seguís teniendo todo y hace el cambio de golpe.", T.muted end
    elseif t.parent_id and t.status == "accepted" then note, ncol = "Trato cerrado tras una contraoferta.", T.muted
    end
    if note then T.text(note, x + 24, by - 4, "ui", 14, ncol, w - 48, "center") end
    local bw, bh, gap = 200, 52, 14
    if t.status == "open" and not t.mine then
        local x1 = x + w / 2 - (bw * 3 + gap * 2) / 2
        T.button(app, "tqs_decline", "Rechazar", x1, by + 22, bw, bh, function()
            act(app, function(cb) Tr.respond(t.id, false, cb) end, I.tr("Trueque rechazado."))
        end, {style = "ghost", size = 17, disabled = S.busy})
        T.button(app, "tqs_counter", "Contraofertar", x1 + bw + gap, by + 22, bw, bh, function()
            if Tr.canOpenFrom(app) then app:go("trade", {counter = t, back = "trades"}) end
        end, {style = "normal", size = 17, disabled = S.busy, icon = Tr.icon("oferta")})
        T.button(app, "tqs_accept", "Aceptar", x1 + 2 * (bw + gap), by + 22, bw, bh, function() confirmAccept(app, t) end,
            {style = "gold", size = 18, disabled = S.busy or not t.can_accept, icon = Tr.icon("trato"), pulse = t.can_accept})
    elseif t.status == "open" and t.mine then
        T.button(app, "tqs_cancel", "Cancelar propuesta", x + w / 2 - 130, by + 22, 260, bh, function()
            act(app, function(cb) Tr.cancel(t.id, cb) end, I.tr("Propuesta cancelada."))
        end, {style = "danger", size = 17, disabled = S.busy})
    elseif p.id then
        T.button(app, "tqs_again", "Proponer otro", x + w / 2 - 130, by + 22, 260, bh, function()
            app:go("trade", {partner = p, back = "trades"})
        end, {style = "normal", size = 17, icon = Tr.icon("trueque")})
    end
end

function S.draw(app)
    B.draw(app, "menu", .35)
    local k = app.data.options.motion and ease((app.t - S.t0) / .35) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    T.icon(Tr.icon("trueque"), 78, 62, 20, T.gold)
    T.text("Trueques", 108, 32, "display", 42, T.gold)
    T.text("Lo que te proponen, lo que propones tú y lo que ya se cerró.", 110, 84, "ui", 17, T.muted)
    T.button(app, "tqs_back", "Volver", 1110, 38, 130, 42, function() leave(app) end, {style = "ghost", size = 17})
    if not Auth.loggedIn() then
        T.text("Inicia sesión para ver tus trueques.", 0, 340, "ui", 20, T.paper, T.W, "center")
        T.gAlpha = old
        return
    end
    local dy = (1 - k) * 14
    T.panel(LEFT.x, LEFT.y + dy, LEFT.w, LEFT.h, {})
    drawList(app, LEFT.x, LEFT.y + dy, LEFT.w, LEFT.h)
    T.panel(RIGHT.x, RIGHT.y + dy, RIGHT.w, RIGHT.h, {gold = true})
    drawDetail(app, RIGHT.x, RIGHT.y + dy, RIGHT.w, RIGHT.h)
    if S.err and not Tr.loaded then T.text(S.err, LEFT.x, LEFT.y + 200, "ui", 15, T.red, LEFT.w, "center") end
    T.gAlpha = old
end

function S.wheelmoved(app, dx, dy)
    local vp = S.vp
    if vp and T.inside(vp.x, vp.y, vp.w, vp.h, app.mx, app.my) then
        S.target = clamp(S.target - dy * 60, 0, math.max(0, S.contentH - S.viewH))
        return true
    end
end

function S.keypressed(app, key)
    if key == "escape" then leave(app); return true end
    if key == "left" or key == "right" then
        local order = {"in", "out", "history"}
        local i = 1
        for j, v in ipairs(order) do if v == S.tab then i = j end end
        i = clamp(i + (key == "right" and 1 or -1), 1, 3)
        S.tab, S.sel = order[i], nil
        return true
    end
end

return S
