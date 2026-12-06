-- Configuración pública del servidor (ONLINE.md, sección 2).
-- URL y ANON_KEY se rellenan al desplegar Supabase. La clave anon es PÚBLICA (no es
-- un secreto) y el launcher usa los mismos valores. Mientras estén vacías, todo lo
-- online queda desactivado y el juego funciona exactamente igual que siempre.
--
-- Orden de prioridad (de más a menos): variables de entorno VESPERAL_SUPABASE_URL y
-- VESPERAL_SUPABASE_KEY (pruebas), los valores de este archivo y, por último, los que
-- trae el archivo de sesión del launcher (url, anon_key).
local C = {
    URL = "",        -- p. ej. "https://xxxxxxxx.supabase.co"
    ANON_KEY = "",   -- clave pública «anon»
}

local fromSession = {url = nil, key = nil}

local function env(name)
    local ok, v = pcall(os.getenv, name)
    if ok and type(v) == "string" and v ~= "" then return v end
    return nil
end

-- Solo https (http únicamente para un servidor local de desarrollo): nunca se envía un
-- token por una conexión sin cifrar.
local function validUrl(u)
    if type(u) ~= "string" or u == "" then return nil end
    u = u:gsub("%s+", ""):gsub("/+$", "")
    if u:find('["\\%c]') then return nil end
    if u:match("^https://[%w%.%-:]+") then return u end
    if u:match("^http://localhost[:/]?") or u:match("^http://127%.0%.0%.1[:/]?") or u == "http://localhost" then return u end
    return nil
end

function C.url()
    return validUrl(env("VESPERAL_SUPABASE_URL")) or validUrl(C.URL) or validUrl(fromSession.url) or ""
end

function C.anonKey()
    local k = env("VESPERAL_SUPABASE_KEY") or (C.ANON_KEY ~= "" and C.ANON_KEY) or fromSession.key or ""
    if type(k) ~= "string" or k:find("[%c%s]") then return "" end
    return k
end

-- ¿Hay servidor configurado?
function C.ok()
    return C.url() ~= "" and C.anonKey() ~= ""
end

-- El launcher entrega url y anon_key en el archivo de sesión: se usan solo si no hay otros.
function C.fill(url, key)
    fromSession.url = type(url) == "string" and url or nil
    fromSession.key = type(key) == "string" and key or nil
end

return C
