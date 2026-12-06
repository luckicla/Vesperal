-- La foto del juego (V.PROFILE = perfil.png, la que se pone en el álbum o arrastrando una imagen) ES la foto online.
--
--   * Al iniciar sesión: si hay foto local y el servidor no la tiene (o es otra: se compara por hash), se sube.
--     Si no hay foto local y el perfil online sí tiene (otro ordenador), se descarga y pasa a ser la del juego.
--   * Cada vez que cambia (app:setProfileImage / pickProfileImage / arrastrar), se sube; si se quita
--     (app:clearProfileImage), se borra avatar_path y el archivo del servidor.
--   * Sin red: queda pendiente (guardado en disco) y se reintenta cada 30 s mientras haya sesión. Nunca bloquea.
--   * Se sube el PNG cuadrado tal cual (128x128 como mucho): el pixelado se aplica al dibujar, igual que en el juego.
-- Estado en disco: online_avatar.json = {hash = <hash de la última foto sincronizada>, pending = "up" | "clear" | nil,
--   uid = <usuario>}. Una foto descargada se marca como sincronizada, así nunca se vuelve a subir ni machaca nada.
local AS = {}

local FILE = "online_avatar.json"
local RETRY_S = 30
local st = nil
local app = nil
local busy = false
local retryAt = nil

local function J() return require("online.json") end
local function V() return require("ui.cardview") end
local function Auth() return require("online.auth") end
local function Api() return require("online.api") end

local function load()
    if st then return st end
    st = {}
    local ok, txt = pcall(love.filesystem.read, FILE)
    if ok and type(txt) == "string" then
        local okd, t = pcall(J().decode, txt)
        if okd and type(t) == "table" then st = t end
    end
    return st
end

local function save()
    pcall(love.filesystem.write, FILE, J().encode({hash = st.hash, pending = st.pending, uid = st.uid}))
end

local function hashOf(bytes)
    if not bytes then return nil end
    if love.data and love.data.hash then
        local ok, h = pcall(love.data.hash, "md5", bytes)
        if ok and h then
            return (h:gsub(".", function(c) return string.format("%02x", c:byte()) end))
        end
    end
    -- reserva: suma simple (basta para saber si cambió)
    local a, b = 1, 0
    for i = 1, #bytes do a = (a + bytes:byte(i)) % 65521; b = (b + a) % 65521 end
    return string.format("%d-%08x", #bytes, b * 65536 + a)
end

local function localBytes()
    local info = love.filesystem.getInfo and love.filesystem.getInfo(V().PROFILE)
    if not info then return nil end
    local ok, bytes = pcall(love.filesystem.read, V().PROFILE)
    if ok and type(bytes) == "string" and #bytes > 0 then return bytes end
    return nil
end

local function refreshViews()
    pcall(function() require("online.avatars").forget() end)
end

local function later() retryAt = (love.timer and love.timer.getTime() or 0) + RETRY_S end

local function upload(bytes)
    if busy then return end
    local h = hashOf(bytes)
    busy = true
    Api().avatar_upload(bytes, function(ok)
        busy = false
        if ok then
            st.hash, st.pending, st.uid = h, nil, Auth().userId()
            save()
            refreshViews()
        else
            st.pending = "up"; save(); later()
        end
    end)
end

local function clear()
    if busy then return end
    busy = true
    Api().avatar_delete(function(ok)
        busy = false
        if ok then
            st.hash, st.pending = nil, nil
            save()
            refreshViews()
        else
            st.pending = "clear"; save(); later()
        end
    end)
end

-- Perfil online recibido (al entrar o al sincronizar): decide si subir, descargar o nada.
function AS.onProfile(p)
    load()
    if type(p) ~= "table" or not Auth().loggedIn() then return end
    local uid = Auth().userId()
    if st.uid and st.uid ~= uid then st.hash, st.pending = nil, nil end   -- otra cuenta en este ordenador
    st.uid = uid
    local remote = type(p.avatar_path) == "string" and p.avatar_path ~= "" and p.avatar_path or nil
    if st.pending == "clear" then clear(); return end
    local bytes = localBytes()
    if bytes then
        local h = hashOf(bytes)
        -- foto local distinta de la última sincronizada, o el servidor no tiene ninguna: se sube la del juego
        if st.pending == "up" or not remote or h ~= st.hash then upload(bytes) end
        return
    end
    if remote and not busy then
        -- este ordenador no tiene foto: se usa la del perfil online
        busy = true
        Api().avatar_download(remote, function(ok, png)
            busy = false
            if not ok or localBytes() then return end      -- si mientras tanto se puso una foto local, manda esa
            if pcall(love.filesystem.write, V().PROFILE, png) then
                V().forgetProfile()
                st.hash, st.pending = hashOf(png), nil
                save()
            end
        end)
    end
end

-- La foto del juego ha cambiado (se puso o se quitó).
function AS.localChanged()
    load()
    local bytes = localBytes()
    if bytes then
        local h = hashOf(bytes)
        if h == st.hash and not st.pending then return end
        st.pending = "up"; save()
        if Auth().loggedIn() then upload(bytes) end
    else
        st.pending = "clear"; save()
        if Auth().loggedIn() then clear() end
    end
end

-- Engancha los métodos del juego que cambian la foto (sin tocar main.lua).
function AS.install(a)
    app = a
    load()
    if a.__avatarSync then return end
    a.__avatarSync = true
    for _, name in ipairs({"setProfileImage", "clearProfileImage"}) do
        local orig = a[name]
        if type(orig) == "function" then
            a[name] = function(self, ...)
                local r = orig(self, ...)
                pcall(AS.localChanged)
                return r
            end
        end
    end
end

-- Reintento de lo pendiente (lo llama Online.update).
function AS.update(dt)
    if not st or not st.pending or busy or not Auth().loggedIn() then return end
    local now = love.timer and love.timer.getTime() or 0
    if retryAt and now < retryAt then return end
    retryAt = now + RETRY_S
    if st.pending == "clear" then clear()
    else
        local bytes = localBytes()
        if bytes then upload(bytes) else st.pending = nil; save() end
    end
end

AS._hash = hashOf
AS._state = function() return load() end
return AS
