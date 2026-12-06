-- Sesión (ONLINE.md, sección 2).
--
--   * Con el launcher: VESPERAL_SESSION_FILE apunta a un JSON temporal
--     {access_token, refresh_token, expires_at, user:{id, username}, url, anon_key}.
--     Se lee al arrancar, se BORRA y la sesión vive solo en memoria. El juego renueva
--     el token él mismo con el refresh_token (solo cuando le queda poco).
--   * Sin launcher (Android o el juego abierto suelto): inicio de sesión por correo y
--     contraseña. La sesión se guarda en un archivo propio de la carpeta de guardado
--     (online_session.dat), NUNCA dentro del perfil (perfil.dat), así que no viaja con
--     copias ni exportaciones del perfil. Está ofuscada (no es cifrado fuerte: evita
--     que el token se lea a simple vista).
--   * Los tokens jamás se imprimen ni se escriben en ningún registro.
local Json = require("online.json")
local Config = require("online.config")
local Net = require("online.net")

local Auth = {}

local session = nil          -- {access_token, refresh_token, expires_at, user={id, username, email}, source}
local listeners = {}
local waiters = nil          -- callbacks esperando a que termine una renovación
local verifying = false
local nextCheck = 0
local retryAt = nil
local launcherPath = nil     -- ruta original de VESPERAL_SESSION_FILE (para devolverle la sesión renovada)

local FILE = "online_session.dat"
local KEYFILE = "online_key.dat"
local REFRESH_MARGIN = 90    -- segundos antes de caducar en los que se renueva

local function now() return os.time() end

