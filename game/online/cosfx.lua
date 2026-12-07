-- Efectos de los cosméticos de Vesperal Online: «entrada» (al sentarte a una partida) y «victoria» (al ganar), más el estilo
-- de foil por defecto de tus cartas. NO hay arte nuevo: todo se compone con los efectos que ya tiene el juego (ui/fx.lua:
-- brasas, ondas, rayos, confeti, estallidos, ondas de pantalla) y con los 4 estilos de foil de ui/cardfx.lua.
--
--   Cosfx.RECIPES[id]          {color, icon, name, steps = {{retraso, fn(ctx)}, ...}}
--   Cosfx.new(app)             estado de una escena (fx de ui/fx.lua + cola de pasos)
--   Cosfx.play(st, id, rect, preview)   lanza una receta en el rectángulo {x, y, w, h} (preview = true: solo dentro del rectángulo)
--   Cosfx.update(st, dt), Cosfx.draw(st)
--   Cosfx.entry(app) / Cosfx.victory(app)   el efecto equipado por ti, a pantalla completa (lo llaman online/init.lua y match_result)
--   V.defaultFoil              estilo de foil por defecto de tus cartas (lo lee ui/cardview.lua)
local T = require("ui.theme")
local X = require("ui.fx")
local g = love.graphics

local Cosfx = {}

local function rnd(a, b) return a + love.math.random() * (b - a) end

local RED, ORANGE, BLUE, GREEN, VIOLET, GOLD, WHITE = {1,.34,.22}, {1,.62,.24}, {.40,.78,1}, {.48,.92,.50}, {.76,.58,1}, {1,.82,.45}, {1,1,1}

-- ctx = {fx, app, x, y, w, h, cx, cy, preview}
local R = {}
Cosfx.RECIPES = R

-- Entradas ---------------------------------------------------------------------------------------------
R["entry_fx:brasas"] = {color = ORANGE, icon = "palo_ascuas", steps = {
    {0,   function(c) X.embers(c.fx, c.x, c.y + c.h * .55, c.w, c.h * .45, ORANGE, 46); X.burst(c.fx, c.cx, c.cy + c.h * .2, RED, 30, 220, .9, 5); X.ring(c.fx, c.cx, c.cy + c.h * .2, 70, ORANGE, .6) end},
    {.25, function(c) X.embers(c.fx, c.x, c.y + c.h * .6, c.w, c.h * .4, RED, 34) end},
}}
R["entry_fx:marea"] = {color = BLUE, icon = "palo_marea", steps = {
    {0,   function(c) X.ring(c.fx, c.cx, c.cy, 60, BLUE, .7); X.burst(c.fx, c.cx, c.cy, BLUE, 22, 200, .8, 5) end},
    {.16, function(c) X.ring(c.fx, c.cx, c.cy, 90, WHITE, .7) end},
    {.32, function(c) X.ring(c.fx, c.cx, c.cy, 125, BLUE, .8) end},
}}
R["entry_fx:zarza"] = {color = GREEN, icon = "palo_zarza", steps = {
    {0,   function(c) X.inward(c.fx, c.cx, c.cy, 120, GREEN, 36) end},
    {.45, function(c) X.burst(c.fx, c.cx, c.cy, GREEN, 30, 230, .9, 5); X.ring(c.fx, c.cx, c.cy, 80, GREEN, .6) end},
}}
R["entry_fx:eclipse"] = {color = VIOLET, icon = "palo_eclipse", steps = {
    {0,   function(c) X.flashScreen(c.fx, {.05,.02,.12}, .55); X.inward(c.fx, c.cx, c.cy, 140, VIOLET, 40) end},
    {.5,  function(c)
        X.burst(c.fx, c.cx, c.cy, GOLD, 40, 260, 1, 6); X.ring(c.fx, c.cx, c.cy, 100, GOLD, .7)
        if not c.preview then X.shockwave(c.app, c.cx, c.cy, 1.1) end
    end},
}}
R["entry_fx:rayo"] = {color = {.80,.90,1}, icon = "swords", steps = {
    {0,   function(c) X.bolt(c.fx, c.cx + rnd(-30, 30), c.y - 10, c.cx, c.cy, {.80,.90,1}, .22, true) end},
    {.22, function(c) X.flashScreen(c.fx, WHITE, .3); X.burst(c.fx, c.cx, c.cy, {.80,.90,1}, 24, 260, .6, 6) end},
}}
R["entry_fx:estrellas"] = {color = GOLD, icon = "star", steps = {
    {0,   function(c) X.burst(c.fx, c.cx, c.cy - c.h * .25, GOLD, 36, 150, 1.3, 6); X.ring(c.fx, c.cx, c.cy - c.h * .25, 60, GOLD, .6) end},
    {.3,  function(c) X.burst(c.fx, c.cx - c.w * .2, c.cy, WHITE, 18, 130, 1.1, 5); X.burst(c.fx, c.cx + c.w * .2, c.cy, GOLD, 18, 130, 1.1, 5) end},
}}

