-- Presentación de Milo (el guía del juego, ui/guide.lua): la PRIMERA vez que se entra al juego (normal u online).
--   1. Se presenta y coquetea (bocadillos de una línea que avanzan con clic).
--   2. Te pide que elijas una mano (ui/cursorpicker.lua, sin su pregunta de siempre). En el móvil no hay manos: se salta.
--   3. «UYYY, qué mano más bonita...»: el bocadillo se cierra y Milo se pone a FLOTAR PERSIGUIENDO el puntero (o el último
--      toque), despacio y cada vez más rápido. Al alcanzarte se pone rojísimo: destello rosa, corazones, y te riñe en broma.
--   4. Después sigue lo de siempre: la pregunta del tutorial básico (ui/tutor.lua / online/tutorial.lua).
--   * Se recuerda en los ajustes (app.data.options.milo_intro, que viajan con la cuenta): sale UNA vez, en los dos juegos.
--   * Versión 2 (options.milo_v2): a quien ya hubiera visto la presentación vieja se le borran la presentación, la mano y los
--     tutoriales, y lo vuelve a hacer todo con el Milo nuevo (una sola vez por cuenta).
--   * Se puede volver a ver desde Ayuda («Conocer a Milo»): M.start(app, {force = true}).
local T = require("ui.theme")
local Gd = require("ui.guide")
local g = love.graphics

local M = {}
M.KEY = "milo_intro"
M.V2 = "milo_v4"   -- (subir el número vuelve a lanzar la presentación y los tutoriales a todas las cuentas)

M.LINES = {
    "Bueno, bueno... ¿a quién tenemos aquí? Vaya quesito :3",
    "Soy Milo, y esto es Vesperial: naipes, noche y buena compañía c:",
    "Qué carita tienes. Elige una de estas manos, a ver con cuál acabas tocándome...",
    "UPSS... jeje, perdón :P",
}
-- en el móvil no hay manos que elegir
M.LINES_MOBILE = {
    "Bueno, bueno... ¿a quién tenemos aquí? Vaya quesito :3",
    "Soy Milo, y esto es Vesperial: naipes, noche y buena compañía c:",
    "Qué carita tienes. A ver si me pillas... ;3",
}
M.CHOSEN = "UYYYY jejeje, qué mano más bonita has escogido. A ver..."
M.CAUGHT = {
    "¡Eh! ¿Quién te ha dado permiso, cielo? ;3",
    "Vale, vale, me has pillado :v",
    "Pues ya que estamos, te enseño a jugar. Sígueme c:",
}

-- Cuenta que ya había visto la presentación vieja: lo repite todo con el Milo nuevo (una vez)
function M.migrate(app)
    local d = app and app.data
    if not d then return end
    d.options = d.options or {}
    local o = d.options
    if o[M.V2] then return end
    o[M.V2] = true
    if o[M.KEY] or d.cursorAsked or o.tip_practice then
        o[M.KEY] = nil                         -- presentación
        d.cursorAsked = nil                    -- la mano (se vuelve a elegir con Milo)
        o.tut_online_amigos = nil              -- tutorial del online (online/tutorial.lua)
        Gd.resetTips(app)                      -- consejos de primera vez y el tutorial básico (tip_practice)
        d.tutorialAgain = true                 -- tutorial de la expedición
        d.seenBazaar = nil
        d.tutAsked = nil                       -- que Milo vuelva a ofrecer el tutorial básico al acabar la presentación
        d.miloRedo = true                      -- (aunque la cuenta ya tenga partidas: ui/tutor.lua)
    end
    pcall(function() app:save() end)
end

function M.seen(app)
    if app and app.miloBusy then return false end
    local o = app and app.data and app.data.options
    return o ~= nil and o[M.KEY] == true and o[M.V2] == true
end

function M.pending(app)
    return app ~= nil and app.data ~= nil and not M.seen(app)
end

-- Persecución ---------------------------------------------------------------------------------------------------------
local CATCH_R = 46          -- distancia a la que te pilla
local MAX_T = 9             -- pase lo que pase, a los 9 s te alcanza

