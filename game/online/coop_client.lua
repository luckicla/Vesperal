-- Cliente del modo cooperativo: consulta (poll) y envía acciones (act) a la Edge Function «match».
-- Es un adaptador mínimo sobre online/api.lua; si el proyecto aporta un match_client común, basta con
-- sustituir este módulo por él (la interfaz es la de abajo y es pequeña).
--
--   local C = require("online.coop_client")
--   local c = C.new(match_id)
--   c:update(dt)                 -- una vez por fotograma
--   c:act({type = "end_turn"}, function(ok, err) end)
--   c.view                       -- última vista del servidor para ESTE jugador (claves numéricas ya normalizadas)
--   c:drain()                    -- eventos nuevos desde la última llamada: { {seq, kind, data}, ... }
--   c:remaining()                -- segundos que quedan del plazo de la fase (nil si no hay)
--   c.status                     -- "ok" | "reconnecting" | "stale"; c.finished; c.version; c.lastError
--
-- Reconexión: el cliente no guarda nada importante. Al volver (o tras un corte) pide `poll` con el último `seq`
-- que vio y el servidor devuelve la vista completa y los eventos que se perdió. Si una acción llega tarde y la
-- versión ya cambió, el servidor responde 409 con la vista nueva y aquí se adopta sin más.
local Api = require("online.api")

local C = {}
C.__index = C

local POLL_FAST, POLL_NORMAL, POLL_SLOW = 1.1, 2.2, 5     -- servidor sin long-polling
C.LP_WAIT = 25          -- long-polling (servidor 0046): una consulta abierta que vuelve cuando otro cambia la partida
local MAX_QUEUE = 4

local function now()
    if love and love.timer and love.timer.getTime then return love.timer.getTime() end
    return os.clock()
end

-- Los objetos JSON llegan con claves de texto: las que son números vuelven a ser números (carriles, columnas...).
-- El motor del servidor (supabase/functions/_shared/lua/json.lua) escribe las claves numéricas de una tabla con huecos
-- como "#n" (un carril 2 ocupado con el 1 libre llega como {"#2": {...}}) y pone «\» delante de las claves de texto que
-- empiezan por «#», «$» o «\». Antes solo se entendía "2": con "#2" la criatura no se encontraba en lanes[2] y el
-- tablero, los ataques y los caminos del mapa salían vacíos con el servidor real (el arnés no pasaba por el JSON).
-- Los json.null de una lista también se quitan.
local Json = require("online.json")
local function numKey(k)
    if type(k) ~= "string" or #k > 10 then return nil end
    local n = k:match("^#?(%-?%d+)$")
    return n and tonumber(n) or nil
