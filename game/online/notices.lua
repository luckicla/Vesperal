-- Avisos de invitación a una sala: aparecen arriba a la derecha en CUALQUIER pantalla (también en el juego normal)
-- con Aceptar / Rechazar. main.lua los dibuja con app.onlineDraw y les da el clic antes que a la escena (app.onlineClick);
-- los instala Online.boot. Las invitaciones no atendidas siguen en el panel de amigos (10 min de vida en el servidor).
require("online.i18n")
local T = require("ui.theme")
local Social = require("online.social")
local Av = require("online.avatars")
local UI = require("online.ui")
local Modes = require("online.modes")
local Auth = require("online.auth")
local I = require("online.i18n")
local g = love.graphics

local N = {}

local W, H, GAP = 340, 128, 10
local SHOW = 22            -- segundos a la vista antes de recogerse solos
local MAXVIS = 3

local toasts = {}          -- {id, inv, t0, out0, busy, msg, msgT}
local seen = {}            -- id de invitación -> true (ya se enseñó)
local rects = {}           -- zonas de clic del último fotograma: {x, y, w, h, fn}

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

local function find(id) for i, t in ipairs(toasts) do if t.id == id then return t, i end end end

-- Nuevas invitaciones -> avisos.
local function sync(app)
    for _, inv in ipairs(Social.invites) do
        if inv.id and not seen[inv.id] then
            seen[inv.id] = true
            toasts[#toasts + 1] = {id = inv.id, inv = inv, t0 = nil}
            pcall(function() app:play("confirm") end)
        end
    end
    -- las que ya no están pendientes (aceptadas en otra parte, caducadas) se retiran
    for i = #toasts, 1, -1 do
        local t = toasts[i]
        local alive = false
        for _, inv in ipairs(Social.invites) do if inv.id == t.id then alive = true; break end end
        if not alive and not t.busy and not t.out0 and not t.msg then t.out0 = app.t end
    end
end

local function dismiss(t, app) if not t.out0 then t.out0 = app.t end end

local function accept(app, t)
    if t.busy then return end
    t.busy, t.msg = true, nil
    Social.respondInvite(t.id, true, function(ok, state, msg)
        t.busy = false
        if ok and type(state) == "table" and (state.room or state[1]) then
            state = state.room and state or state[1]
            dismiss(t, app)
            app:go("lobby", {state = state, back = app.sceneName ~= "lobby" and app.sceneName or "online_menu"})
        else
            t.msg, t.msgT = msg or "No se pudo entrar en la sala.", app.t
        end
    end)
end

local function decline(app, t)
    if t.busy then return end
    t.busy = true
    Social.respondInvite(t.id, false, function() t.busy = false; dismiss(t, app) end)
end

-- Dibujo (llamado por love.draw con la escena y los modales ya pintados) ---------------------------------
function N.draw(app)
    rects = {}
    if not Auth.loggedIn() then return end
    local Presence = require("online.presence")
    -- En "friends" las invitaciones ya salen en la pestaña Solicitudes (con su insignia): el aviso taparía el panel.
    if app.sceneName == "combat" or app.sceneName == "friends" or Presence.where == "match" then return end
    sync(app)
    local motion = app.data.options.motion
    local x = T.X1 - W - 16
    local y = T.Y0 + 96
    local shown = 0
    for i = #toasts, 1, -1 do
        local t = toasts[i]
        if t.out0 and app.t - t.out0 > .35 then table.remove(toasts, i) end
    end
    for _, t in ipairs(toasts) do
        if shown >= MAXVIS then break end
        t.t0 = t.t0 or app.t
        local age = app.t - t.t0
        if age > SHOW and not t.out0 and not t.busy then dismiss(t, app) end
        if t.msg and t.msgT and app.t - t.msgT > 3.2 then dismiss(t, app) end
        local kin = motion and ease(age / .3) or 1
        local kout = t.out0 and (motion and ease((app.t - t.out0) / .3) or 1) or 0
        local k = kin * (1 - kout)
        local slide = (1 - k) * 60
        local old = T.gAlpha
        T.gAlpha = old * k
        local ty = y + shown * (H + GAP)
        local tx = x + slide
        T.panel(tx, ty, W, H, {r = 10, gold = true, fill = {.07,.05,.10}, border = T.goldDk})
        local inv = t.inv
        local from = inv.from or {}
        Av.draw(app, from, tx + 18, ty + 16, 48, 1, 0)
        local nx, nw = tx + 82, W - 82 - 16
        UI.userText(UI.fit(Social.nameOf(from), "bold", 18, nw), nx, ty + 12, "bold", 18, T.gold, nw)
        local mode = Modes.get(inv.mode)
        local what = I.f("te invita a una sala de %s", mode and I.tr(mode.label) or tostring(inv.mode or "?"))
        T.text(UI.fit(what, "ui", 14, nw), nx, ty + 36, "ui", 14, T.paper, nw)
        if t.msg then
            T.text(t.msg, nx, ty + 56, "ui", 13, T.red, nw)
        elseif (tonumber(inv.bet) or 0) > 0 then
            T.icon("coin", nx + 7, ty + 63, 8, T.gold)
            T.text(I.f("Apuesta: %d oro", inv.bet), nx + 20, ty + 55, "ui", 14, T.gold, nw - 20)
        end
        local bw = (W - 36 - 10) / 2
        local by = ty + H - 50
        local over1 = T.button(app, "inv_ok" .. t.id, "Aceptar", tx + 18, by, bw, 34, function() accept(app, t) end,
            {style = "gold", size = 16, disabled = t.busy or t.out0 ~= nil})
        T.button(app, "inv_no" .. t.id, "Rechazar", tx + 18 + bw + 10, by, bw, 34, function() decline(app, t) end,
            {style = "ghost", size = 16, disabled = t.busy or t.out0 ~= nil})
        if not t.out0 and not t.busy then
            rects[#rects + 1] = {x = tx + 18, y = by, w = bw, h = 34, fn = function() accept(app, t) end}
            rects[#rects + 1] = {x = tx + 18 + bw + 10, y = by, w = bw, h = 34, fn = function() decline(app, t) end}
        end
        -- barra fina que se vacía: tiempo a la vista
        local left = math.max(0, 1 - age / SHOW)
        T.color(T.goldDk, .6 * k); g.rectangle("fill", tx + 18, ty + H - 8, (W - 36) * left, 2)
        T.gAlpha = old
        shown = shown + 1
    end
end

-- Clic: se ofrece antes que a la escena. Devuelve true si lo ha usado.
function N.click(app, x, y, b)
    if b ~= 1 then return false end
    for _, r in ipairs(rects) do
        if T.inside(r.x, r.y, r.w, r.h, x, y) then
            pcall(function() app:play("tap") end)
            r.fn()
            return true
        end
    end
    return false
end

function N.reset() toasts, seen, rects = {}, {}, {} end

Auth.on(function(ev) if ev == "logout" or ev == "expired" then N.reset() end end)

return N
