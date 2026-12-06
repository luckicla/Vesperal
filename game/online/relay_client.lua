-- Adaptador mínimo de la partida de relevos sobre api.lua (no hay match_client.lua en esta rama).
--
--   local C = require("online.relay_client")
--   local c = C.new(app, {match_id = "..."})
--   c:update(dt)            -- cada fotograma: consulta al servidor cada segundo (nunca dos a la vez)
--   c.view                  -- última vista del modo relay (ver supabase/README.md, «Modo relay»)
--   c:drain()               -- eventos nuevos (de tu mesa y de la partida) desde la última vez
--   c:act({type = "end_turn"}, function(ok, code) end)    -- acción en tu mesa (reintenta si cambió la versión)
--   c:remaining(i)          -- segundos que le quedan a la mesa i (0-based) según el último sondeo
--
-- Todo es asíncrono y pasa por api.lua (Api.match_poll / Api.match_act). El cliente nunca decide resultados.
local Api = require("online.api")

local C = {}
C.__index = C

C.POLL = 1.0            -- contrato: la partida se consulta cada 1 s
local MAX_RETRY = 3     -- reintentos tras version_mismatch

local function now(app) return (app and app.t) or 0 end

function C.new(app, opts)
    opts = opts or {}
    return setmetatable({
        app = app, match_id = opts.match_id, since = 0, version = 0, view = nil, meta = nil,
        busy = false, acting = false, queue = {}, events = {}, timer = C.POLL, recvT = 0,
        err = nil, fails = 0, finished = false, paused = false, viewSeq = 0,
    }, C)
end

-- Aplica una respuesta de poll/act (también la de un conflicto de versión, que trae la vista actual).
function C:apply(data)
    if type(data) ~= "table" then return false end
    local m = data.match
    if m and m.version and m.version < self.version then return false end        -- respuesta vieja
    if m then self.meta = m; self.version = m.version or self.version; self.finished = m.finished and true or false end
    if type(data.events) == "table" then
        for _, ev in ipairs(data.events) do
            if (ev.seq or 0) > self.since then
                self.events[#self.events + 1] = ev
                self.since = ev.seq
            end
        end
    end
    if data.last_seq and data.last_seq > self.since then self.since = data.last_seq end
    if type(data.view) == "table" then
        self.view = data.view
        self.recvT = now(self.app)
        self.viewSeq = self.viewSeq + 1
    end
    return true
end

function C:poll()
    if self.busy or self.acting or not self.match_id then return end
    self.busy = true
    Api.match_poll(self.match_id, self.since, function(ok, data, err)
        self.busy = false
        if ok then
            self.err, self.fails = nil, 0
            self:apply(data)
        else
            self.fails = self.fails + 1
            self.err = err and err.code or "network"
            if type(data) == "table" then self:apply(data) end
        end
    end)
end

function C:update(dt)
    if self.paused then return end
    self.timer = self.timer + dt
    if self.timer >= C.POLL then
        self.timer = 0
        -- las acciones pendientes tienen prioridad sobre el sondeo
        if not self.acting and #self.queue > 0 then self:pump() else self:poll() end
    end
end

function C:pump()
    if self.acting or self.busy or #self.queue == 0 then return end
    local job = table.remove(self.queue, 1)
    self.acting = true
    local function try(n)
        Api.match_act(self.match_id, self.version, job.action, function(ok, data, err)
            local code = (type(data) == "table" and data.error) or (err and err.code) or nil
            if type(data) == "table" then self:apply(data) end
            if ok then
                self.acting, self.err = false, nil
                if job.cb then pcall(job.cb, true) end
                if #self.queue > 0 then self:pump() end
                return
            end
            if code == "version_mismatch" and n < MAX_RETRY then return try(n + 1) end     -- otro jugador se nos adelantó
            self.acting = false
            self.err = code
            if job.cb then pcall(job.cb, false, code or "network") end
            if #self.queue > 0 then self:pump() end
        end)
    end
    try(0)
end

-- Envía una acción de tu mesa. Se encolan: salen de una en una, con la versión más reciente.
function C:act(action, cb)
    self.queue[#self.queue + 1] = {action = action, cb = cb}
    if not self.acting and not self.busy then self:pump() end
end

function C:drain()
    local list = self.events
    self.events = {}
    return list
end

-- Segundos restantes de la mesa i (0-based) o nil si no corre su reloj.
function C:remaining(i)
    local v = self.view
    local t = v and v.tables and v.tables[i + 1]
    if not t or t.deadline_in == nil then return nil end
    return math.max(0, t.deadline_in - (now(self.app) - self.recvT))
end

-- Indica si hay acciones sin confirmar (para atenuar los botones).
function C:pending() return self.acting or #self.queue > 0 end

return C
