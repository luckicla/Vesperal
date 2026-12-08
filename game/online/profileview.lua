-- Perfil público de un jugador, con sus cosméticos, desde CUALQUIER pantalla de Vesperal Online (amigos, clasificación, sala,
-- cola, rivales en partida, resultados, torneos, cooperativo, relevos, todos contra todos...).
--
--   PV.open(app, who, opts)        abre la ficha encima de la pantalla actual (app.modal: la partida sigue por debajo)
--                                  who = fila del servidor ({user_id|id, username, display_name, avatar_path, cosmetics...})
--                                  opts.full = true: añade «Ver perfil completo» (solo desde menús, nunca en partida)
--   PV.hit(app, who, x, y, w, h)   zona pulsable que abre la ficha (con el brillo y el aviso «Ver perfil» al pasar)
--   PV.fetch(who, cb)              get_public_profile (0035) con caché de 60 s; si el servidor aún no la tiene, get_profile
--   PV.eqOf(who)                   cosméticos equipados de una fila ({frame, title, ...}; acepta `cosmetics` o *_item)
--   PV.itemOf(prof)                función id -> objeto del catálogo (la Tienda si está cargada, o los `items` del perfil)
--   PV.drawSheet(app, prof, x, y, w, h)   la ficha (tarjeta de perfil, estadísticas y vitrina); la usa también Mi cuenta
--
-- Solo arte que ya existe (tarjeta Cos.profileCard, dorsos, foils, iconos de los efectos de online/cosfx.lua).
require("online.i18n")
local T = require("ui.theme")
local Api = require("online.api")
local Auth = require("online.auth")
local Cos = require("online.cosmetics")
local Err = require("online.errors")
local I = require("online.i18n")
local g = love.graphics

local PV = {}
PV.TTL = 60

local cache = {}            -- clave (uid o @nombre) -> {t, data} | {loading = true, waiters = {...}}

local function clock() return (love and love.timer and love.timer.getTime and love.timer.getTime()) or os.clock() end
local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function str(v) return type(v) == "string" and v ~= "" and v or nil end

function PV.uidOf(u)
    if type(u) ~= "table" then return str(u) end
    return str(u.user_id) or str(u.id)
end

function PV.isSelf(u)
    local uid = PV.uidOf(u)
    return uid ~= nil and uid == Auth.userId()
end

-- Cosméticos equipados de una fila del servidor (friends_list, room_state, leaderboard, contexto de partida...).
function PV.eqOf(u)
    local eq = {}
    if type(u) ~= "table" then return eq end
    local c = type(u.cosmetics) == "table" and u.cosmetics or {}
    for _, k in ipairs(Cos.KINDS) do
        local v = c[k]
        if v == nil then v = u[k .. "_item"] end
        if str(v) then eq[k] = v end
    end
    return eq
end

-- Objeto del catálogo por id: el de la Tienda si ya se cargó y, si no, el que manda el perfil público (nombre, rareza, palo).
function PV.itemOf(prof)
    local items = type(prof) == "table" and type(prof.items) == "table" and prof.items or {}
    return function(id)
        local ok, Shop = pcall(require, "online.shop")
        local it = ok and Shop.item(id) or nil
        if it then return it end
        local s = items[id]
        if type(s) == "table" then
            return {id = id, kind = s.kind, data = {name = str(s.name), text = str(s.text), rarity = tonumber(s.rarity), suit = tonumber(s.suit)}}
        end
    end
end

local function unwrap(d)
    if type(d) == "table" and d.id == nil and type(d[1]) == "table" then return d[1] end
    return d
end

-- Respuesta de get_profile (servidor sin 0035) al formato de get_public_profile.
local function fromLegacy(d)
    d = unwrap(d)
    if type(d) ~= "table" then return nil end
    local out = {}
    for k, v in pairs(d) do out[k] = v end
    out.cosmetics = PV.eqOf(d)
    out.items = type(d.items) == "table" and d.items or {}
    return out
end

local function finish(key, ok, data, err)
    local c = cache[key]
    local waiters = c and c.waiters or {}
    if ok then cache[key] = {t = clock(), data = data} else cache[key] = nil end
    for _, fn in ipairs(waiters) do pcall(fn, ok, data, err) end
end

