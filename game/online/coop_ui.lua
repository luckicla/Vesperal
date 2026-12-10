-- Piezas de interfaz del modo cooperativo: lista de jugadores (fotos y nombres), placas de equipo,
-- barra superior, plazo de la fase y avisos de conexión. Solo usa recursos que ya existen en el juego.
local T = require("ui.theme")
local VW = require("ui.ventana")
local V = require("ui.cardview")
local U = require("ui.common")
local K = require("data.content")
local UI = require("online.ui")
local g = love.graphics

local CU = {}

-- Jugadores ---------------------------------------------------------------------------------
-- roster[user_id] = {name = "...", avatar_path = "...", img = Image|false}
CU.roster = {}
local order = {}

function CU.setRoster(members)
    for _, m in ipairs(members or {}) do
        local uid = m.user_id
        if uid then
            local r = CU.roster[uid] or {}
            r.name = m.display_name or m.username or r.name
            r.username = m.username or r.username
            if m.avatar_path ~= r.avatar_path then r.avatar_path = m.avatar_path; r.img = nil end
            r.display_name = m.display_name or r.display_name
            if type(m.cosmetics) == "table" then r.cosmetics = m.cosmetics end
            if m.frame_item ~= nil then r.frame_item = m.frame_item end
            CU.roster[uid] = r
            order[#order + 1] = uid
        end
    end
end

-- El jugador como fila del servidor (para abrir su ficha: online/profileview.lua).
function CU.who(uid)
    local r = CU.roster[uid] or {}
    return {user_id = uid, username = r.username, display_name = r.display_name or r.name, avatar_path = r.avatar_path,
        cosmetics = r.cosmetics, frame_item = r.frame_item}
end

function CU.name(uid, seat)
    local r = CU.roster[uid]
    if r and r.name and r.name ~= "" then return r.name end
    return "Jugador " .. tostring(seat or "?")
end

-- Descarga (una vez) la foto de un compañero. Si falla se queda con el retrato por defecto.
local function loadAvatar(uid, r)
    if r.img ~= nil or not r.avatar_path then return end
    r.img = false
    local ok, Api = pcall(require, "online.api")
    if not ok or not Api.avatar_download then return end
    Api.avatar_download(r.avatar_path, function(good, bytes)
        if not good then return end
        local ok2, img = pcall(function()
            local fd = love.filesystem.newFileData(bytes, "avatar.png")
            local im = g.newImage(fd)
            im:setFilter("nearest", "nearest")
            return im
        end)
        if ok2 and img then r.img = img end
    end)
end

-- Avatar cuadrado con marco en píxeles (como UI.avatar, pero de cualquier jugador).
function CU.avatar(app, uid, x, y, size, alpha, hover, mine)
    local a = alpha or 1
    local img
    if mine then
        if V.hasProfile() then img = V.pixelated(V.PROFILE, 32) end
    else
        local r = CU.roster[uid]
        if r then loadAvatar(uid, r); if r.img then img = r.img end end
    end
    if not img then img = T.image("art/retratos/jugador.png") end
    local border = T.mix(T.goldDk, T.gold, hover or 0)
    T.rrect(x - 3, y - 3, size + 6, size + 6, 6, {.04,.02,.06}, a)
    T.rrect(x - 2, y - 2, size + 4, size + 4, 5, border, a)
    T.rrect(x - 1, y - 1, size + 2, size + 2, 4, {.04,.02,.06}, a)
    if img then T.drawCover(img, x, y, size, size, a)
    else T.rrect(x, y, size, size, 3, T.panel2, a) end
    -- el marco que lleva equipado (el tuyo, el de la Tienda)
    pcall(function()
        local Cos = require("online.cosmetics")
        local frame = mine and require("online.shop").mine().frame or require("online.profileview").eqOf(CU.roster[uid]).frame
        if size >= 28 then Cos.frameOver(frame, x, y, size, a) end
    end)
end

-- Texto de plazo: «0:42».
function CU.clock(sec)
    sec = math.max(0, math.floor((sec or 0) + .99))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

-- Estado de un jugador para la placa.
function CU.statusOf(tm, view)
    if tm.abandoned then return "Se fue", T.faint end
    if tm.down then return "Caído", T.red end
    if tm.away then return "Ausente", T.faint end
    if tm.ready then return "Listo", T.green end
    return nil
end

-- Placa de jugador: foto, nombre, vida y estado. opts: focus, mini (ver carriles), sel (pasar carta), onClick, alpha
function CU.plate(app, x, y, w, h, tm, opts)
    opts = opts or {}
    local a = opts.alpha or 1
    local over = T.inside(x, y, w, h, app.mx, app.my) and not app.blockHover and not app.modal
    local down = tm.down or tm.abandoned
    local fill = opts.focus and {.13,.10,.18} or {.07,.05,.10}
    T.panel(x, y, w, h, {r = 10, fill = over and {.17,.12,.21} or fill, border = opts.focus and T.gold or (opts.pulse and T.green or T.line), alpha = a})
    local av = h - 16
    CU.avatar(app, tm.user_id, x + 9, y + 8, av, a * (down and .45 or 1), opts.focus and 1 or 0, opts.mine)
    local tx = x + av + 20
    local mw = opts.mini and (4 * 34 + 3 * 3) or 0
    local nw = w - (tx - x) - 10 - (opts.mini and (mw + 8) or 0)
    UI.userText(UI.fit(CU.name(tm.user_id, tm.seat) .. (opts.mine and " (tú)" or ""), "ui", 15, nw), tx, y + 6, "ui", 15,
        down and T.faint or T.paper, nw, "left", a)
    local hp = math.max(0, tm.hp or 0)
    local col = down and {.40,.40,.45} or ((hp / math.max(1, tm.max or 1)) < .34 and {.90,.35,.30} or {.30,.80,.45})
    T.bar(tx, y + 27, nw, 10, hp, math.max(1, tm.max or 1), col, nil, a)
    T.text(hp .. "/" .. (tm.max or 0), tx, y + 40, "num", 13, T.paper, nil, nil, a)
    local st, sc = CU.statusOf(tm, app)
    if opts.statusText then st, sc = opts.statusText, opts.statusColor or T.muted end
    if st then T.text(st, tx + 54, y + 41, "ui", 12, sc, nw - 54, "right", a) end
    if over and opts.tip then T.tooltip(app, opts.tip[1], opts.tip[2]) end
    -- opts.profile: la placa entera abre su ficha; opts.profileAvatar: solo la foto (la placa hace otra cosa)
    if opts.profile and tm.user_id then require("online.profileview").hit(app, CU.who(tm.user_id), x, y, w, h)
    elseif opts.profileAvatar and tm.user_id then require("online.profileview").hit(app, CU.who(tm.user_id), x + 6, y + 5, av + 6, av + 6, {tip = false}) end
    return over, tx, nw
end

-- Pinta con pcall SIN dejar estado roto si falla a medias: un error dentro de una carta dejaba T.gDim/T.localScale
-- multiplicados (no se reinician cada fotograma), la pila de push() sin su pop() y un recorte activo, y todo lo que se
-- pintaba después (el combate siguiente incluido) salía oscuro, desplazado o recortado.
function CU.safeDraw(fn, ...)
    local oa, od, ol = T.gAlpha, T.gDim, T.localScale
    local push, pop = g.push, g.pop
    local depth = 0
    g.push = function(...) depth = depth + 1; return push(...) end
    g.pop = function(...) depth = depth - 1; return pop(...) end
    local ok, err = pcall(fn, ...)
    g.push, g.pop = push, pop
    if not ok then
        for _ = 1, depth do pcall(pop) end
        T.gAlpha, T.gDim, T.localScale = oa, od, ol
        pcall(g.setScissor)
        pcall(g.setShader)
        pcall(g.setBlendMode, "alpha")
    end
    return ok, err
end

-- Cartel de conexión (abajo a la izquierda): solo aparece si algo va mal.
function CU.netNotice(app, client)
    if not client then return end
    local s = client.status
    if s == "ok" then return end
    local txt = s == "stale" and "Sin conexión con el servidor. La partida te espera: reconectando..." or "Reconectando..."
    local w = T.width(txt, "ui", 14) + 44
    local y = T.H - 38
    local pulse = app.data.options.motion and (math.sin(app.t * 4) * .5 + .5) or .5
    T.rrect(12, y, w, 28, 8, {.10,.04,.05}, .92)
    T.rrect(12.5, y + .5, w - 1, 27, 8, T.red, .5 + .3 * pulse, "line")
    UI.dot(app, 28, y + 14, 5, "connecting")
    T.text(txt, 42, y + 5, "ui", 14, T.paper)
end

-- Barra superior común (mapa, hogueras, tienda...). back(): se pulsa «Salir».
function CU.topBar(app, S, o)
    o = o or {}
    local v = S.view
    T.rrect(0, 0, T.W, 58, 0, {.035,.025,.055}, .92)
    T.color(T.gold, .35); g.rectangle("fill", 0, 58, T.W, 1)
    T.button(app, "cp_leave", "Menú", 16, 10, 92, 38, o.leave and function() CU.pauseMenu(app, o.leave) end, {style = "ghost", size = 16})
    local actName = v.map and v.map.actName
    T.text(actName or "Expedición conjunta", 124, 8, "display", 20, T.gold, 230)
    T.text("Acto " .. (v.map and v.map.act or 1) .. " de " .. (v.map and v.map.acts or 1), 124, 32, "ui", 13, T.muted)
    local me = v.me or {}
    local x = 370
    T.icon("heart", x, 29, 13, T.red)
    T.text((me.hp or 0) .. " / " .. (me.max or 0), x + 20, 17, "bold", 21, T.paper)
    if T.inside(x - 16, 8, 120, 42, app.mx, app.my) then
        T.tooltip(app, "Tu vida", "Tu vida se mantiene entre duelos. Si caes en un combate, tus compañeros siguen y, si ganan, te levantas con un tercio de vida.")
    end
    x = 500
    T.icon("chip", x, 29, 12, T.gold)
    T.text(tostring(me.fichas or 0), x + 20, 17, "bold", 21, T.gold)
    if T.inside(x - 16, 8, 100, 42, app.mx, app.my) then
        T.tooltip(app, "Fichas", "Moneda de la expedición: cada jugador lleva las suyas. Se gastan en el mercader y desaparecen al terminar.")
    end
    x = 610
    local relics = me.relics or {}
    for i, id in ipairs(relics) do
        local r = K.relicById[id]
        local rx = x + (i - 1) * 38
        if r and rx < 880 then
            T.relicIcon(r.icon, rx, 29, 15, nil, r.id)
            if T.inside(rx - 16, 13, 32, 32, app.mx, app.my) then T.relicTip(app, r) end
        end
    end
    if #relics == 0 then T.text("Sin reliquias", x - 10, 20, "ui", 14, T.faint) end
    -- plazo de la fase
    local rem = S.client and S.client:remaining()
    if rem and not (v.over) then
        local total = v.phase_seconds or 60
        local low = rem <= 10
        local c = low and T.red or T.paper
        T.text(CU.clock(rem), 930, 14, "num", 24, c, 100, "right")
        T.bar(930, 44, 100, 5, rem, math.max(1, total), low and T.red or T.gold)
        if T.inside(900, 8, 140, 44, app.mx, app.my) then
            T.tooltip(app, "Plazo", "Si se acaba el tiempo sin que actúes, el servidor decide por ti. Tras dos plazos seguidos pasas a piloto automático hasta que vuelvas.")
        end
    end
    T.button(app, "cp_deck", "Mazo (" .. (me.cards or 0) .. ")", 1110, 10, 154, 38, function()
        U.openDeck(app, {title = "Tu mazo", cards = me.deck or {}})
    end, {style = "ghost", size = 15})
end

-- Menú de la partida (rueda o «Menú»): seguir, Ajustes encima de la partida (sin salir de ella) o abandonar.
-- onLeave abre la confirmación de abandonar.
function CU.pauseMenu(app, onLeave)
    local prev = app.modal
    local function close() app.modal = prev end
    app.modal = {
        outside = close,
        draw = function()
            VW.dim(app, .72)
            local w, h = 440, 330
            local x0, y0 = T.W / 2 - w / 2, math.floor(T.H / 2 - h / 2)
            VW.begin(app, x0, y0, w, h)
            T.text("Expedición en curso", x0, y0 + 22, "display", 32, T.gold, w, "center")
            T.text("La partida no se detiene: tus compañeros siguen jugando.", x0 + 36, y0 + 72, "ui", 15, T.muted, w - 72, "center")
            VW.button(app, "cpm_go", "Seguir jugando", x0 + 70, y0 + 120, w - 140, 50, close, {style = "gold", size = 19})
            VW.button(app, "cpm_opts", "Ajustes", x0 + 70, y0 + 184, w - 140, 46, function()
                close(); require("scenes.options").openOverlay(app)
            end, {style = "ghost", size = 17, icon = "gear"})
            VW.button(app, "cpm_leave", "Abandonar", x0 + 70, y0 + 246, w - 140, 46, function() close(); onLeave() end, {style = "danger", size = 17})
        end,
    }
end

-- Pregunta de confirmación (abandonar la expedición).
function CU.confirmLeave(app, onYes)
    local prev = app.modal
    local function close() app.modal = prev end
    app.modal = {
        outside = close,
        draw = function()
            VW.dim(app, .7)
            local w, h = 520, 250
            local x0, y0 = T.W / 2 - w / 2, math.floor(T.H / 2 - h / 2)
            VW.begin(app, x0, y0, w, h)
            T.text("¿Abandonar la expedición?", x0 + 30, y0 + 26, "display", 28, T.gold, w - 60, "center")
            T.text("Tus compañeros siguen sin ti (el piloto automático juega tu mesa). No recibirás recompensas y se te devuelve la apuesta.",
                x0 + 36, y0 + 76, "body", 16, T.paper, w - 72, "center")
            VW.button(app, "cl_no", "Seguir jugando", x0 + 30, y0 + h - 76, 220, 48, close, {style = "ghost", size = 16})
            VW.button(app, "cl_yes", "Abandonar", x0 + w - 250, y0 + h - 76, 220, 48, function() close(); onYes() end, {style = "danger", size = 17})
        end,
    }
end

-- Gráfico de «quién ha votado»: pequeños retratos que aparecen con rebote sobre un punto.
-- users: lista de user_id; cx, cy: centro del grupo; t0[uid]: instante en que votó.
function CU.voteBubbles(app, S, users, cx, cy, size, t0)
    local n = #users
    if n == 0 then return end
    local gap = size + 4
    local x0 = cx - (n * gap - 4) / 2
    for i, uid in ipairs(users) do
        local k = 1
        if app.data.options.motion and t0 and t0[uid] then
            local q = math.min(1, (app.t - t0[uid]) / .35)
            local c = 1.7; local e = q - 1
            k = 1 + e * e * ((c + 1) * e + c)
        end
        local s = size * math.max(.01, k)
        local bx, by = x0 + (i - 1) * gap + size / 2, cy - (k - 1) * 10
        T.rrect(bx - s / 2 - 3, by - s / 2 - 3, s + 6, s + 6, 6, {.03,.02,.05}, .95)
        CU.avatar(app, uid, bx - s / 2, by - s / 2, s, math.min(1, k * 1.2), 1, uid == S.view.you)
    end
end

-- Fila de avatares con el estado «listo» de cada jugador (botín, hoguera, tienda...).
-- ready: tabla user_id -> bool. Devuelve el ancho ocupado.
function CU.readyRow(app, S, x, y, size, ready, opts)
    opts = opts or {}
    local gap = 10
    local n = 0
    for _, tm in ipairs(S.view.team) do
        local ok = ready[tm.user_id] or tm.away or tm.abandoned
        local ax = x + n * (size + gap)
        CU.avatar(app, tm.user_id, ax, y, size, (tm.away or tm.abandoned) and .45 or 1, ready[tm.user_id] and 1 or 0, tm.user_id == S.view.you)
        UI.dot(app, ax + size / 2, y + size + 9, 4.5, ready[tm.user_id] and "online" or ((tm.away or tm.abandoned) and "none" or "connecting"))
        if T.inside(ax, y, size, size + 14, app.mx, app.my) and not app.modal then
            T.tooltip(app, CU.name(tm.user_id, tm.seat), ready[tm.user_id] and "Listo" or (tm.abandoned and "Se fue" or (tm.away and "Ausente (piloto automático)" or "Pensando...")))
        end
        n = n + 1
    end
    return n * (size + gap) - gap
end

return CU
