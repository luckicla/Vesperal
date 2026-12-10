-- Tutorial de Vesperal Online: El Loco (el bufón guía del juego, ui/guide.lua con art/ui/guia.png) enseña el menú online
-- la primera vez que entras con sesión. No solo habla: cada frase SEÑALA lo que explica (se oscurece el resto, marco
-- dorado y una flecha que rebota): tu retrato (arriba a la izquierda), Amigos (y Mayús derecho), Clasificación y perfiles,
-- trueques, Inventario, Tienda, Bazar y, abriendo «Jugar», las partidas rápidas y las salas. Se puede saltar («Saltar»).
-- Al terminar pregunta si quieres una PARTIDA DE PRUEBA contra un bot (online/practice.lua).
--   * Sale UNA vez por cuenta: la marca va en los ajustes (app.data.options.tut_online_amigos), que se guardan en la cuenta
--     (save_settings, online/sync.lua), así que tampoco vuelve a salir en otro ordenador.
--   * Se puede volver a ver desde Ayuda (scenes/help.lua: «Recorrido del menú») con Tut.start(app, true): si no estás en
--     el menú, primero te lleva a él.
-- Lo llama online/init.lua en cada fotograma (solo en Vesperal Online).
require("online.i18n")
local T = require("ui.theme")
local VW = require("ui.ventana")
local Gd = require("ui.guide")

local Tut = {}
Tut.KEY = "tut_online_amigos"
Tut.DELAY = 1.2              -- segundos en el menú antes de que salga (que se vea el menú primero)

local inMenu = 0
local pending = false        -- pedido desde Ayuda: sale al llegar al menú
local app_                   -- app (para que los focos lean los botones del último fotograma)

-- Rectángulo de un botón del menú por su id (los que dibujó la escena en este fotograma), o la unión de los que
-- empiezan por un prefijo
local function hitRect(id, prefix, except)
    local hits = app_ and app_.hits or {}
    local x0, y0, x1, y1
    for _, h in ipairs(hits) do
        local ok = h.id == id or (prefix and type(h.id) == "string" and h.id:sub(1, #prefix) == prefix and h.id ~= except)
        if ok then
            x0, y0 = math.min(x0 or h.x, h.x), math.min(y0 or h.y, h.y)
            x1, y1 = math.max(x1 or h.x + h.w, h.x + h.w), math.max(y1 or h.y + h.h, h.y + h.h)
        end
    end
    if not x0 then return nil end
    return {x = x0, y = y0, w = x1 - x0, h = y1 - y0}
end
local function focusOn(id, prefix, except) return function() return hitRect(id, prefix, except) end end

local function modePanel(open)
    local ok, MP = pcall(require, "online.modepanel")
    if not ok then return end
    if open and MP.view() == "main" then MP.toggle(app_) end
    if not open and MP.view() ~= "main" then MP.reset(app_) end
end

Tut.LINES = {
    {text = "¡Hola, hola! Soy El Loco, el bufón de la Casa. Aquí, en Vesperal Online, se juega contra gente de verdad. Te enseño el menú en un momento."},
    {text = "Este eres tú: tu retrato con el marco que lleves. Púlsalo para ver tu perfil y tu cuenta.", focus = focusOn("ui_chip"), arrow = true},
    {text = "En Amigos buscas gente por su nombre, ves quién está en línea y les invitas a tu sala. Truco: Mayús derecho abre tus amigos en cualquier pantalla.",
     focus = focusOn("m_Amigos"), arrow = true},
    {text = "¿Quieres cotillear? Pulsa el nombre o el retrato de cualquier jugador (en amigos, la Clasificación, la sala o al acabar una partida) y verás su perfil.",
     focus = focusOn("m_Clasificación"), arrow = true},
    {text = "Desde su perfil le propones un trueque: cartas, foils y oro. Le llega a su bandeja (aviso en Amigos) y puede aceptar, rechazar o contraofertar. El cambio se hace de golpe: nada se pierde.",
     focus = focusOn("m_Amigos")},
    {text = "En la Tienda compras marcos, dorsos, foils y mazos...", focus = focusOn("m_Tienda"), arrow = true},
    {text = "...y en el Inventario tienes todo lo que consigues: equípalo y presume.", focus = focusOn("m_Inventario"), arrow = true},
    {text = "El Bazar es para cartas: sobres y cartas sueltas con tu oro.", focus = focusOn("m_Bazar"), arrow = true},
    {text = "Y para jugar, «Jugar». Arriba, las partidas rápidas: te busco rival al instante (duelo o clasificatoria).",
     focus = focusOn(nil, "mq_"), arrow = true, onShow = function() modePanel(true) end},
    {text = "Debajo, las salas: creas una con tus normas (duelo, relevos, todos contra todos, cooperativo...) o te unes con un código.",
     focus = focusOn(nil, "mm_", "mm_back"), onShow = function() modePanel(true) end},
}

function Tut.seen(app)
    local o = app and app.data and app.data.options
    return o ~= nil and o[Tut.KEY] == true
end

-- Pregunta final: ¿partida de prueba contra un bot?
function Tut.askPractice(app)
    modePanel(false)
    local function close() app.modal = nil end
    app.modal = {
        outside = close,
        draw = function()
            VW.dim(app, .72)
            local w, h = 560, 250
            local x0, y0 = T.W / 2 - w / 2, T.H / 2 - h / 2
            VW.begin(app, x0, y0, w, h)
            T.text("¿Una partida de prueba?", x0, y0 + 24, "display", 32, T.gold, w, "center")
            T.text("Un duelo contra un bot, sin puntuación ni oro: te explico sobre la marcha cómo se juega (un par de minutos).",
                x0 + 40, y0 + 76, "body", 18, T.paper, w - 80, "center")
            VW.button(app, "tut_np", "Ahora no", x0 + 40, y0 + h - 76, 220, 50, function()
                close()
                app:notify("La tienes en Ayuda: «Partida de prueba».")
            end, {style = "ghost", size = 17})
            VW.button(app, "tut_yes", "¡Vamos!", x0 + w - 260, y0 + h - 76, 220, 50, function()
                close()
                require("online.practice").start(app, {back = "menu"})
            end, {style = "gold", size = 20, pulse = true})
        end,
    }
end

-- Empieza la explicación (force: aunque ya se haya visto, desde Ayuda).
function Tut.start(app, force)
    if not app or app.guide then return false end
    if not force and Tut.seen(app) then return false end
    app_ = app
    app.data.options = app.data.options or {}
    app.data.options[Tut.KEY] = true          -- vista (se guarda en la cuenta con los ajustes)
    pcall(function() app:save() end)
    if app.sceneName ~= "menu" then
        pending = true
        app:go("menu")
        return true
    end
    pending = false
    Gd.say(app, Tut.LINES, {side = "right", done = function() Tut.askPractice(app) end,
        skip = function() modePanel(false) end})
    return true
end

function Tut.update(app, dt)
    app_ = app
    if not app or (Tut.seen(app) and not pending) then inMenu = 0; return end
    local ok, Auth = pcall(require, "online.auth")
    if not ok or not Auth.loggedIn() then inMenu = 0; return end
    if app.sceneName ~= "menu" or app.modal or app.guide or app.trans then inMenu = 0; return end
    -- con el selector de modos abierto, esperar
    local okMP, MP = pcall(require, "online.modepanel")
    if okMP and MP.view and MP.view() ~= "main" then inMenu = 0; return end
    inMenu = inMenu + (dt or 0)
    if inMenu >= (pending and .4 or Tut.DELAY) then
        inMenu = 0
        Tut.start(app, true)
    end
end

return Tut
