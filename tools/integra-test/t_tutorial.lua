-- Tutorial del bufón en Vesperal Online (online/tutorial.lua) y partida de prueba contra un bot (online/practice.lua).
--   1. Menú online: cada frase señala su botón (foco dorado + flecha), abre «Jugar» para las partidas rápidas y las salas,
--      se puede saltar y al final pregunta por la partida de prueba.
--   2. Partida de prueba: duelo local con la mano preparada; el bufón espera a que el jugador haga cada cosa (arrastrar,
--      doble clic para devolver, equipo, baza, terminar turno, instantáneo en el turno rival...). Sale al menú sin dejar
--      la derrota puesta (app.defeatAt).
-- Uso: SRV=<repo del servidor> texlua t_tutorial.lua [shots]   -> /tmp/tuto-*.png
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
local app = dofile("./appstub.lua")
_G.VESPERAL = app
REC.patch()
local shots = arg[1] == "shots"
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end, pending = function() return 0 end}
package.loaded["online.api"] = FS.api()
app.mode = "online"
local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
assert(#On.errors == 0, table.concat(On.errors, "\n"))
local T = require("ui.theme")
local Gd = require("ui.guide")
local Tut = require("online.tutorial")
local fails, errors = {}, {}
local function check(c, msg) if not c then fails[#fails + 1] = msg; print("FALLO " .. msg) else print("ok  " .. msg) end end

local scenes = {menu = require("scenes.menu"), combat = require("scenes.combat"), help = require("scenes.help")}
local cur
local function go(name, args)
    app.sceneName = name
    cur = scenes[name]
    app.scene = cur
    if cur and cur.enter then
        local ok, err = pcall(cur.enter, app, args)
        if not ok then errors[#errors + 1] = name .. ".enter: " .. tostring(err) end
    end
end
function app:go(name, args) self.went = {name, args}; go(name, args) end
local function frame(mx, my)
    app.t = app.t + 1 / 30; CLOCK = app.t; app.dt = 1 / 30
    app.mx, app.my = mx or app.mx or 640, my or app.my or 360
    Gd.update(app)
    pcall(Tut.update, app, 1 / 30)
    if cur.update then local ok, err = pcall(cur.update, app, 1 / 30); if not ok then errors[#errors + 1] = "update: " .. tostring(err) end end
    REC.reset(); app.hits = {}; app.tip = nil
    local ok, err = xpcall(cur.draw, debug.traceback, app)
    if not ok then errors[#errors + 1] = "draw: " .. tostring(err) end
    if app.guide then app.tip = nil; local ok2, e2 = xpcall(Gd.draw, debug.traceback, app); if not ok2 then errors[#errors + 1] = "guide: " .. e2 end end
    if app.modal then app.hits = {}; app.modal.draw(app) end
    T.drawTooltip(app)
end
local function frames(n, mx, my) for _ = 1, n do frame(mx, my) end end
local function shot(name)
    if not shots then return end
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
-- un clic como el de main.lua (guía, modal o escena)
local function clickAt(x, y)
    app.mx, app.my = x, y
    if app.guide and not app.modal then
        if Gd.mousepressed(app, x, y, 1) then return end
        if not Gd.passthrough(app) then Gd.advance(app); return end
    end
    if app.modal then
        for i = #app.hits, 1, -1 do local h = app.hits[i]; if T.inside(h.x, h.y, h.w, h.h, x, y) then h.fn(); return end end
        return
    end
    if cur.mousepressed and cur.mousepressed(app, x, y, 1) then return end
    for i = #app.hits, 1, -1 do local h = app.hits[i]; if T.inside(h.x, h.y, h.w, h.h, x, y) then h.fn(); return end end
end
local function release(x, y) if cur.mousereleased and (not app.guide or Gd.passthrough(app)) then cur.mousereleased(app, x, y, 1) end end
local function advanceLine()     -- termina de escribir y pasa
    Gd.advance(app); frame(); if app.guide then Gd.advance(app) end; frames(8)
end
local function focusRect()
    local gd = app.guide
    local l = Gd.lineOf(gd)
    local f = l.focus
    if type(f) == "function" then f = f() end
    return f
end

-- 1. Recorrido del menú ------------------------------------------------------------------------------------------------
app.data.options[Tut.KEY] = nil
go("menu")
frames(60, 1100, 650)
check(app.guide ~= nil, "menú: el bufón sale solo la primera vez")
local names = {"hola", "retrato", "amigos", "perfiles", "trueques", "tienda", "inventario", "bazar", "rapidas", "salas"}
local want = {retrato = "ui_chip", amigos = "m_Amigos", perfiles = "m_Clasificación", tienda = "m_Tienda", inventario = "m_Inventario", bazar = "m_Bazar"}
for i, nm in ipairs(names) do
    frames(45, 1100, 650)
    local fr = focusRect()
    if want[nm] then
        local ok = false
        for _, h in ipairs(app.hits) do if h.id == want[nm] and fr and math.abs(h.x - fr.x) < 1 and math.abs(h.y - fr.y) < 1 then ok = true end end
        check(ok, "menú: «" .. nm .. "» señala su botón")
    elseif nm == "rapidas" or nm == "salas" then
        check(fr ~= nil and require("online.modepanel").view() == "modes", "menú: «" .. nm .. "» abre Jugar y lo señala")
    end
    if i == 1 or nm == "retrato" or nm == "amigos" or nm == "inventario" or nm == "rapidas" or nm == "salas" then shot("tuto-menu-" .. i .. "-" .. nm) end
    if i < #names then advanceLine() end
end
advanceLine()
frames(10)
check(app.modal ~= nil and app.guide == nil, "menú: al terminar pregunta por la partida de prueba")
check(require("online.modepanel").view() == "main", "menú: Jugar vuelve a plegarse")
shot("tuto-menu-pregunta")
-- saltar: desde Ayuda vuelve a empezar y «Saltar» lo cierra
app.modal = nil
Tut.start(app, true)
frames(30)
check(app.guide ~= nil, "Ayuda: se puede volver a ver")
local btn = app.guide.btns and app.guide.btns[1]
check(btn ~= nil, "menú: botón «Saltar»")
if btn then clickAt(btn.x + 4, btn.y + 4) end
check(app.guide == nil and app.modal == nil, "menú: «Saltar» lo cierra sin preguntar")

-- 2. Partida de prueba ---------------------------------------------------------------------------------------------------
app.defeatAt = 123        -- (de una derrota anterior: al volver al menú no debe quedar)
local Pr = require("online.practice")
local realRun = app.data.run
Pr.start(app, {back = "menu"})
check(app.sceneName == "combat" and app.defeatAt == nil, "prueba: entra al duelo")
local C = scenes.combat
local f = C._view() and Pr.current.run.fight
frames(120, 640, 600)
check(app.guide ~= nil, "prueba: el bufón empieza")
shot("tuto-prueba-1-hola")
advanceLine()
frames(30); shot("tuto-prueba-2-mana"); advanceLine()
-- arrastrar el Fósforo (mano 1) a un carril
frames(30, 640, 600)
shot("tuto-prueba-3-arrastra")
local function handPos(i)
    local n = #f.p.hand
    local spacing = math.min(112, 470 / math.max(1, n - 1))
    return 577 - spacing * (n - 1) / 2 + (i - 1) * spacing, 610
end
local function idxOf(id) for i, c in ipairs(f.p.hand) do if c.id == id then return i end end end
C._play(idxOf("s1_1"), {lane = 2})
frames(60, 500, 399)
check(Gd.lineOf(app.guide).text:find("Doble clic") ~= nil, "prueba: tras poner la criatura, explica el doble clic")
frames(20, 500, 399)
shot("tuto-prueba-4-doble-clic")
clickAt(500, 399); release(500, 399); frames(3, 500, 399); clickAt(500, 399); release(500, 399)
frames(60, 640, 600)
check(not f.p.lanes[2] and Gd.lineOf(app.guide).text:find("Espada") ~= nil, "prueba: el doble clic la devuelve y sigue el guion")
C._play(idxOf("s1_1"), {lane = 2}); frames(40)
C._play(idxOf("s1_18"), {side = "p", lane = 2}); frames(60)
check(Gd.lineOf(app.guide).text:find("Pasa el ratón") ~= nil, "prueba: equipo puesto")
shot("tuto-prueba-5-cartas"); advanceLine()
frames(20); shot("tuto-prueba-6-baza")
C._run(function() require("logic.fight").pokerPlay(f, f.p) end); frames(90)
check(Gd.lineOf(app.guide).text:find("Terminar turno") ~= nil, "prueba: baza usada")
shot("tuto-prueba-7-terminar")
C.keypressed(app, "space")
local sawReact = false
for _ = 1, 600 do
    frame(640, 600)
    if C._view().reacting then sawReact = true; break end
    if f.active == "p" and not C._busy() then break end
end
check(sawReact, "prueba: ventana de instantáneos en el turno del bot")
if sawReact then
    frames(30)
    shot("tuto-prueba-8-instantaneo")
    local hi = idxOf("s1_22")
    C._play(hi, {hero = "e"})
    frames(30)
end
for _ = 1, 600 do frame(640, 600); if f.active == "p" and not C._busy() and not C._view().reacting then break end end
frames(30)
check(app.guide ~= nil and Gd.lineOf(app.guide).text:find("Escudo") ~= nil, "prueba: vuelve tu turno: escudo y aturdir")
shot("tuto-prueba-9-escudo")
advanceLine(); frames(20); shot("tuto-prueba-10-fin"); advanceLine()
check(app.guide == nil, "prueba: el bufón termina")
-- salir desde la pausa
app.defeatAt = 1
C.keypressed(app, "escape"); frames(5)
check(app.modal ~= nil, "prueba: Esc abre la pausa de la prueba")
shot("tuto-prueba-pausa")
for _, h in ipairs(app.hits) do if h.id == "pz_quit" then h.fn() end end
frames(5)
check(app.sceneName == "menu" and app.defeatAt == nil, "prueba: al salir vuelve al menú sin la derrota puesta")
check(app.data.run == realRun, "prueba: la expedición guardada no se toca")
-- desde Ayuda
go("help", {back = "menu"}); frames(5)
local has = false
for _, h in ipairs(app.hits) do if h.id == "hp_practice" then has = true; h.fn() end end
check(has and app.sceneName == "combat", "Ayuda: «Partida de prueba»")
frames(10)
for _, e in ipairs(errors) do print("ERROR " .. e) end
check(#errors == 0, "sin errores")
if #fails > 0 then print(#fails .. " FALLOS"); os.exit(1) end
print("TUTORIAL OK")
