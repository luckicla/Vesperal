-- Mi cuenta (el perfil propio: foto que se sube a Storage, nombre, correo y cerrar sesión, y tu ficha pública con tus
-- cosméticos y estadísticas; se abre desde el retrato de arriba a la izquierda del menú de Vesperal Online) o el perfil de
-- otro jugador (app:go("profile", {user_id = id, back = "friends"})). Escena «profile».
-- La ficha (tarjeta con fondo, marco, placa, emblema, título y frase; estadísticas; vitrina) es la misma que se abre al pulsar
-- a cualquier jugador (online/profileview.lua). Se compra en la Tienda y se equipa en el Inventario.
require("online.i18n")
local T = require("ui.theme")
local B = require("ui.backdrop")
local V = require("ui.cardview")
local Auth = require("online.auth")
local Api = require("online.api")
local UI = require("online.ui")
local Av = require("online.avatars")
local Social = require("online.social")
local Sync = require("online.sync")
local Modes = require("online.modes")
local Err = require("online.errors")
local I = require("online.i18n")
local Presence = require("online.presence")
local PV = require("online.profileview")
local g = love.graphics
local S = {}

S.uid, S.back, S.backArgs = nil, "menu", nil
S.data, S.loading, S.err = nil, false, nil
S.t0 = 0
S.msg, S.msgT, S.msgKind = nil, 0, "ok"
S.photoMod, S.photoBytes, S.uploading = nil, nil, false
S.busy = false

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end
local function say(app, text, kind) S.msg, S.msgT, S.msgKind = text, app.t, kind or "ok" end
local function isSelf() return S.uid == nil or S.uid == Auth.userId() end

Presence.registerScene("profile", "online", "Mirando un perfil")

local function photoInfo()
    local ok, info = pcall(love.filesystem.getInfo, V.PROFILE)
    return ok and info or nil
end

local function load(app)
    S.loading, S.err = true, nil
    local uid = S.uid or Auth.userId()
    if not uid then S.loading = false; return end
    PV.fetch(uid, function(ok, data, err)
        S.loading = false
        if app.sceneName ~= "profile" then return end
        if ok then
            S.data = data
            if isSelf() then Social.me = data end
        else S.err = Err.text(err, "No se pudo cargar el perfil.") end
    end, true)
end

function S.enter(app, args)
    args = args or {}
    S.uid = args.user_id
    if S.uid == Auth.userId() then S.uid = nil end
    S.back, S.backArgs = args.back or "menu", args.backArgs
    if S.back == "profile" then S.back = "menu" end
    S.t0 = app.t
    S.data, S.err, S.msg, S.busy, S.uploading = nil, nil, nil, false, false
    local info = photoInfo()
    S.photoMod = info and info.modtime or nil
    S.photoBytes = nil
    if Auth.loggedIn() then load(app) end
    if S.uid == nil then Social.refreshFriends() end
    if not Social.room then Presence.clear() end
end

local function leave(app) app:go(S.back or "menu", S.backArgs) end

-- Foto propia: es la del juego (app:pickProfileImage, arrastrar una imagen o el álbum). La sube online/avatar_sync.lua;
-- aquí solo se refresca el retrato cuando cambia y se avisa al terminar.
local function watchPhoto(app)
    if not isSelf() then return end
    local info = photoInfo()
    local mod = info and info.modtime or nil
    if mod == S.photoMod then return end
    S.photoMod = mod
    Av.forget()
    say(app, info and "Foto de perfil actualizada." or "Foto de perfil quitada.", "ok")
end

local acc = 0
function S.update(app, dt)
    acc = acc + dt
    if acc >= .8 then acc = 0; watchPhoto(app) end
    if S.msg and S.msgKind == "err" and app.t - S.msgT > 5 then S.msg = nil end
    if S.msg and S.msgKind == "ok" and app.t - S.msgT > 4 and not S.uploading then S.msg = nil end
end

local PX, PY, PW, PH = 110, 108, 1060, 572

