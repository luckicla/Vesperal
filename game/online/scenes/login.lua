-- Inicio de sesión: pestañas «Entrar» (nombre de usuario o correo + contraseña) y «Crear cuenta» (nombre + contraseña,
-- correo opcional plegado), elección de nombre para cuentas de correo sin nombre (claim_username), añadir un correo
-- a una cuenta que no lo tiene y panel de la cuenta (cerrar sesión). Con launcher no hace falta: la sesión llega sola.
-- Escena «login»; se abre con app:go("login", {back = "menu"}).
local utf8 = require("utf8")
local T = require("ui.theme")
local B = require("ui.backdrop")
local Auth = require("online.auth")
local Api = require("online.api")
local Sync = require("online.sync")
local Net = require("online.net")
local Config = require("online.config")
local UI = require("online.ui")
local Mode = require("appmode")
local g = love.graphics
local S = {}

S.f = {who = "", password = "", password2 = "", name = "", mail = "", username = ""}
S.mode, S.focus, S.busy, S.msg, S.msgKind, S.show = "login", nil, false, nil, "err", false
S.showMail = false         -- «Añadir correo (opcional)» desplegado en Crear cuenta
S.nameStatus, S.nameDue, S.nameSeq = "idle", nil, 0   -- comprobación en vivo del nombre al crear cuenta
S.back = "menu"
S.rects, S.fa = {}, {}
S.t0, S.modeT0 = 0, 0

local PX, PW = 370, 540        -- panel
local CX, CW = 420, 440        -- contenido
local MAXLEN = {who = 120, password = 72, password2 = 72, name = 16, mail = 120, username = 16}
local CHECK_DELAY = .35        -- segundos sin teclear antes de preguntar si el nombre está libre

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

-- Teclado ---------------------------------------------------------------------
local function setFocus(app, key)
    S.focus = key
    if key then
        pcall(love.keyboard.setKeyRepeat, true)
        if app.mobile then pcall(love.keyboard.setTextInput, true) end
    else
        pcall(love.keyboard.setKeyRepeat, false)
        if app.mobile then pcall(love.keyboard.setTextInput, false) end
    end
end

local FIRST = {login = "who", register = "name", username = "username", addemail = "mail"}

local function setMode(app, mode)
    S.mode, S.modeT0, S.msg = mode, app.t, nil
    S.show = false
    if mode == "register" then S.nameDue = nil end
    -- el primer campo recibe el teclado (las pantallas de cuenta y sin servidor no tienen campos)
    setFocus(app, FIRST[mode])
end

local function leave(app, ok)
    setFocus(app, nil)
    S.f.password, S.f.password2 = "", ""
    -- tras iniciar sesión (ok) se va a S.next si la pantalla se abrió con next (p. ej. desde la ficha de Vesperal Online); si no, a S.back
    app:go((ok and S.next) or S.back or Mode.home())
end

function S.enter(app, args)
    args = args or {}
    S.back = args.back or Mode.home()
    if S.back == "login" then S.back = Mode.home() end
    S.next = args.next
    S.t0, S.modeT0 = app.t, app.t
    S.busy, S.msg, S.show, S.focus = false, nil, false, nil
    S.f.password, S.f.password2 = "", ""
    S.showMail, S.nameStatus, S.nameDue = false, "idle", nil
    S.direct = false
    if not Config.ok() then S.mode = "unconfigured"
    elseif Auth.loggedIn() then
        -- «Añadir correo» desde Mi cuenta (escena profile): el formulario directamente y, al guardarlo, de vuelta allí
        S.direct = args.mode == "addemail" and Auth.username() ~= nil
        S.mode = S.direct and "addemail" or (Auth.username() and "account" or "username")
    else S.mode = args.mode or "login" end
    setFocus(app, FIRST[S.mode])
end

-- Textos de error --------------------------------------------------------------
local AUTH_ERR = {
    invalid_credentials = "Nombre, correo o contraseña incorrectos.",
    locked = "Demasiados intentos con ese nombre. Espera 15 minutos.",
    email_not_confirmed = "Confirma tu correo antes de entrar.",
    network = "No hay conexión con el servidor.",
    unavailable = "Este dispositivo no puede conectarse todavía.",
    user_exists = "Ese correo ya tiene una cuenta.",
    email_taken = "Ese correo ya está en otra cuenta.",
    name_taken = "Ese nombre no está disponible.",
    invalid_name = "El nombre debe tener de 3 a 16 caracteres: letras, números, _ y -.",
    weak_password = "La contraseña necesita al menos 8 caracteres.",
    rate_limited = "Demasiados intentos. Espera un momento.",
    signup_disabled = "Ahora mismo no se admiten cuentas nuevas.",
    invalid_email = "Escribe un correo válido.",
    unconfigured = "El servidor todavía no está configurado.",
}
local function authErr(code) return AUTH_ERR[code] or "No se pudo completar. Inténtalo de nuevo." end

