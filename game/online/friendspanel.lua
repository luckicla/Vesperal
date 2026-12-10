-- Panel de amigos reutilizable (lo usan la escena «friends» y la sala previa como panel lateral).
--
--   local FP = require("online.friendspanel")
--   local p = FP.new("amigos")                 -- una instancia por pantalla (guarda búsqueda, pestaña y desplazamiento)
--   p:enter(app)                               -- al abrir la pantalla / el panel
--   p:update(app, dt)                          -- cada fotograma
--   p:draw(app, x, y, w, h, ctx)               -- dentro de un rectángulo (el marco lo dibuja quien lo llama)
--   p:mousepressed(app, x, y, b) / p:mousereleased(app, x, y, b)   -- (devuelven true si se han usado)
--   p:textinput(app, text) / p:keypressed(app, key) / p:wheelmoved(app, dx, dy)
--   ctx = {room_id = id de TU sala (para Invitar), members = {user_id = true} de tu sala, inviteOnly = true,
--          onJoin = function(estadoDeSala), onProfile = function(user_id)}
--
-- Buscador con autocompletado (search_users con 0,35 s de espera), pestañas Amigos y Solicitudes (que incluye las
-- invitaciones a salas), lista con foto o inicial y estado en directo, Invitar / Unirse / Perfil / Quitar.
require("online.i18n")
local utf8 = require("utf8")
local T = require("ui.theme")
local VW = require("ui.ventana")
local U = require("ui.common")
local Social = require("online.social")
local Av = require("online.avatars")
local Cos = require("online.cosmetics")
local PV = require("online.profileview")
local UI = require("online.ui")
local Modes = require("online.modes")
local Api = require("online.api")
local I = require("online.i18n")
local Tr = require("online.trades")
local g = love.graphics

local FP = {}
FP.__index = FP

local ROW, GAP, EXTRA = 62, 6, 46
local DEBOUNCE = .35
local SB = 8                       -- ancho reservado a la barra de desplazamiento

function FP.new(id)
    return setmetatable({id = id or "fp", query = "", focus = false, results = nil, resultsErr = nil, searching = false,
        searchAt = nil, tab = "friends", scroll = 0, target = 0, expanded = nil, msg = nil, msgT = 0, msgKind = "ok",
        hv = {}, drag = nil, rects = {}, contentH = 0, viewH = 0, busy = {}}, FP)
end

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

function FP:enter(app)
    self.query, self.focus, self.results, self.resultsErr, self.searching = "", false, nil, nil, false
    self.searchAt, self.expanded, self.msg, self.scroll, self.target, self.drag = nil, nil, nil, 0, 0, nil
    self.t0 = app.t
    Social.refreshFriends()
    Social.refreshInvites()
    Tr.refresh()
end

function FP:setFocus(app, on)
    self.focus = on
    pcall(love.keyboard.setKeyRepeat, on)
    if app.mobile then pcall(love.keyboard.setTextInput, on) end
end

function FP:say(app, text, kind)
    self.msg, self.msgT, self.msgKind = text, app.t, kind or "ok"
end

-- Búsqueda -------------------------------------------------------------------------------------------------
function FP:runSearch(app)
    local q = self.query
    if #q < 2 then self.results, self.searching = nil, false; return end
    self.searching = true
    Social.search(q, function(ok, data)
        if q ~= self.query then return end
        self.searching = false
        if ok then self.results, self.resultsErr = data, nil
        else self.results, self.resultsErr = nil, data end
    end)
end

local function setQuery(self, app, q)
    if q == self.query then return end
    self.query = q
    self.scroll, self.target = 0, 0
    self.expanded = nil
    if #q < 2 then
        Social.cancelSearch()
        self.results, self.resultsErr, self.searching, self.searchAt = nil, nil, false, nil
    else
        self.searching = true
        self.searchAt = app.t + DEBOUNCE
        self.resultsErr = nil
    end
end

