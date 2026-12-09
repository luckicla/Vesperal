-- Red: peticiones HTTPS asíncronas con cola (ONLINE.md, sección 1).
--
--   * LÖVE 12: `require("https")` (lua-https), dentro de un hilo (la llamada bloquea).
--   * LÖVE 11.5 de escritorio: `curl` en un hilo, como hacía el antiguo actualizador.
--   * Android/iOS sin https ni curl: la red queda «no disponible» (Net.available() == false)
--     y todas las peticiones fallan al instante con err = "unavailable". Nada se rompe.
--
-- Nunca se bloquea el dibujado: el trabajo va en hilos y Net.update(dt) (una vez por
-- fotograma) recoge las respuestas y llama a los callbacks.
--
-- Seguridad: los tokens nunca se escriben en registros ni en la línea de órdenes del
-- sistema (curl los recibe por la entrada estándar; en Windows, por un archivo temporal
-- que se borra al terminar).
local Json = require("online.json")
local Config = require("online.config")

local Net = {}

Net.MAX_PARALLEL = 3
Net.TIMEOUT = 12            -- segundos por intento
Net.backend = nil           -- nil (sin iniciar) | "probing" | "https" | "curl" | "none" | "custom"
Net.reachable = nil         -- true/false según el último resultado (nil: aún no se sabe)
Net.transport = nil         -- function(wire, done): backend propio (pruebas)
Net.lastError = nil

local queue, active, inbox = {}, {}, {}
local nextId = 1
local chan, tmpdir, isWin

local function now()
    if love and love.timer and love.timer.getTime then return love.timer.getTime() end
    return os.clock()
end
Net.now = now

