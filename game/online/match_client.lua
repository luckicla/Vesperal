-- Cliente de partida online reutilizable (duelo, clasificatoria; pensado también para coop, relevos y todos contra todos).
--
-- Habla con la Edge Function `match` (poll / act) y se ocupa de lo pesado, para que cada pantalla de partida solo
-- tenga que pintar y enviar acciones:
--   * sondeo con versión y número de evento (nunca entrega un evento dos veces ni desordenado);
--   * acciones con control de versión (una a la vez; la respuesta ya trae los eventos nuevos y la vista);
--   * reconexión: si se cae la red reintenta con espera creciente y, al volver, se resincroniza solo;
--   * plazo del turno con el reloj del servidor (`remaining()`), ventana de instantáneos incluida;
--   * rendición;
--   * eventos privados del jugador (`priv`) y públicos, ya filtrados por el servidor;
--   * presencia de otros jugadores (opcional) para avisar de una desconexión.
-- La API completa está documentada en game/online/README.md (sección «Cliente de partida»).
--
-- Uso mínimo:
--   local MC = require("online.match_client")
--   local mc = MC.new{match_id = id, fresh = true,
--       on_items  = function(items, mc) ... end,     -- eventos nuevos, en orden ({seq, kind, data, s})
--       on_view   = function(view, meta, mc, drained) ... end,   -- vista autoritativa de cada respuesta
--       on_status = function(status, mc) ... end,
--       on_finished = function(result, mc) ... end}
--   mc:start();  cada fotograma: mc:update(dt);  mc:act({type = "end_turn"}, function(ok, err) ... end)
local Api = require("online.api")
local Auth = require("online.auth")
local Json = require("online.json")

local MC = {}
MC.__index = MC

MC.POLL_BASE = 1.0          -- s entre sondeos con un servidor sin long-polling (contrato: cada 1 s en partida)
MC.POLL_MY_TURN = 2.0       -- en tu turno las respuestas a tus acciones ya traen todo: se sondea menos
-- Long-polling (servidor 0046): cada sondeo pide `wait` s; el servidor responde en cuanto OTRO cambia la partida (o vence
-- un plazo), así que basta con tener siempre UNA consulta abierta: ~2-3 peticiones por minuto si no pasa nada, en vez de
-- 30-60. Las acciones propias salen a la vez (no esperan a que vuelva la consulta) y su respuesta ya trae todo.
-- 45 s (servidor que acepta hasta 45; uno que solo acepta 25 responde a los 25 y no pasa nada).
MC.LP_WAIT = 45
MC.LP_QUICK = 1.0           -- si una espera vuelve enseguida sin nada nuevo (no debería), se espera esto antes de repetir
MC.BACKOFF = {1, 2, 4, 8}   -- espera tras fallos de red consecutivos
MC.MORE = 700               -- si una respuesta trae tantos eventos, probablemente hay más: se vuelve a pedir enseguida
-- Presencia del rival (get_profile): solo cuando su turno lleva PRESENCE_QUIET s sin ninguna novedad de la partida (si
-- juega, está ahí; si no, a los 3 plazos sin jugar pierde igual). Antes: cada 8 s toda la partida (7,5 peticiones/min).
MC.PRESENCE_EVERY = 20
MC.PRESENCE_QUIET = 20

-- ---------------------------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------------------------
local null = Json.null

-- Convierte la respuesta del servidor en tablas de Lua cómodas: json.null desaparece y las claves "#n" (tablas con
-- huecos del motor) vuelven a ser números. Las vistas y eventos del servidor ya no usan claves numéricas, pero así
-- el cliente no depende de ello.
local function normalize(v, depth)
    if v == null then return nil end
    if type(v) ~= "table" then return v end
    depth = (depth or 0) + 1
    if depth > 12 then return v end
    local out, renamed = {}, false
    for k, x in pairs(v) do
        local nk = k
        if type(k) == "string" then
            local n = k:match("^#(%-?%d+)$")
            if n then nk = tonumber(n); renamed = true end
        end
        local nx = normalize(x, depth)
        if nx ~= nil then out[nk] = nx end
    end
    return out