-- Eventos: "login" (hay sesión utilizable), "refresh", "logout", "expired", "profile".
function Auth.on(fn) listeners[#listeners + 1] = fn end
local function emit(ev, info)
    for _, fn in ipairs(listeners) do pcall(fn, ev, info) end
end

-- Consultas -------------------------------------------------------------
function Auth.configured() return Config.ok() end
function Auth.loggedIn() return session ~= nil end
function Auth.verifying() return verifying end
function Auth.userId() return session and session.user and session.user.id end
function Auth.username() return session and session.user and session.user.username end
function Auth.email() return session and session.user and session.user.email end
function Auth.source() return session and session.source end
function Auth.token() return session and session.access_token end
function Auth.expiresIn() return session and (session.expires_at - now()) or nil end

function Auth.setProfile(p)
    if not session or type(p) ~= "table" then return end
    local u = session.user
    local changed = false
    for _, k in ipairs({"username", "display_name", "avatar_path", "frame_item", "title_item"}) do
        if type(p[k]) == "string" and p[k] ~= "" and u[k] ~= p[k] then u[k] = p[k]; changed = true end
    end
    if changed then emit("profile", u) end
end
function Auth.setUsername(name) Auth.setProfile({username = name}) end

-- Persistencia ofuscada (solo sesiones iniciadas dentro del juego) ---------------
local function randomHex(n)
    local t = {}
    for i = 1, n do t[i] = string.format("%02x", (love and love.math and love.math.random(0, 255)) or math.random(0, 255)) end
    return table.concat(t)
end

local function keyBytes()
    local key = love.filesystem.read(KEYFILE)
    if not key or #key < 32 then
        key = randomHex(24)
        love.filesystem.write(KEYFILE, key)
    end
    return key
end

local function stream(key, n)
    local out, i = {}, 0
    local hash = love.data and love.data.hash
    while #table.concat(out) < n do
        i = i + 1
        local block
        if hash then
            local ok, h = pcall(hash, "sha256", key .. ":" .. i)
            block = (ok and type(h) == "string" and #h >= 16) and h or nil
        end
        if not block then
            local x = i * 2654435761 % 4294967296
            local b = {}
            for j = 1, 16 do x = (x * 1103515245 + 12345 + key:byte((j - 1) % #key + 1)) % 2147483648; b[j] = string.char(math.floor(x / 256) % 256) end
            block = table.concat(b)
        end
        out[#out + 1] = block
    end
    return table.concat(out):sub(1, n)
end

local function xor(data, key)
    local ks = stream(key, #data)
    local out = {}
    for i = 1, #data do out[i] = string.char(bit and bit.bxor(data:byte(i), ks:byte(i)) or ((data:byte(i) + ks:byte(i)) % 256)) end
    return table.concat(out)
end

local function unxor(data, key)
    local ks = stream(key, #data)
    local out = {}
    for i = 1, #data do out[i] = string.char(bit and bit.bxor(data:byte(i), ks:byte(i)) or ((data:byte(i) - ks:byte(i)) % 256)) end
    return table.concat(out)
end

local function persist()
    if not session or session.source ~= "local" then return end
    local ok = pcall(function()
        local payload = Json.encode({rt = session.refresh_token, user = {id = session.user.id, username = session.user.username, email = session.user.email}})
        love.filesystem.write(FILE, "VS1" .. xor(payload, keyBytes()))
    end)
    return ok
end

local function forgetFile()
    if love and love.filesystem then pcall(love.filesystem.remove, FILE) end
end

local function loadPersisted()
    local raw = love.filesystem.read(FILE)
    if not raw or raw:sub(1, 3) ~= "VS1" then return nil end
    local ok, t = pcall(function() return Json.decode(unxor(raw:sub(4), keyBytes())) end)
    if not ok or type(t) ~= "table" or type(t.rt) ~= "string" or type(t.user) ~= "table" or type(t.user.id) ~= "string" then return nil end
    return {access_token = "", refresh_token = t.rt, expires_at = 0, source = "local",
        user = {id = t.user.id, username = t.user.username, email = t.user.email}}
end

-- Validación de lo que llega del servidor o del launcher ---------------------------
local function validSession(t)
    if type(t) ~= "table" then return nil end
    if type(t.access_token) ~= "string" or t.access_token == "" or t.access_token:find("[%c%s\"\\]") then return nil end
    if type(t.refresh_token) ~= "string" or t.refresh_token == "" or t.refresh_token:find("[%c%s\"\\]") then return nil end
    local user = type(t.user) == "table" and t.user or {}
    if type(user.id) ~= "string" or user.id == "" then return nil end
    local exp = tonumber(t.expires_at)
    if not exp and tonumber(t.expires_in) then exp = now() + tonumber(t.expires_in) end
    if not exp then exp = now() + 3000 end
    return {
        access_token = t.access_token, refresh_token = t.refresh_token, expires_at = exp,
        user = {id = user.id, username = type(user.username) == "string" and user.username or nil,
            email = type(user.email) == "string" and user.email or nil},
    }
end

-- Devuelve al launcher la sesión renovada: <ruta original>.out.json con el mismo JSON del
-- contrato, para que la adopte y no haya dos renovaciones del mismo refresh_token.
-- Se crea vacío, se le quitan los permisos a otros usuarios (chmod 600; en Windows el
-- directorio temporal ya es del usuario) y solo entonces se escribe el token. Se escribe en
-- un temporal y se renombra, así el launcher nunca lee un archivo a medias.
local function writeBackToLauncher()
    if not (session and session.source == "launcher" and launcherPath) then return end
    pcall(function()
        local out = launcherPath .. ".out.json"
        local tmp = out .. ".tmp"
        local isWin = love and love.system and love.system.getOS and love.system.getOS() == "Windows"
        if not isWin and tmp:find("[']") then return end   -- no se puede entrecomillar con seguridad: no se escribe
        local f = io.open(tmp, "wb")
        if not f then return end
        f:close()
        if not isWin then os.execute("chmod 600 '" .. tmp .. "' 2>/dev/null") end
        f = io.open(tmp, "wb")
        if not f then return end
        f:write(Json.encode({
            access_token = session.access_token, refresh_token = session.refresh_token, expires_at = session.expires_at,
            user = {id = session.user.id, username = session.user.username},
            url = Config.url(), anon_key = Config.anonKey(),
        }))
        f:close()
        if isWin then os.remove(out) end
        if not os.rename(tmp, out) then os.remove(tmp) end
    end)
end

-- Arranque ------------------------------------------------------------------
-- Lee (y borra) el archivo del launcher o, si no hay, la sesión guardada en el juego.
function Auth.init()
    local path = os.getenv and os.getenv("VESPERAL_SESSION_FILE")
    if path and path ~= "" then
        local f = io.open(path, "rb")
        if f then
            local raw = f:read("*a")
            f:close()
            pcall(os.remove, path)         -- se borra siempre, aunque no se pueda leer
            local t = Json.try(raw)
            local s = validSession(t)
            if s then
                s.source = "launcher"
                launcherPath = path
                if type(t.url) == "string" or type(t.anon_key) == "string" then Config.fill(t.url, t.anon_key) end
                session = s
                emit("login", {source = "launcher"})
                return true
            end
        end
    end
    if Config.ok() then
        local s = loadPersisted()
        if s then
            session = s
            verifying = true
            Auth.refresh(function(ok)
                if ok then emit("login", {source = "local"}) end
            end)
            return true
        end
    end
    return false
end

-- Renovación ------------------------------------------------------------------
local function clearSession(reason)
    local had = session ~= nil
    session = nil
    verifying = false
    forgetFile()
    if had then emit(reason or "logout") end
end

-- Pide un token nuevo con el refresh_token. cb(ok, err): err = "network" si no hubo conexión
-- (la sesión se conserva y se reintenta), "invalid" si el servidor la rechazó (se cierra).
function Auth.refresh(cb)
    if not session then if cb then cb(false, "no_session") end; return end
    if waiters then
        if cb then waiters[#waiters + 1] = cb end
        return
    end
    waiters = {cb}
    local sent = session.refresh_token
    Net.request({
        method = "POST", path = "/auth/v1/token?grant_type=refresh_token", json = {refresh_token = sent},
        token = false, retries = 2, timeout = 15,
        cb = function(res)
            local list = waiters or {}
            waiters = nil
            local ok, err = false, nil
            if res.ok and type(res.json) == "table" then
                local s = session and validSession({access_token = res.json.access_token, refresh_token = res.json.refresh_token,
                    expires_at = res.json.expires_at, expires_in = res.json.expires_in,
                    user = {id = res.json.user and res.json.user.id or session.user.id}})
                if s and session then
                    session.access_token, session.refresh_token, session.expires_at = s.access_token, s.refresh_token, s.expires_at
                    local em = res.json.user and res.json.user.email
                    if type(em) == "string" then session.user.email = em end
                    persist()
                    writeBackToLauncher()
                    verifying = false
                    retryAt = nil
                    ok = true
                    emit("refresh")
                else
                    err = "invalid"
                end
            elseif res.status == 400 or res.status == 401 or res.status == 403 or res.status == 422 then
                err = "invalid"
                if session and session.refresh_token == sent then clearSession("expired") end
            else
                err = "network"
                retryAt = now() + 30
            end
            for _, f in ipairs(list) do pcall(f, ok, err) end
        end,
    })
end

-- Entrega un token válido (renovándolo antes si hace falta). cb(token) o cb(nil, err).
function Auth.fresh(cb)
    if not session then return cb(nil, "no_session") end
    if session.access_token ~= "" and session.expires_at - now() > REFRESH_MARGIN then
        return cb(session.access_token)
    end
    Auth.refresh(function(ok, err)
        if ok and session then cb(session.access_token) else cb(nil, err or "network") end
    end)
end

-- Fuerza una renovación aunque no haya caducado (tras un 401).
function Auth.forceRefresh(cb)
    if session then session.expires_at = 0 end
    Auth.fresh(cb)
end

function Auth.update(dt)
    if not session then return end
    local t = now()
    if t < nextCheck then return end
    nextCheck = t + 5
    if waiters then return end
    if session.access_token == "" or session.expires_at - t < REFRESH_MARGIN then
        if retryAt and t < retryAt then return end
        Auth.refresh()
    end
end

-- Inicio de sesión dentro del juego -------------------------------------------------
local function mapError(res)
    local s = (tostring(res.code or "") .. " " .. tostring(res.err or "")):lower()
    if res.status == 0 then return "network" end
    if s:find("invalid") and (s:find("credential") or s:find("grant")) then return "invalid_credentials" end
    if s:find("not_confirmed") or s:find("not confirmed") then return "email_not_confirmed" end
    if s:find("already") or s:find("exists") or s:find("registered") then return "user_exists" end
    if s:find("weak") or s:find("password") and s:find("short") then return "weak_password" end
    if s:find("rate") or res.status == 429 then return "rate_limited" end
    if s:find("signup") and s:find("disabled") then return "signup_disabled" end
    if s:find("email") and (s:find("invalid") or s:find("valid")) then return "invalid_email" end
    if res.status == 400 or res.status == 401 then return "invalid_credentials" end
    return "unknown"
end
Auth.mapError = mapError

local function adopt(res, cb)
    local s = res.json and validSession(res.json)
    if not s then return false end
    local em = res.json.user and res.json.user.email
    if type(em) == "string" then s.user.email = em end
    s.source = "local"
    local un = res.json.user and res.json.user.user_metadata and res.json.user.user_metadata.username
    if type(un) == "string" then s.user.username = un end
    session = s
    verifying = false
    persist()
    emit("login", {source = "local"})
    return true
end

-- cb(ok, err): err es un código («network», «invalid_credentials», «email_not_confirmed»…).
function Auth.signIn(email, password, cb)
    if not Config.ok() then return cb(false, "unconfigured") end
    Net.request({
        method = "POST", path = "/auth/v1/token?grant_type=password", json = {email = email, password = password},
        token = false, timeout = 15,
        cb = function(res)
            if res.ok and adopt(res) then return cb(true) end
            cb(false, res.ok and "unknown" or mapError(res))
        end,
    })
end

-- cb(ok, info): info = "confirm_email" si el servidor pide confirmar el correo antes de entrar.
function Auth.signUp(email, password, cb)
    if not Config.ok() then return cb(false, "unconfigured") end
    Net.request({
        method = "POST", path = "/auth/v1/signup", json = {email = email, password = password},
        token = false, timeout = 15,
        cb = function(res)
            if res.ok then
                if adopt(res) then return cb(true) end
                return cb(true, "confirm_email")
            end
            cb(false, mapError(res))
        end,
    })
end

-- Cierra la sesión. Con sesión del launcher solo se olvida aquí (el launcher sigue dentro).
function Auth.signOut(cb)
    local s = session
    if not s then if cb then cb(true) end; return end
    clearSession("logout")
    if s.source == "local" and s.access_token ~= "" and Config.ok() then
        Net.request({
            method = "POST", path = "/auth/v1/logout?scope=local", token = s.access_token, timeout = 8,
            cb = function() if cb then cb(true) end end,
        })
    elseif cb then cb(true) end
end

return Auth