-- Código del hilo -----------------------------------------------------------
local WORKER = [==[
require("love.thread")
local mode, req, tmpdir, isWin = ...
local chan = love.thread.getChannel("vesperal_net")

local function readFile(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end
local function writeFile(p, s)
    local f = io.open(p, "wb")
    if not f then return false end
    f:write(s)
    f:close()
    return true
end
local ESC = {['\\'] = '\\\\', ['"'] = '\\"', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t'}
local function esc(s) return (tostring(s):gsub('[\\"\n\r\t]', ESC)) end

-- Windows: lanza un proceso SIN ventana de consola (io.popen haría parpadear una).
-- Devuelve (se_pudo_crear, terminó_a_tiempo). Si algo falla, devuelve nil.
local function winRun(cmd, timeoutMs)
    local ok, created, finished = pcall(function()
        local ffi = require("ffi")
        pcall(ffi.cdef, [[
            typedef struct { uint32_t cb; void* lpReserved; void* lpDesktop; void* lpTitle; uint32_t dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags; uint16_t wShowWindow, cbReserved2; void* lpReserved2; void* hStdInput; void* hStdOutput; void* hStdError; } VSP_SI;
            typedef struct { void* hProcess; void* hThread; uint32_t dwProcessId, dwThreadId; } VSP_PI;
            int __stdcall MultiByteToWideChar(unsigned int, uint32_t, const char*, int, uint16_t*, int);
            int __stdcall CreateProcessW(const uint16_t*, uint16_t*, void*, void*, int, uint32_t, void*, const uint16_t*, VSP_SI*, VSP_PI*);
            uint32_t __stdcall WaitForSingleObject(void*, uint32_t);
            int __stdcall TerminateProcess(void*, unsigned int);
            int __stdcall CloseHandle(void*);
        ]])
        local k = ffi.load("kernel32")
        local n = k.MultiByteToWideChar(65001, 0, cmd, -1, nil, 0)
        local w = ffi.new("uint16_t[?]", n)
        k.MultiByteToWideChar(65001, 0, cmd, -1, w, n)
        local si = ffi.new("VSP_SI")
        si.cb = ffi.sizeof(si)
        si.dwFlags = 1          -- STARTF_USESHOWWINDOW
        si.wShowWindow = 0      -- SW_HIDE
        local pi = ffi.new("VSP_PI")
        if k.CreateProcessW(nil, w, nil, nil, 0, 0x08000000, nil, nil, si, pi) == 0 then return false, false end
        local r = k.WaitForSingleObject(pi.hProcess, timeoutMs)
        local done = (r == 0)
        if not done then k.TerminateProcess(pi.hProcess, 1) end
        k.CloseHandle(pi.hProcess)
        k.CloseHandle(pi.hThread)
        return true, done
    end)
    if not ok then return nil end
    return created, finished
end

local function run()
    if mode == "probe" then
        local found = false
        if isWin then
            local created = winRun("curl --version", 4000)
            if created == nil then
                local h = io.popen("curl --version 2>NUL")
                local out = h and h:read("*a") or ""
                if h then h:close() end
                found = out:find("curl", 1, true) ~= nil
            else
                found = created
            end
        else
            local h = io.popen("curl --version 2>/dev/null")
            local out = h and h:read("*a") or ""
            if h then h:close() end
            found = out:find("curl", 1, true) ~= nil
        end
        chan:push({probe = true, ok = found})
        return
    end

    if mode == "https" then
        local https = require("https")
        local ok, code, body = pcall(https.request, req.url, {method = req.method, headers = req.headers, data = req.body})
        if ok and tonumber(code) then
            chan:push({id = req.id, att = req.att, status = tonumber(code), body = body or ""})
        else
            chan:push({id = req.id, att = req.att, status = 0, body = "", err = "network"})
        end
        return
    end

    -- curl: la configuración (con las cabeceras y el token) va por la entrada estándar
    local base = tmpdir .. "/r" .. req.id .. "_" .. os.time() .. "_" .. math.random(100000, 999999)
    local out, hdr, cfgf, bodyf = base .. ".out", base .. ".hdr", base .. ".cfg", base .. ".body"
    local cfg = {
        "silent",
        "max-time = " .. math.floor(req.timeout),
        "connect-timeout = " .. math.floor(math.min(8, req.timeout)),
        'request = "' .. esc(req.method) .. '"',
        'url = "' .. esc(req.url) .. '"',
        'output = "' .. esc(out) .. '"',
        'dump-header = "' .. esc(hdr) .. '"',
    }
    for k, v in pairs(req.headers) do cfg[#cfg + 1] = 'header = "' .. esc(k .. ": " .. v) .. '"' end
    local usedBodyFile = false
    if req.body and req.body ~= "" then
        local b = req.body
        if #b < 100000 and not b:find("\0", 1, true) and b:sub(1, 1) ~= "@" then
            cfg[#cfg + 1] = 'data-raw = "' .. esc(b) .. '"'
        elseif writeFile(bodyf, b) then
            usedBodyFile = true
            cfg[#cfg + 1] = 'data-binary = "@' .. esc(bodyf) .. '"'
        end
    end
    local text = table.concat(cfg, "\n") .. "\n"
    if isWin then
        if writeFile(cfgf, text) then
            local created = winRun('curl -K "' .. cfgf .. '"', (req.timeout + 6) * 1000)
            if created == nil then
                local h = io.popen('curl -K "' .. cfgf .. '" 2>NUL')
                if h then h:read("*a"); h:close() end
            end
            os.remove(cfgf)
        end
    else
        local h = io.popen("curl -K - 2>/dev/null", "w")
        if h then h:write(text); h:close() end
    end
    local body, head = readFile(out), readFile(hdr)
    os.remove(out); os.remove(hdr)
    if usedBodyFile then os.remove(bodyf) end
    local status = 0
    if head then for code in head:gmatch("HTTP/[%d%.]+ (%d%d%d)") do status = tonumber(code) end end
    if status > 0 then
        chan:push({id = req.id, att = req.att, status = status, body = body or ""})
    else
        chan:push({id = req.id, att = req.att, status = 0, body = "", err = "network"})
    end
end

local ok = pcall(run)
if not ok then
    if mode == "probe" then chan:push({probe = true, ok = false})
    else chan:push({id = req and req.id or 0, att = req and req.att, status = 0, body = "", err = "thread"}) end
end
]==]

-- Estado ----------------------------------------------------------------
function Net.init()
    if Net.backend then return Net.backend end
    if Net.transport then Net.backend = "custom"; return Net.backend end
    if not (love and love.thread and love.thread.newThread) then Net.backend = "none"; return Net.backend end
    chan = love.thread.getChannel("vesperal_net")
    if pcall(require, "https") then Net.backend = "https"; return Net.backend end
    local osName = love.system and love.system.getOS and love.system.getOS() or ""
    if osName == "Android" or osName == "iOS" then Net.backend = "none"; return Net.backend end
    isWin = osName == "Windows"
    pcall(love.filesystem.createDirectory, "net_tmp")
    tmpdir = love.filesystem.getSaveDirectory() .. "/net_tmp"
    -- restos de peticiones anteriores (si el juego se cerró en mitad de una)
    pcall(function()
        for _, f in ipairs(love.filesystem.getDirectoryItems("net_tmp")) do love.filesystem.remove("net_tmp/" .. f) end
    end)
    Net.backend = "probing"
    local ok, th = pcall(love.thread.newThread, WORKER)
    if ok and th then
        local okS = pcall(th.start, th, "probe", {id = 0}, tmpdir, isWin and true or false)
        if not okS then Net.backend = "none" end
    else
        Net.backend = "none"
    end
    return Net.backend
end

-- true: se puede usar la red; false: este dispositivo no puede; nil: comprobándolo.
function Net.available()
    local b = Net.backend
    if b == nil then Net.init(); b = Net.backend end
    if b == "probing" then return nil end
    return b ~= "none"
end

-- ¿La ventana del juego está en segundo plano (otra ventana delante o minimizada)? Los sondeos que no corren prisa
-- (sala, cola, latido rápido) se espacian entonces. Net.forceUnfocused: para las pruebas.
function Net.unfocused()
    if Net.forceUnfocused ~= nil then return Net.forceUnfocused end
    local w = love and love.window
    if not w then return false end
    local ok, v = pcall(function() return w.hasFocus() end)
    if ok and v == false then return true end
    local ok2, m = pcall(function() return w.isMinimized() end)
    return ok2 and m == true
end

function Net.pending()
    local n = #queue
    for _ in pairs(active) do n = n + 1 end
    return n
end

-- Peticiones -----------------------------------------------------------
-- opts: method, path (relativa al servidor) o url (completa), json (tabla) o body (texto),
--       headers (tabla), token (access_token del usuario; sin él no se envía Authorization),
--       timeout, retries (intentos extra si falla la red o hay 5xx/429; 0 por defecto),
--       raw (no decodificar JSON), priority ("high"), cb(res).
-- res: {ok, status, body, json, err, code, attempts, id}. Devuelve el id (Net.cancel).
function Net.request(opts)
    if Net.backend == nil then Net.init() end
    local r = {
        id = nextId,
        method = (opts.method or ((opts.json ~= nil or opts.body) and "POST" or "GET")):upper(),
        retries = opts.retries or 0,
        timeout = opts.timeout or Net.TIMEOUT,
        cb = opts.cb, raw = opts.raw, attempt = 0, notBefore = 0,
    }
    nextId = nextId + 1
    local url = opts.url
    local headers = {}
    if opts.path then
        local base = Config.url()
        if base == "" then return Net.failNow(r, "unconfigured") end
        url = base .. opts.path
        -- Claves nuevas de Supabase (sb_publishable_...): no son JWT y van SOLO en `apikey`. En `Authorization: Bearer` va
        -- únicamente el access_token del usuario; sin sesión (login, refresh) la petición lleva solo `apikey`.
        headers["apikey"] = Config.anonKey()
        local tok = opts.token
        if type(tok) == "string" and tok ~= "" and not tok:find("^sb_") then headers["Authorization"] = "Bearer " .. tok end
    end
    if type(url) ~= "string" or url == "" or url:find('[%c"\\%s]') then return Net.failNow(r, "bad_url") end
    if not (url:match("^https://") or url:match("^http://localhost") or url:match("^http://127%.0%.0%.1")) then
        return Net.failNow(r, "bad_url")
    end
    if opts.json ~= nil then
        local ok, body = pcall(Json.encode, opts.json)
        if not ok then return Net.failNow(r, "bad_body") end
        r.body = body
        headers["Content-Type"] = "application/json"
    elseif opts.body then
        r.body = opts.body
    end
    headers["Accept"] = headers["Accept"] or "application/json"
    for k, v in pairs(opts.headers or {}) do headers[k] = v end
    -- sin saltos de línea ni caracteres de control en las cabeceras
    for k, v in pairs(headers) do
        v = tostring(v)
        if k:find("[%c:%s]") or v:find("%c") then return Net.failNow(r, "bad_header") end
        headers[k] = v
    end
    r.url, r.headers = url, headers
    if Net.backend == "none" then return Net.failNow(r, "unavailable") end
    if opts.priority == "high" then table.insert(queue, 1, r) else queue[#queue + 1] = r end
    return r.id
end

-- Falla sin salir a la red (el callback se llama en el siguiente Net.update).
function Net.failNow(r, err)
    inbox[#inbox + 1] = {r = r, res = {ok = false, status = 0, body = "", err = err, attempts = 0, id = r.id, local_failure = true}}
    return r.id
end

function Net.cancel(id)
    for i, r in ipairs(queue) do if r.id == id then table.remove(queue, i); return true end end
    if active[id] then active[id] = nil; return true end
    for i = #inbox, 1, -1 do if inbox[i].r.id == id then table.remove(inbox, i); return true end end
    return false
end

local function finish(r, status, body, err)
    local res = {ok = status >= 200 and status < 300, status = status, body = body or "", err = err, attempts = r.attempt + 1, id = r.id}
    if res.ok == false and not err then res.err = status == 0 and "network" or ("http_" .. status) end
    local b = res.body
    if not r.raw and b ~= "" then
        local first = b:match("^%s*(.)")
        if first == "{" or first == "[" or first == '"' then
            local v = Json.try(b)
            if v ~= nil then res.json = v end
        end
    end
    local j = res.json
    if not res.ok and type(j) == "table" and not j[1] then
        local msg = j.message or j.msg or j.error_description or j.error
        if type(msg) == "string" and msg ~= "" then res.err = msg end
        local code = j.error_code or j.code or j.error
        if code ~= nil then res.code = tostring(code) end
    end
    if status > 0 then Net.reachable = true; Net.lastError = nil
    elseif err ~= "unconfigured" and err ~= "unavailable" and err ~= "bad_url" and err ~= "bad_body" and err ~= "bad_header" then
        Net.reachable = false; Net.lastError = err
    end
    return res
end

local function complete(r, res)
    if r.cb then
        local ok, e = pcall(r.cb, res)
        if not ok then Net.lastCallbackError = tostring(e) end   -- nunca se imprime un token: solo el mensaje
    end
end

local function launch(r)
    r.startedAt = now()
    r.deadSince = nil
    active[r.id] = r
    local wire = {id = r.id, att = r.attempt, method = r.method, url = r.url, headers = r.headers, body = r.body, timeout = r.timeout}
    if Net.transport then
        local fired = false
        local function done(t)
            if fired then return end
            fired = true
            t = t or {}
            inbox[#inbox + 1] = {r = r, msg = {id = r.id, status = tonumber(t.status) or 0, body = t.body or "", err = t.err}}
        end
        local ok = pcall(Net.transport, wire, done)
        if not ok then done({status = 0, err = "network"}) end
        return
    end
    local mode = Net.backend == "https" and "https" or "curl"
    local okT, th = pcall(love.thread.newThread, WORKER)
    if okT and th and pcall(th.start, th, mode, wire, tmpdir or "", isWin and true or false) then
        r.thread = th
    else
        inbox[#inbox + 1] = {r = r, msg = {id = r.id, status = 0, body = "", err = "thread"}}
    end
end

local function settle(r, status, body, err)
    active[r.id] = nil
    r.thread = nil
    -- reintento con espera creciente si falló la red, el servidor o hay límite de uso
    if (status == 0 or status >= 500 or status == 429) and r.attempt < r.retries and err ~= "unavailable" then
        r.attempt = r.attempt + 1
        r.notBefore = now() + 0.8 * 2 ^ (r.attempt - 1)
        queue[#queue + 1] = r
        return
    end
    complete(r, finish(r, status, body, err))
end

function Net.update(dt)
    if Net.backend == nil then return end
    -- respuestas de los hilos
    if chan then
        for _ = 1, 20 do
            local m = chan:pop()
            if not m then break end
            if m.probe then
                if Net.backend == "probing" then Net.backend = m.ok and "curl" or "none" end
            else
                local r = active[m.id]
                if r and (m.att == nil or m.att == r.attempt) then inbox[#inbox + 1] = {r = r, msg = m} end
            end
        end
    end
    -- sin saber aún si hay curl: las peticiones esperan en la cola
    if Net.backend == "none" then
        for i = #queue, 1, -1 do
            local r = table.remove(queue, i)
            inbox[#inbox + 1] = {r = r, res = {ok = false, status = 0, body = "", err = "unavailable", attempts = 0, id = r.id, local_failure = true}}
        end
    end
    -- vigilancia: tiempo agotado, o hilo terminado sin haber dejado respuesta
    local t = now()
    for id, r in pairs(active) do
        local th = r.thread
        if th and not th:isRunning() then r.deadSince = r.deadSince or t end
        local dead = r.deadSince and t - r.deadSince > 1.5
        local over = r.startedAt and t - r.startedAt > r.timeout + 8
        if over or dead then
            inbox[#inbox + 1] = {r = r, msg = {id = id, status = 0, body = "", err = dead and "thread" or "timeout"}}
        end
    end
    -- entregas
    local box = inbox
    inbox = {}
    for _, item in ipairs(box) do
        local r = item.r
        if item.res then
            complete(r, item.res)
        elseif active[r.id] == r then
            settle(r, item.msg.status, item.msg.body, item.msg.err)
        end
    end
    -- lanzar de la cola (sin pasar del máximo en paralelo; los reintentos esperan su hora)
    if Net.backend ~= "probing" then
        local running = 0
        for _ in pairs(active) do running = running + 1 end
        local i = 1
        while i <= #queue and running < Net.MAX_PARALLEL do
            local r = queue[i]
            if r.notBefore <= t then
                table.remove(queue, i)
                launch(r)
                running = running + 1
            else
                i = i + 1
            end
        end
    end
end

return Net