end
MC.normalize = normalize

-- Carriles de una vista o instantánea: {["1"]=unidad|false,...} -> {[1]=unidad,...} (sin huecos de false)
function MC.lanes(map)
    local out = {}
    for k, u in pairs(map or {}) do
        local n = tonumber(k)
        if n and type(u) == "table" then out[n] = u end
    end
    return out
end

-- «2026-12-06T10:00:00.123+00:00» o «...Z» -> segundos desde 1970 (UTC), con decimales. nil si no se entiende.
local function daysFromCivil(y, m, d)
    y = m <= 2 and y - 1 or y
    local era = math.floor((y >= 0 and y or y - 399) / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end
function MC.parseTime(s)
    if type(s) ~= "string" then return nil end
    local y, mo, d, h, mi, sec, rest = s:match("^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)(.*)$")
    if not y then return nil end
    local t = daysFromCivil(tonumber(y), tonumber(mo), tonumber(d)) * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(sec)
    local frac = rest:match("^%.(%d+)")
    if frac then t = t + tonumber("0." .. frac) end
    local sign, oh, om = rest:match("([+-])(%d%d):?(%d%d)%s*$")
    if sign then
        local off = tonumber(oh) * 3600 + tonumber(om) * 60
        t = t - (sign == "+" and off or -off)
    end
    return t
end

local function errCode(err)
    if type(err) == "table" then return err.code or err.message or "error" end
    return tostring(err or "error")
end

-- ---------------------------------------------------------------------------------------------
-- Creación
-- ---------------------------------------------------------------------------------------------
-- opts: match_id (obligatorio), mode, user_id (por defecto el de la sesión), fresh (true = partida recién empezada:
-- se reproduce desde el principio; false = reconexión: solo se toma el estado actual), watch (lista de user_id cuya
-- presencia se vigila), on_items, on_view, on_status, on_finished, on_error.
function MC.new(opts)
    local self = setmetatable({}, MC)
    self.id = assert(opts.match_id, "match_id")
    self.mode = opts.mode
    self.userId = opts.user_id or Auth.userId()
    self.on = {items = opts.on_items, view = opts.on_view, status = opts.on_status, finished = opts.on_finished,
               error = opts.on_error, presence = opts.on_presence}
    self.fresh = opts.fresh ~= false
    self.watch = opts.watch or {}
    self.since = nil                -- último evento entregado (nil = aún no se sondeó)
    self.version = nil              -- versión del estado que ve el cliente
    self.view = nil                 -- última vista autoritativa
    self.meta = nil                 -- último «match» (turn_user, deadline, finished, result...)
    self.context = nil              -- sala y jugadores (llega con el primer sondeo)
    self.you = nil                  -- «p» o «e»: tu lado en el servidor
    self.status = "connecting"      -- connecting | playing | reconnecting | finished | error
    self.finished = false
    self.result = nil
    self.t = 0                      -- reloj propio (suma de dt)
    self.acc = 0
    self.busy = false               -- una petición en curso
    self.queue = nil                -- acción pendiente mientras hay un sondeo en curso
    self.fails = 0
    self.lastOk = 0
    self.stopped = true
    self.serverBase, self.serverT = nil, 0
    self.presence = {}
    self.presAcc = 0
    self.presBusy = false
    self.actions = 0
    self.lp = nil                   -- true: el servidor hace long-polling; false: no (sondeo cada 1-2 s); nil: aún no se sabe
    self.gap = 0                    -- espera antes del siguiente sondeo con long-polling
    return self
end

function MC:setStatus(st, info)
    if self.status == st and not info then return end
    self.status = st
    self.statusInfo = info
    if self.on.status then pcall(self.on.status, st, self, info) end
end

function MC:start()
    self.stopped = false
    self.acc = 99     -- primer sondeo ya
    self:setStatus("connecting")
end

function MC:stop() self.stopped = true end

-- ---------------------------------------------------------------------------------------------
-- Tiempo del servidor
-- ---------------------------------------------------------------------------------------------
-- Hora del servidor ahora (segundos desde 1970), a partir de la última respuesta y del reloj propio.
function MC:serverNow()
    if not self.serverBase then return nil end
    return self.serverBase + (self.t - self.serverT)
end

-- Segundos que quedan del plazo del turno (nil si no hay plazo). Es el plazo de quien tiene que actuar ahora:
-- en la ventana de instantáneos, el de quien responde.
function MC:remaining()
    local dl = self.deadline
    local now = self:serverNow()
    if not dl or not now then return nil end
    return math.max(0, dl - now)
end

-- ¿Me toca? (turno normal o ventana de instantáneos)
function MC:myTurn()
    local m = self.meta
    return m ~= nil and not self.finished and m.turn_user == self.userId
end

-- ¿Estoy en la ventana de instantáneos del turno rival? (la vista trae `options.react`)
function MC:reacting()
    local v = self.view
    return v ~= nil and v.options ~= nil and v.options.react == true
end

-- ---------------------------------------------------------------------------------------------
-- Respuestas
-- ---------------------------------------------------------------------------------------------
-- Aplica una respuesta de poll o act (también la de un 409 con resincronización). Devuelve true si era nueva.
function MC:consume(data)
    data = normalize(data)
    if type(data) ~= "table" then return false end
    if data.match then
        local m = data.match
        local ver = tonumber(m.version) or 0
        local newer = self.version == nil or ver >= self.version
        local base = MC.parseTime(m.server_time)
        if base and newer then self.serverBase, self.serverT = base, self.t end
        if newer then
            if ver ~= self.version then self.changedAt = self.t end
            self.meta = m
            self.version = ver
            self.deadline = MC.parseTime(m.deadline)
        end
    end
    if data.context then self.context = data.context end
    -- respuesta más vieja que lo que ya se ve (una consulta larga que vuelve tras la respuesta de una acción propia):
    -- sus eventos ya se entregaron y su vista no vale
    local stale = data.match ~= nil and self.version ~= nil and (tonumber(data.match.version) or 0) < self.version
    -- eventos: solo los que aún no se han entregado, en orden de seq
    local items = {}
    local evs = data.events or {}
    local lastSeq = self.since
    for _, ev in ipairs(evs) do
        local seq = tonumber(ev.seq)
        if seq and (lastSeq == nil or seq > lastSeq) then
            items[#items + 1] = ev
            lastSeq = seq
        end
    end
    -- con resincronización (since = -1) no hay eventos: se salta hasta el último que existe
    local nlast = tonumber(data.last_seq)
    if nlast and #evs == 0 and nlast > (lastSeq or -1) then lastSeq = nlast end
    if lastSeq and (self.since == nil or lastSeq > self.since) then self.since = lastSeq end
    local drained = #evs < MC.MORE
    if stale then data.view = nil end
    if data.view and (self.view == nil or drained) then
        self.view = data.view
        self.you = data.view.you or self.you
    end
    if #items > 0 and self.on.items then
        local ok, err = pcall(self.on.items, items, self)
        if not ok and self.on.error then pcall(self.on.error, "items: " .. tostring(err), self) end
    end
    if data.view and self.on.view and drained then
        local ok, err = pcall(self.on.view, self.view, self.meta, self, drained)
        if not ok and self.on.error then pcall(self.on.error, "view: " .. tostring(err), self) end
    end
    -- fin de la partida (cuando ya no quedan eventos por entregar)
    if self.meta and self.meta.finished and drained and not self.finished then
        self.finished = true
        self.result = self.meta.result
        self.stopped = true
        self:setStatus("finished")
        if self.on.finished then pcall(self.on.finished, self.result, self) end
    end
    if not drained then self.acc = 99; self.urgent = true; self.gap = 0 end     -- más eventos: volver a pedir enseguida
    return true
end

-- ---------------------------------------------------------------------------------------------
-- Sondeo
-- ---------------------------------------------------------------------------------------------
local function fatal(code)
    return code == "not_member" or code == "match_not_found" or code == "not_authenticated" or code == "invalid_match_id"
        or code == "mode_not_implemented" or code == "invalid_mode"
end

function MC:failed(err)
    local code = errCode(err)
    if fatal(code) or (type(err) == "table" and err.status == 401 and self.fails >= 2) then
        self.stopped = true
        self:setStatus("error", code)
        if self.on.error then pcall(self.on.error, code, self) end
        return
    end
    self.fails = self.fails + 1
    self:setStatus("reconnecting", code)
end

function MC:poll()
    if self.busy or self.stopped then return end
    self.busy = true
    local since = self.since
    if since == nil then since = self.fresh and 0 or -1 end
    local args = {op = "poll", match_id = self.id, since = since}
    -- consulta larga: con la versión que ya se ve (sin ella, la primera, o con eventos aún por pedir, responde al momento)
    local wait = 0
    if self.lp ~= false and self.version ~= nil and self.since ~= nil and not self.urgent then wait = MC.LP_WAIT end
    self.urgent = nil
    if wait > 0 then args.wait, args.version = wait, self.version end
    local sentAt, sentVersion = self.t, self.version
    Api.edge("match", args, function(ok, data, err)
        self.busy = false
        if self.stopped and not self.finishing then return end
        if ok and type(data) == "table" and data.ok ~= false then
            self.fails = 0
            self.lastOk = self.t
            if data.lp == true then self.lp = true elseif wait > 0 then self.lp = false end
            if data.presence_touched then pcall(function() require("online.presence").touched() end) end
            if self.status ~= "playing" and not self.finished then self:setStatus("playing") end
            self:consume(data)
            if self.lp then
                -- se vuelve a preguntar enseguida (la consulta abierta es la que espera); si volvió al momento sin nada
                -- nuevo, un poco de calma para no machacar al servidor
                local quick = wait > 0 and self.t - sentAt < .5 and self.version == sentVersion
                self.gap = quick and MC.LP_QUICK or 0
                self.acc = 0
            end
        else
            self:failed(err or {code = "bad_response"})
        end
        self:flush()
    end, {retries = 1, timeout = wait > 0 and wait + 12 or 8})
end

-- Consulta corta extra, en paralelo a la larga (tras perder la respuesta de una acción: puede que el servidor sí la
-- aplicara, y la consulta larga no despierta por cambios propios). Una a la vez.
function MC:resync()
    if self.resyncing or self.stopped or self.version == nil then return end
    self.resyncing = true
    Api.edge("match", {op = "poll", match_id = self.id, since = self.since or 0}, function(ok, data)
        self.resyncing = false
        if self.stopped then return end
        if ok and type(data) == "table" and data.ok ~= false then
            self.fails = 0
            self.lastOk = self.t
            self:consume(data)
        end
    end, {retries = 1, timeout = 8})
end

-- Envía la acción que esperaba a que acabase un sondeo.
function MC:flush()
    local q = self.queue
    if q and not self.busy then
        self.queue = nil
        self:act(q.action, q.cb)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Acciones
-- ---------------------------------------------------------------------------------------------
-- Envía una acción ({type = "play", index = 3, uid = 12, target = {...}}, {type = "end_turn"}, {type = "surrender"}...).
-- cb(ok, err, data): err es el código del servidor («not_your_turn», «version_mismatch», «illegal:...»);
-- tras un error la vista y los eventos ya se han resincronizado. Devuelve false si no se pudo aceptar
-- (otra acción en curso, partida terminada o sin versión todavía).
function MC:act(action, cb)
    if self.finished then if cb then cb(false, "match_finished") end return false end
    if self.version == nil then if cb then cb(false, "not_ready") end return false end
    if self.actBusy then if cb then cb(false, "busy") end return false end
    if self.busy and not self.lp then
        -- hay un sondeo en curso: se envía en cuanto termine (su respuesta puede cambiar la versión). Con long-polling no se
        -- espera: la consulta abierta puede durar 25 s y una respuesta vieja se descarta por versión (MC:consume)
        if self.queue then if cb then cb(false, "busy") end return false end
        self.queue = {action = action, cb = cb}
        return true
    end
    local viaPoll = not self.busy
    if viaPoll then self.busy = true end
    self.actBusy = true
    self.actions = self.actions + 1
    Api.edge("match", {op = "act", match_id = self.id, version = self.version, action = action, since = self.since or 0},
        function(ok, data, err)
            if viaPoll then self.busy = false end
            self.actBusy = false
            local code
            if ok and type(data) == "table" and data.ok ~= false then
                self.fails = 0
                self.lastOk = self.t
                self:consume(data)
            else
                code = errCode(data and data.error and {code = data.error} or err)
                -- 409/400 con resincronización: el cuerpo trae vista y eventos (lo que haya cambiado)
                if type(data) == "table" and (data.view or data.events) then
                    self.fails = 0
                    self:consume(data)
                    if data.error then code = tostring(data.error) end
                else
                    self:failed(err or {code = code})
                    -- respuesta perdida: ¿se aplicó o no? Se pregunta ya (si hay una consulta larga abierta, no despertaría)
                    if self.lp and self.busy then self:resync() end
                end
            end
            if cb then pcall(cb, code == nil, code, data) end
            if not self.lp then self.acc = 0 end
            self:flush()
        end, {retries = 1, timeout = 10})
    return true
end

-- Rendirse (vale aunque no sea tu turno). Mejor de 3 o de 5: toda la serie.
function MC:surrender(cb) return self:act({type = "surrender"}, cb) end

-- ---------------------------------------------------------------------------------------------
-- Presencia de otros jugadores (opcional)
-- ---------------------------------------------------------------------------------------------
-- self.presence[user_id] = {where = "match"|"online"|"offline"|..., at = reloj propio}. Un jugador cuya presencia no
-- es «match» durante varios sondeos seguidos se considera desconectado (`MC:isAway(user_id)`).
function MC:pollPresence()
    if self.presBusy or #self.watch == 0 then return end
    self.presBusy = true
    local pending = #self.watch
    for _, uid in ipairs(self.watch) do
        Api.get_profile(uid, function(ok, data)
            pending = pending - 1
            if pending <= 0 then self.presBusy = false end
            if not ok or type(data) ~= "table" then return end
            data = normalize(data)
            if data[1] and type(data[1]) == "table" then data = data[1] end
            local pr = data.presence or {}
            local p = self.presence[uid] or {misses = 0}
            p.where, p.at, p.profile = pr.where or "offline", self.t, data
            if p.where == "match" or p.where == "lobby" then p.misses = 0 else p.misses = (p.misses or 0) + 1 end
            self.presence[uid] = p
            if self.on.presence then pcall(self.on.presence, uid, p, self) end
        end)
    end
end

-- true si ya no hay señales del jugador (dos comprobaciones seguidas sin estar en partida).
function MC:isAway(uid)
    local p = self.presence[uid]
    return p ~= nil and (p.misses or 0) >= 2
end

-- ---------------------------------------------------------------------------------------------
-- Fotograma
-- ---------------------------------------------------------------------------------------------
function MC:update(dt)
    self.t = self.t + dt
    if self.stopped then return end
    self.acc = self.acc + dt
    local every = MC.POLL_BASE
    if self.fails > 0 then every = MC.BACKOFF[math.min(#MC.BACKOFF, self.fails)] or 8
    elseif self.lp then every = self.gap or 0
    elseif self:myTurn() then every = MC.POLL_MY_TURN end
    if self.acc >= every and not self.busy then
        self.acc = 0
        self:poll()
    end
    if #self.watch > 0 then
        -- solo si el rival tiene el turno y la partida lleva un rato sin novedades
        local quiet = self.t - (self.changedAt or 0)
        if self.meta and not self:myTurn() and not self.finished and quiet >= MC.PRESENCE_QUIET then
            self.presAcc = self.presAcc + dt
            if self.presAcc >= MC.PRESENCE_EVERY then self.presAcc = 0; self:pollPresence() end
        else
            self.presAcc = MC.PRESENCE_EVERY        -- (la primera comprobación, en cuanto toque)
            for _, p in pairs(self.presence) do p.misses = 0 end      -- hay novedades: nadie está ausente
        end
    end
end

-- Segundos sin respuesta del servidor (para avisar «Sin conexión desde hace N s»).
function MC:offlineFor()
    if self.fails == 0 then return 0 end
    return self.t - self.lastOk
end

return MC