local function nameErr(err)
    local s = ((err and err.code or "") .. " " .. (err and err.message or "")):lower()
    if err and (err.status == 0) then return authErr(err.code == "unavailable" and "unavailable" or "network") end
    if s:find("taken") or s:find("exist") or s:find("duplicate") or s:find("unique") or s:find("already") then return "Ese nombre no está disponible." end
    if s:find("reserved") then return "Ese nombre no está disponible." end
    if s:find("invalid") or s:find("format") or s:find("length") or s:find("check") then
        return "El nombre debe tener de 3 a 16 caracteres: letras, números, _ y -."
    end
    return "No se pudo reservar ese nombre."
end

-- Acciones -----------------------------------------------------------------------
local validEmail, validName = Auth.validEmail, Auth.validName

local function afterSession(app)
    S.busy, S.msg = true, nil
    Sync.pull(function(ok)
        S.busy = false
        if app.sceneName ~= "login" then return end
        if not Auth.loggedIn() then return end
        if Auth.username() then
            app:notify("Sesión iniciada: " .. Auth.username(), T.gold)
            app:play("confirm")
            leave(app, true)
        elseif ok then
            setMode(app, "username")
        else
            app:notify("Sesión iniciada. Se sincronizará en cuanto haya conexión.", T.gold)
            leave(app, true)
        end
    end)
end

-- Comprobación en vivo del nombre (crear cuenta): idle / invalid / checking / free / taken / error
local function nameTyped()
    S.nameSeq = S.nameSeq + 1
    local n = S.f.name
    if n == "" then S.nameStatus, S.nameDue = "idle", nil
    elseif not validName(n:lower()) then S.nameStatus, S.nameDue = "invalid", nil
    else S.nameStatus, S.nameDue = "checking", true end   -- nameDue pasa a ser una hora en el próximo update
end

function S.update(app, dt)
    if S.mode ~= "register" or not S.nameDue then return end
    if S.nameDue == true then S.nameDue = app.t + CHECK_DELAY; return end
    if app.t < S.nameDue then return end
    S.nameDue = nil
    local seq, n = S.nameSeq, S.f.name
    Auth.nameAvailable(n, function(ok, status)
        if S.nameSeq ~= seq or S.mode ~= "register" then return end
        if ok then S.nameStatus = status == "free" and "free" or status == "taken" and "taken" or "invalid"
        else S.nameStatus = "error" end
    end)
end