end
local function normalize(v, depth)
    if type(v) ~= "table" or v == Json.null then return v end
    depth = depth or 0
    if depth > 16 then return v end
    local out
    for k, x in pairs(v) do
        local nk = numKey(k)
        if nk == nil and type(k) == "string" and k:sub(1, 1) == "\\" then nk = k:sub(2) end
        if nk ~= nil and nk ~= k then out = out or {}; out[#out + 1] = {k, nk, normalize(x, depth + 1)}
        elseif x == Json.null then out = out or {}; out[#out + 1] = {k, nil}
        else v[k] = normalize(x, depth + 1) end
    end
    if out then
        for _, e in ipairs(out) do v[e[1]] = nil end
        for _, e in ipairs(out) do if e[2] ~= nil then v[e[2]] = e[3] end end
    end
    return v
end
C.normalize = normalize

-- «2026-12-06T20:44:35.123Z» -> segundos Unix (UTC): la función del cliente común de partida (online/match_client.lua).
local parseIso = require("online.match_client").parseTime
C.parseIso = parseIso

function C.new(match_id, opts)
    opts = opts or {}
    local self = setmetatable({}, C)
    self.match_id = match_id
    self.version = 0
    self.seq = 0
    self.view = nil
    self.events = {}
    self.finished = false
    self.status = "reconnecting"
    self.lastError = nil
    self.t = 0
    self.nextPoll = 0
    self.polling = false
    self.queue = {}
    self.sending = false
    self.fails = 0
    self.deadlineAt = nil
    self.turnUser = nil
    self.onChange = opts.onChange
    self.api = opts.api or Api
    self.stopped = false
    self.fast = 0           -- segundos de sondeo rápido tras actuar
    self.lp = nil           -- true: el servidor hace long-polling; false: no; nil: aún no se sabe
    return self
end

function C:stop() self.stopped = true end

-- Fuerza un sondeo cuanto antes (por ejemplo al volver a la ventana).
function C:pollNow() self.nextPoll = 0 end

local function adopt(self, res)
    if type(res) ~= "table" then return end
    res = normalize(res)
    -- respuesta más vieja que lo que ya se ve (consulta larga que vuelve tras la respuesta de una acción): solo eventos
    if type(res.match) == "table" and type(res.match.version) == "number" and res.match.version < self.version then
        res = {events = res.events, last_seq = res.last_seq}
    end
    local m = res.match
    if type(m) == "table" then
        if type(m.version) == "number" then self.version = m.version end
        self.finished = m.finished and true or false
        self.turnUser = m.turn_user
        local dl, st = parseIso(m.deadline), parseIso(m.server_time)
        if dl and st then self.deadlineAt = now() + math.max(0, dl - st) else self.deadlineAt = nil end
        if self.finished then self.deadlineAt = nil end
    end
    if type(res.events) == "table" then
        for _, ev in ipairs(res.events) do
            if type(ev.seq) == "number" and ev.seq > self.seq then
                self.seq = ev.seq
                self.events[#self.events + 1] = ev
            end
        end
    end
    if type(res.last_seq) == "number" and res.last_seq > self.seq then self.seq = res.last_seq end
    if type(res.view) == "table" then self.view = res.view end
    self.status = "ok"
    self.fails = 0
    self.lastError = nil
    if self.onChange then pcall(self.onChange, self) end
end

-- Segundos que quedan del plazo de la fase en curso.
function C:remaining()
    if not self.deadlineAt then return nil end
    return math.max(0, self.deadlineAt - now())
end

function C:drain()
    local list = self.events
    self.events = {}
    return list
end

local function failed(self, err)
    self.fails = self.fails + 1
    self.lastError = err
    if self.fails >= 2 then self.status = "reconnecting" end
    if self.fails >= 6 then self.status = "stale" end
end

local function pump(self)
    if self.sending or #self.queue == 0 or self.stopped then return end
    local job = table.remove(self.queue, 1)
    self.sending = true
    self.api.match_act(self.match_id, self.version, job.action, function(ok, res, err)
        self.sending = false
        if ok then
            adopt(self, res)
            if job.cb then pcall(job.cb, true, res) end
        else
            -- el servidor devuelve la vista nueva dentro del error (409 de versión o acción no válida)
            local body = type(res) == "table" and res or nil
            local code = (body and body.error) or (type(err) == "table" and err.code) or err
            if body and (body.view or body.match) then adopt(self, body) end
            local stale = tostring(code) == "version_mismatch"
            -- otro jugador se adelantó: ya con la versión nueva, se reintenta (hasta 3 veces, como el resto de modos)
            if stale and (job.tries or 0) < 3 and body and body.match then
                job.tries = (job.tries or 0) + 1
                table.insert(self.queue, 1, job)
                self.sending = false
                pump(self)
                return
            end
            if not (body and body.view) then failed(self, code) end
            if job.cb then pcall(job.cb, false, tostring(code or "error"), stale) end
        end
        if not self.lp then
            self.fast = 3
            self.nextPoll = now() + .25
        end
        pump(self)
    end)
end

-- Envía una acción. Si ya hay una en vuelo, queda en cola (máximo unas pocas).
function C:act(action, cb)
    if self.stopped or self.finished then
        if cb then cb(false, "match_finished") end
        return false
    end
    if #self.queue >= MAX_QUEUE then
        if cb then cb(false, "busy") end
        return false
    end
    self.queue[#self.queue + 1] = {action = action, cb = cb}
    pump(self)
    return true
end

function C:busy() return self.sending or #self.queue > 0 end

function C:update(dt)
    if self.stopped then return end
    self.t = self.t + dt
    if self.fast > 0 then self.fast = self.fast - dt end
    local t = now()
    if self.polling or self.finished or t < self.nextPoll then return end
    if self.sending and not self.lp then return end
    self.polling = true
    local wait = (self.lp ~= false and self.version > 0) and C.LP_WAIT or 0
    local sentAt, sentVersion = t, self.version
    self.api.match_poll(self.match_id, self.seq, function(ok, res, err)
        self.polling = false
        local gap = POLL_NORMAL
        if ok and type(res) == "table" and wait > 0 then
            if res.lp == true then self.lp = true else self.lp = false end
        elseif ok and type(res) == "table" and res.lp == true then
            self.lp = true
        end
        if ok and type(res) == "table" and res.presence_touched then pcall(function() require("online.presence").touched() end) end
        if ok and self.lp then
            adopt(self, res)
            -- se vuelve a preguntar enseguida (si volvió al momento sin nada nuevo, tras 1 s)
            local quick = wait > 0 and now() - sentAt < .5 and self.version == sentVersion
            self.nextPoll = now() + (quick and 1 or 0)
            return
        end
        if ok then
            adopt(self, res)
            local v = self.view
            local mine = v and v.you
            if self.fast > 0 then gap = POLL_FAST
            elseif v and v.phase == "fight" and v.fight and mine and v.fight.tables and v.fight.tables[mine]
                and v.fight.tables[mine].ended then gap = POLL_FAST          -- esperando a los compañeros
            elseif self.finished then gap = POLL_SLOW end
        else
            failed(self, type(err) == "table" and err.code or err)
            gap = math.min(POLL_SLOW, POLL_NORMAL * (1 + self.fails * .5))
        end
        self.nextPoll = now() + gap
    end, wait > 0 and {wait = wait, version = self.version} or nil)
end

return C