function FP:update(app, dt)
    Social.watching()
    if self.searchAt and app.t >= self.searchAt then self.searchAt = nil; self:runSearch(app) end
    if self.msg and app.t - self.msgT > 4 then self.msg = nil end
    self.scroll = self.scroll + (self.target - self.scroll) * math.min(1, dt * 14)
    if math.abs(self.target - self.scroll) < .3 then self.scroll = self.target end
end

-- Entrada ----------------------------------------------------------------------------------------------------
function FP:wantsKeyboard() return self.focus end

function FP:textinput(app, text)
    if not self.focus then return false end
    local q = self.query
    for _, cp in utf8.codes(text) do
        local c = utf8.char(cp):lower()
        if c:match("^[a-z0-9_]$") and #q < 16 then q = q .. c end
    end
    setQuery(self, app, q)
    return true
end

function FP:keypressed(app, key)
    if not self.focus then return false end
    if key == "backspace" then
        setQuery(self, app, self.query:sub(1, math.max(0, #self.query - 1)))
    elseif key == "escape" then
        if self.query ~= "" then setQuery(self, app, "") else self:setFocus(app, false) end
    elseif key == "return" or key == "kpenter" then
        if #self.query >= 2 then self.searchAt = nil; self:runSearch(app) end
        self:setFocus(app, false)
    elseif key == "v" and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
        local ok, clip = pcall(love.system.getClipboardText)
        if ok and clip then self:textinput(app, (clip:gsub("[\r\n]+", ""))) end
    elseif key == "f11" then
        return false
    end
    return true      -- mientras se escribe, ninguna otra tecla llega a la escena
end

function FP:wheelmoved(app, dx, dy)
    local r = self.rects.list
    if not r or not T.inside(r.x, r.y, r.w, r.h, app.mx, app.my) then return false end
    local max = math.max(0, self.contentH - self.viewH)
    self.target = math.max(0, math.min(max, self.target - dy * 60))
    return true
end

-- Arrastrar la lista con el ratón o el dedo: pulsar en la lista no es clic hasta soltar sin haberse movido.
function FP:mousepressed(app, x, y, b)
    local sf = self.rects.search
    if b == 1 and sf and T.inside(sf.x, sf.y, sf.w, sf.h, x, y) then
        -- el clic lo recoge la zona del campo (registrada al dibujar)
        return false
    end
    if self.focus and b == 1 then self:setFocus(app, false) end
    local r = self.rects.list
    if b == 1 and r and T.inside(r.x, r.y, r.w, r.h, x, y) and self.contentH > self.viewH then
        self.drag = {y = y, start = self.target, moved = false}
        return true
    end
    return false
end

function FP:mousereleased(app, x, y, b)
    local d = self.drag
    if not d then return false end
    self.drag = nil
    if not d.moved and b == 1 then app.clickHits(x, y) end
    return true
end

function FP:dragUpdate(app)
    local d = self.drag
    if not d then return end
    if not love.mouse.isDown(1) then self.drag = nil; return end
    local dy = app.my - d.y
    if math.abs(dy) > 8 then d.moved = true end
    if d.moved then
        local max = math.max(0, self.contentH - self.viewH)
        self.target = math.max(0, math.min(max, d.start - dy))
        self.scroll = self.target
    end
end

-- Contenido -------------------------------------------------------------------------------------------------------
local function fitT(s, kind, size, w)
    if T.width(s, kind, size) <= w then return s end
    while #s > 2 and T.width(s .. "...", kind, size) > w do
        local cut = #s
        while cut > 1 and s:byte(cut) >= 0x80 and s:byte(cut) < 0xC0 do cut = cut - 1 end
        s = s:sub(1, cut - 1)
    end
    return s .. "..."
end

local KIND_COLOR = {online = T.green, game = T.blue, launcher = T.violet, lobby = T.gold, match = {1.00, .55, .30}, offline = T.faint}

-- Lista plana de elementos según la pestaña / búsqueda.
function FP:build(ctx)
    local items = {}
    local function add(kind, h, data) items[#items + 1] = {kind = kind, h = h, data = data} end
    local q = self.query
    if #q >= 2 then
        if self.resultsErr then add("note", 70, self.resultsErr)
        elseif self.results == nil then add("note", 70, "Buscando jugadores...")
        elseif #self.results == 0 then add("note", 70, "Nadie se llama así.")
        else for _, u in ipairs(self.results) do add("result", ROW, u) end end
    elseif #q == 1 then
        add("note", 70, "Escribe al menos 2 letras.")
    elseif self.tab == "friends" then
        local fl = Social.list("friend")
        if not Api.available() then add("note", 90, "Sin conexión con el servidor.")
        elseif not Social.loaded then add("note", 70, "Cargando...")
        elseif #fl == 0 then add("note", 100, "Aún no tienes amigos. Escribe su nombre en el buscador para encontrarlos.")
        else
            local on, off = {}, {}
            for _, f in ipairs(fl) do
                local kind = Social.status(f.presence)
                if kind == "offline" then off[#off + 1] = f else on[#on + 1] = f end
            end
            local function section(title, list)
                if #list == 0 then return end
                add("header", 28, I.tr(title) .. " · " .. #list)
                for _, f in ipairs(list) do
                    add("friend", ROW + (self.expanded == f.user_id and EXTRA or 0), f)
                end
            end
            section("En línea", on)
            section("Desconectados", off)
        end
    else
        local inc, out = Social.list("incoming"), Social.list("outgoing")
        -- trueques que te han propuesto (0038) y el acceso a la bandeja
        local tin = Tr.incoming()
        add("tradelink", 46, #tin)
        if #tin > 0 then
            add("header", 28, I.tr("Trueques recibidos") .. " · " .. #tin)
            for _, t in ipairs(tin) do add("trade", ROW, t) end
        end
        if #Social.invites > 0 then
            add("header", 28, I.tr("Invitaciones a salas") .. " · " .. #Social.invites)
            for _, inv in ipairs(Social.invites) do add("invite", ROW, inv) end
        end
        if #inc > 0 then
            add("header", 28, I.tr("Solicitudes recibidas") .. " · " .. #inc)
            for _, f in ipairs(inc) do add("req_in", ROW, f) end
        end
        if #out > 0 then
            add("header", 28, I.tr("Solicitudes enviadas") .. " · " .. #out)
            for _, f in ipairs(out) do add("req_out", ROW, f) end
        end
        if #Social.invites + #inc + #out + #tin == 0 then add("note", 100, "No hay solicitudes, invitaciones ni trueques.") end
    end
    return items
end

-- Botones de una fila (de derecha a izquierda). acts = {{key, label, fn, style, disabled}, ...} o {note = texto}
local function actionsWidth(acts)
    if not acts then return 0 end
    if acts.note then return T.width(acts.note, "ui", 14) + 20 end
    local w = 0
    for _, a in ipairs(acts) do w = w + math.max(78, T.width(a[2], "ui", 15) + 26) + 6 end
    return w + 4
end

function FP:drawActions(app, acts, x, y, w, viewport)
    if not acts then return end
    local rx = x + w - 10
    if acts.note then
        local tw = T.width(acts.note, "ui", 14)
        T.text(acts.note, rx - tw, y + (ROW - 16) / 2, "ui", 14, acts.color or T.muted)
        return
    end
    for i = #acts, 1, -1 do
        local a = acts[i]
        local bw = math.max(78, T.width(a[2], "ui", 15) + 26)
        rx = rx - bw
        T.button(app, self.id .. "_" .. a[1], a[2], rx, y + (ROW - 34) / 2, bw, 34, a[3], {style = a[4] or "ghost", size = 15, disabled = a[5]})
        rx = rx - 6
    end
end

function FP:rowFrame(app, x, y, w, h, key, hover)
    local hv = self.hv[key] or 0
    hv = hv + ((hover and 1 or 0) - hv) * math.min(1, app.dt * 14)
    self.hv[key] = hv
    if not VW.flat(app, x, y, w, h, {boost = -.1 + .3 * hv, hl = hv > .6}) then
        T.rrect(x, y, w, h, 8, {.05,.03,.08}, .55)
        T.rrect(x, y, w, h, 8, T.mix({.13,.10,.18}, {.19,.14,.25}, hv), .96)
        T.rrect(x + .5, y + .5, w - 1, h - 1, 8, T.mix(T.line, T.goldDk, hv), 1, "line")
    end
    return hv
end

-- Acciones disponibles para un amigo.
function FP:friendActions(app, f, ctx)
    local kind = Social.status(f.presence)
    local online = kind ~= "offline"
    local rid = ctx.room_id
    if rid then
        if ctx.members and ctx.members[f.user_id] then return {note = "En la sala", color = T.green} end
        if Social.invitedRecently(f.user_id, rid) then return {note = "Invitado", color = T.gold} end
        if online then
            return {{"inv" .. f.user_id, "Invitar", function() self:doInvite(app, f, ctx) end, "gold", self.busy["i" .. f.user_id]}}
        end
        return nil
    end
    if ctx.inviteOnly then return nil end
    local acts = {}
    if f.joinable and f.presence and f.presence.room_id then
        acts[#acts + 1] = {"join" .. f.user_id, "Unirse", function() self:doJoin(app, f, ctx) end, "gold", self.busy["j" .. f.user_id]}
    end
    -- sin sala propia (panel superpuesto): Invitar crea una sala de duelo, invita y lleva a ella
    if ctx.onInviteNew and online and f.status == "accepted" then
        acts[#acts + 1] = {"invn" .. f.user_id, "Invitar", function() ctx.onInviteNew(f) end, #acts == 0 and "gold" or "normal", false}
    end
    return #acts > 0 and acts or nil
end

function FP:doInvite(app, f, ctx)
    self.busy["i" .. f.user_id] = true
    Social.invite(f.user_id, ctx.room_id, function(ok, _, msg)
        self.busy["i" .. f.user_id] = nil
        if ok then self:say(app, I.f("Invitación enviada a %s.", Social.nameOf(f)), "ok")
        else self:say(app, msg or "No se pudo invitar.", "err") end
    end)
end

function FP:doJoin(app, f, ctx)
    self.busy["j" .. f.user_id] = true
    Social.join(f.presence.room_id, function(ok, state, msg)
        self.busy["j" .. f.user_id] = nil
        if ok and type(state) == "table" then
            if state[1] and not state.room then state = state[1] end
            if ctx.onJoin then ctx.onJoin(state) else app:go("lobby", {state = state, back = app.sceneName}) end
        else
            self:say(app, msg or "No se pudo entrar en la sala.", "err")
        end
    end)
end

function FP:confirmRemove(app, f)
    local prev = app.modal
    local function close() app.modal = prev end
    app.modal = {
        outside = close,
        draw = function()
            VW.dim(app, .7)
            local w = 460
            local q = I.f("¿Quitar a %s de tus amigos?", Social.nameOf(f))
            local nb, lb = T.lines(q, "display", 24, w - 60)
            local h = 32 + nb * lb + 24 + 48 + 28
            local x0, y0 = T.W / 2 - w / 2, math.floor(T.H / 2 - h / 2)
            VW.begin(app, x0, y0, w, h)
            -- el nombre del usuario no se traduce: se pinta aparte
            UI.userText(q, x0 + 30, y0 + 28, "display", 24, T.gold, w - 60, "center")
            local by = y0 + 28 + nb * lb + 24
            VW.button(app, "fr_no", "Cancelar", T.W / 2 - 200, by, 190, 48, close, {style = "ghost", size = 16})
            VW.button(app, "fr_yes", "Quitar", T.W / 2 + 10, by, 190, 48, function()
                close()
                Social.remove(f.user_id, function(ok, _, msg)
                    if ok then self:say(app, "Amigo quitado.", "ok") else self:say(app, msg or "No se pudo quitar.", "err") end
                end)
            end, {style = "danger", size = 17})
        end,
    }
end

-- Bandeja de trueques y editor (se cierra el panel superpuesto si está abierto).
local function closeOverlay(app)
    pcall(function() local Ov = require("online.overlay"); if Ov.isOpen() then Ov.close(app) end end)
end
function FP:openTrades(app, id)
    closeOverlay(app)
    app:go("trades", {open = id, back = app.sceneName ~= "trades" and app.sceneName or "menu"})
end
function FP:openTrade(app, f)
    closeOverlay(app)
    app:go("trade", {partner = f, back = app.sceneName ~= "trade" and app.sceneName or "menu"})
end

function FP:openProfile(app, uid, ctx)
    if ctx.onProfile then ctx.onProfile(uid) else require("online.profileview").open(app, Social.find(uid) or {user_id = uid}) end
end

-- Dibujo de una fila según su tipo.
function FP:drawItem(app, it, x, y, w, ctx, vp)
    local d = it.data
    local inView = T.inside(vp.x, vp.y, vp.w, vp.h, app.mx, app.my) and not app.blockHover and not app.modal
    if it.kind == "header" then
        T.text(it.data, x + 4, y + 5, "ui", 14, T.muted, w - 8)
        T.color(T.line, .6); g.rectangle("fill", x + 4, y + 25, w - 8, 1)
        return
    elseif it.kind == "note" then
        T.text(it.data, x + 16, y + 14, "ui", 16, T.muted, w - 32, "center")
        return
    elseif it.kind == "tradelink" then
        -- acceso a la bandeja de trueques (desde partidas y salas no se sale: se avisa)
        T.icon(Tr.icon("trueque"), x + 22, y + 20, 11, T.gold)
        T.text("Trueques", x + 42, y + 9, "bold", 16, T.paper, w - 220)
        if Tr.canOpenFrom(app) then
            T.button(app, self.id .. "_trades", "Mis trueques", x + w - 170, y + 2, 160, 34, function() self:openTrades(app) end,
                {style = it.data > 0 and "gold" or "ghost", size = 15})
        else
            T.text("Ábrelos desde el menú", x + w - 220, y + 11, "ui", 13, T.muted, 210, "right")
        end
        return
    end
    local over = inView and T.inside(x, y, w, ROW, app.mx, app.my)
    local key = it.kind .. tostring(type(d) == "table" and (d.user_id or d.id) or d)
    self:rowFrame(app, x, y, w, it.h, key, over)
    local hover = self.hv[key] or 0
    local acts, kind, status, who = nil, "offline", "", d
    if it.kind == "friend" then
        kind, status = Social.status(d.presence)
        acts = self:friendActions(app, d, ctx)
        T.hit(app, x, y, w, ROW, function() self.expanded = (self.expanded ~= d.user_id) and d.user_id or nil end)
    elseif it.kind == "req_in" then
        status = "Quiere ser tu amigo"
        acts = {{"ok" .. d.user_id, "Aceptar", function() self:respond(app, d, true) end, "gold", self.busy["r" .. d.user_id]},
                {"no" .. d.user_id, "Rechazar", function() self:respond(app, d, false) end, "ghost", self.busy["r" .. d.user_id]}}
    elseif it.kind == "req_out" then
        status = "Solicitud enviada"
        acts = {{"cx" .. d.user_id, "Cancelar", function() self:respond(app, d, nil) end, "ghost", self.busy["r" .. d.user_id]}}
    elseif it.kind == "invite" then
        who = d.from or {}
        local m = Modes.get(d.mode)
        status = I.f("Te invita a %s", m and I.tr(m.label) or tostring(d.mode or "?")) .. ((tonumber(d.bet) or 0) > 0 and (" · " .. I.f("%d oro", d.bet)) or "")
        acts = {{"iok" .. d.id, "Aceptar", function() self:respondInvite(app, d, true, ctx) end, "gold", self.busy["v" .. d.id]},
                {"ino" .. d.id, "Rechazar", function() self:respondInvite(app, d, false, ctx) end, "ghost", self.busy["v" .. d.id]}}
    elseif it.kind == "trade" then
        who = d.partner or {}
        local sd = Tr.sides(d)
        status = I.tr("Das") .. " " .. Tr.summary(sd.give, sd.giveGold) .. " · " .. I.tr("Recibes") .. " " .. Tr.summary(sd.want, sd.wantGold)
        if Tr.canOpenFrom(app) then
            acts = {{"tv" .. d.id, "Ver", function() self:openTrades(app, d.id) end, "gold", false}}
        end
    elseif it.kind == "result" then
        local fs = d.friendship
        if d.is_friend or fs == "accepted" then acts = {note = "Amigo", color = T.green}
        elseif fs == "pending_out" then acts = {note = "Solicitud enviada", color = T.muted}
        elseif fs == "pending_in" then
            acts = {{"ac" .. d.id, "Aceptar", function() self:respondResult(app, d, true) end, "gold", self.busy["q" .. d.id]}}
        elseif fs == "blocked" or fs == "blocked_by" then acts = nil
        else
            acts = {{"ad" .. d.id, "Añadir", function() self:addFriend(app, d) end, "gold", self.busy["q" .. d.id]}}
        end
        kind, status = Social.status(d.presence)
    end
    -- foto, nombre y estado
    local ax, ay = x + 10, y + 9
    -- retrato con el marco equipado (friends_list / search_users traen `cosmetics`)
    Cos.avatar(app, ax, ay, 44, PV.eqOf(who).frame, 1, hover, who)
    if it.kind == "friend" or it.kind == "result" then Av.dot(app, ax + 42, ay + 42, 5, kind) end
    local nameW = w - 68 - actionsWidth(acts) - 8
    UI.userText(UI.fit(Social.nameOf(who), "bold", 17, nameW), x + 68, y + 9, "bold", 17, T.paper, nameW)
    local sc = (it.kind == "friend" or it.kind == "result") and (KIND_COLOR[kind] or T.muted) or T.muted
    T.text(fitT(status, "ui", 13, nameW), x + 68, y + 34, "ui", 13, sc, nameW)
    self:drawActions(app, acts, x, y, w, vp)
    -- fila ampliada de un amigo: Perfil y Quitar
    if it.kind == "friend" and self.expanded == d.user_id then
        local by = y + ROW + 2
        local canTrade = Tr.canOpenFrom(app) and require("online").hasScene("trade")
        local n = canTrade and 3 or 2
        local bw = (w - 20 - 8 * (n - 1)) / n
        T.button(app, self.id .. "_pf" .. d.user_id, "Perfil", x + 10, by, bw, 34, function() self:openProfile(app, d.user_id, ctx) end, {style = "normal", size = 15})
        if canTrade then
            T.button(app, self.id .. "_tq" .. d.user_id, "Trueque", x + 10 + bw + 8, by, bw, 34, function() self:openTrade(app, d) end,
                {style = "gold", size = 15, icon = Tr.icon("trueque")})
        end
        T.button(app, self.id .. "_rm" .. d.user_id, "Quitar", x + 10 + (n - 1) * (bw + 8), by, bw, 34, function() self:confirmRemove(app, d) end, {style = "danger", size = 15})
    end
end

function FP:respond(app, f, accept)
    self.busy["r" .. f.user_id] = true
    local fn = accept == nil and Social.remove or function(uid, cb) Social.respond(uid, accept, cb) end
    fn(f.user_id, function(ok, _, msg)
        self.busy["r" .. f.user_id] = nil
        if ok then
            if accept then self:say(app, "Ahora sois amigos.", "ok") elseif accept == nil then self:say(app, "Solicitud cancelada.", "ok") else self:say(app, "Solicitud rechazada.", "ok") end
        else self:say(app, msg or "No se pudo completar.", "err") end
    end)
end

function FP:respondResult(app, u, accept)
    self.busy["q" .. u.id] = true
    Social.respond(u.id, accept, function(ok, _, msg)
        self.busy["q" .. u.id] = nil
        if ok then u.friendship, u.is_friend = "accepted", true; self:say(app, "Ahora sois amigos.", "ok")
        else self:say(app, msg or "No se pudo completar.", "err") end
    end)
end

function FP:addFriend(app, u)
    self.busy["q" .. u.id] = true
    Social.request(u.id, function(ok, data, msg)
        self.busy["q" .. u.id] = nil
        if ok then
            local st = type(data) == "table" and data.status or "pending"
            if st == "accepted" then u.friendship, u.is_friend = "accepted", true; self:say(app, "Ahora sois amigos.", "ok")
            else u.friendship = "pending_out"; self:say(app, "Solicitud enviada.", "ok") end
        else self:say(app, msg or "No se pudo enviar la solicitud.", "err") end
    end)
end

function FP:respondInvite(app, inv, accept, ctx)
    self.busy["v" .. inv.id] = true
    Social.respondInvite(inv.id, accept, function(ok, state, msg)
        self.busy["v" .. inv.id] = nil
        if accept and ok and type(state) == "table" then
            if state[1] and not state.room then state = state[1] end
            if ctx.onJoin then ctx.onJoin(state) else app:go("lobby", {state = state, back = app.sceneName}) end
        elseif accept then self:say(app, msg or "No se pudo entrar en la sala.", "err")
        else self:say(app, "Invitación rechazada.", "ok") end
    end)
end

-- Recorta al rectángulo visible vp las zonas de clic registradas desde el índice hits0 (lo que asoma por arriba o
-- por abajo de una lista con desplazamiento no debe poder pulsarse). Lo usa también la sala previa.
function FP.clipHits(app, hits0, vp)
    for i = #app.hits, hits0 + 1, -1 do
        local ht = app.hits[i]
        local x0, y0 = math.max(ht.x, vp.x), math.max(ht.y, vp.y)
        local x1, y1 = math.min(ht.x + ht.w, vp.x + vp.w), math.min(ht.y + ht.h, vp.y + vp.h)
        if x1 <= x0 or y1 <= y0 then table.remove(app.hits, i)
        else ht.x, ht.y, ht.w, ht.h = x0, y0, x1 - x0, y1 - y0 end
    end
end

-- Dibujo del panel ---------------------------------------------------------------------------------------------------
function FP:draw(app, x, y, w, h, ctx)
    ctx = ctx or {}
    Social.watching()
    self:dragUpdate(app)
    -- buscador
    local fx, fy, fw, fh = x + 12, y + 8, w - 24, 40
    self.rects.search = {x = fx, y = fy, w = fw, h = fh}
    local over = T.inside(fx, fy, fw, fh, app.mx, app.my) and not app.blockHover and not app.modal
    self.hv.search = (self.hv.search or 0) + (((self.focus and 1) or (over and .5 or 0)) - (self.hv.search or 0)) * math.min(1, app.dt * 14)
    if not VW.flat(app, fx, fy, fw, fh, {boost = -.45, hl = self.hv.search > .6}) then
        T.rrect(fx, fy, fw, fh, 7, {.05,.04,.08}, .95)
        T.rrect(fx + .5, fy + .5, fw - 1, fh - 1, 7, T.mix(T.line, T.gold, self.hv.search), 1, "line")
    end
    local clearW = self.query ~= "" and 36 or 0
    if self.query == "" and not self.focus then
        T.text("Buscar jugadores por nombre", fx + 12, fy + 11, "ui", 15, T.faint, fw - 24)
    else
        local show = self.query
        while #show > 1 and UI.userWidth(show, "bold", 18) > fw - 24 - clearW do show = show:sub(2) end
        T.noWave = true
        UI.userText(show, fx + 12, fy + 8, "bold", 18, T.paper, fw - 24 - clearW)
        T.noWave = false
        if self.focus and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then
            T.color(T.gold); g.rectangle("fill", fx + 13 + UI.userWidth(show, "bold", 18), fy + 8, 2, fh - 16)
        end
    end
    T.hit(app, fx, fy, fw - clearW, fh, function() self:setFocus(app, true) end)
    if self.query ~= "" then
        T.button(app, self.id .. "_clr", "", fx + fw - 34, fy + 6, 28, 28, function() setQuery(self, app, "") end, {style = "ghost", icon = "x", size = 16, r = 6})
    end
    -- pestañas (o rótulo de resultados)
    local ty = y + 56
    if #self.query >= 1 then
        T.text("Resultados", x + 16, ty + 8, "ui", 15, T.muted, w - 32)
        if self.searching then
            local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
            T.text(dots, x + 16 + T.width("Resultados", "ui", 15) + 4, ty + 8, "ui", 15, T.gold)
        end
    else
        local inc = Social.incomingCount() + #Social.invites + Tr.incomingCount()
        local tw = (w - 24 - 8) / 2
        T.button(app, self.id .. "_tf", I.tr("Amigos") .. " " .. #Social.list("friend"), x + 12, ty, tw, 34, function() self.tab = "friends"; self.target = 0 end,
            {style = self.tab == "friends" and "normal" or "ghost", size = 15, selected = self.tab == "friends"})
        T.button(app, self.id .. "_tr", "Solicitudes", x + 12 + tw + 8, ty, tw, 34, function() self.tab = "requests"; self.target = 0 end,
            {style = self.tab == "requests" and "normal" or "ghost", size = 15, selected = self.tab == "requests"})
        if inc > 0 then
            local bx, by = x + 12 + tw + 8 + tw - 14, ty + 2
            T.color({.03,.02,.05}); g.circle("fill", bx, by, 11, 20)
            T.color(T.red); g.circle("fill", bx, by, 9, 20)
            T.text(tostring(math.min(inc, 99)), bx - 11, by - 8, "bold", 13, {1,1,1}, 22, "center")
        end
    end
    -- lista con desplazamiento
    local ly = y + 100
    local msgH = 30
    local lh = h - 100 - msgH - 4
    local lx, lw = x + 12, w - 24
    local vp = {x = lx, y = ly, w = lw, h = lh}
    self.rects.list = vp
    self.viewH = lh
    local items = self:build(ctx)
    local total = 0
    for _, it in ipairs(items) do total = total + it.h + GAP end
    total = math.max(0, total - GAP)
    self.contentH = total
    local max = math.max(0, total - lh)
    self.target = math.max(0, math.min(max, self.target))
    self.scroll = math.max(0, math.min(max, self.scroll))
    local rowW = lw - (max > 0 and SB + 4 or 0)
    U.scissorVirtual(lx - 2, ly, lw + 4, lh)
    local hits0 = #app.hits
    local cy = ly - self.scroll
    for _, it in ipairs(items) do
        if cy + it.h >= ly - 4 and cy <= ly + lh + 4 then self:drawItem(app, it, lx, cy, rowW, ctx, vp) end
        cy = cy + it.h + GAP
    end
    g.setScissor()
    FP.clipHits(app, hits0, vp)
    -- barra de desplazamiento
    if max > 0 then
        local bx = lx + lw - SB
        T.rrect(bx, ly, SB, lh, 3, {.03,.02,.05}, .8)
        local kh = math.max(28, lh * lh / total)
        local ky = ly + (lh - kh) * (self.scroll / max)
        T.rrect(bx, ky, SB, kh, 3, T.goldDk, 1)
        T.rrect(bx + 1, ky + 1, SB - 2, 2, 1, T.gold, .8)
    end
    -- mensaje (zona fija de una línea)
    if self.msg then
        local k = math.min(1, (4 - (app.t - self.msgT)) * 2)
        T.text(fitT(self.msg, "ui", 14, w - 32), x + 16, y + h - msgH + 4, "ui", 14, self.msgKind == "err" and T.red or T.green, w - 32, "center", k)
    end
end

return FP
