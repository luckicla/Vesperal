-- Envoltorios de TODAS las RPC y Edge Functions del contrato (ONLINE.md, sección 4).
--
--   Api.<rpc>(arg1, arg2, ..., callback [, opts])
--
-- Los argumentos van en el mismo orden que en el contrato; los que sean nil se omiten (el
-- servidor usa su valor por defecto). El callback recibe SIEMPRE (ok, data, err):
--   ok   true si el servidor respondió 2xx
--   data el JSON de la respuesta ya decodificado (nil si venía vacía)
--   err  si ok == false: {status = n, code = "...", message = "..."}; status 0 = sin conexión
--        (code «network»), «no_session» si no hay sesión, «unavailable» si el dispositivo
--        no puede usar la red, «unconfigured» si falta la URL del servidor.
-- Se renueva el token solo cuando hace falta (y una vez más si el servidor contesta 401).
-- Todo es asíncrono: nunca bloquea el dibujado. Ver README.md.
local Config = require("online.config")
local Net = require("online.net")
local Auth = require("online.auth")

local Api = {}

-- ¿Se pueden hacer llamadas ahora mismo? (servidor configurado, sesión y red posible)
function Api.available()
    return Config.ok() and Auth.loggedIn() and Net.available() ~= false
end

local function fail(cb, status, code, message)
    if cb then pcall(cb, false, nil, {status = status, code = code, message = message or code}) end
end

local function toErr(res)
    local code = res.code
    if code == nil then code = res.status == 0 and (res.err or "network") or ("http_" .. tostring(res.status)) end
    -- P0001: RAISE EXCEPTION de una función del servidor sin código propio. El motivo va en el mensaje:
    -- si es una clave (deck_invalid, already_in_match...) se usa como código; si es texto, se enseña tal cual (recortado).
    if tostring(code) == "P0001" and type(res.err) == "string" and res.err ~= "" then
        local m = res.err:match("^%s*(.-)%s*$")
        code = m:match("^[%w_]+$") and m or m:sub(1, 90)
    end
    return {status = res.status, code = tostring(code), message = res.err or tostring(code)}
end

-- Petición con el token del usuario. spec: method, path, json | body, headers, retries, timeout, raw.
function Api.request(spec, cb)
    if not Config.ok() then return fail(cb, 0, "unconfigured") end
    if not Auth.loggedIn() then return fail(cb, 0, "no_session") end
    if Net.available() == false then return fail(cb, 0, "unavailable") end
    local function go(token, retried)
        Net.request({
            method = spec.method, path = spec.path, json = spec.json, body = spec.body, headers = spec.headers,
            retries = spec.retries, timeout = spec.timeout, raw = spec.raw, token = token,
            cb = function(res)
                if res.status == 401 and not retried then
                    -- token caducado o rechazado: se renueva una vez y se repite
                    Auth.forceRefresh(function(t2)
                        if t2 then go(t2, true) else fail(cb, 401, "unauthorized") end
                    end)
                    return
                end
                if cb then
                    if res.ok then pcall(cb, true, res.json, nil, res)
                    else pcall(cb, false, res.json, toErr(res), res) end
                end
            end,
        })
    end
    Auth.fresh(function(token, err)
        if not token then return fail(cb, 0, err == "network" and "network" or (err or "no_session")) end
        go(token, false)
    end)
end

-- Llama a una RPC por su nombre con una tabla de argumentos con nombre.
function Api.rpc(name, args, cb, opts)
    opts = opts or {}
    Api.request({method = "POST", path = "/rest/v1/rpc/" .. name, json = args or {},
        retries = opts.retries, timeout = opts.timeout}, cb)
end

-- Edge Function (POST /functions/v1/<nombre>).
function Api.edge(name, args, cb, opts)
    opts = opts or {}
    Api.request({method = "POST", path = "/functions/v1/" .. name, json = args or {},
        retries = opts.retries, timeout = opts.timeout}, cb)
end

