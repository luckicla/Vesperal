-- Jester (ui/guide.lua, ui/tutor.lua): recorrido del menú online (online/tutorial.lua) y partida de prueba (online/practice.lua).
--   1. Menú online: 3 toques (Amigos, Jugar, partidas rápidas/salas); cada frase señala su botón y no avanza hasta tocarlo
--      (un clic fuera se ignora), se puede saltar y al final pregunta por la partida de prueba.
--   2. Partida de prueba: duelo local con la mano preparada; Jester espera a que el jugador haga cada cosa (criatura, equipo,
--      baza, terminar turno, instantáneo en el turno rival); feliz al acertar, impaciente si tarda. Sale al menú sin dejar
--      la derrota puesta (app.defeatAt).
--   3. Consejos de «primera vez» (Gd.tip): una sola vez, y Gd.resetTips los reactiva.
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
    pcall(require("ui.cursor").maybeAsk, app)   -- como main.lua: primero la presentación de Milo, luego la mano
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
app.data.options.milo_intro = nil
app.data.options.milo_v4 = nil
app.data.cursorAsked = true      -- cuenta vieja (con partidas y ya preguntada): con la versión nueva lo vuelve a hacer todo
app.data.tutAsked = true; app.data.runs = 3
go("menu")
frames(60, 1100, 650)
-- presentación de Milo: primero, una sola vez, con sus líneas; después sigue lo de siempre
local Milo = require("ui.milo")
check(app.guide ~= nil and app.guide.lines == Milo.LINES, "menú: primero se presenta Milo")
check(#Milo.LINES >= 3 and #Milo.LINES <= 6, "presentación: entre 3 y 6 frases")
check(app.data.options.milo_v4 == true and app.data.cursorAsked == nil, "presentación v2: la cuenta vieja vuelve a elegir mano")
check(not Milo.seen(app), "presentación: no cuenta como vista hasta acabar")
for _ = 1, #Milo.LINES do if app.guide and app.guide.lines == Milo.LINES then advanceLine() end end
check(app.guide == nil or app.guide.lines ~= Milo.LINES, "presentación: termina con clics")
local sawChase, sawCaught
for _ = 1, 900 do
    frame(1100, 650)
    if app.guide and app.guide.lines[1] == Milo.CHOSEN then advanceLine()
    elseif app.modal and app.modal.sticky and not app.guide and app.modal.outside and app.data.cursorAsked == nil and app.modal.close and app.modal.fx then
        app.modal.close()                                                        -- selector de manos (si lo hay)
    elseif app.modal and app.guide == nil and not app.modal.fx then sawChase = true
    elseif app.guide and app.guide.lines == Milo.CAUGHT then sawCaught = true; break end
end
check(sawChase, "presentación: Milo persigue al puntero")
check(sawCaught, "presentación: al pillarte se sonroja y habla")
for _ = 1, #Milo.CAUGHT do if app.guide and app.guide.lines == Milo.CAUGHT then advanceLine() end end
check(Milo.seen(app) and app.data.cursorAsked == true, "presentación: queda recordada")
frames(90, 1100, 650)
check(app.guide ~= nil and Gd.lineOf(app.guide).text:find("Tutorial básico", 1, true), "menú: Milo pregunta primero por el tutorial básico")
advanceLine(); frames(5, 1100, 650)
check(app.modal ~= nil, "menú: sale la ventana ¿Tutorial básico? (se puede decir que no)")
shot("tuto-menu-pregunta")
local sawNo
for _, h in ipairs(app.hits) do if h.id == "tut_np" then sawNo = h end end
check(sawNo ~= nil, "menú: botón «Ahora no»")
if sawNo then sawNo.fn() end
frames(30, 1100, 650)
check(app.modal == nil and app.guide ~= nil and app.guide.lines == Tut.LINES, "menú: al decir que no, sigue el recorrido corto")
check(#Tut.LINES == 3, "menú: recorrido corto (3 toques)")
local want = {"m_Amigos", "m_new"}
local function tapFocus()
    local fr = focusRect()
    clickAt(fr.x + fr.w / 2, fr.y + fr.h / 2); frames(10, 1100, 650)
end
for i = 1, 3 do
    frames(45, 1100, 650)
    local fr = focusRect()
    if want[i] then
        local ok = false
        for _, h in ipairs(app.hits) do if h.id == want[i] and fr and math.abs(h.x - fr.x) < 1 and math.abs(h.y - fr.y) < 1 then ok = true end end
        check(ok, "menú: paso " .. i .. " señala " .. want[i])
    else
        check(fr ~= nil and require("online.modepanel").view() == "modes", "menú: paso 3 abre Jugar y señala las partidas rápidas")
    end
    shot("tuto-menu-" .. i)
    -- (un clic fuera del foco cierra el recorrido y llega al juego: el guía nunca bloquea; no se prueba aquí para seguir)
    tapFocus()
    if i < 3 then check(app.guide ~= nil and app.guide.i == i + 1, "menú: tocar lo señalado avanza") end
    check(app.sceneName == "menu", "menú: el clic del foco no abre otra pantalla (se queda en el menú)")
end
frames(10)
check(app.modal == nil and app.guide == nil, "menú: el recorrido termina sin más preguntas")
check(require("online.modepanel").view() == "main", "menú: Jugar vuelve a plegarse")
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
check(app.guide ~= nil, "prueba: Milo empieza")
check(Gd.lineOf(app.guide).text:find("Milo", 1, true) ~= nil, "prueba: se presenta como Milo")
local function oneLine(i) local t = Gd.lineOf(app.guide).text; return #t < 80 and not t:find("\n") end
check(oneLine(), "prueba: frase de una línea")
shot("tuto-prueba-1-criatura")
-- espera al jugador: un clic fuera del foco no avanza; la cabecera de la mesa sí vale
local i0 = app.guide.i
clickAt(60, 60); frames(3, 640, 600)
check(app.guide.i == i0, "prueba: un clic fuera del foco no avanza")
-- impaciente si tarda
for _ = 1, 30 * 9 do frame(640, 600) end
shot("tuto-prueba-1b-impaciente")
local function handPos(i)
    local n = #f.p.hand
    local spacing = math.min(112, 470 / math.max(1, n - 1))
    return 577 - spacing * (n - 1) / 2 + (i - 1) * spacing, 610
end
local function idxOf(id) for i, c in ipairs(f.p.hand) do if c.id == id then return i end end end
C._play(idxOf("s1_1"), {lane = 2})
frames(8, 640, 600)
check(app.guide.happyAt ~= nil and app.t - app.guide.happyAt < 1.1, "prueba: Milo se alegra al acertar")
shot("tuto-prueba-2-feliz")
frames(60, 640, 600)
check(Gd.lineOf(app.guide).text:find("equipo") ~= nil, "prueba: sigue con el equipo")
C._play(idxOf("s1_18"), {side = "p", lane = 2}); frames(60)
check(Gd.lineOf(app.guide).text:find("baza") ~= nil, "prueba: equipo puesto, sigue la baza")
shot("tuto-prueba-3-baza")
C._run(function() require("logic.fight").pokerPlay(f, f.p) end); frames(90)
check(Gd.lineOf(app.guide).text:find("Terminar turno") ~= nil, "prueba: baza usada, sigue terminar turno")
shot("tuto-prueba-4-terminar")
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
    check(Gd.lineOf(app.guide).text:find("instantáneo") ~= nil, "prueba: explica el instantáneo")
    shot("tuto-prueba-5-instantaneo")
    C._play(idxOf("s1_22"), {hero = "e"})
    frames(30)
end
for _ = 1, 600 do frame(640, 600); if f.active == "p" and not C._busy() and not C._view().reacting then break end end
frames(40)
check(app.guide ~= nil and Gd.lineOf(app.guide).text:find("Listo") ~= nil, "prueba: vuelve tu turno y Milo se despide")
advanceLine()
check(app.guide == nil, "prueba: Milo termina")
-- salir desde la pausa
app.defeatAt = 1
C.keypressed(app, "escape"); frames(5)
check(app.modal ~= nil, "prueba: Esc abre la pausa de la prueba")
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

-- 2b. Juego normal (offline): Jester pregunta una vez y el duelo de práctica usa la misma baraja fija
app.guide = nil; app.modal = nil
app.mode = "offline"
app.data.cursorAsked = true; app.data.runs = 0; app.data.tutAsked = nil
app.data.options.tip_practice = nil
local Tutor0 = require("ui.tutor")
go("menu"); app.t = app.t + 0
for _ = 1, 120 do frame(640, 360); pcall(Tutor0.update, app, 1 / 30) end
check(app.guide ~= nil and Gd.lineOf(app.guide).text:find("Tutorial básico", 1, true), "offline: Milo pregunta en el primer arranque")
check(app.data.tutAsked == true, "offline: solo una vez")
advanceLine(); frames(5)
local yes
for _, h in ipairs(app.hits) do if h.id == "tut_yes" then yes = h end end
check(app.modal ~= nil and yes ~= nil, "offline: ventana con «¡Vamos!»")
if yes then yes.fn() end
frames(120, 640, 600)
check(app.sceneName == "combat" and app.guide ~= nil, "offline: ¡Vamos! te pone en el duelo de práctica con Milo")
local runP = Pr.current.run
local ids = {}
for _, c in ipairs(runP.fight.p.deck) do ids[#ids + 1] = c.id end
check(table.concat(ids, ",") == table.concat(Pr.DECK, ","), "offline: la baraja es la fija de ui/practice.lua")
check(app.data.options.tip_practice == true, "offline: queda marcado (el primer duelo de la expedición no repite lo básico)")
check(app.data.run == realRun, "offline: no toca la expedición guardada")
app.guide = nil
app.sceneName = "menu"; cur = scenes.menu; app.scene = cur
app.guide = nil; app.mode = "online"

-- 3. Consejos de «primera vez» -------------------------------------------------------------------------------------------
app.guide = nil; app.modal = nil
check(not Gd.tipSeen(app, "demo"), "consejo: al principio no visto")
check(Gd.tip(app, "demo", {text = "Refuerzo: va detrás de una criatura tuya y le cubre las espaldas.", tap = "swallow"}), "consejo: sale")
check(app.data.options.tip_demo == true, "consejo: queda marcado en los ajustes")
app.guide = nil
check(not Gd.tip(app, "demo", {text = "otra vez"}), "consejo: no vuelve a salir")
Gd.resetTips(app)
check(not Gd.tipSeen(app, "demo"), "consejo: «Volver a ver el tutorial» los reactiva")
-- ingles: todas las frases nuevas traducidas
pcall(Lang.set, "en")
local Tutor = require("ui.tutor")
local ctx = {f = f, view = {}, busy = false}
local missing = {}
local function need(t) if type(t) == "string" and Lang.tr(t) == t then missing[#missing + 1] = t end end
for _, l in ipairs(Tutor.basics(ctx, {equip = true, bot = true, last = "Listo, estrella. Sigue con el bot o sal con Esc."})) do need(l.text) end
for _, l in ipairs(Tutor.basics(ctx)) do need(l.text) end
for _, l in ipairs(Tut.LINES) do need(l.text) end
for _, k in ipairs({"LINES", "LINES_MOBILE", "CAUGHT"}) do for _, t in ipairs(require("ui.milo")[k]) do need(t) end end
need(require("ui.milo").CHOSEN); need("¡Ven aquí, cielo!"); need("Elige una de estas manos :3")
need("Conocer a Milo"); need("Una cosita, cielo: ¿con qué mano te identificas más? Elige: será tu puntero.")
for _, t in pairs(Tutor.SCENE_TIPS) do need(t.text) end
for _, t in ipairs({"Instantáneo: se lanza en el turno rival, antes de que ataquen.", "Refuerzo: va detrás de una criatura tuya y le cubre las espaldas.",
    "Equipo: suéltalo sobre una criatura y la deja estupenda.", "Artefacto: se queda contigo y hace su magia solo.",
    "Cambios: marca cartas de póker y cámbialas por una jugada mejor.", "¿Hola? Aquí, cielo :l", "Te espero, ¿eh? :3", "Que no muerdo... mucho ;3",
    "¡Eso es! c:", "¡Así, así! :3", "Mmm, qué bien :P", "Soy Milo. Elige un duelo iluminado, cielo.",
    "Este mazo es solo online. Toca «Automático» y te lo monto yo.", "Caben 17 cartas. Toca «Automático» y te lo monto yo."}) do need(t) end
for _, m in ipairs(missing) do print("FALLO sin traducir: " .. m) end
check(#missing == 0, "inglés: todas las frases de Milo traducidas")
pcall(Lang.set, "es")
for _, e in ipairs(errors) do print("ERROR " .. e) end
check(#errors == 0, "sin errores")
if #fails > 0 then print(#fails .. " FALLOS"); os.exit(1) end
print("TUTORIAL OK")
