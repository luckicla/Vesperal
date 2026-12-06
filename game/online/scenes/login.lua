-- Inicio de sesión mínimo: correo y contraseña (entrar o crear cuenta), nombre de usuario
-- (claim_username) y panel de la cuenta (cerrar sesión). Con launcher no hace falta: la
-- sesión llega sola. Escena «login»; se abre con app:go("login", {back = "menu"}).
local utf8 = require("utf8")
local T = require("ui.theme")
local B = require("ui.backdrop")
local Auth = require("online.auth")
local Api = require("online.api")
local Sync = require("online.sync")
local Net = require("online.net")
local Config = require("online.config")
local UI = require("online.ui")
local g = love.graphics
local S = {}

S.f = {email = "", password = "", username = ""}
S.mode, S.focus, S.busy, S.msg, S.msgKind, S.show = "login", nil, false, nil, "err", false
S.back = "menu"
S.rects, S.fa = {}, {}
S.t0, S.modeT0 = 0, 0

local PX, PW = 370, 540        -- panel
local CX, CW = 420, 440        -- contenido
local MAXLEN = {email = 120, password = 72, username = 16}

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

local function setMode(app, mode)
    S.mode, S.modeT0, S.msg = mode, app.t, nil
    -- el primer campo recibe el teclado (las pantallas de cuenta y sin servidor no tienen campos)
    local first = ({login = "email", register = "email", username = "username"})[mode]
    setFocus(app, first)
end

local function leave(app)
    setFocus(app, nil)
    S.f.password = ""
    app:go(S.back or "menu")
end

function S.enter(app, args)
    args = args or {}
    S.back = args.back or "menu"
    if S.back == "login" then S.back = "menu" end
    S.t0, S.modeT0 = app.t, app.t
    S.busy, S.msg, S.show, S.focus = false, nil, false, nil
    S.f.password = ""
    if not Config.ok() then S.mode = "unconfigured"
    elseif Auth.loggedIn() then S.mode = Auth.username() and "account" or "username"
    else S.mode = args.mode or "login" end
    setFocus(app, ({login = "email", register = "email", username = "username"})[S.mode])
end

-- Textos de error --------------------------------------------------------------
local AUTH_ERR = {
    invalid_credentials = "Correo o contraseña incorrectos.",
    email_not_confirmed = "Confirma tu correo antes de entrar.",
    network = "No hay conexión con el servidor.",
    unavailable = "Este dispositivo no puede conectarse todavía.",
    user_exists = "Ese correo ya tiene una cuenta.",
    weak_password = "La contraseña es demasiado débil.",
    rate_limited = "Demasiados intentos. Espera un momento.",
    signup_disabled = "Ahora mismo no se admiten cuentas nuevas.",
    invalid_email = "Escribe un correo válido.",
    unconfigured = "El servidor todavía no está configurado.",
}
local function authErr(code) return AUTH_ERR[code] or "No se pudo completar. Inténtalo de nuevo." end

local function nameErr(err)
    local s = ((err and err.code or "") .. " " .. (err and err.message or "")):lower()
    if err and (err.status == 0) then return authErr(err.code == "unavailable" and "unavailable" or "network") end
    if s:find("taken") or s:find("exist") or s:find("duplicate") or s:find("unique") or s:find("already") then return "Ese nombre ya está cogido." end
    if s:find("invalid") or s:find("format") or s:find("length") or s:find("check") then
        return "El nombre debe tener de 3 a 16 caracteres: letras minúsculas, números y _."
    end
    return "No se pudo reservar ese nombre."
end

-- Acciones -----------------------------------------------------------------------
local function validEmail(e) return e:match("^[^@%s]+@[^@%s]+%.[^@%s]+$") ~= nil end
local function validName(n) return #n >= 3 and #n <= 16 and n:match("^[a-z0-9_]+$") ~= nil end

local function afterSession(app)
    S.busy, S.msg = true, nil
    Sync.pull(function(ok)
        S.busy = false
        if app.sceneName ~= "login" then return end
        if not Auth.loggedIn() then return end
        if Auth.username() then
            app:notify("Sesión iniciada: " .. Auth.username(), T.gold)
            app:play("confirm")
            leave(app)
        elseif ok then
            setMode(app, "username")
        else
            app:notify("Sesión iniciada. Se sincronizará en cuanto haya conexión.", T.gold)
            leave(app)
        end
    end)
end

local function submit(app)
    if S.busy then return end
    setFocus(app, nil)
    local f = S.f
    if S.mode == "login" or S.mode == "register" then
        if not validEmail(f.email) then S.msg, S.msgKind = "Escribe un correo válido.", "err"; return end
        if #f.password < 6 then S.msg, S.msgKind = "La contraseña necesita al menos 6 caracteres.", "err"; return end
        if Net.available() == false then S.msg, S.msgKind = authErr("unavailable"), "err"; return end
        S.busy, S.msg = true, nil
        local reg = S.mode == "register"
        local fn = reg and Auth.signUp or Auth.signIn
        fn(f.email, f.password, function(ok, info)
            if app.sceneName ~= "login" then S.busy = false; return end
            if not ok then
                S.busy, S.msg, S.msgKind = false, authErr(info), "err"
                setFocus(app, "password")
                return
            end
            if info == "confirm_email" then
                S.busy = false
                setMode(app, "login")
                S.msg, S.msgKind = "Te hemos enviado un correo. Confírmalo y luego entra.", "ok"
                return
            end
            afterSession(app)
        end)
    elseif S.mode == "username" then
        local n = f.username
        if not validName(n) then
            S.msg, S.msgKind = "El nombre debe tener de 3 a 16 caracteres: letras minúsculas, números y _.", "err"
            return
        end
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
            leave(app)
        end)
    end