-- RPC del contrato: nombre = {parámetros en orden, retries, timeout}.
-- (username_available(name) y login_email(name, password) también son del contrato, pero se llaman SIN sesión: están en auth.lua.)
-- retries > 0 solo en las que se pueden repetir sin efectos dobles (lecturas e idempotentes).
local SPEC = {
    -- cuenta
    claim_username     = {"name"},
    set_account_email  = {"email", "password"},   -- añade/cambia el correo (pide la contraseña); ver Auth.setEmail
    search_users       = {"prefix", "limit", retries = 1, timeout = 8},
    get_profile        = {"user_id", retries = 2},
    -- perfil público (0035): lo ve todo el mundo; cosméticos equipados con su nombre y rareza, estadísticas públicas
    get_public_profile  = {"user_id", "username", retries = 1, timeout = 10},
    get_public_profiles = {"user_ids", retries = 1, timeout = 10},
    -- datos
    get_my_state       = {retries = 2, timeout = 20},
    save_settings      = {"data", retries = 2},
    save_inventory     = {"decks", retries = 2},
    save_online_decks  = {"decks", retries = 2},
    push_collection    = {"cards", retries = 2},   -- 0047: lo que tienes en el ordenador sube a la cuenta (nunca baja)   -- mazo y baraja elegidos para Vesperal Online (aparte de los del juego normal)
    buy_pack           = {"pack_id", timeout = 20},
    buy_item           = {"item_id", timeout = 20},
    -- tienda (0015): ofertas, lotes, sobres con guarda de precio y cosméticos de perfil
    get_shop           = {retries = 1, timeout = 12},
    buy_offer          = {"offer_id", "expected_price", timeout = 20},
    open_pack_online   = {"pack_id", "expected_price", timeout = 20},
    equip_cosmetic     = {"kind", "item_id", timeout = 12},
    get_cosmetics      = {"user_ids", retries = 1, timeout = 10},
    import_local_profile = {"collection", "gold", "decks", timeout = 20},   -- una sola vez por cuenta
    get_foil_styles    = {retries = 2, timeout = 12},   -- (0040) estilo de cada copia foil: {styles = {card_id = {estilo, ...}}}
    debug_refill_gold  = {retries = 1, timeout = 12},   -- (0030) obsoleta desde la 0054 (solo activa el infinito); ver online/debug_gold.lua
    debug_gold_set     = {"enabled", retries = 1, timeout = 12},   -- (0054) oro infinito del modo depuración: activar/desactivar; el saldo lo calcula el servidor
    submit_offline_run = {"run_id", "rewards", retries = 2},   -- idempotente: el servidor descarta repetidos
    -- amigos
    friend_request     = {"user_id"},
    friend_respond     = {"user_id", "accept"},
    friend_remove      = {"user_id"},
    friends_list       = {retries = 1, timeout = 8},
    -- presencia
    heartbeat          = {"where", "detail", "room_id", timeout = 8},
    -- (0046) latido + amigos / invitaciones / trueques en UNA llamada: cada lista solo llega si cambió su firma (*_sig)
    pulse              = {"where", "detail", "room_id", "friends_sig", "invites_sig", "trades_sig", timeout = 10},
    -- salas
    room_create        = {"mode", "rules", "bet", "max_players"},
    room_join          = {"code_or_id"},
    room_leave         = {"room_id", retries = 1},
    room_set_ready     = {"room_id", "ready", retries = 1},
    room_set_team      = {"room_id", "team", retries = 1},
    room_set_loadout   = {"room_id", "loadout", retries = 1},   -- 0037: tu mazo y tu baraja de póker en la sala (nil = lo guardado)
    room_update_rules  = {"room_id", "rules", "bet", retries = 1},
    room_kick          = {"room_id", "user_id"},
    room_start         = {"room_id"},
    room_state         = {"room_id", retries = 1, timeout = 8},
    invite_send        = {"user_id", "room_id"},
    invite_respond     = {"invite_id", "accept"},
    my_invites         = {retries = 1, timeout = 8},
    -- trueques (0038): colección comerciable, proponer, contraofertar, aceptar / rechazar, cancelar y bandeja
    trade_collection   = {"user_id", retries = 1, timeout = 10},
    trade_create       = {"to_user", "give", "want", "give_gold", "want_gold", timeout = 15},
    trade_counter      = {"trade_id", "give", "want", "give_gold", "want_gold", timeout = 15},
    trade_respond      = {"trade_id", "accept", timeout = 15},
    trade_cancel       = {"trade_id", retries = 1, timeout = 12},
    trade_get          = {"trade_id", retries = 1, timeout = 10},
    my_trades          = {"scope", "lim", retries = 1, timeout = 10},
    -- emparejamiento
    queue_join         = {"mode", "rating"},
    queue_leave        = {retries = 1},
    queue_poll         = {retries = 1, timeout = 8},
    -- partidas (duelo y clasificatoria; las usan match_duel y match_result)
    my_active_match    = {retries = 2, timeout = 8},
    match_result       = {"match_id", retries = 2, timeout = 8},
}
Api.SPEC = SPEC
Api.BEFORE_PLAY = {room_create = true, room_join = true, room_set_ready = true, room_start = true, room_set_loadout = true,
    queue_join = true}