local function chase(app, fin)
    local m = {sticky = true, music = nil}
    local st = {x = 130, y = 520, t0 = app.t, last = app.t, caught = nil, hearts = {}}
    local function close()
        if app.modal == m then app.modal = nil end
        Gd.say(app, M.CAUGHT, {side = "left", done = fin, skip = fin})
    end
    m.close = close
    m.outside = function() end
    m.draw = function()
        local dt = math.min(.05, math.max(0, app.t - st.last)); st.last = app.t
        local k = app.t - st.t0
        local tx, ty = app.mx or T.W / 2, app.my or T.H / 2
        if not st.caught then
            -- flota hacia el puntero: despacio al principio y cada vez más rápido
            local sp = 40 + k * k * 34
            local dx, dy = tx - st.x, ty - (st.y - 40)
            local d = math.sqrt(dx * dx + dy * dy)
            if d > 1 then
                local step = math.min(d, sp * dt)
                st.x, st.y = st.x + dx / d * step, st.y + dy / d * step
            end
            if d <= CATCH_R or k >= MAX_T then
                st.caught = app.t
                app:play("chord", 1.25); app:play("rare", 1.4)
                for i = 1, 14 do
                    local a = i / 14 * math.pi * 2
                    st.hearts[i] = {a = a, sp = 120 + (i * 37 % 90), r = 7 + i % 3 * 3}
                end
            end
        end
        local c = st.caught and (app.t - st.caught) or nil
        local bx = st.x + (c and 0 or math.sin(app.t * 2.3) * 10)
        local by = st.y + math.sin(app.t * 3.1) * 12 - 40
        -- estela rosa mientras persigue
        if not c then T.glow(bx, by, 120, {1, .55, .8}, .18 + math.min(.25, k * .03)) end
        Gd.mascot(app, bx, by - 30, false, 1.05 + (c and math.min(.15, c * .6) or 0), c and "pillado" or "flota", st.caught)
        if c then
            -- sonrojo: destello rosa y corazones
            T.fill({1, .45, .75}, math.max(0, .45 - c * .6))
            for _, h in ipairs(st.hearts) do
                local r = h.sp * c
                local a = math.max(0, 1 - c / 1.2)
                T.text("<3", bx + math.cos(h.a) * r, by - 60 + math.sin(h.a) * r - c * 40, "bold", h.r * 2, {1, .45, .7}, 60, "center", a)
            end
            T.text("!!", bx + 46, by - 150, "bold", 38, {1, .5, .75}, 80, "left")
            if c > 1.1 then close() end
        elseif k > 1.5 then
            T.text("¡Ven aquí, cielo!", bx, by - 170 + math.sin(app.t * 4) * 4, "bold", 20, {1, .7, .85}, 300, "center")
        end
    end
    app.modal = m
    app:play("whoosh")
end

-- Elegir mano y, después, la persecución
local function handThenChase(app, fin)
    local okP, P = pcall(require, "ui.cursorpicker")
    local Cur = require("ui.cursor")
    if app.mobile or not okP or not P.openFirst or not Cur.supported(app) then
        app.data.cursorAsked = true
        chase(app, fin)
        return
    end
    P.openFirst(app, function()
        Gd.say(app, {M.CHOSEN}, {side = "left", done = function() chase(app, fin) end, skip = function() chase(app, fin) end})
    end)
end

-- opts: {force = true (aunque ya se haya visto), done = fn al terminar o saltar}
function M.start(app, opts)
    opts = opts or {}
    if not app or app.guide or app.modal or not app.data then return false end
    M.migrate(app)
    if not opts.force and M.seen(app) then return false end
    app.data.options = app.data.options or {}
    if not app.data.options[M.KEY] then
        app.data.options[M.KEY] = true          -- vista: se guarda ya (también si la salta)
        pcall(function() app:save() end)
    end
    app.miloBusy = true
    app.cursorAsking = true                     -- que no salga la pregunta de la mano de siempre por medio
    local function fin()
        app.miloBusy = nil
        app.cursorAsking = nil
        app.data.cursorAsked = true
        pcall(function() app:save() end)
        if opts.done then opts.done() end
    end
    local lines = app.mobile and M.LINES_MOBILE or M.LINES
    Gd.say(app, lines, {side = "left", done = function() handThenChase(app, fin) end, skip = fin})
    return true
end

return M