local function submit(app)
    if S.busy then return end
    setFocus(app, nil)
    local f = S.f
    local function fail(text) S.msg, S.msgKind = text, "err" end
    if S.mode == "login" then
        if f.who == "" or f.password == "" then return fail(authErr("invalid_credentials")) end
        if f.who:find("@", 1, true) and not validEmail(f.who) then return fail(authErr("invalid_email")) end
        if Net.available() == false then return fail(authErr("unavailable")) end
        S.busy, S.msg = true, nil
        Auth.signIn(f.who, f.password, function(ok, err)
            if app.sceneName ~= "login" then S.busy = false; return end
            if not ok then
                S.busy, S.msg, S.msgKind = false, authErr(err), "err"
                setFocus(app, "password")
                return
            end
            afterSession(app)
        end)
    elseif S.mode == "register" then
        if not validName(f.name:lower()) then return fail(authErr("invalid_name")) end
        if #f.password < 8 then return fail(authErr("weak_password")) end
        if f.password ~= f.password2 then return fail("Las contraseñas no coinciden.") end
        local mail = S.showMail and f.mail or ""
        if mail ~= "" and not validEmail(mail) then return fail(authErr("invalid_email")) end
        if Net.available() == false then return fail(authErr("unavailable")) end
        S.busy, S.msg = true, nil
        Auth.signUp(f.name, f.password, mail, function(ok, info)
            if app.sceneName ~= "login" then S.busy = false; return end
            if not ok then
                S.busy, S.msg, S.msgKind = false, authErr(info), "err"
                if info == "name_taken" then S.nameStatus = "taken" elseif info == "invalid_name" then S.nameStatus = "invalid" end
                setFocus(app, (info == "name_taken" or info == "invalid_name") and "name" or "password")
                return
            end
            if info == "email_failed" then app:notify("Cuenta creada, pero no se pudo guardar el correo. Puedes añadirlo desde tu cuenta.", T.gold) end
            afterSession(app)
        end)
    elseif S.mode == "addemail" then
        if not validEmail(f.mail) then return fail(authErr("invalid_email")) end
        if f.password == "" then return fail(authErr("invalid_credentials")) end
        if Net.available() == false then return fail(authErr("unavailable")) end
        S.busy, S.msg = true, nil
        Auth.setEmail(f.mail, f.password, function(ok, err)
            S.busy = false
            if app.sceneName ~= "login" then return end
            if not ok then
                S.msg, S.msgKind = authErr(err), "err"
                setFocus(app, "password")
                return
            end
            app:notify("Correo guardado. Ya puedes recuperar la contraseña con él.", T.gold)
            app:play("confirm")
            S.f.password, S.f.mail = "", ""
            if S.direct then leave(app) else setMode(app, "account") end
        end)
    elseif S.mode == "username" then
        local n = f.username
        if not validName(n) then return fail(authErr("invalid_name")) end
        S.busy, S.msg = true, nil
        Api.claim_username(n, function(ok, _, err)
            S.busy = false
            if app.sceneName ~= "login" then return end
            if not ok then
                S.msg, S.msgKind = nameErr(err), "err"
                setFocus(app, "username")
                return
            end
            Auth.setUsername(n)
            Sync.pullSoon(1)
            app:notify("Nombre reservado: " .. n, T.gold)
            app:play("confirm")
            leave(app, true)
        end)
    end
end

local function fieldsOf(mode)
    if mode == "login" then return {"who", "password"} end
    if mode == "register" then
        if S.showMail then return {"name", "password", "password2", "mail"} end
        return {"name", "password", "password2"}
    end
    if mode == "addemail" then return {"mail", "password"} end
    if mode == "username" then return {"username"} end
    return {}
end

-- Entrada de texto ----------------------------------------------------------------
function S.textinput(app, text)
    local key = S.focus
    if not key or S.busy then return end
    local s = S.f[key]
    for _, ch in utf8.codes(text) do
        local c = utf8.char(ch)
        if key == "username" then
            c = c:lower()
            if not c:match("^[a-z0-9_%-]$") then c = "" end
        elseif key == "name" then
            if not c:match("^[A-Za-z0-9_%-]$") then c = "" end
        elseif key == "who" or key == "mail" then
            if not c:match("^[%w%.%-_+@']$") then c = "" end
        elseif ch < 32 or ch == 127 then c = "" end
        if c ~= "" and #s + #c <= MAXLEN[key] then s = s .. c end
    end
    S.f[key] = s
    S.msg = nil
    if key == "name" then nameTyped() end
end