-- Lecturas: si ya hay una petición idéntica en vuelo (misma RPC y mismos argumentos), no se manda otra: la respuesta
-- de la primera llega a todos los que la pidieron (dos pantallas o paneles que piden lo mismo a la vez).
Api.SHARED = {get_profile = true, get_public_profile = true, get_public_profiles = true, friends_list = true,
    my_invites = true, my_trades = true, room_state = true, get_cosmetics = true, get_shop = true, trade_collection = true,
    trade_get = true, my_active_match = true, match_result = true, get_foil_styles = true, queue_poll = true}
local inflight = {}
Api._inflight = inflight
local function shared(name, body, cb, go)
    local okJ, Json = pcall(require, "online.json")
    local okE, key = false, nil
    if okJ then okE, key = pcall(Json.encode, body) end
    if not okE or type(key) ~= "string" then return go(cb) end
    key = name .. "|" .. key
    local waiting = inflight[key]
    if waiting then waiting[#waiting + 1] = cb; return end
    waiting = {cb}
    inflight[key] = waiting
    go(function(...)
        if inflight[key] == waiting then inflight[key] = nil end
        for _, c in ipairs(waiting) do if c then pcall(c, ...) end end
    end)
end

for name, spec in pairs(SPEC) do
    Api[name] = function(...)
        local n = select("#", ...)
        local args = {...}
        local ci
        for i = 1, n do if type(args[i]) == "function" then ci = i; break end end
        local cb = ci and args[ci] or nil
        local opts = ci and args[ci + 1] or nil
        local last = (ci or (n + 1)) - 1
        local body = {}
        for i, pname in ipairs(spec) do
            if i <= last and args[i] ~= nil then body[pname] = args[i] end
        end
        local function go()
            if Api.SHARED[name] then
                shared(name, body, cb, function(c) Api.rpc(name, body, c, {retries = spec.retries, timeout = spec.timeout}) end)
            else
                Api.rpc(name, body, cb, {retries = spec.retries, timeout = spec.timeout})
            end
        end
        -- antes de entrar en una partida o sala, lo pendiente (el mazo recién editado) llega primero al servidor:
        -- si no, el servidor validaba el mazo viejo («Tu mazo no vale» con el mazo de antes)
        if Api.BEFORE_PLAY[name] and Api.beforePlay then Api.beforePlay(go) else go() end
    end
end

-- Edge Functions ------------------------------------------------------------
-- Eventos nuevos de la partida y vista del estado para este jugador.
-- opts.wait (s) y opts.version: long-polling (servidor 0046). El servidor no responde hasta que OTRO cambie la partida, venza
-- un plazo o pasen `wait` s; un servidor viejo lo ignora y responde al momento (sin `lp` en la respuesta).
Api.LP_WAIT = 45
function Api.match_poll(match_id, since, cb, opts)
    local body = {op = "poll", match_id = match_id, since = since or 0}
    local timeout = 8
    if opts and tonumber(opts.wait) and opts.wait > 0 and opts.version ~= nil then
        body.wait, body.version = opts.wait, opts.version
        timeout = opts.wait + 12
    end
    Api.edge("match", body, cb, {retries = 1, timeout = timeout})
end
-- Aplica una acción (con la versión del estado que ve el cliente: el servidor rechaza las viejas).
function Api.match_act(match_id, version, action, cb)
    Api.edge("match", {op = "act", match_id = match_id, version = version, action = action}, cb, {retries = 1, timeout = 10})
end
-- Empareja la siguiente ronda de un torneo.
-- Retirarse de un torneo en marcha: pierdes tu partida actual y las que te queden (Edge Function tournament, op withdraw).
function Api.tournament_withdraw(tournament_id, cb)
    Api.edge("tournament", {op = "withdraw", tournament_id = tournament_id}, cb, {timeout = 12})
end

function Api.tournament_advance(tournament_id, cb)
    Api.edge("tournament", {op = "advance", tournament_id = tournament_id}, cb, {timeout = 12})
end

-- Identificador de objeto de la tienda para buy_item (kind: "deck", "poker_deck", ...).
-- Cambiar el formato aquí si el servidor lo define de otra manera.
function Api.itemId(kind, id) return tostring(kind) .. ":" .. tostring(id) end

-- Tablas con acceso propio (RLS) y Storage ----------------------------------------
-- Cambia campos del propio perfil (display_name, avatar_path). Cosméticos: por RPC.
function Api.update_profile(fields, cb)
    local uid = Auth.userId()
    if not uid then return fail(cb, 0, "no_session") end
    local clean = {}
    for _, k in ipairs({"display_name", "avatar_path"}) do if fields[k] ~= nil then clean[k] = fields[k] end end
    Api.request({method = "PATCH", path = "/rest/v1/profiles?id=eq." .. uid, json = clean,
        headers = {Prefer = "return=minimal"}, retries = 1}, cb)
end

local function avatarObject(path)
    path = tostring(path or "")
    path = path:gsub("^avatars/", "")
    if path == "" or path:find("[^%w%._%-]") then return nil end
    return path
end

-- Descarga la foto de un usuario (avatar_path del perfil). cb(ok, png_bytes).
function Api.avatar_download(avatar_path, cb)
    local obj = avatarObject(avatar_path)
    if not obj then return fail(cb, 0, "bad_path") end
    Api.request({method = "GET", path = "/storage/v1/object/authenticated/avatars/" .. obj, raw = true,
        headers = {Accept = "image/png"}, retries = 1, timeout = 15}, function(ok, _, err, res)
        if ok and res and res.body and res.body:sub(2, 4) == "PNG" and #res.body < 2 * 1024 * 1024 then
            if cb then pcall(cb, true, res.body) end
        else
            fail(cb, res and res.status or 0, err and err.code or "bad_image")
        end
    end)
end

-- Sube la foto propia (PNG ya reducido) y actualiza avatar_path. cb(ok, avatar_path).
function Api.avatar_upload(png_bytes, cb)
    local uid = Auth.userId()
    if not uid then return fail(cb, 0, "no_session") end
    if type(png_bytes) ~= "string" or png_bytes:sub(2, 4) ~= "PNG" or #png_bytes > 2 * 1024 * 1024 then
        return fail(cb, 0, "bad_image")
    end
    Api.request({method = "POST", path = "/storage/v1/object/avatars/" .. uid .. ".png", body = png_bytes,
        headers = {["Content-Type"] = "image/png", ["x-upsert"] = "true"}, timeout = 20}, function(ok, _, err)
        if not ok then return fail(cb, err and err.status or 0, err and err.code or "upload") end
        local p = "avatars/" .. uid .. ".png"
        Api.update_profile({avatar_path = p}, function(ok2, _, err2)
            if ok2 then Auth.setProfile({avatar_path = p}); if cb then pcall(cb, true, p) end
            else fail(cb, err2 and err2.status or 0, err2 and err2.code or "profile") end
        end)
    end)
end

-- Quita la foto propia: avatar_path = null en el perfil y borra el archivo del servidor. cb(ok).
function Api.avatar_delete(cb)
    local uid = Auth.userId()
    if not uid then return fail(cb, 0, "no_session") end
    Api.update_profile({avatar_path = require("online.json").null}, function(ok, _, err)
        if not ok then return fail(cb, err and err.status or 0, err and err.code or "profile") end
        Auth.setProfile({avatar_path = false})
        Api.request({method = "DELETE", path = "/storage/v1/object/avatars/" .. uid .. ".png", timeout = 15}, function()
            if cb then pcall(cb, true) end      -- si el archivo ya no estaba, da igual: el perfil ya no lo enseña
        end)
    end)
end

return Api