-- Perfil público de un jugador (who = fila, id o {username = ...}). cb(ok, perfil | err).
function PV.fetch(who, cb, force)
    local uid = PV.uidOf(who)
    local name = type(who) == "table" and not uid and str(who.username) or nil
    local key = uid or (name and ("@" .. name:lower()))
    if not key then if cb then cb(false, nil, {code = "not_found"}) end; return end
    local c = cache[key]
    if c and c.data and not force and clock() - c.t < PV.TTL then
        if cb then cb(true, c.data) end
        return c.data
    end
    if c and c.loading then
        if cb then c.waiters[#c.waiters + 1] = cb end
        return
    end
    cache[key] = {loading = true, waiters = {cb}}
    Api.get_public_profile(uid, (not uid) and name or nil, function(ok, data, err)
        data = unwrap(data)
        if ok and type(data) == "table" then return finish(key, true, data) end
        -- servidor sin la migración 0035: el perfil de siempre y los cosméticos aparte
        local missing = err and (err.status == 404 or tostring(err.code):find("PGRST202", 1, true))
        if missing and uid then
            Api.get_profile(uid, function(ok2, d2, err2)
                local prof = ok2 and fromLegacy(d2) or nil
                if not prof then return finish(key, false, nil, err2) end
                Api.get_cosmetics(require("online.json").array({uid}), function(ok3, d3)
                    if ok3 and type(d3) == "table" and type(d3[uid]) == "table" then
                        for k, v in pairs(d3[uid]) do if str(v) then prof.cosmetics[k] = v end end
                    end
                    finish(key, true, prof)
                end)
            end)
            return
        end
        finish(key, false, nil, err)
    end)
end

function PV.forget(uid) if uid then cache[uid] = nil else cache = {} end end
function PV.cached(uid) local c = cache[uid]; return c and c.data or nil end

-- ---------------------------------------------------------------------------------------------
-- Ficha
-- ---------------------------------------------------------------------------------------------
-- Une lo que ya se sabía del jugador (la fila de la lista) con lo que manda el servidor.
function PV.merge(who, data)
    local p = {}
    if type(who) == "table" then for k, v in pairs(who) do p[k] = v end end
    if type(data) == "table" then for k, v in pairs(data) do if v ~= nil then p[k] = v end end end
    p.id = PV.uidOf(p)
    p.user_id = p.id
    return p
end

local function statBox(x, y, w, h, label, value, color, a)
    T.rrect(x, y, w, h, 8, {.10,.07,.15}, .96 * a)
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, T.line, a, "line")
    T.text(label, x + 10, y + 8, "ui", 13, T.muted, w - 20, nil, a)
    local s = tostring(value)
    local size = 28
    while size > 16 and T.width(s, "display", size) > w - 20 do size = size - 2 end
    T.text(s, x + 10, y + 26 + (28 - size) / 2, "display", size, color or T.gold, w - 20, nil, a)
end

-- Una pieza de la vitrina (lo que no cabe en la tarjeta: dorsos, foil y efectos).
local function showcase(app, kind, id, item, x, y, w, h, a)
    T.rrect(x, y, w, h, 8, {.045,.03,.075}, a)
    local col = item and Cos.rarityColor(item) or T.line
    T.rrect(x + .5, y + .5, w - 1, h - 1, 8, col, (id and .6 or .3) * a, "line")
    T.text(Cos.LABEL1[kind], x + 4, y + 5, "ui", 12, T.muted, w - 8, "center", a)
    local cx, cy = x + w / 2, y + h / 2 + 2
    local art = h - 46
    if not id then
        T.icon(Cos.KIND_ICON[kind] or (kind:find("fx") and "star") or "card", cx, cy, 11, nil, .25 * a)
        T.text("Ninguno", x + 4, y + h - 19, "ui", 12, T.faint, w - 8, "center", a)
        return
    end
    if kind == "card_back" then Cos.cardBack(id, cx, cy, math.min(w * .5, art * 5 / 7), a, {shadow = false})
    elseif kind == "poker_back" then Cos.pokerBack(id, cx, cy, math.min(w * .5, art * 7 / 10), a, {shadow = false})
    elseif kind == "foil_style" then Cos.foilCard(Cos.short(id), cx, cy, math.min(w * .5, art * 5 / 7), a)
    else
        local Cosfx = require("online.cosfx")
        local r = Cosfx.recipe(id)
        local c = r and r.color or T.gold
        T.glow(cx, cy, art * .55, c, .3 * a)
        T.icon(r and r.icon or "star", cx, cy, art * .26, nil, a)
        for i = 1, 5 do
            local an = app.t * .8 + i * math.pi * 2 / 5
            T.star(cx + math.cos(an) * art * .38, cy + math.sin(an) * art * .3, 2 + (i % 2) * 2, c, .7 * a)
        end
    end
    -- nombre en una sola línea: letra algo menor si hace falta y, si aun así no cabe, recortado con «...»
    local UI = require("online.ui")
    local txt = require("idioma").tr(Cos.nameOf(id, item))
    local size = 12
    while size > 10 and UI.userWidth(txt, "ui", size) > w - 12 do size = size - 1 end
    if UI.userWidth(txt, "ui", size) > w - 12 then
        while #txt > 1 and UI.userWidth(txt .. "...", "ui", size) > w - 12 do txt = txt:sub(1, -2):gsub("[\128-\191]+$", ""):gsub("[\192-\255]$", "") end
        txt = txt:gsub("%s+$", "") .. "..."
    end
    UI.userText(txt, x + 4, y + h - 19 + (12 - size) / 2, "ui", size, T.paper, w - 8, "center", a)   -- ya traducido