function S.draw(app)
    B.draw(app, "menu", .35)
    local k = app.data.options.motion and ease((app.t - S.t0) / .35) or 1
    local old = T.gAlpha
    T.gAlpha = old * k
    T.text(isSelf() and "Mi cuenta" or "Perfil", 56, 36, "display", 42, T.gold)
    T.text(isSelf() and "Tu foto, tu nombre, tus estadísticas en línea, tus cosméticos y tu sesión." or "Estadísticas en línea y cosméticos equipados.",
        58, 90, "ui", 17, T.muted)
    T.button(app, "pf_back", "Volver", 1110, 38, 130, 42, function() leave(app) end, {style = "ghost", size = 17})
    local py = PY - (1 - k) * 16
    T.panel(PX, py, PW, PH, {gold = true})
    if not Auth.loggedIn() then
        T.text("Inicia sesión para ver tu perfil.", PX + 40, py + 200, "ui", 20, T.paper, PW - 80, "center")
        T.button(app, "pf_login", "Iniciar sesión", PX + PW / 2 - 130, py + 270, 260, 52, function() app:go("login", {back = "profile"}) end,
            {style = "gold", size = 19})
        T.gAlpha = old
        return
    end
    local d = S.data
    local me = isSelf()
    -- columna izquierda: foto y nombre
    local lx, lw = PX + 40, 300
    local size = 140
    -- el marco equipado sobresale ~16 % por cada lado (y algunos llevan adornos aún más altos): hueco arriba para que no
    -- se salga del panel
    local ax, ay = lx + (lw - size) / 2, py + 62
    local who = d or {username = Auth.username(), avatar_path = nil}
    -- retrato con el marco equipado
    local frame = PV.eqOf(d or {}).frame
    if me then frame = require("online.shop").mine().frame or frame end
    require("online.cosmetics").avatar(app, ax, ay, size, frame, 1, 0, (not me) and who or nil)
    local name = Social.nameOf(d or {username = Auth.username()})
    UI.userText(UI.fit(name, "display", 32, lw), lx, ay + size + 26, "display", 32, T.gold, lw, "center")
    local uname = (d and d.username) or Auth.username()
    if uname and uname ~= name then UI.userText(UI.fit("@" .. uname, "ui", 16, lw), lx, ay + size + 68, "ui", 16, T.muted, lw, "center") end
    local ty = ay + size + 94
    if d and d.presence and not me then
        local kind, text = Social.status(d.presence)
        Av.dot(app, lx + lw / 2 - T.width(text, "ui", 15) / 2 - 12, ty + 9, 5, kind)
        T.text(text, lx, ty, "ui", 15, T.paper, lw, "center")
    elseif me then
        T.text(UI.stateText(), lx, ty, "ui", 15, T.paper, lw, "center")
        -- correo de la cuenta (solo sirve para recuperar la contraseña)
        local mail = Auth.email()
        if Auth.noEmail() or not mail then T.text("Sin correo", lx, ty + 24, "ui", 15, T.faint, lw, "center")
        else UI.userText(UI.fit(mail, "ui", 15, lw), lx, ty + 24, "ui", 15, T.muted, lw, "center") end
    end
    -- botones de la columna izquierda
    local by = py + PH - 150
    if me then
        -- foto, correo y sesión (lo que antes estaba en «Cuenta» del inicio de sesión)
        local half = (lw - 12) / 2
        local y1 = ty + 54
        T.button(app, "pf_photo", "Cambiar foto", lx, y1, half, 44, function() app:pickProfileImage() end, {style = "gold", size = 16, disabled = S.uploading})
        T.button(app, "pf_nophoto", "Quitar foto", lx + half + 12, y1, half, 44, function()
            app:clearProfileImage()
        end, {style = "ghost", size = 15, disabled = S.uploading or not V.hasProfile()})
        local y2 = y1 + 54
        if Auth.source() ~= "launcher" then
            T.button(app, "pf_mail", (Auth.noEmail() or not Auth.email()) and "Añadir correo" or "Cambiar correo", lx, y2, lw, 40, function()
                app:go("login", {mode = "addemail", back = "profile"})
            end, {style = "ghost", size = 15})
            y2 = y2 + 50
        end
        T.button(app, "pf_logout", "Cerrar sesión", lx, y2, lw, 44, function()
            Auth.signOut()
            pcall(function() require("online.presence").reset() end)
            app:notify("Sesión cerrada.", T.gold)
            app:go("login", {back = "menu", next = "menu"})
        end, {style = "danger", size = 16})
    elseif d then
        local fs = d.friendship
        -- trueque (0038): encima de los botones de amistad
        if PV.canTrade(app, d, d) then
            T.button(app, "pf_trade", "Proponer trueque", lx + 20, by - 58, lw - 40, 46, function()
                app:go("trade", {partner = d, back = "profile", backArgs = {user_id = d.id, back = S.back, backArgs = S.backArgs}})
            end, {style = "gold", size = 16, icon = require("online.trades").icon("trueque")})
        end
        if fs == "none" then
            T.button(app, "pf_add", "Añadir amigo", lx + 20, by, lw - 40, 46, function()
                if S.busy then return end
                S.busy = true
                Social.request(d.id, function(ok, data, msg)
                    S.busy = false
                    if ok then d.friendship = (type(data) == "table" and data.status == "accepted") and "accepted" or "pending_out"; say(app, d.friendship == "accepted" and "Ahora sois amigos." or "Solicitud enviada.", "ok")
                    else say(app, msg or "No se pudo enviar la solicitud.", "err") end
                end)
            end, {style = "gold", size = 17, disabled = S.busy})
        elseif fs == "pending_in" then
            T.button(app, "pf_acc", "Aceptar solicitud", lx + 20, by, lw - 40, 46, function()
                if S.busy then return end
                S.busy = true
                Social.respond(d.id, true, function(ok, _, msg)
                    S.busy = false
                    if ok then d.friendship = "accepted"; say(app, "Ahora sois amigos.", "ok") else say(app, msg or "No se pudo completar.", "err") end
                end)
            end, {style = "gold", size = 17, disabled = S.busy})
        elseif fs == "pending_out" then
            T.text("Solicitud enviada", lx, by + 12, "ui", 16, T.muted, lw, "center")
        elseif fs == "accepted" then
            local f = Social.find(d.id)
            if f and f.joinable and f.presence and f.presence.room_id then
                T.button(app, "pf_join", "Unirse a su sala", lx + 20, by, lw - 40, 46, function()
                    if S.busy then return end
                    S.busy = true
                    Social.join(f.presence.room_id, function(ok, state, msg)
                        S.busy = false
                        if ok then if state and state[1] and not state.room then state = state[1] end; app:go("lobby", {state = state, back = "menu"})
                        else say(app, msg or "No se pudo entrar en la sala.", "err") end
                    end)
                end, {style = "gold", size = 17, disabled = S.busy})
            elseif Social.room then
                local inRoom = Social.room.members and Social.room.members[d.id]
                T.button(app, "pf_inv", inRoom and "Ya está en tu sala" or "Invitar a mi sala", lx + 20, by, lw - 40, 46, function()
                    Social.invite(d.id, Social.room.id, function(ok, _, msg)
                        if ok then say(app, "Invitación enviada.", "ok") else say(app, msg or "No se pudo invitar.", "err") end
                    end)
                end, {style = "gold", size = 17, disabled = inRoom ~= nil})
            end
            T.button(app, "pf_rm", "Quitar de amigos", lx + 20, by + 56, lw - 40, 40, function()
                if S.busy then return end
                S.busy = true
                Social.remove(d.id, function(ok, _, msg)
                    S.busy = false
                    if ok then d.friendship = "none"; say(app, "Amigo quitado.", "ok") else say(app, msg or "No se pudo quitar.", "err") end
                end)
            end, {style = "ghost", size = 15, disabled = S.busy})
        end
    end
    -- columna derecha: la ficha pública (la misma que ven los demás al pulsarte)
    local rx = PX + 380
    local rw = PW - 380 - 36
    if S.loading and not d then
        local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
        T.text(I.tr("Cargando") .. dots, rx, py + 220, "ui", 20, T.muted, rw, "center")
    elseif S.err and not d then
        T.text(S.err, rx, py + 200, "ui", 18, T.red, rw, "center")
        T.button(app, "pf_retry", "Reintentar", rx + rw / 2 - 100, py + 250, 200, 46, function() load(app) end, {style = "normal", size = 17})
    elseif d then
        T.text(me and "Así te ven los demás" or "Su ficha", rx, py + 26, "display", 24, T.gold, rw)
        local prof = PV.merge(d, nil)
        if me then prof.id, prof.user_id = Auth.userId(), Auth.userId() end
        local sheetH = PH - 60 - 70 - (me and 60 or 0)
        PV.drawSheet(app, prof, rx, py + 66, rw, sheetH)
        if me then
            local hy = py + 66 + sheetH + 16
            -- tres botones a la derecha (Trueques, Inventario, Tienda); si la columna es estrecha ocupan todo el ancho y la
            -- nota se omite (antes se apretujaba en una columna de pocas letras)
            local gap = 10
            local bw = math.min(190, math.floor((rw - gap * 2) / 3))
            local bx0 = rx + rw - (bw * 3 + gap * 2)
            if bx0 - rx >= 240 then
                T.text("Se compra en la Tienda y se equipa en el Inventario.", rx, hy + 2, "ui", 14, T.muted, bx0 - rx - 16)
            end
            local function bxAt(i) return bx0 + (i - 1) * (bw + gap) end
            if Modes.hasScene("trades") then
                local Tr = require("online.trades")
                T.button(app, "pf_trades", "Trueques", bxAt(1), hy, bw, 42, function() app:go("trades", {back = "profile"}) end,
                    {style = "normal", size = 15, icon = Tr.icon("trueque")})
                local n = Tr.incomingCount()
                if n > 0 then
                    local cx = bxAt(1) + bw - 4
                    T.color({.03,.02,.05}); love.graphics.circle("fill", cx, hy + 4, 12, 20)
                    T.color(T.red); love.graphics.circle("fill", cx, hy + 4, 10, 20)
                    T.text(tostring(math.min(n, 99)), cx - 11, hy - 4, "bold", 13, {1,1,1}, 22, "center")
                end
            end
            if Modes.hasScene("online_inventory") then
                T.button(app, "pf_inv", "Inventario", bxAt(2), hy, bw, 42, function() app:go("online_inventory", {back = "profile"}) end, {style = "gold", size = 15, icon = "bag"})
            end
            if Modes.hasScene("online_shop") then
                T.button(app, "pf_shop", "Tienda", bxAt(3), hy, bw, 42, function() app:go("online_shop", {back = "profile"}) end, {style = "normal", size = 15, icon = "chest"})
            end
        end
    end
    -- mensaje (zona fija abajo)
    if S.msg then
        local k2 = math.min(1, (S.uploading and 1) or (5 - (app.t - S.msgT)) * 2)
        T.text(S.msg, PX + 40, py + PH - 36, "ui", 15, S.msgKind == "err" and T.red or T.green, PW - 80, "center", k2)
    end
    T.gAlpha = old
end

function S.keypressed(app, key)
    if key == "escape" then leave(app); return true end
end

return S
