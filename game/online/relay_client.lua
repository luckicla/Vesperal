-- Adaptador mínimo de la partida de relevos sobre api.lua (no hay match_client.lua en esta rama).
--
--   local C = require("online.relay_client")
--   local c = C.new(app, {match_id = "..."})
--   c:update(dt)            -- cada fotograma: consulta al servidor cada segundo (nunca dos a la vez)
--   c.view                  -- última vista del modo relay (ver supabase/README.md, «Modo relay»)
--   c:drain()               -- eventos nuevos (de tu mesa y de la partida) desde la última vez
--   c:act({type = "end_turn"}, function(ok, code) end)    -- acción en tu mesa (reintenta si cambió la versión)
--   c:remaining(i)          -- segundos que le quedan a la mesa i (0-based) según el último sondeo
--   c:rotIn()               -- relevo por reloj: segundos hasta el próximo giro (nil en el relevo clásico)
--
-- Relevo por reloj: el servidor gira a todos cada `view.rot_every` s aunque estés a mitad de turno. Cada acción sale
-- con el número de relevo (`relevo`) en el que se preparó: si entretanto ha habido giro, se descarta aquí (o la
-- descarta el servidor con `rotated`/`rotating`) y su aviso recibe (false, "rotated"). Así nunca se juega en la mesa
-- nueva una carta pensada para la anterior.
--
-- Todo es asíncrono y pasa por api.lua (Api.match_poll / Api.match_act). El cliente nunca decide resultados.
local Api = require("online.api")

local C = {}
C.__index = C

C.POLL = 1.0            -- contrato: la partida se consulta cada 1 s (servidor sin long-polling)
C.LP_WAIT = 45          -- long-polling (servidor 0046; hasta 45 s con el servidor nuevo, uno viejo responde a los 25)
local MAX_RETRY = 3     -- reintentos tras version_mismatch

local function now(app) return (app and app.t) or 0 end

function C.new(app, opts)
    opts = opts or {}
    return setmetatable({
        app = app, match_id = opts.match_id, since = 0, version = 0, view = nil, meta = nil,
        busy = false, acting = false, queue = {}, events = {}, timer = C.POLL, recvT = 0,
        err = nil, fails = 0, finished = false, paused = false, viewSeq = 0,
        lp = nil, gap = 0,      -- lp: true = el servidor hace long-polling; false = no; nil = aún no se sabe
    }, C)
end

-- Aplica una respuesta de poll/act (también la de un conflicto de versión, que trae la vista actual).
local function relevoOf(view) return view and (view.relevo or view.round) or nil end

