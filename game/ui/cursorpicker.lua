-- Selector de manos (cursor del ratón): ventana con las 23 manos, cada una grande y animada. Pasar el ratón por encima la
-- prueba como cursor de verdad; un clic la elige y se guarda (app.data.options.cursor).
--   P.open(app)    desde Opciones
--   P.first(app)   primer arranque: Jester pregunta («¿Con qué mano te identificas más?») y luego abre el selector
local T = require("ui.theme")
local VW = require("ui.ventana")
local Gd = require("ui.guide")
local Cur = require("ui.cursor")
local g = love.graphics
local P = {}

local COLS, CW, CH = 8, 120, 128
local GAP = 8
local SCALE = 3                      -- 32 px × 3 = 96 px
local GESTURE_T = .55                -- segundos por gesto (sin ratón encima)

local function open(app, first, after)
    local sets = Cur.SETS
    local rows = math.max(1, math.ceil(#sets / COLS))
    local w = COLS * (CW + GAP) - GAP + 76
    local head, foot = 122, 76
    local h = head + rows * (CH + GAP) + foot
    local m = {fx = {}}
    local function close()
        if app.modal == m then app.modal = nil end
        app.cursorAsking = nil
        app.data.cursorAsked = true
        app:save()
        if after then local f = after; after = nil; f() end   -- presentación de Milo (ui/milo.lua): sigue con la persecución
    end
    m.close = close
    m.outside = function() close() end
    m.sticky = first and true or nil

    local function choose(id, cx, cy)
        local o = app.data.options
        o.cursor = id
        app.data.cursorAsked = true
        app:save()
        app:play("confirm")
        if id ~= "sistema" then
            -- pequeña celebración: estrellitas que salen de la mano elegida
            for i = 1, 18 do
                local a = (i / 18) * math.pi * 2 + (i % 3) * .2
                local sp = 90 + (i * 53 % 110)
                m.fx[#m.fx + 1] = {x = cx, y = cy, vx = math.cos(a) * sp, vy = math.sin(a) * sp - 40, t0 = app.t,
                    r = 4 + (i % 4), c = (i % 2 == 0) and T.gold or {1, .93, .7}}
            end
            local s = Cur.byId[id]
            app:notify("¡Buena mano! " .. (s and s.name or ""), T.gold)
        else
            app:notify("Cursor del sistema activado.", T.gold)
        end
        if first then m.closeAt = app.t + 1.1 end
    end

    m.draw = function()
        VW.dim(app, .72)
        local x0, y0 = math.floor(T.W / 2 - w / 2), math.floor(T.H / 2 - h / 2)
        VW.begin(app, x0, y0, w, h)
        -- cabecera: Jester y su pregunta
        Gd.mascot(app, x0 + 74, y0 + 82, false, .5)
        T.shadowText(after and "Elige una de estas manos :3" or "¿Con qué mano te identificas más?", x0 + 140, y0 + 24, "display", 28, T.gold, w - 180)
        T.text("Pásale el ratón para probarla y haz clic en la tuya.",
            x0 + 140, y0 + 66, "body", 16, T.muted, w - 190)
        local chosen = Cur.chosen(app)
        local gx = x0 + 38
        local gy = y0 + head
        local t = love.timer.getTime()
        local down = love.mouse.isDown(1)
        for i, s in ipairs(sets) do
            local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
            local cx, cy = gx + col * (CW + GAP), gy + row * (CH + GAP)
            local over = T.inside(cx, cy, CW, CH, app.mx, app.my) and not app.blockHover
            local sel = chosen == s.id
            T.rrect(cx, cy + 2, CW, CH, 10, {0, 0, 0}, .25)
            T.rrect(cx, cy, CW, CH, 10, over and {.30, .22, .42} or {.16, .12, .24}, sel and .95 or .8)
            g.setLineWidth(sel and 3 or 2)
            T.rrect(cx, cy, CW, CH, 10, sel and T.gold or (over and {.85, .72, .45} or {.34, .27, .46}), 1, "line")
            g.setLineWidth(1)
            -- gesto: encima del ratón, «hover» (o «click» al pulsar); si no, recorre sus 8 gestos desfasada de las demás
            local v
            if over then v = down and "click" or "hover"
            else v = Cur.VARIANTS[(math.floor(t / GESTURE_T + i * .37) % #Cur.VARIANTS) + 1] end
            local img = Cur.image(s.id, v)
            local bob = over and math.sin(t * 9) * 1.5 or 0
            if img then
                T.color({1, 1, 1})
                g.draw(img, cx + (CW - 32 * SCALE) / 2, cy + 8 + bob, 0, SCALE, SCALE)
            end
            T.text(s.name, cx + 2, cy + 8 + 32 * SCALE + 6, "ui", 14, sel and T.gold or T.paper, CW - 4, "center")
            if sel then T.star(cx + CW - 14, cy + 14, 7, T.gold) end
            if over then Cur.preview(app, s.id) end
            local id = s.id
            T.hit(app, cx, cy, CW, CH, function() choose(id, cx + CW / 2, cy + 8 + 48) end, "cur_" .. id)
        end
        -- pie: cursor del sistema y salir
        local by = y0 + h - foot + 14
        VW.button(app, "cur_sys", "Usar el cursor del sistema", x0 + 38, by, 330, 46,
            function() choose("sistema", x0 + 200, by) end, {size = 16, selected = (not chosen) and (app.data.options.cursor == "sistema") or nil})
        VW.button(app, "cur_close", first and "Ahora no" or "Cerrar", x0 + w - 38 - 200, by, 200, 46, close,
            {style = first and "ghost" or "gold", size = 17})
        T.text(first and "Podrás cambiarla después en Opciones, en Pantalla." or "Tu elección se guarda al momento.",
            x0 + 390, by + 14, "ui", 13, T.faint or T.muted, w - 38 - 200 - 400, "left")
        VW.finish(app)
        -- celebración
        for _, p in ipairs(m.fx) do
            local k = app.t - p.t0
            if k < 1 then
                local a = 1 - k
                T.star(p.x + p.vx * k, p.y + p.vy * k + 120 * k * k, p.r * (1 + k * .4), p.c, a)
            end
        end
    end
    app.modal = m
    return m
end

function P.open(app)
    if app.mobile then return end
    app:play("tap")
    open(app, false)
end

-- Presentación de Milo (ui/milo.lua): el selector sin su pregunta; after() al elegir o cerrar
function P.openFirst(app, after)
    if app.mobile then after(); return end
    open(app, true, after)
end

-- Primer arranque: Jester pregunta y, al terminar (o saltar la charla), abre el selector. «Saltar» no pregunta más.
function P.first(app)
    local function ask() if not app.modal then open(app, true) else app.cursorAsking = nil end end
    Gd.say(app, {
        {text = "Una cosita, cielo: ¿con qué mano te identificas más? Elige: será tu puntero."},
    }, {
        side = "left",
        done = ask,
        skip = function() app.cursorAsking = nil; app.data.cursorAsked = true; app:save() end,
    })
end

return P
