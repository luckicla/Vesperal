-- Banco de pruebas común de la escena de torneos: réplica de LÖVE (love_stub.lua), módulos online de mentira y un servidor de
-- mentira (script[nombre] = respuesta o función(args)). Lo usan shot_scene.lua (imágenes) y test_scene.lua (comportamiento).
package.path = "game/?.lua;tools/torneos-test/?.lua;" .. package.path
local STUB = dofile("tools/torneos-test/love_stub.lua")
local J = require("online.json")
local ME = "00000000-0000-4000-8000-000000000003"

-- Módulos que dependen de LÖVE real o del servidor: versiones mínimas ---------------------------------------------------
package.loaded["online.auth"] = {loggedIn = function() return true end, userId = function() return ME end, username = function() return "jugador3" end,
    verifying = function() return false end}
package.loaded["online.net"] = {reachable = true}
package.loaded["online.sync"] = {state = "ok", pending = function() return 0 end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["ui.backdrop"] = {draw = function()
    love.graphics.setColor(.05, .03, .09, 1); love.graphics.rectangle("fill", 0, 0, 1280, 720)
    love.graphics.setBlendMode("add")
    for i = 0, 6 do love.graphics.setColor(.20, .08, .30, .06); love.graphics.circle("fill", 640 + (i - 3) * 160, 360, 300 - i * 22) end
    love.graphics.setBlendMode("alpha")
end}

local T = require("ui.theme"); T.load()
require("idioma").set(os.getenv("LANG_GAME") or "es")

local function read(p) local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s end
local function fixture(fmt, n) return J.decode(read(string.format("tools/torneos-test/fixtures/%s_%d.json", fmt, n))) end

local function uuid(i) return string.format("00000000-0000-4000-8000-%012d", i) end
local NAMES = {"Lucia", "Marcos", "Jugador Tres", "Valentina", "Hugo", "Irene", "Dario", "Noa", "Pablo", "Carmen", "Alvaro", "Sara", "Teo",
    "Elena", "Bruno", "Marta", "Iker", "Paula", "Raul", "Alba", "Nico", "Lara", "Oscar", "Ines", "Leo", "Vera", "Adrian", "Julia", "Sergio",
    "Rosa", "Mateo", "Clara"}
local function playersOf(ids)
    local out = {}
    for i, id in ipairs(ids) do
        out[i] = {user_id = id, username = NAMES[i]:lower():gsub(" ", "_"), display_name = NAMES[i], rating = 1500 - i * 7, seed = i, out = false}
    end
    return out
end

local function tournamentData(fmt, n, idx)
    local fx = fixture(fmt, n)
    local b = fx.timeline[idx or #fx.timeline]
    local my
    for _, r in ipairs(b.rounds) do for _, m in ipairs(r.matches) do
        if m.status == "playing" and (m.a == ME or m.b == ME) then
            my = {match_key = m.id, match_id = m.match_id or "real", show_by = os.date("!%Y-%m-%dT%H:%M:%SZ", os.time() + 95), opponent = m.a == ME and m.b or m.a, checked_in = false}
        end
    end end
    return {
        tournament = {id = "t1", room_id = "r1", format = fmt, seeding = "rating", round = b.rounds and #b.rounds or 0, bracket = b, finished = b.champion ~= nil},
        room = {id = "r1", status = b.champion and "finished" or "playing", bet = 100, rules = {format = fmt, best_of = 3}, max_players = n, host = uuid(1), code = "K7QXMD"},
        config = {title = "Copa de Vesper", public = true, show_seconds = 180, max_forfeits = 2, payout = "podium"},
        players = playersOf(fx.players), my = my, is_member = true, escrow_total = 100 * n, stale = false, server_time = os.date("!%Y-%m-%dT%H:%M:%SZ"),
    }
end

-- Servidor de mentira ----------------------------------------------------------------------------------------------------------
local script = {}
local Api = {}
package.loaded["online.api"] = Api
function Api.available() return true end
local calls = {}
function Api.rpc(name, args, cb)
    calls[#calls + 1] = {name = name, args = args}
    local r = script[name]
    if type(r) == "function" then r = r(args) end
    if type(r) == "table" and r.__error then cb(false, nil, {status = 400, code = "x", message = r.__error}); return end
    if r == nil then cb(false, nil, {status = 400, code = "x", message = "no_script_" .. name}) else cb(true, r) end
end
function Api.tournament_advance(id, cb) calls[#calls + 1] = {name = "advance", args = {id = id}}; cb(true, {}) end
function Api.avatar_download(path, cb) cb(false) end

local app = {data = {options = {motion = true, particles = true}, oro = 640}, t = 5, dt = 1 / 60, mx = -50, my = -50, hits = {}, sceneName = "tournament",
    play = function() end, notify = function(self, text) self.lastNotice = text end, go = function(self, name, args) self.wentTo = {name, args} end}
package.loaded["online"] = {SCENES = {"login", "online_menu", "tournament", "duel"}}   -- init.lua real necesita LÖVE


local H = {STUB = STUB, app = app, script = script, calls = calls, T = T, J = J, ME = ME, NAMES = NAMES, uuid = uuid,
    tournamentData = tournamentData, fixture = fixture, playersOf = playersOf, Api = Api}
function H.scene() return require("online.scenes.tournament") end
function H.frames(n, dt)
    local S = H.scene()
    for _ = 1, n or 6 do
        app.t = app.t + (dt or 1 / 60)
        S.update(app, dt or 1 / 60)
        STUB.time = app.t
    end
end
-- Dibuja un fotograma (deja app.hits listos para pulsar botones).
function H.draw()
    local S = H.scene()
    STUB.reset()
    app.hits = {}
    love.graphics.clear(.02, .014, .03)
    S.draw(app)
    if app.modal then app.hits = {}; app.modal.draw(app) end
    T.drawTooltip(app)
end
function H.save(out) STUB.save(out) end
-- Pulsa el botón de id dado (como clickHits de main.lua: el último registrado que contenga el punto). Devuelve true si existía.
function H.press(id)
    H.draw()
    for i = #app.hits, 1, -1 do
        local h = app.hits[i]
        if h.id == id then
            local S = H.scene()
            app.mx, app.my = h.x + h.w / 2, h.y + h.h / 2
            h.fn()
            return true
        end
    end
    return false
end
function H.hasButton(id) H.draw(); for _, h in ipairs(app.hits) do if h.id == id then return true end end return false end
function H.reset()
    for k in pairs(calls) do calls[k] = nil end
    for k in pairs(script) do script[k] = nil end
    app.wentTo, app.lastNotice, app.modal = nil, nil, nil
end
function H.callsOf(name)
    local out = {}
    for _, c in ipairs(calls) do if c.name == name then out[#out + 1] = c.args end end
    return out
end
return H
