-- Tutorial de Vesperal Online: Jester (el guía del juego, ui/guide.lua con art/ui/guia.png) enseña el menú online la primera
-- vez que entras con sesión, en tres toques: Amigos, Jugar y las partidas rápidas/salas. Cada frase es de una línea, señala
-- el botón (se oscurece el resto, marco dorado y flecha) y no sigue hasta que lo tocas; el clic no llega al botón, solo
-- avanza la guía. Se puede saltar («Saltar»). Todo lo demás (trueques, tienda, inventario, modos por equipos...) lo explica
-- ui/tutor.lua la primera vez que aparece.
-- La primera vez, ANTES del recorrido, Jester pregunta si quieres el tutorial básico (duelo contra un bot, ui/practice.lua).
--   * Sale UNA vez por cuenta: la marca va en los ajustes (app.data.options.tut_online_amigos), que se guardan en la cuenta
--     (save_settings, online/sync.lua), así que tampoco vuelve a salir en otro ordenador.
--   * Se puede volver a ver desde Ayuda (scenes/help.lua: «Recorrido del menú») con Tut.start(app, true): si no estás en
--     el menú, primero te lleva a él.
-- Lo llama online/init.lua en cada fotograma (solo en Vesperal Online).
require("online.i18n")
local T = require("ui.theme")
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
    {text = "Hola, soy Milo. Aquí está tu gente: toca Amigos.", focus = focusOn("m_Amigos"), arrow = true, tap = "swallow"},
    {text = "Y aquí, Jugar: es donde pasa la magia.", focus = focusOn("m_new"), arrow = true, tap = "swallow"},
    {text = "Arriba, rival al instante; abajo, salas con tus normas.", focus = focusOn(nil, "mq_"), arrow = true, tap = "swallow",
     onShow = function() modePanel(true) end},
}

function Tut.seen(app)
    local o = app and app.data and app.data.options
    return o ~= nil and o[Tut.KEY] == true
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
    local function tour() Gd.say(app, Tut.LINES, {side = "right", done = function() modePanel(false) end,
        skip = function() modePanel(false) end}) end
    if force then tour() else
        -- primera vez: primero pregunta si quieres el tutorial básico (duelo contra un bot); si no, el recorrido del menú
        require("ui.practice").askWithJester(app, {onNo = tour})
    end
    return true
end

function Tut.update(app, dt)
    app_ = app
    if not app or (Tut.seen(app) and not pending) then inMenu = 0; return end
    local ok, Auth = pcall(require, "online.auth")
    if not ok or not Auth.loggedIn() then inMenu = 0; return end
    if app.sceneName ~= "menu" or app.modal or app.guide or app.trans then inMenu = 0; return end
    if not pending and not require("ui.milo").seen(app) then inMenu = 0; return end   -- primero se presenta Milo (ui/milo.lua)
    -- con el selector de modos abierto, esperar
    local okMP, MP = pcall(require, "online.modepanel")
    if okMP and MP.view and MP.view() ~= "main" then inMenu = 0; return end
    inMenu = inMenu + (dt or 0)
    if inMenu >= (pending and .4 or Tut.DELAY) then
        inMenu = 0
        Tut.start(app, pending)       -- sola: primera vez (pregunta); pedida desde Ayuda: el recorrido
    end
end

return Tut