end

local function fieldsOf(mode)
    if mode == "login" or mode == "register" then return {"email", "password"} end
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
            if not c:match("^[a-z0-9_]$") then c = "" end
        elseif key == "email" then
            if not c:match("^[%w%.%-_+@']$") then c = "" end
        elseif ch < 32 or ch == 127 then c = "" end
        if c ~= "" and #s + #c <= MAXLEN[key] then s = s .. c end
    end
    S.f[key] = s
    S.msg = nil
end

function S.keypressed(app, key)
    if key == "escape" then
        if S.focus then setFocus(app, nil) else leave(app) end
        return true
    end
    local focus = S.focus
    if not focus then
        if key == "return" and (S.mode == "login" or S.mode == "register" or S.mode == "username") then submit(app); return true end
        return false
    end
    local list = fieldsOf(S.mode)
    if key == "backspace" then
        local s = S.f[focus]
        if #s > 0 then S.f[focus] = s:sub(1, (utf8.offset(s, -1) or 1) - 1) end
        S.msg = nil
    elseif key == "tab" then
        for i, k in ipairs(list) do
            if k == focus then setFocus(app, list[i % #list + 1]); break end
        end
    elseif key == "return" or key == "kpenter" then
        if focus == "email" then setFocus(app, "password") else submit(app) end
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
        UI.userText(txt, CX + 12, fy + 8, "bold", 18, T.paper, w - 24)
        if focused and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then
            T.color(T.gold)
            g.rectangle("fill", CX + 13 + UI.userWidth(txt, "bold", 18), fy + 8, 2, h - 16)
        end
    end
    T.hit(app, CX, fy, w, h, function() setFocus(app, key) end)
    return fy + h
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
    login = {"Iniciar sesión", "Entra con tu cuenta para guardar tu oro y tu colección en línea."},
    register = {"Crear cuenta", "Un correo y una contraseña bastan. Después elegirás tu nombre."},
    username = {"Elige tu nombre", "Así te verán tus amigos. De 3 a 16 caracteres: minúsculas, números y _."},
}

-- Alturas de cada panel y posición de sus partes (relativas al borde de arriba del panel).
local LAY = {
    login    = {ph = 450, msg = 270, go = 322, sec = 388},
    username = {ph = 372, msg = 206, go = 258, sec = 324},
}
LAY.register = LAY.login

local function drawForm(app, k, ck)
    local L = LAY[S.mode]
    local PH = L.ph
    local py = math.floor((T.H - PH) / 2) - (1 - k) * 18
    T.panel(PX, py, PW, PH, {gold = true})
    local t = TITLES[S.mode]
    T.text(t[1], PX, py + 26, "display", 34, T.gold, PW, "center", ck)
    T.text(t[2], CX, py + 76, "ui", 16, T.paper, CW, "center", ck)
    local old = T.gAlpha
    T.gAlpha = old * ck
    if S.mode == "username" then
        field(app, "username", "Nombre de usuario", py + 126, {hint = "p. ej. luna_42"})
    else
        field(app, "email", "Correo", py + 126, {hint = "tucorreo@ejemplo.com"})
        field(app, "password", "Contraseña", py + 198, {mask = true, w = CW - 92})
        T.button(app, "lg_show", S.show and "Ocultar" or "Ver", CX + CW - 84, py + 218, 84, 40, function() S.show = not S.show end,
            {style = "ghost", size = 14})
    end
    message(app, py + L.msg)
    local primary = S.mode == "login" and "Entrar" or S.mode == "register" and "Crear cuenta" or "Reservar nombre"
    T.button(app, "lg_go", primary, CX, py + L.go, CW, 52, function() submit(app) end,
        {style = "gold", size = 20, font = "display", disabled = S.busy, pulse = not S.busy and not S.msg})
    if S.mode == "username" then
        T.button(app, "lg_later", "Más tarde", CX, py + L.sec, CW, 42, function() leave(app) end, {style = "ghost", size = 16, disabled = S.busy})
    else
        local half = (CW - 12) / 2
        T.button(app, "lg_switch", S.mode == "login" and "Crear una cuenta" or "Ya tengo cuenta", CX, py + L.sec, half, 42,
            function() setMode(app, S.mode == "login" and "register" or "login") end, {style = "ghost", size = 16, disabled = S.busy})
        T.button(app, "lg_back", "Volver", CX + half + 12, py + L.sec, half, 42, function() leave(app) end, {style = "ghost", size = 16})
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
    local PH = 410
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
    end
    local half = (CW - 12) / 2
    T.button(app, "lg_out", "Cerrar sesión", CX, py + 330, half, 52, function()
        Auth.signOut()
        require("online.presence").reset()
        S.f.password = ""
        app:notify("Sesión cerrada.", T.gold)
        setMode(app, "login")
    end, {style = "danger", size = 17})
    T.button(app, "lg_back", "Volver", CX + half + 12, py + 330, half, 52, function() leave(app) end, {style = "gold", size = 18})
    T.gAlpha = old
end

local function drawUnconfigured(app, k, ck)
    local PH = 270
    local py = math.floor((T.H - PH) / 2) - (1 - k) * 18
    T.panel(PX, py, PW, PH, {gold = true})
    T.text("Vesperal Online", PX, py + 30, "display", 34, T.gold, PW, "center")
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
    if S.mode == "account" and not Auth.loggedIn() then setMode(app, "login")
    elseif S.mode == "login" and Auth.loggedIn() and not S.busy then
        S.mode = Auth.username() and "account" or "username"
    end
end

return S
