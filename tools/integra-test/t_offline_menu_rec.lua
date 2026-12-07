-- Graba las órdenes de dibujo del MENÚ PRINCIPAL del juego normal (sin expedición y con expedición en marcha) para comparar dos
-- versiones del juego: GAME=<juego A> texlua t_offline_menu_rec.lua outA ; GAME=<juego B> texlua t_offline_menu_rec.lua outB ; diff.
-- Con ONLINE_CFG=0 el juego se prueba como un ordenador sin servidor configurado ni sesión (sin ficha de conexión en las versiones
-- con online); con ONLINE_CFG=1 se simula servidor configurado (como el juego real).
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(7)
if os.getenv("ONLINE_CFG") == "1" then
    package.loaded["online.config"] = {ok = function() return true end, URL = "https://x.invalid", ANON_KEY = "k"}
end
local app = dofile("./appstub.lua")
app.version = "1.0.x"
app.mode = os.getenv("APP_MODE") or "offline"
_G.VESPERAL = app
REC.patch()
local R = require("logic.run")
local Menu = require("scenes.menu")
local out = arg[1] or "menu"
local fh = io.open(out .. ".log", "w")
local function dump(tag)
    fh:write("== " .. tag .. "\n")
    for _, e in ipairs(REC.log) do
        local parts = {}
        for k, v in pairs(e) do
            if type(v) == "function" then v = "fn"
            elseif type(v) == "table" then local t = {} for i, x in ipairs(v) do t[i] = string.format("%.3f", x) end v = "[" .. table.concat(t, ",") .. "]"
            elseif type(v) == "number" then v = string.format("%.3f", v) end
            parts[#parts + 1] = k .. "=" .. tostring(v)
        end
        table.sort(parts)
        fh:write(table.concat(parts, " "), "\n")
    end
end
local function pass(tag)
    Menu.enter(app)
    app.t = 0
    for frames = 1, 130 do
        app.t = frames / 60; CLOCK = app.t; app.dt = 1 / 60
        app.mx, app.my = (frames > 100) and 300 or 900, (frames > 100) and 300 or 400
        REC.reset(); app.hits = {}
        Menu.draw(app)
        if frames == 5 or frames == 60 or frames == 130 then dump(tag .. " frame " .. frames) end
    end
end
pass("sin expedicion")
local run = R.new(app.data, "starter", "Normal", "clasica", nil, "seed1", false)
app.data.run = run
pass("con expedicion")
fh:close()
print("menu grabado")