function S.keypressed(app, key)
    if key == "escape" then
        if S.focus then setFocus(app, nil) else leave(app) end
        return true
    end
    local focus = S.focus
    if not focus then
        if key == "return" and fieldsOf(S.mode)[1] then submit(app); return true end
        return false
    end
    local list = fieldsOf(S.mode)
    if key == "backspace" then
        local s = S.f[focus]
        if #s > 0 then S.f[focus] = s:sub(1, (utf8.offset(s, -1) or 1) - 1) end
        S.msg = nil
        if focus == "name" then nameTyped() end
    elseif key == "tab" then
        for i, k in ipairs(list) do
            if k == focus then setFocus(app, list[i % #list + 1]); break end
        end
    elseif key == "return" or key == "kpenter" then
        if focus == list[#list] then submit(app)
        else
            for i, k in ipairs(list) do
                if k == focus then setFocus(app, list[i + 1]); break end
            end
        end
    elseif key == "v" and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
        local ok, clip = pcall(love.system.getClipboardText)
        if ok and clip then S.textinput(app, (clip:gsub("[\r\n]+", ""))) end
    end
    return true
end

function S.mousepressed(app, x, y, b)
    if S.focus then
        local r = S.rects[S.focus]
        if not (r and T.inside(r.x, r.y, r.w, r.h, x, y)) then setFocus(app, nil) end
    end
    return false
end

-- Dibujo ------------------------------------------------------------------------------
local function field(app, key, label, y, opts)
    opts = opts or {}
    local w = opts.w or CW
    T.text(label, CX, y, "ui", 14, T.muted)
    local fy = y + 20
    local h = 40
    S.rects[key] = {x = CX, y = fy, w = w, h = h}
    local focused = S.focus == key
    local over = T.inside(CX, fy, w, h, app.mx, app.my) and not app.blockHover
    local target = focused and 1 or (over and .5 or 0)
    S.fa[key] = (S.fa[key] or 0) + (target - (S.fa[key] or 0)) * math.min(1, app.dt * 14)
    local k = S.fa[key]
    T.rrect(CX, fy, w, h, 7, {.05,.04,.08}, .95)
    T.rrect(CX + .5, fy + .5, w - 1, h - 1, 7, T.mix(T.line, T.gold, k), 1, "line")
    local txt = S.f[key]
    if opts.mask and not S.show then txt = string.rep("*", utf8.len(txt) or #txt) end
    -- si no cabe, se ve el final (donde se escribe)
    while #txt > 1 and UI.userWidth(txt, "bold", 18) > w - 24 do
        txt = txt:sub((utf8.offset(txt, 2) or 2))
    end
    if txt == "" and not focused and opts.hint then
        T.text(opts.hint, CX + 12, fy + 11, "ui", 14, T.faint, w - 24)
    else
        T.noWave = true
        UI.userText(txt, CX + 12, fy + 8, "bold", 18, T.paper, w - 24)
        T.noWave = false
        if focused and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then
            T.color(T.gold)
            g.rectangle("fill", CX + 13 + UI.userWidth(txt, "bold", 18), fy + 8, 2, h - 16)
        end
    end
    T.hit(app, CX, fy, w, h, function() setFocus(app, key) end)
    return fy + h
end

-- Campo de contraseña con su botón «Ver»/«Ocultar» al lado.
local function passField(app, key, label, y)
    field(app, key, label, y, {mask = true, w = CW - 92})
    T.button(app, "lg_show_" .. key, S.show and "Ocultar" or "Ver", CX + CW - 84, y + 20, 84, 40, function() S.show = not S.show end,
        {style = "ghost", size = 14})
end

local function message(app, y)
    -- zona fija de 2 líneas: aunque cambie el texto, nada se mueve ni se solapa
    local text, col
    if S.busy then
        local dots = string.rep(".", math.floor(app.t * 2.5) % 4)
        text, col = (S.mode == "username" and "Reservando el nombre" or "Conectando") .. dots, T.gold
    elseif S.msg then
        text, col = S.msg, S.msgKind == "ok" and T.green or T.red
    elseif Net.available() == false then
        text, col = "Este dispositivo no puede conectarse todavía.", T.muted
    end
    if text then T.text(text, CX, y, "ui", 15, col, CW, "center") end
end

local function panelAnim(app)
    local k = app.data.options.motion and ease((app.t - S.t0) / .35) or 1
    local ck = app.data.options.motion and ease((app.t - S.modeT0) / .22) or 1
    return k, ck
end

local TITLES = {
    login = "Iniciar sesión",
    register = "Crear cuenta",
    addemail = "Añadir un correo",
    username = "Elige tu nombre",
}

-- Alturas de cada panel y posición de sus partes (relativas al borde de arriba del panel).
local function layout()
    if S.mode == "login" then
        return {ph = 440, tabs = 70, who = 120, password = 190, msg = 262, go = 304, note = 368}
    elseif S.mode == "register" then
        local L = {tabs = 70, name = 120, status = 184, password = 208, password2 = 276, fold = 346}
        if S.showMail then
            L.mail, L.mailnote, L.msg, L.go, L.ph = 388, 454, 496, 536, 610
        else
            L.msg, L.go, L.ph = 388, 428, 502
        end
        return L
    elseif S.mode == "addemail" then
        return {ph = 412, text = 76, mail = 156, password = 226, msg = 296, go = 338}
    end
    return {ph = 372, msg = 206, go = 258, sec = 324}   -- username
end

local NAME_STATUS = {
    idle = {"De 3 a 16 caracteres: letras, números, _ y -", "faint"},
    invalid = {"Usa de 3 a 16 caracteres: letras, números, _ y -", "red"},
    checking = {"Comprobando...", "muted"},
    free = {"Disponible", "green"},
    taken = {"Ese nombre no está disponible.", "red"},
    error = {"No se pudo comprobar el nombre ahora.", "muted"},
}

local function tabs(app, y)
    local half = (CW - 12) / 2
    local function tab(id, label, mode, x)
        local on = S.mode == mode
        -- la pestaña activa se ve dorada y no hace nada; la otra cambia de pantalla (y no se puede mientras se conecta)
        local fn = on and function() end or (not S.busy and function() setMode(app, mode) end or nil)
        T.button(app, id, label, x, y, half, 38, fn, {style = on and "gold" or "ghost", size = 17})
    end
    tab("lg_tab_in", "Entrar", "login", CX)
    tab("lg_tab_up", "Crear cuenta", "register", CX + half + 12)
end

-- Triángulo plegable + texto: «Añadir correo (opcional, para recuperar la contraseña)»
local function fold(app, y)
    local label = "Añadir correo (opcional, para recuperar la contraseña)"
    local hover = T.hit(app, CX, y, CW, 36, function() if not S.busy then S.showMail = not S.showMail; if S.showMail then setFocus(app, "mail") end end end, "lg_fold")
    local col = hover and T.paper or T.gold
    T.color(col)
    local cx, cy = CX + 8, y + 10
    if S.showMail then g.polygon("fill", cx - 5, cy - 3, cx + 5, cy - 3, cx, cy + 4)
    else g.polygon("fill", cx - 3, cy - 5, cx + 4, cy, cx - 3, cy + 5) end
    T.text(label, CX + 24, y + 3, "ui", 14, col, CW - 24)
end

local function drawForm(app, k, ck)
    local L = layout()
    local PH = L.ph
    local py = math.floor((T.H - PH) / 2) - (1 - k) * 18
    T.panel(PX, py, PW, PH, {gold = true})
    T.text(TITLES[S.mode], PX, py + 26, "display", 34, T.gold, PW, "center", ck)
    local old = T.gAlpha
    T.gAlpha = old * ck
    if S.mode ~= "username" then
        T.button(app, "lg_back", "Volver", PX + 18, py + 18, 92, 34, function() leave(app) end, {style = "ghost", size = 15})
    end
    if S.mode == "login" or S.mode == "register" then tabs(app, py + L.tabs) end

    if S.mode == "login" then
        field(app, "who", "Nombre o correo", py + L.who, {hint = "Tu nombre de usuario"})
        passField(app, "password", "Contraseña", py + L.password)
        T.text("¿Olvidaste la contraseña? Se recupera desde el launcher y solo si tu cuenta tiene un correo; sin él no hay forma de recuperarla.",
            CX, py + L.note, "ui", 14, T.faint, CW, "center")
    elseif S.mode == "register" then
        field(app, "name", "Nombre de usuario", py + L.name, {hint = "p. ej. luna_42"})
        local st = NAME_STATUS[S.nameStatus] or NAME_STATUS.idle
        T.text(st[1], CX, py + L.status, "ui", 14, st[2] == "green" and T.green or st[2] == "red" and T.red or st[2] == "muted" and T.muted or T.faint, CW)
        passField(app, "password", "Contraseña", py + L.password)
        field(app, "password2", "Repetir contraseña", py + L.password2, {mask = true, w = CW - 92})
        fold(app, py + L.fold)
        if S.showMail then
            field(app, "mail", "Correo (opcional)", py + L.mail, {hint = "tucorreo@ejemplo.com"})
            T.text("Sin correo no podrás recuperar la contraseña si la olvidas. Puedes añadirlo después desde tu cuenta.",
                CX, py + L.mailnote, "ui", 14, T.muted, CW)
        end
    elseif S.mode == "addemail" then
        T.text("Solo sirve para recuperar la contraseña si la olvidas. Tu nombre de usuario sigue valiendo para entrar. Revisa que esté bien escrito.",
            CX, py + L.text, "ui", 16, T.paper, CW, "center")
        field(app, "mail", "Correo", py + L.mail, {hint = "tucorreo@ejemplo.com"})
        passField(app, "password", "Tu contraseña (para confirmar)", py + L.password)
    else
        T.text("Así te verán tus amigos. De 3 a 16 caracteres: letras, números, _ y -", CX, py + 76, "ui", 16, T.paper, CW, "center", ck)
        field(app, "username", "Nombre de usuario", py + 126, {hint = "p. ej. luna_42"})
    end

    message(app, py + L.msg)
    local primary = ({login = "Entrar", register = "Crear cuenta", addemail = "Guardar correo"})[S.mode] or "Reservar nombre"
    T.button(app, "lg_go", primary, CX, py + L.go, CW, 52, function() submit(app) end,
        {style = "gold", size = 20, font = "display", disabled = S.busy, pulse = not S.busy and not S.msg})
    if S.mode == "username" then
        T.button(app, "lg_later", "Más tarde", CX, py + L.sec, CW, 42, function() leave(app) end, {style = "ghost", size = 16, disabled = S.busy})
    end
    T.gAlpha = old
end

local SYNC_TEXT = {
    ok = "Tu cuenta está sincronizada.",
    loading = "Sincronizando tu cuenta...",
    pending = "Hay cambios pendientes de enviar.",
    error = "No se pudo sincronizar. Se reintentará.",
    idle = "",
}

local function drawAccount(app, k, ck)
    local noEmail = Auth.noEmail() and Auth.source() == "local"
    local PH = noEmail and 430 or 410
    local py = math.floor((T.H - PH) / 2) - (1 - k) * 18
    T.panel(PX, py, PW, PH, {gold = true})
    local old = T.gAlpha
    T.gAlpha = old * ck
    local st = UI.state()
    local size = 96
    local ax = T.W / 2 - size / 2
    UI.avatar(app, ax, py + 34, size, 1, 0)
    UI.dot(app, ax + size - 4, py + 34 + size - 4, 9, st)
    local name = UI.fit(Auth.username() or "...", "display", 32, CW)
    UI.userText(name, CX, py + 150, "display", 32, T.gold, CW, "center")
    T.text(UI.stateText(st), CX, py + 196, "ui", 17, T.paper, CW, "center")
    T.text(SYNC_TEXT[Sync.state] or "", CX, py + 224, "ui", 15, T.muted, CW, "center")
    if Auth.source() == "launcher" then
        T.text("Sesión iniciada desde el launcher.", CX, py + 252, "ui", 14, T.faint, CW, "center")
    elseif noEmail then
        T.text("Sin correo: no podrás recuperar la contraseña.", CX, py + 252, "ui", 14, T.gold, CW, "center")
        T.button(app, "lg_addmail", "Añadir correo", CX, py + 280, CW, 40, function()
            S.f.mail, S.f.password = "", ""
            setMode(app, "addemail")
        end, {style = "ghost", size = 16})
    end
    local half = (CW - 12) / 2
    local by = py + PH - 80
    T.button(app, "lg_out", "Cerrar sesión", CX, by, half, 52, function()
        Auth.signOut()
        require("online.presence").reset()
        S.f.password = ""
        app:notify("Sesión cerrada.", T.gold)
        setMode(app, "login")
    end, {style = "danger", size = 17})
    T.button(app, "lg_back", "Volver", CX + half + 12, by, half, 52, function() leave(app) end, {style = "gold", size = 18})
    T.gAlpha = old
end

local function drawUnconfigured(app, k, ck)
    local PH = 270
    local py = math.floor((T.H - PH) / 2) - (1 - k) * 18
    T.panel(PX, py, PW, PH, {gold = true})
    T.text("Vesperial Online", PX, py + 30, "display", 34, T.gold, PW, "center")
    T.text("El servidor todavía no está configurado. Cuando lo esté, aquí podrás iniciar sesión.", CX, py + 86, "ui", 16, T.paper, CW, "center")
    T.button(app, "lg_back", "Volver", CX + CW / 2 - 110, py + 190, 220, 50, function() leave(app) end, {style = "gold", size = 18})
end

function S.draw(app)
    B.draw(app, "newrun", .35)
    S.rects = {}
    local k, ck = panelAnim(app)
    local old = T.gAlpha
    T.gAlpha = old * k
    if S.mode == "account" then drawAccount(app, k, ck)
    elseif S.mode == "unconfigured" then drawUnconfigured(app, k, ck)
    else drawForm(app, k, ck) end
    T.gAlpha = old
    -- si la sesión se cierra o se abre desde fuera (caducada, launcher), la pantalla se ajusta
    if (S.mode == "account" or S.mode == "addemail") and not Auth.loggedIn() then setMode(app, "login")
    elseif S.mode == "login" and Auth.loggedIn() and not S.busy then
        S.mode = Auth.username() and "account" or "username"
    end
end

return S