-- Victorias --------------------------------------------------------------------------------------------
R["win_fx:confeti"] = {color = GOLD, icon = "star", steps = {
    {0,   function(c) X.confetti(c.fx, 70, c.x, c.x + c.w, c.y - 10) end},
    {.6,  function(c) X.confetti(c.fx, 40, c.x, c.x + c.w, c.y - 10) end},
}}
R["win_fx:ondas"] = {color = BLUE, icon = "palo_marea", steps = {
    {0,   function(c) X.ring(c.fx, c.cx, c.cy, 60, BLUE, .9); X.burst(c.fx, c.cx, c.cy, BLUE, 20, 180, .8, 5) end},
    {.2,  function(c) X.ring(c.fx, c.cx, c.cy, 110, WHITE, .9) end},
    {.4,  function(c) X.ring(c.fx, c.cx, c.cy, 160, BLUE, .9) end},
    {.6,  function(c) X.ring(c.fx, c.cx, c.cy, 210, WHITE, .9) end},
}}
local function firework(c, col)
    local fx, fy = c.x + c.w * rnd(.2, .8), c.y + c.h * rnd(.18, .5)
    X.burst(c.fx, fx, fy, col, 44, 300, 1.1, 5); X.ring(c.fx, fx, fy, 60, col, .5)
end
R["win_fx:fuegos"] = {color = RED, icon = "fire", steps = {
    {0,   function(c) firework(c, GOLD) end}, {.28, function(c) firework(c, RED) end},
    {.55, function(c) firework(c, WHITE) end}, {.8, function(c) firework(c, GOLD) end}, {1.1, function(c) firework(c, ORANGE) end},
}}
R["win_fx:corona_brasas"] = {color = ORANGE, icon = "crown", steps = {
    {0,   function(c) X.inward(c.fx, c.cx, c.cy, 160, ORANGE, 50); X.embers(c.fx, c.x, c.y + c.h * .6, c.w, c.h * .4, RED, 30) end},
    {.4,  function(c) X.burst(c.fx, c.cx, c.cy, ORANGE, 50, 260, 1, 6); X.ring(c.fx, c.cx, c.cy, 110, RED, .7); X.ring(c.fx, c.cx, c.cy, 70, GOLD, .6) end},
}}
R["win_fx:tormenta"] = {color = {.80,.90,1}, icon = "swords", steps = {
    {0,   function(c) X.bolt(c.fx, c.x + c.w * .25, c.y - 10, c.x + c.w * .3, c.cy, {.80,.90,1}, .22, true) end},
    {.18, function(c) X.bolt(c.fx, c.x + c.w * .75, c.y - 10, c.x + c.w * .7, c.cy, {.80,.90,1}, .22, true) end},
    {.34, function(c) X.bolt(c.fx, c.cx, c.y - 10, c.cx, c.cy, WHITE, .22, true); X.flashScreen(c.fx, WHITE, .3) end},
    {.58, function(c) if not c.preview then X.shockwave(c.app, c.cx, c.cy, 1.0) end; X.ring(c.fx, c.cx, c.cy, 130, {.80,.90,1}, .8) end},
}}
R["win_fx:eclipse_final"] = {color = VIOLET, icon = "palo_eclipse", steps = {
    {0,   function(c) X.flashScreen(c.fx, {.04,.02,.10}, .6); X.inward(c.fx, c.cx, c.cy, 180, VIOLET, 50) end},
    {.55, function(c)
        X.burst(c.fx, c.cx, c.cy, GOLD, 70, 320, 1.2, 7); X.ring(c.fx, c.cx, c.cy, 130, GOLD, .8); X.ring(c.fx, c.cx, c.cy, 80, VIOLET, .7)
        if not c.preview then X.shockwave(c.app, c.cx, c.cy, 1.4) end
    end},
    {.8,  function(c) X.confetti(c.fx, 30, c.x, c.x + c.w, c.y - 10) end},
}}

