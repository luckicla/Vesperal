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

local POLL_FAST, POLL_NORMAL, POLL_SLOW = 1.1, 2.2, 5
local MAX_QUEUE = 4

local function now()
    if love and love.timer and love.timer.getTime then return love.timer.getTime() end
    return os.clock()
end

-- Los objetos JSON llegan con claves de texto: las que son números vuelven a ser números (carriles, columnas...).
local function normalize(v, depth)
    if type(v) ~= "table" then return v end
    depth = depth or 0
    if depth > 14 then return v end
    local out
    for k, x in pairs(v) do
        local nk = k
        if type(k) == "string" and k:match("^%d+$") and #k < 9 then nk = tonumber(k) end
        if nk ~= k then out = out or {}; out[nk] = normalize(x, depth + 1)
        else v[k] = normalize(x, depth + 1) end
    end
    if out then
        for k, x in pairs(out) do v[k] = x end
        for k in pairs(v) do
            if type(k) == "string" and k:match("^%d+$") and #k < 9 then v[k] = nil end
        end
    end
    return v
end
C.normalize = normalize

-- «2026-12-06T20:44:35.123Z» -> segundos Unix (UTC).
local function parseIso(s)
    if type(s) ~= "string" then return nil end
    local y, mo, d, h, mi, se = s:match("^(%d+)-(%d+)-(%d+)[T ](%d+):(%d+):(%d+)")
    if not y then return nil end
    y, mo, d, h, mi, se = tonumber(y), tonumber(mo), tonumber(d), tonumber(h), tonumber(mi), tonumber(se)
    local frac = s:match("^%d+-%d+-%d+[T ]%d+:%d+:%d+(%.%d+)")
    local yy = mo <= 2 and y - 1 or y
    local era = math.floor(yy / 400)
    local yoe = yy - era * 400
    local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    return days * 86400 + h * 3600 + mi * 60 + se + (frac and tonumber(frac) or 0)
end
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
    return self
end

function C:stop() self.stopped = true end

-- Fuerza un sondeo cuanto antes (por ejemplo al volver a la ventana).
function C:pollNow() self.nextPoll = 0 end

local function adopt(self, res)
    if type(res) ~= "table" then return end
    res = normalize(res)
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
            if not (body and body.view) then failed(self, code) end
            if job.cb then pcall(job.cb, false, tostring(code or "error"), stale) end
        end
        self.fast = 3
        self.nextPoll = now() + .25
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
    if self.sending then return end
    self.polling = true
    self.api.match_poll(self.match_id, self.seq, function(ok, res, err)
        self.polling = false
        local gap = POLL_NORMAL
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
    end)
end

return C
