-- Tu mesa de relevos jugada con el MISMO combate del juego: adapta relay_client.lua (la partida de relevos entera) a
-- la interfaz del cliente de partida (match_client.lua) que usa la escena de duelo online (scenes/match_duel.lua, que a
-- su vez dibuja y juega con scenes/combat.lua). Así la mesa de relevos se ve y se juega igual que un duelo normal.
--
--   local RD = require("online.relay_duel")
--   local a = RD.new(relayClient, {room = room, ppl = personas, userId = uid})
--   a:setView(view)                 -- cada vista nueva del modo relay (la escena relay.lua la recibe)
--   a:push(ev)                      -- cada evento de TU mesa (data.table == tu mesa), en orden
--   a.seatKey                       -- cambia al girar de mesa o de silla (la escena reinicia el duelo)
-- match_duel llama a: start, stop, update, act, surrender, reacting, myTurn, remaining, isAway, y lee id, userId, you,
-- view, meta, context, status, deadline, watch.
local RD = {}
RD.__index = RD

function RD.new(client, opts)
    opts = opts or {}
    local self = setmetatable({}, RD)
    self.client = client
    self.id = client.match_id
    self.userId = opts.userId
    self.room = opts.room or {}
    self.ppl = opts.ppl or {}
    self.mode = "relay"
    self.status = "playing"
    self.finished = false
    self.watch = {}
    self.view = nil           -- vista de duelo de tu mesa (my.view)
    self.meta = {}
    self.context = nil
    self.on = {}
    self.seq = 0
    return self
end

-- match_duel instala sus funciones de aviso (on_items, on_view...) a través de esto.
function RD:bind(opts)
    self.on = {items = opts.on_items, view = opts.on_view, finished = opts.on_finished, error = opts.on_error, status = opts.on_status}
end

function RD:start() self.stopped = false end
function RD:stop() self.stopped = true end
function RD:update(dt) end                 -- el sondeo lo hace relay.lua con relay_client

local function person(ppl, uid)
    local p = ppl and ppl[uid] or nil
    return {user_id = uid, display_name = p and (p.display_name or p.name) or nil, username = p and (p.username or p.user) or nil,
        avatar_path = p and (p.avatar_path or p.avatar) or nil, team = p and p.team or nil}
end

-- Vista nueva del modo relay. Devuelve true si cambió tu silla (otra mesa u otro lado): hay que reiniciar el duelo.
function RD:setView(rv)
    self.relay = rv
    local my = rv and rv.my
    if not my then return false end
    local key = tostring(my.table) .. ":" .. tostring(my.side)
    local changed = key ~= self.seatKey
    self.seatKey = key
    self.you = my.side
    self.view = my.view
    local t = rv.tables and rv.tables[my.table + 1]
    self.meta = {turn_user = my.can_act and self.userId or nil, finished = rv.over or false, version = self.client.version}
    if t then
        local foeSide = my.side == "p" and "e" or "p"
        self.context = {room = {id = self.room.id, mode = "relay", rules = rv.rules or self.room.rules or {}, bet = self.room.bet or 0},
            players = {person(self.ppl, self.userId), person(self.ppl, t[foeSide] and t[foeSide].user_id)}}
    end
    if self.on.view and not changed then pcall(self.on.view, self.view, self.meta, self, true) end
    return changed
end

-- Evento de tu mesa (llega con `s`, la foto del tablero, como en el duelo).
function RD:push(ev)
    self.seq = self.seq + 1
    if self.on.items then pcall(self.on.items, {{seq = self.seq, kind = ev.kind, data = ev.data, s = ev.s}}, self) end
end

function RD:act(action, cb)
    if action.type == "surrender" then if cb then cb(false, "surrender_not_allowed") end return false end
    self.client:act(action, function(ok, code) if cb then pcall(cb, ok, code) end end)
    return true
end
function RD:surrender(cb) return self:act({type = "surrender"}, cb) end

function RD:reacting()
    local v = self.view
    return v ~= nil and v.options ~= nil and v.options.react == true
end
function RD:myTurn() return self.relay and self.relay.my and self.relay.my.can_act or false end
function RD:remaining()
    local my = self.relay and self.relay.my
    if not my then return nil end
    return self.client:remaining(my.table)
end
function RD:isAway() return false end

return RD