-- Tras un giro: las acciones en cola eran de la mesa anterior; se descartan avisando a quien las pidió.
function C:dropStale()
    local cur = relevoOf(self.view)
    local keep = {}
    for _, job in ipairs(self.queue) do
        if job.relevo ~= nil and cur ~= nil and job.relevo ~= cur then
            if job.cb then pcall(job.cb, false, "rotated") end
        else
            keep[#keep + 1] = job
        end
    end
    self.queue = keep
end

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
        local before = relevoOf(self.view)
        self.view = data.view
        self.recvT = now(self.app)
        self.viewSeq = self.viewSeq + 1
        if before ~= nil and relevoOf(self.view) ~= before then self:dropStale() end
    end
    return true
end

function C:poll()
    if self.busy or (self.acting and not self.lp) or not self.match_id then return end
    self.busy = true
    self.busyT = now(self.app)
    local wait = (self.lp ~= false and self.version > 0) and C.LP_WAIT or 0
    self.busyWait = wait
    local sentAt, sentVersion = now(self.app), self.version
    Api.match_poll(self.match_id, self.since, function(ok, data, err)
        self.busy = false
        if ok then
            self.err, self.fails = nil, 0
            if type(data) == "table" then
                if data.lp == true then self.lp = true elseif wait > 0 then self.lp = false end
                if data.presence_touched then pcall(function() require("online.presence").touched() end) end
            end
            self:apply(data)
            -- con long-polling se vuelve a preguntar enseguida (si volvió al momento sin nada nuevo, tras 1 s)
            local quick = wait > 0 and now(self.app) - sentAt < .5 and self.version == sentVersion
            self.gap = quick and 1 or 0
        else
            self.fails = self.fails + 1
            self.err = err and err.code or "network"
            if type(data) == "table" then self:apply(data) end
            self.gap = math.min(8, C.POLL * 2 ^ math.min(3, self.fails))
        end
        if self.lp then self.timer = 0 end
    end, wait > 0 and {wait = wait, version = self.version} or nil)
end

-- Red de seguridad del relevo por reloj (a veces «no se efectúa»): el servidor solo gira cuando alguien le consulta o
-- vence el plazo dentro de una consulta larga. Si pasa el giro previsto y no llega vista nueva (consulta larga colgada,
-- respuesta perdida, cola o consulta atascadas), se desbloquea lo atascado y se lanza una consulta corta EXTRA, en
-- paralelo, que fuerza el giro en el servidor y trae la vista actual (apply descarta lo viejo por versión).
C.STUCK_S = 20          -- una consulta o acción sin respuesta tanto tiempo se da por perdida
C.NUDGE_LATE = 2.5      -- s pasados del giro previsto sin vista nueva => consulta de rescate
C.NUDGE_EVERY = 2.5

function C:watchdog(dt)
    local t = now(self.app)
    -- (una consulta larga dura hasta LP_WAIT s: no está atascada antes; si no, se abría otra a la vez cada 20 s)
    local stuck = C.STUCK_S + ((self.lp and self.busyWait) or 0)
    if self.busy and self.busyT and t - self.busyT > stuck then self.busy = false; self.gap = 0 end
    if self.acting and self.actT and t - self.actT > C.STUCK_S then
        self.acting = false
        if #self.queue > 0 then self:pump() end
    end
    local v = self.view
    if not v or v.over or self.finished or not self.match_id then return end
    local late
    if v.timed and v.rot_in ~= nil then late = (t - self.recvT) - v.rot_in
    else late = (t - self.recvT) - (C.LP_WAIT + 15) end    -- sin reloj: si en ese rato no ha llegado nada, se resincroniza
    if late < C.NUDGE_LATE and not (v.timed and v.rot_in == nil and t - self.recvT > 12) then return end
    if self.nudging or (self.nudgeT and t - self.nudgeT < C.NUDGE_EVERY) then return end
    self.nudging, self.nudgeT = true, t
    Api.match_poll(self.match_id, self.since, function(ok, data)
        self.nudging = false
        if ok and type(data) == "table" then
            self.fails = 0
            self:apply(data)
        end
    end)
end

function C:update(dt)
    if self.paused then return end
    self:watchdog(dt)
    self.timer = self.timer + dt
    if self.lp then
        -- consulta larga siempre abierta; las acciones salen a la vez (su respuesta ya trae la vista nueva)
        if not self.acting and #self.queue > 0 then self:pump() end
        if not self.busy and self.timer >= (self.gap or 0) then self:poll() end
        return
    end
    if self.timer >= C.POLL then
        self.timer = 0
        -- las acciones pendientes tienen prioridad sobre el sondeo
        if not self.acting and #self.queue > 0 then self:pump() else self:poll() end
    end
end

function C:pump()
    if self.acting or (self.busy and not self.lp) or #self.queue == 0 then return end
    local job = table.remove(self.queue, 1)
    local cur = relevoOf(self.view)
    if job.relevo ~= nil and cur ~= nil and job.relevo ~= cur then         -- se preparó antes del último giro
        if job.cb then pcall(job.cb, false, "rotated") end
        return self:pump()
    end
    self.acting = true
    self.actT = now(self.app)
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
            -- otro jugador se nos adelantó: se reintenta con la versión nueva, salvo que entretanto haya girado
            local moved = job.relevo ~= nil and relevoOf(self.view) ~= nil and relevoOf(self.view) ~= job.relevo
            if moved then code = "rotated" end
            if code == "version_mismatch" and n < MAX_RETRY then return try(n + 1) end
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
    -- sello del relevo en el que se prepara (copia: no se toca la tabla de quien llama)
    local stamp = relevoOf(self.view)
    local a = {}
    for k, v in pairs(action) do a[k] = v end
    if stamp ~= nil then a.relevo = stamp end
    self.queue[#self.queue + 1] = {action = a, cb = cb, relevo = stamp}
    if not self.acting and (not self.busy or self.lp) then self:pump() end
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

-- Relevo por reloj: segundos hasta el próximo giro según el último sondeo (nil si la partida no va por reloj).
function C:rotIn()
    local v = self.view
    if not v or not v.timed or v.rot_in == nil or v.over then return nil end
    return math.max(0, v.rot_in - (now(self.app) - self.recvT))
end

-- Indica si hay acciones sin confirmar (para atenuar los botones).
function C:pending() return self.acting or #self.queue > 0 end

return C