function Cosfx.recipe(id) return R[id] end

-- Estado ----------------------------------------------------------------------------------------------
function Cosfx.new(app) return {app = app, fx = X.new(app), q = {}, t = 0} end

function Cosfx.play(st, id, rect, preview)
    local r = R[id]
    if not r then return false end
    local c = {fx = st.fx, app = st.app, x = rect.x, y = rect.y, w = rect.w, h = rect.h, cx = rect.x + rect.w / 2, cy = rect.y + rect.h / 2, preview = preview}
    for _, s in ipairs(r.steps) do st.q[#st.q + 1] = {at = st.t + s[1], fn = s[2], ctx = c} end
    return true
end

function Cosfx.busy(st) return #st.q > 0 or #st.fx.parts > 0 or #st.fx.rings > 0 or #st.fx.bolts > 0 or st.fx.flash > 0 end

function Cosfx.update(st, dt)
    st.t = st.t + dt
    for i = #st.q, 1, -1 do
        local s = st.q[i]
        if s.at <= st.t then
            table.remove(st.q, i)
            pcall(s.fn, s.ctx)
        end
    end
    X.update(st.fx, dt)
end

function Cosfx.draw(st)
    X.draw(st.fx)
    X.drawBanners(st.fx)
end

-- Qué hay equipado -------------------------------------------------------------------------------------
local function equipped(kind)
    local ok, Shop = pcall(require, "online.shop")
    if not ok then return nil end
    local m = Shop.mine()
    return m and m[kind] or nil
end
Cosfx.equipped = equipped

-- Efecto de pantalla completa del juego en curso (una sola vez por llamada)
local live = nil
local W, H = 1280, 720
local function fire(app, kind, rect)
    if app and app.data and app.data.options and app.data.options.motion == false then return false end   -- «sin animaciones»
    local id = equipped(kind)
    if not id or not R[id] then return false end
    if not live then live = Cosfx.new(app) end
    live.app, live.fx.app = app, app
    return Cosfx.play(live, id, rect, false)
end
-- Al sentarte a la partida: el efecto sale de tu lado de la mesa (abajo).
function Cosfx.entry(app) return fire(app, "entry_fx", {x = 240, y = 300, w = 800, h = 380}) end
-- Al ganar: sobre el título de victoria.
function Cosfx.victory(app) return fire(app, "win_fx", {x = 160, y = 60, w = 960, h = 420}) end
function Cosfx.liveUpdate(app, dt) if live then live.app, live.fx.app = app, app; Cosfx.update(live, dt) end end
function Cosfx.liveDraw(app)
    if live and Cosfx.busy(live) then Cosfx.draw(live) end
end
function Cosfx.reset() live = nil end

-- Estilo de foil por defecto de tus cartas: el cosmético foil_style equipado (nombre del estilo de cardfx) o nil.
function Cosfx.foilDefault()
    local id = equipped("foil_style")
    return id and id:match("^foil_style:(%a+)$") or nil
end
pcall(function()
    local V = require("ui.cardview")
    V.defaultFoil = Cosfx.foilDefault
end)

return Cosfx
