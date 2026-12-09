-- Adaptador mínimo de partida «todos contra todos» sobre api.lua (Edge Function `match`).
--
--   local C = require("online.ffa_client")
--   local c = C.new(match_id)             -- o C.new(match_id, {transport = ...}) en pruebas
--   c:update(dt)                          -- cada fotograma: pregunta al servidor cada 1 s (nunca dos a la vez)
--   c.view                                -- vista del estado para este jugador (ver ffa.lua: M.view), ya normalizada
--   c:send(action, function(ok, code, msg) end)   -- {type="play", index, uid, foe, target} etc.
--   c:takeEvents()                        -- eventos nuevos (cada uno una sola vez)
--   c:remaining()                         -- segundos que quedan del turno (según el servidor)
--
-- Normaliza la vista: `side.lanes` pasa de lista a tabla por carril (como el motor del duelo) y se guarda la lista
-- en `side.laneList`. El servidor manda siempre; este archivo no decide nada. Todo el HTTP va por api.lua.
local Api = require("online.api")

local C = {}
C.__index = C

local INTERVAL = 1.0        -- contrato: la partida se consulta cada segundo (servidor sin long-polling)
C.LP_WAIT = 45              -- long-polling (servidor 0046; hasta 45 s con el servidor nuevo, uno viejo responde a los 25)
local MAX_SEEN = 4000

-- ISO 8601 UTC -> segundos desde 1970 (sin depender de la zona horaria del sistema)
-- Hora ISO del servidor -> segundos (la misma función que el cliente común de partida: online/match_client.lua).
C.parseTime = require("online.match_client").parseTime

