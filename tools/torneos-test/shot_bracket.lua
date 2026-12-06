-- Imagen del cuadro animado (solo la vista del cuadro) con la réplica de LÖVE.  Uso: texlua tools/torneos-test/shot_bracket.lua
package.path = "game/?.lua;tools/torneos-test/?.lua;" .. package.path
local S = dofile("tools/torneos-test/love_stub.lua")
local T = require("ui.theme"); T.load()
require("idioma").set(os.getenv("LANG_GAME") or "es")
local J = require("online.json")
local D = require("online.tourney_draw")
local function read(p) local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s end
local fmt, n = arg[1] or "single_elim", tonumber(arg[2] or 8)
local fx = J.decode(read(string.format("tools/torneos-test/fixtures/%s_%d.json", fmt, n)))
local app = {data = {options = {motion = true, particles = true}}, t = 0, dt = 1 / 60, mx = 0, my = 0, hits = {}, play = function() end,
    notify = function() end}
local players = {}
for i, id in ipairs(fx.players) do players[i] = {user_id = id, username = "jugador" .. i, display_name = "Jugador " .. i, rating = 1000 + i} end
local v = D.new(app)
D.setPlayers(v, players, fx.players[3])
local views = {single_elim = {"main"}, double_elim = {"w", "l", "f"}, groups_then_elim = {"ko"}}
D.setView(v, "bracket", views[fmt])
local idx = tonumber(arg[3] or #fx.timeline)
D.setBracket(v, fx.timeline[idx], false)
for i = 1, 5 do D.update(v, app, 1 / 60) end
S.reset()
love.graphics.clear(.03, .02, .05)
D.draw(v, app)
S.save("/tmp/o2-t-bracket.html")