end

PV.SHOWCASE = {"card_back", "poker_back", "foil_style", "entry_fx", "win_fx"}

-- Ficha completa en (x, y, w, h): tarjeta de perfil (fondo, marco, placa, emblema, título, frase), estadísticas públicas y
-- vitrina. prof = PV.merge(who, datos del servidor). o.loading: aún llegan los datos.
function PV.drawSheet(app, prof, x, y, w, h, o)
    o = o or {}
    local a = o.alpha or 1
    local self = PV.isSelf(prof)
    local eq = PV.eqOf(prof)
    if self then
        local ok, Shop = pcall(require, "online.shop")
        if ok then for k, v in pairs(Shop.mine()) do if str(v) then eq[k] = v end end end
    end
    local itemOf = PV.itemOf(prof)
    local Social = require("online.social")
    local UI = require("online.ui")
    local name = Social.nameOf(prof)
    local cardH = o.cardH or 196
    Cos.profileCard(app, x, y, w, cardH, eq, name, itemOf, a, (not self) and prof or nil)
    -- abajo a la derecha de la tarjeta: @usuario y dónde está (si se puede ver)
    local foot = prof.username and ("@" .. prof.username) or ""
    local fy = y + cardH - 24
    local px = x + w - 14
    if type(prof.presence) == "table" and prof.presence.where and prof.presence.where ~= "offline" then
        local kind, text = Social.status(prof.presence)
        local tw = T.width(text, "ui", 13)
        T.text(text, px - tw, fy, "ui", 13, T.paper, tw + 2, nil, a)
        require("online.avatars").dot(app, px - tw - 10, fy + 9, 4, kind)
        px = px - tw - 24
    end
    if foot ~= "" then
        local fw = math.min(UI.userWidth(foot, "ui", 13), w * .4)
        UI.userText(UI.fit(foot, "ui", 13, fw), px - fw, fy, "ui", 13, T.muted, fw + 2, "right")
    end
    if prof.is_bot then
        T.text("Rival automático", x + w - 160, y + 12, "ui", 12, T.muted, 146, "right", a)
    end
    -- estadísticas públicas
    local st = type(prof.stats) == "table" and prof.stats or {}
    local wins, losses = tonumber(st.wins) or tonumber(prof.wins) or 0, tonumber(st.losses) or tonumber(prof.losses) or 0
    local total = wins + losses
    local pct = total > 0 and math.floor(wins * 100 / total + .5) or 0
    local rating = tonumber(st.rating) or tonumber(prof.rating)
    local league = str(st.league) or str(prof.league)
    local rank = tonumber(st.rank) or tonumber(prof.rank)
    local sy = y + cardH + 16
    local bh, gap = 72, 10
    local n = 5
    local bw = (w - gap * (n - 1)) / n
    -- liga con su medalla
    do
        local bx = x
        T.rrect(bx, sy, bw, bh, 8, {.10,.07,.15}, .96 * a)
        T.rrect(bx + .5, sy + .5, bw - 1, bh - 1, 8, T.line, a, "line")
        T.text("Liga", bx + 10, sy + 8, "ui", 13, T.muted, bw - 20, nil, a)
        if league then
            local MU = require("online.match_ui")
            MU.badge(app, bx + 26, sy + 46, 12, league, a)
            local l = MU.LEAGUES[MU.leagueIndex(league)]
            T.text(I.tr(league), bx + 48, sy + 32, "display", 22, l.color, bw - 54, nil, a)
        else
            T.text("-", bx + 10, sy + 28, "display", 26, T.faint, bw - 20, nil, a)
        end
    end
    statBox(x + (bw + gap), sy, bw, bh, "Puntuación", rating or "-", T.gold, a)
    statBox(x + 2 * (bw + gap), sy, bw, bh, "Puesto", rank and ("#" .. rank) or "-", rank and T.paper or T.faint, a)
    statBox(x + 3 * (bw + gap), sy, bw, bh, "Victorias", wins .. " / " .. losses, T.green, a)
    statBox(x + 4 * (bw + gap), sy, bw, bh, "Victorias %", pct .. " %", T.paper, a)
    -- vitrina: dorsos, foil y efectos (lo que no se ve en la tarjeta)
    local vy = sy + bh + 16
    local vh = y + h - vy
    if vh >= 70 then
        local sw = (w - gap * (#PV.SHOWCASE - 1)) / #PV.SHOWCASE
        for i, k in ipairs(PV.SHOWCASE) do
            local id = eq[k]
            showcase(app, k, id, id and itemOf(id), x + (i - 1) * (sw + gap), vy, sw, vh, a)
        end
    end
    if o.loading then
        local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
        T.text(I.tr("Cargando") .. dots, x + w - 130, y + 12, "ui", 13, T.muted, 116, "right", a)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Ventana
-- ---------------------------------------------------------------------------------------------
local W, H = 800, 540

local function friendButton(app, st, x, y, w)
    local d = st.data
    if not d or PV.isSelf(st.who) or d.is_self then return end
    local Social = require("online.social")
    local fs = d.friendship
    local uid = PV.uidOf(st.who)
    local function act(fn, okMsg, after)
        if st.busy then return end
        st.busy = true
        fn(function(ok, _, msg)
            st.busy = false
            if ok then d.friendship = after; app:notify(I.tr(okMsg), T.gold); PV.forget(uid)
            else app:notify(msg or I.tr("No se pudo completar."), T.red) end
        end)
    end
    if fs == "none" and not d.is_bot then
        T.button(app, "pv_add", "Añadir amigo", x, y, w, 46, function()
            act(function(cb) Social.request(uid, cb) end, "Solicitud enviada.", "pending_out")
        end, {style = "green", size = 16, disabled = st.busy})
    elseif fs == "pending_in" then
        T.button(app, "pv_acc", "Aceptar solicitud", x, y, w, 46, function()
            act(function(cb) Social.respond(uid, true, cb) end, "Ahora sois amigos.", "accepted")
        end, {style = "green", size = 16, disabled = st.busy})
    elseif fs == "pending_out" then
        T.text("Solicitud enviada", x, y + 13, "ui", 16, T.muted, w, "center")
    elseif fs == "accepted" then
        T.icon("amigos", x + 22, y + 22, 11, T.green)
        T.text("Sois amigos", x + 40, y + 12, "ui", 16, T.green, w - 40)
    end
end

-- ¿Se le puede proponer un trueque desde aquí? (no a ti, no a un bot, y no en partida, sala, cola ni torneo)
function PV.canTrade(app, who, data)
    if not Auth.loggedIn() or PV.isSelf(who) then return false end
    local d = type(data) == "table" and data or {}
    if d.is_self or d.is_bot or (type(who) == "table" and who.is_bot) then return false end
    if d.friendship == "blocked" or d.friendship == "blocked_by" then return false end
    local ok, Tr = pcall(require, "online.trades")
    return ok and Tr.canOpenFrom(app) and require("online").hasScene("trade")
end

local function drawWindow(app, st, close)
    local k = app.data.options.motion ~= false and ease((app.t - st.t0) / .25) or 1
    T.fill({.02,.01,.03}, .72 * k)
    local x0, y0 = math.floor(T.W / 2 - W / 2), math.floor(T.H / 2 - H / 2 + (1 - k) * 18)
    local old = T.gAlpha
    T.gAlpha = old * k
    T.panel(x0, y0, W, H, {gold = true})
    -- zona de la ventana: pulsar dentro no la cierra
    app.hits[#app.hits + 1] = {x = x0, y = y0, w = W, h = H, fn = function() end, id = "pv_body"}
    -- (la tecla Esc y pulsar fuera la cierran: app.modal.outside)
    local prof = PV.merge(st.who, st.data)
    local pad = 22
    PV.drawSheet(app, prof, x0 + pad, y0 + pad, W - pad * 2, H - pad * 2 - 66, {loading = st.data == nil and st.err == nil})
    if st.err and not st.data then
        T.text(st.err, x0 + pad, y0 + H - 118, "ui", 14, T.red, W - pad * 2, "center")
    end
    local by = y0 + H - 64
    friendButton(app, st, x0 + pad, by, 200)
    local bx = x0 + W - pad - 130
    T.button(app, "pv_close", "Cerrar", bx, by, 130, 46, close, {style = "ghost", size = 16})
    -- trueque (0038): con cualquiera que no seas tú ni un bot, y solo desde pantallas de las que se puede salir
    if PV.canTrade(app, st.who, st.data) then
        local Tr = require("online.trades")
        T.button(app, "pv_trade", "Proponer trueque", x0 + pad + 210, by, 196, 46, function()
            close()
            app:go("trade", {partner = PV.merge(st.who, st.data), back = app.sceneName, backArgs = st.opts.backArgs})
        end, {style = "gold", size = 15, icon = Tr.icon("trueque")})
    end
    if st.opts.full and app.sceneName ~= "profile" then
        T.button(app, "pv_full", "Ver perfil completo", bx - 210, by, 200, 46, function()
            close()
            app:go("profile", {user_id = PV.uidOf(st.who), back = app.sceneName, backArgs = st.opts.backArgs})
        end, {style = "normal", size = 16, icon = "book"})
    end
    T.gAlpha = old
end

-- Abre la ficha de un jugador encima de la pantalla actual.
function PV.open(app, who, opts)
    if not PV.uidOf(who) and not (type(who) == "table" and who.username) then return end
    local st = {who = who, data = nil, err = nil, t0 = app.t, opts = opts or {}, busy = false}
    local prev = app.modal
    local modal
    local function close() if app.modal == modal then app.modal = prev end end
    modal = {outside = close, draw = function(a) drawWindow(a or app, st, close) end}
    app.modal = modal
    PV.current = st
    pcall(function() app:play("tap") end)
    PV.fetch(who, function(ok, data, err)
        if ok then st.data = data
            if not PV.uidOf(st.who) and type(st.who) == "table" then st.who.id = data.id end
        else st.err = Err.text(err, "No se pudo cargar el perfil.") end
    end)
    return st
end

-- Zona pulsable sobre el nombre o el retrato de un jugador: abre su ficha. Devuelve true si el puntero está encima.
function PV.hit(app, who, x, y, w, h, opts)
    if not PV.uidOf(who) or app.modal then return false end
    local c = opts and opts.clip
    if c then
        -- solo la parte visible (listas con desplazamiento)
        local x0, y0 = math.max(x, c.x), math.max(y, c.y)
        local x1, y1 = math.min(x + w, c.x + c.w), math.min(y + h, c.y + c.h)
        if x1 - x0 < 4 or y1 - y0 < 4 then return false end
        x, y, w, h = x0, y0, x1 - x0, y1 - y0
    end
    local over = T.hit(app, x, y, w, h, function() PV.open(app, who, opts) end, "pv_" .. PV.uidOf(who))
    if over then
        g.setLineWidth(2)
        T.rrect(x - 3, y - 3, w + 6, h + 6, 7, T.gold, .65, "line")
        g.setLineWidth(1)
        if not (opts and opts.tip == false) then T.tooltip(app, I.tr("Ver perfil"), nil, {w = 150}) end
    end
    return over
end

require("online.auth").on(function(ev)
    if ev == "logout" or ev == "expired" or ev == "login" then cache = {} end
end)

return PV