local function normalize(view)
    if type(view) ~= "table" then return nil end
    for _, s in ipairs(view.sides or {}) do
        if type(s.lanes) == "table" and not s._norm then
            local map, list = {}, {}
            for _, u in ipairs(s.lanes) do map[u.lane] = u; list[#list + 1] = u end
            s.lanes, s.laneList = map, list
            s._norm = true
        end
        s.artifacts = s.artifacts or {}
    end
    return view
end
C.normalize = normalize

-- Transporte real: api.lua. En pruebas se puede pasar otro con los mismos dos métodos.
local function apiTransport(match_id)
    return {
        poll = function(since, cb, opts) Api.match_poll(match_id, since, cb, opts) end,
        act = function(version, action, cb) Api.match_act(match_id, version, action, cb) end,
    }
end

function C.new(match_id, opts)
    opts = opts or {}
    local self = setmetatable({}, C)
    self.match_id = match_id
    self.transport = opts.transport or apiTransport(match_id)
    self.interval = opts.interval or INTERVAL
    self.since = 0
    self.version = nil
    self.view = nil
    self.match = nil
    self.queue = {}
    self.seen = {}
    self.inflight = false
    self.timer = self.interval          -- la primera consulta sale en el primer fotograma
    self.clock = 0
    self.fails = 0
    self.error = nil                    -- último fallo de red (code) o nil
    self.finished = false
    self.rev = 0                        -- sube con cada vista nueva (para que la escena sepa que cambió)
    self._left, self._leftAt = nil, 0
    return self
end

function C:_apply(data)
    if type(data) ~= "table" then return false end
    -- respuesta más vieja que lo que ya se ve (consulta larga que vuelve tras la respuesta de una acción): solo sus eventos
    if data.match and self.version and (tonumber(data.match.version) or 0) < self.version then
        data = {events = data.events, last_seq = data.last_seq}
    end
    if data.match then
        self.match = data.match
        self.version = data.match.version or self.version
        self.finished = data.match.finished and true or false
        local dl, st = C.parseTime(data.match.deadline), C.parseTime(data.match.server_time)
        if dl and st then self._left, self._leftAt = math.max(0, dl - st), self.clock
        elseif not dl then self._left = nil end
    end
    if type(data.events) == "table" then
        -- la primera respuesta trae el historial entero de la partida: se descarta (solo cuenta lo que pase desde ahora)
        if not self.synced then
            self.synced = true
            if data.view then
                local last = tonumber(data.last_seq)
                if last then self.since = math.max(self.since, last) end
                for _, ev in ipairs(data.events) do local q = tonumber(ev.seq); if q then self.seen[q] = true end end
                data = {match = data.match, view = data.view}
            end
        end
        for _, ev in ipairs(data.events or {}) do
            local seq = tonumber(ev.seq)
            if seq and seq > self.since and not self.seen[seq] then
                self.seen[seq] = true
                self.queue[#self.queue + 1] = ev
            end
        end
        local last = tonumber(data.last_seq)
        if last and last > self.since then self.since = last end
        if #self.queue > MAX_SEEN then
            local keep = {}
            for i = #self.queue - MAX_SEEN + 1, #self.queue do keep[#keep + 1] = self.queue[i] end
            self.queue = keep
        end
    end
    if data.view then
        self.view = normalize(data.view)
        self.rev = self.rev + 1
    end
    return true
end

-- Una consulta al servidor (si no hay otra en curso).
function C:poll()
    if self.inflight then return end
    self.inflight = true
    self.timer = 0
    local wait = (self.lp ~= false and self.version ~= nil and self.synced) and C.LP_WAIT or 0
    local sentAt, sentVersion = self.clock, self.version
    self.transport.poll(self.since, function(ok, data, err)
        self.inflight = false
        if ok and type(data) == "table" and data.ok ~= false then
            self.fails = 0
            self.error = nil
            if data.lp == true then self.lp = true elseif wait > 0 then self.lp = false end
            if data.presence_touched then pcall(function() require("online.presence").touched() end) end
            self:_apply(data)
            if self.lp then
                -- se vuelve a preguntar enseguida (si volvió al momento sin nada nuevo, tras 1 s)
                local quick = wait > 0 and self.clock - sentAt < .5 and self.version == sentVersion
                self.gap = quick and 1 or 0
                self.timer = 0
            end
        else
            self.fails = self.fails + 1
            local code = (err and err.code) or (type(data) == "table" and data.error) or "network"
            self.error = tostring(code)
            if type(data) == "table" and data.view then self:_apply(data) end
        end
    end, wait > 0 and {wait = wait, version = self.version} or nil)
end

function C:update(dt)
    self.clock = self.clock + dt
    if self.inflight then return end
    self.timer = self.timer + dt
    -- tras un fallo se espera un poco más (hasta 4 s) para no machacar al servidor
    local wait = self.interval + math.min(3, self.fails * .75)
    if self.lp and self.fails == 0 then wait = self.gap or 0 end
    if self.timer >= wait and not self.finishedSeen then self:poll() end
    if self.finished then self.finishedSeen = true end
end

-- Envía una acción. cb(ok, code, message). Si la versión ya no vale (409) el servidor devuelve la vista nueva y
-- se aplica sola; la escena recibe ok = false con code = "version_mismatch" y puede reintentar.
local MAX_RETRY = 3     -- reintentos tras version_mismatch (como relevos y el cliente común)

function C:send(action, cb, _try)
    if self.acting then if cb then cb(false, "busy") end; return false end
    if not self.version then if cb then cb(false, "no_version") end; return false end
    self.acting = true
    self.transport.act(self.version, action, function(ok, data, err)
        self.acting = false
        if ok and type(data) == "table" and data.ok ~= false then
            self.fails = 0
            self.error = nil
            self:_apply(data)
            self.timer = 0
            if cb then cb(true) end
        else
            local code = (type(data) == "table" and data.error) or (err and err.code) or "network"
            local msg = type(data) == "table" and data.message or nil
            if type(data) == "table" and (data.view or data.match) then self:_apply(data) end
            -- otro jugador se adelantó: con la versión nueva ya aplicada se reintenta sola
            if tostring(code) == "version_mismatch" and (_try or 0) < MAX_RETRY and self.version then
                return self:send(action, cb, (_try or 0) + 1)
            end
            if err and err.status == 0 then self.error = tostring(code) end
            if cb then cb(false, tostring(code), msg) end
        end
    end)
    return true
end

function C:takeEvents()
    local q = self.queue
    self.queue = {}
    return q
end

-- Segundos que quedan del turno actual (nil si no hay plazo).
function C:remaining()
    if not self._left then return nil end
    return math.max(0, self._left - (self.clock - self._leftAt))
end

return C
