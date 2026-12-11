-- Opciones: pestañas a la izquierda y filas con interruptores, barras y selectores.
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local Lang = require("idioma")
local V = require("ui.cardview")
local g = love.graphics
local S = {}

local TABS = {
    {id="video", name="Pantalla", icon="gear"},
    {id="audio", name="Sonido", icon="star"},
    {id="game", name="Partida", icon="deck"},
    {id="profile", name="Perfil", icon="heart"},
    {id="lang", name="Idioma", icon="book"},
    {id="help", name="Cómo se juega", icon="question"},   -- abre la ayuda
    {id="mods", name="Mods", icon="mods"},                -- abre la pantalla Mods (también para instalar el primero)
}

local DEFAULTS = {display="Ventana", window="1280 × 720", vsync=true, particles=true, motion=true, hints=true,
    music=60, effects=75, master=100, speed="Normal", difficulty="Normal", bg="Animado", fps=false,
    pfShape="Cuadrado", pfTop="Ojo", pfColor=1, eyeFollow=true, battleMusic="Tranquila"}

function S.enter(app, args)
    -- al volver de Cómo se juega o de Mods se conserva desde dónde se abrieron los Ajustes
    if not (args and args.keep) then S.back = args and args.back end
    S.tab = S.tab or "video"
    S.anim = S.anim or {}
    S.drag = nil
    local o = app.data.options
    for _, k in ipairs({"pfShape", "pfTop", "pfColor", "eyeFollow", "battleMusic"}) do if o[k] == nil then o[k] = DEFAULTS[k] end end
end


-- Pixel art: todo se dibuja en una rejilla de píxeles de tamaño P.
local P = 3
local function snap(v) return math.floor(v / P + .5) * P end
-- Barra/pastilla pixelada: contorno oscuro de 1 píxel, esquinas recortadas, relleno y brillo.
local function pixelBar(x, y, w, h, fill, light)
    x, y, w, h = snap(x), snap(y), snap(w), snap(h)
    local O = {.04,.02,.06}
    T.color(O)
    g.rectangle("fill", x + P, y, w - 2 * P, h)
    g.rectangle("fill", x, y + P, w, h - 2 * P)
    T.color(fill)
    g.rectangle("fill", x + 2 * P, y + P, w - 4 * P, h - 2 * P)
    g.rectangle("fill", x + P, y + 2 * P, w - 2 * P, h - 4 * P)
    if light then
        T.color(light); g.rectangle("fill", x + 2 * P, y + P, w - 4 * P, P)
        T.color({0,0,0}, .25); g.rectangle("fill", x + 2 * P, y + h - 2 * P, w - 4 * P, P)
    end
end
-- Botón deslizante: sprite redondo de 10x10 píxeles (del mismo alto que el interruptor).
local KNOB = {
    "..OOOOOO..",
    ".OHHHHHHO.",
    "OHHHCCCCSO",
    "OHHCCCCCSO",
    "OHCCCCCCSO",
    "OHCCCCCCSO",
    "OCCCCCCSSO",
    "OCCCCCSSSO",
    ".OSSSSSSO.",
    "..OOOOOO..",
}
local function pixelKnob(cx, cy, hot)
    local x, y = snap(cx - 5 * P), snap(cy - 5 * P)
    local cols = {O={.04,.02,.06}, H={1,1,.96}, C=hot and {1,.92,.66} or {.98,.88,.64}, S=hot and {.86,.66,.36} or {.76,.58,.36}}
    T.color({0,0,0}, .35); g.rectangle("fill", x + 2 * P, y + 10 * P, 6 * P, P)
    for j, row in ipairs(KNOB) do
        for i = 1, 10 do
            local ch = row:sub(i, i)
            if ch ~= "." then T.color(cols[ch]); g.rectangle("fill", x + (i - 1) * P, y + (j - 1) * P, P, P) end
        end
    end
end

local PX, PY, PW = 320, 140, 904
local ROW = 54            -- alto de cada fila (etiqueta + control)
local CTRL_X = 340        -- los selectores y barras empiezan aquí (desde PX): sitio de sobra para que el texto no toque las gemas
local PDARK = .15   -- el mismo panel líquido translúcido, solo un poco más oscuro

-- Alto del panel de contenido según la pestaña (así no queda hueco vacío debajo de las filas).
local function panelHeight(app, o)
    local n
    if S.tab == "video" and app.mobile then return 22 + 3 * ROW + 76 + 14
    elseif S.tab == "video" then n = 4 + 1 + 1 + (((o.display or "Ventana") == "Ventana") and 1 or 0)   -- (+1: la fila «Cursor»)
    elseif S.tab == "audio" then return 22 + 4 * ROW + 14 + 50 + 42 + 18
    elseif S.tab == "game" then return 22 + 3 * ROW + 62 + 8
    elseif S.tab == "profile" then
        n = 4 + (((o.pfTop or "Ojo") == "Ojo") and 1 or 0)
        return 22 + 156 + n * ROW + 10
    else n = 1 end
    return 22 + n * ROW + 12
end

-- Ajustes por encima de una partida online (S.openOverlay): la partida sigue debajo sin salir de su escena. Solo se
-- ofrecen las pestañas que no tocan nada del online (pantalla, sonido, partida e idioma): ni el perfil (foto, marco y
-- retrato se comparten con la cuenta), ni los mods, ni la ayuda (son otras escenas), ni «Restablecer».
local OVERLAY_TABS = {video = true, audio = true, game = true, lang = true}

function S.draw(app)
    local ov = S.overlay
    if ov then
        B.draw(app, "options", .3)   -- el mismo fondo de shader que las opciones del menú
        T.shadowText("Ajustes", 56, 40, "display", 44, T.gold, 600)
        T.text("Los cambios se guardan al momento. La partida sigue mientras tanto.", 56, 96, "ui", 16, T.muted, 900)
        T.button(app, "ov_back", "Volver a la partida", T.W - 300, 44, 244, 50, function() S.closeOverlay(app) end, {style = "gold", size = 17})
        if not OVERLAY_TABS[S.tab] then S.tab = "video" end
    else
        B.draw(app, "options", .3)
        local backTo = (S.back == "combat" and app.data.run and app.data.run.fight) and "combat" or S.back or "menu"
        U.header(app, "Opciones", "Los cambios se guardan al momento.", backTo)
    end
    local o = app.data.options
    -- pestañas
    local shown = 0
    for i, tb in ipairs(TABS) do
      -- «Mods» no se ofrece con una partida en marcha (se llega desde la pausa del combate): recargar mods a mitad de un combate la rompería
      if not (tb.id == "mods" and S.back) and not (ov and not OVERLAY_TABS[tb.id]) then
        shown = shown + 1
        local y = PY + (shown - 1) * 64
        local sel = S.tab == tb.id
        T.button(app, "otab_" .. tb.id, tb.name, 56, y, 236, 52, function()
            app:play("tap")
            if tb.id == "help" then app:go("help", {back="options"})
            elseif tb.id == "mods" then app:go("mods", {back="options"})
            else S.tab = tb.id end
        end,
            {style=sel and "normal" or "ghost", selected=sel, size=18})
      end
    end
    local PH = panelHeight(app, o)
    T.panel(PX, PY, PW, PH, {fill={.07,.05,.10}, dark = PDARK})
    local y = PY + 22
    local hoverInfo
    -- fila genérica: etiqueta a la izquierda, control a la derecha
    local function label(text, info)
        T.text(text, PX + 32, y + 14, "ui", 19, T.paper)
        if info and T.inside(PX + 20, y, PW - 40, ROW - 4, app.mx, app.my) then hoverInfo = info end
        T.color(T.line, .45); g.line(PX + 28, y + ROW - 2, PX + PW - 28, y + ROW - 2)
    end
    local CX = PX + CTRL_X
    local function toggle(key, text, info, after)
        label(text, info)
        local on = o[key] and true or false
        local function flip()
            o[key] = not o[key]; app:play("tap"); app:save()
            if after then after() end
        end
        -- toda la fila es clicable; el interruptor es una pastilla de la piel del juego: dorada con «Sí», violeta apagada con «No»
        T.hit(app, PX + 20, y, PW - 40, ROW - 4, flip)
        T.choice(app, "ot_" .. key, on and "Sí" or "No", CX, y + 7, 104, 40, flip, {selected = on, size = 18})
        y = y + ROW
    end
    local function choice(key, text, values, info, after, labels)
        label(text, info)
        local n = #values
        local total = PX + PW - 32 - CX
        local gap = 8
        local bw = math.floor((total - (n - 1) * gap) / n)
        for i, v in ipairs(values) do
            local x = CX + (i - 1) * (bw + gap)
            local sel = o[key] == v
            T.choice(app, "oc_" .. key .. i, labels and labels[i] or v, x, y + 7, bw, 40, function()
                if o[key] ~= v then o[key] = v; app:save(); if after then after() end end
            end, {selected = sel, size = n > 3 and 14 or 16})
        end
        y = y + ROW
    end
    local function slider(key, text, info)
        label(text, info)
        local x, w = CX + 6, 340
        local ty = y + 27
        local v = o[key] or 0
        local over = T.inside(x - 10, y + 6, w + 20, 40, app.mx, app.my)
        if love.mouse.isDown(1) and (S.drag == key or (over and not S.drag)) then
            S.drag = key
            local nv = math.floor(math.max(0, math.min(1, (app.mx - x) / w)) * 100 / 5 + .5) * 5
            if nv ~= v then o[key] = nv; v = nv end
        elseif S.drag == key and not love.mouse.isDown(1) then
            S.drag = nil; app:save(); app:play("tap")
        end
        pixelBar(x - 3, ty - 9, w + 6, 18, {.16,.12,.22})
        local fw = snap(w * v / 100)
        if fw > 6 then
            T.color(T.gold); g.rectangle("fill", snap(x), snap(ty - 3), fw, 2 * P)
            T.color({1,.95,.7}); g.rectangle("fill", snap(x), snap(ty - 3), fw, P)
        end
        pixelKnob(x + w * v / 100, ty, over or S.drag == key)
        T.text(v .. "%", x + w + 18, y + 15, "bold", 18, T.gold, 70)
        y = y + ROW
    end

    if S.tab == "video" and app.mobile then
        -- en el móvil la ventana no se toca: siempre pantalla completa
        toggle("particles", "Partículas", "Chispas, ceniza y brillos. Desactívalas si el móvil va justo.")
        toggle("motion", "Temblor y movimiento", "Sacudidas de pantalla y movimiento del fondo.")
        toggle("fps", "Mostrar FPS", "Muestra los fotogramas por segundo en una esquina.")
        T.text("Controles táctiles: toca para elegir, arrastra para jugar cartas, mantén pulsado para cancelar o ver detalles. El botón Atrás pausa o vuelve.", PX + 32, y + 14, "body", 15, T.muted, PW - 64)
    elseif S.tab == "video" then
        local displayInfo = "Sin bordes: una ventana sin marco que ocupa todo el monitor (cambias de programa al instante). Pantalla completa: modo exclusivo. F11 alterna entre ventana y sin bordes."
        -- el panel de amigos con Shift derecho solo existe en Vesperal Online
        if app.mode == "online" then displayInfo = displayInfo .. " Shift derecho abre el panel de amigos en cualquier pantalla." end
        choice("display", "Modo de pantalla", {"Ventana", "Sin bordes", "Pantalla completa"},
            displayInfo,
            function() app:applyWindow() end, {"Ventana", "Sin bordes", "Completa"})
        -- el tamaño solo tiene sentido en modo ventana
        if (o.display or "Ventana") == "Ventana" then
            choice("window", "Tamaño de ventana", {"960 × 540", "1280 × 720", "1600 × 900", "1920 × 1080"},
                "Tamaño de la ventana del juego.", function() app:applyWindow() end)
        end
        toggle("vsync", "Sincronización vertical", "Evita cortes en la imagen. Desactívala si notas retraso.", function() app:applyWindow() end)
        toggle("particles", "Partículas", "Chispas, ceniza y brillos. Desactívalas si el equipo va justo.")
        toggle("motion", "Temblor y movimiento", "Sacudidas de pantalla y movimiento del fondo.")
        toggle("fps", "Mostrar FPS", "Muestra los fotogramas por segundo en una esquina.")
        -- cursor del ratón: abre el selector de manos (ui/cursorpicker.lua); allí también está «Usar el cursor del sistema»
        label("Cursor", "La mano que usas como puntero. Elige entre 23 o vuelve al cursor del sistema.")
        local Cur = require("ui.cursor")
        local cs = Cur.chosen(app)
        T.button(app, "o_cursor", cs and Cur.byId[cs].name or "Cursor del sistema", CX, y + 7, 330, 40,
            function() require("ui.cursorpicker").open(app) end, {size = 16, icon = "star"})
        y = y + ROW
    elseif S.tab == "audio" then
        slider("master", "Volumen general", "Afecta a la música y a los efectos.")
        slider("music", "Música", "La música cambia de arreglo según la pantalla, sin cortes.")
        slider("effects", "Efectos", "Cartas, golpes, sobres y botones.")
        choice("battleMusic", "Música de combate", {"Tranquila", "Intensa"},
            "Tranquila: en los duelos suena la versión suave y fuera la intensa. Intensa: al revés.")
        T.text("Puedes poner sonidos propios en la carpeta sfx (mira sfx/LEEME.txt).", PX + 32, y + 14, "body", 15, T.muted, PW - 64)
        y = y + 50
        T.button(app, "o_test", "Probar sonido", PX + 32, y, 220, 42, function() app:play("rare"); app:play("chord") end, {size=16})
    elseif S.tab == "game" then
        choice("difficulty", "Dificultad", (app.data.wins or 0) > 0 and {"Aprendiz", "Normal", "Experto"} or {"Aprendiz", "Normal"},
            "Aprendiz: rivales con menos vida y menos astutos. Experto (se desbloquea al ganar una expedición): rivales más duros, niebla en el mapa y +30% de oro. Se aplica al empezar una expedición.")
        choice("speed", "Velocidad de animación", {"Normal", "Rápida"}, "Rápida acorta las animaciones de combate.")
        toggle("hints", "Consejos en combate", "Muestra ayudas a la izquierda del tablero durante los duelos.")
        T.button(app, "o_tut", "Volver a ver el tutorial", PX + 32, y + 8, 300, 46, function()
            app.data.tutorialAgain = true
            app.data.seenBazaar = nil
            require("ui.guide").resetTips(app)     -- los consejos de «primera vez» de Jester vuelven a salir
            app:save()
            app:notify("El tutorial saldrá en tu próxima expedición.", T.gold)
        end, {size=16})
        if not app.mobile then
            T.button(app, "o_prac", "Tutorial básico (duelo)", PX + 352, y + 8, 300, 46, function()
                require("ui.practice").start(app, {back = "menu"})
            end, {size=16})
        end
        -- las actualizaciones se hacen desde el launcher (en el móvil, descargando el APK nuevo)
        if app.mobile then
            T.button(app, "o_upd", "Descargar la última versión", PX + 352, y + 8, 300, 46, function()
                love.system.openURL("https://github.com/luckicla/Vesperal/releases/latest/download/Vesperal-Android.apk")
            end, {size=16})
        else
            T.text("Las actualizaciones se instalan desde Vesperal Launcher.", PX + 352, y + 22, "ui", 14, T.muted, 300)
        end
        T.text("Versión instalada: v" .. (app.version or "?"), PX + 672, y + 22, "ui", 14, T.muted, 200)
        y = y + ROW
    elseif S.tab == "profile" then
        -- retrato: si no has elegido ninguna imagen, el hueco queda vacío esperando la tuya
        local has = V.hasProfile()
        local res = o.portraitRes or 48
        if has then
            V.playerPortrait(PX + 104, y + 86, 46, nil, 1, res)
        else
            -- sin imagen: el marco con tu estilo y un «?» dentro
            local st = V.profileStyle
            local col = (V.FRAME_COLORS[st.color or 1] or V.FRAME_COLORS[1])[2]
            local tops = {Ojo="eye", Punto="dot", Corona="crown", Nada="none"}
            if st.shape == "Redondo" then V.roundPortrait(PX + 104, y + 86, 46, col, nil, nil, 1, tops[st.top] or "eye")
            else V.squarePortrait(PX + 104, y + 86, 46, col, nil, nil, 1, res, tops[st.top] or "eye") end
            T.text("?", PX + 44, y + 62, "display", 40, T.faint, 120, "center")
        end
        -- secreto: 10 toques en la gema de abajo del marco activan el modo depuración (oro infinito)
        local gx, gy = PX + 104, y + 86 + 46 + 16
        T.hit(app, gx - 16, gy - 12, 32, 24, function()
            S.secret = (S.secret or 0) + 1
            app:play("tap", 1 + S.secret * .05)
            if S.secret >= 10 then
                S.secret = 0
                app.data.debug = not app.data.debug
                -- con sesión online el oro es del servidor: no se guarda ni se restaura el local (se rellena allí:
                -- online/debug_gold.lua, para cualquier cuenta desde la 0031)
                local online = app.online and app.online.loggedIn and app.online.loggedIn()
                if app.data.debug then app.data.oroAntes = app.data.oro end
                if not app.data.debug and app.data.oroAntes then
                    if not online then app.data.oro = app.data.oroAntes end
                    app.data.oroAntes = nil
                end
                app:save(); app:play("rare")
                app:notify(app.data.debug and "Modo depuración: oro infinito." or "Modo depuración desactivado.", T.gold)
                if online and app.data.debug then
                    pcall(function() require("online.debug_gold").refill(app, "toggle") end)
                end
            end
        end)
        local tx = PX + 220
        T.text(has and "Tu imagen de perfil" or "Sin imagen de perfil", tx, y + 8, "display", 22, T.paper, PW - 260)
        T.text("Elige una imagen PNG o JPG de tu ordenador (o arrástrala a la ventana). Se convertirá en tu retrato en pixel art.",
            tx, y + 40, "body", 16, T.muted, PW - 260)
        T.button(app, "o_pf_pick", "Elegir imagen", tx, y + 96, 200, 42, function() app:pickProfileImage() end, {style="gold", size=15})
        if has then
            T.button(app, "o_pf_rm", "Quitar imagen", tx + 212, y + 96, 200, 42, function() app:clearProfileImage() end, {size=15})
        end
        y = y + 156
        local labels = {"Fino", "Medio", "Grueso"}
        local values = {64, 48, 32}
        label("Detalle del pixelado", "Cuántos píxeles tiene tu retrato. Grueso se parece más a los sprites del juego.")
        local bw = math.floor((PX + PW - 32 - CX - 16) / 3)
        for i, l in ipairs(labels) do
            local sel = res == values[i]
            T.choice(app, "o_pf_r" .. i, l, CX + (i - 1) * (bw + 8), y + 7, bw, 40, function()
                o.portraitRes = values[i]; app:save()
            end, {selected = sel, size = 16})
        end
        y = y + ROW
        choice("pfShape", "Forma del marco", {"Cuadrado", "Redondo"}, "Cómo se ve tu retrato en todo el juego.")
        choice("pfTop", "Adorno de arriba", {"Ojo", "Punto", "Corona", "Nada"}, "Lo que lleva tu marco encima. El ojo mira hacia el ratón.")
        -- colores del marco: muestras en pixel art
        label("Color del marco", "El color del borde de tu retrato.")
        for i, c in ipairs(V.FRAME_COLORS) do
            local bx = CX + (i - 1) * 64
            local sel = (o.pfColor or 1) == i
            T.choice(app, "o_pf_c" .. i, "", bx, y + 7, 58, 40, function() o.pfColor = i; app:save(); app:play("tap") end,
                {selected = sel, content=function()
                    T.color({.85,.75,.55}); g.rectangle("fill", bx + 13, y + 15, 32, 20)
                    T.color({.04,.02,.05}); g.rectangle("fill", bx + 15, y + 17, 28, 16)
                    T.color(c[2]); g.rectangle("fill", bx + 17, y + 19, 24, 12)
                    T.color(T.mix(c[2], {1,1,1}, .35)); g.rectangle("fill", bx + 17, y + 19, 24, 3)
                end})
            if T.inside(bx, y + 7, 58, 40, app.mx, app.my) then hoverInfo = c[1] end
        end
        y = y + ROW
        if o.eyeFollow == nil then o.eyeFollow = true end
        if (o.pfTop or "Ojo") == "Ojo" then
            toggle("eyeFollow", "Ojo que te sigue", "El ojo dorado encima de tu retrato mira hacia donde tengas el ratón.")
        end
    elseif S.tab == "lang" then
        label("Idioma · Language", "El cambio es inmediato. · Changes apply instantly.")
        local langs = {{"en", "English"}, {"es", "Español"}}
        for i, l in ipairs(langs) do
            local sel = (o.language or "en") == l[1]
            local bx = CX + (i - 1) * 216
            T.choice(app, "olang_" .. l[1], "", bx, y + 7, 204, 40, function()
                o.language = l[1]; Lang.set(l[1]); app:save(); app:play("confirm")
            end, {selected = sel, content=function()
                -- el nombre de cada idioma se escribe en su propio idioma (sin traducir)
                local prev = Lang.lang; Lang.lang = "es"
                T.shadowText(l[2], bx, y + 17, "ui", 17, T.paper, 204, "center")
                Lang.lang = prev
            end})
        end
        y = y + ROW
    end
    -- descripción de la fila bajo el ratón
    if hoverInfo then
        -- debajo del panel, para no tapar ninguna fila
        T.rrect(PX, PY + PH + 8, PW, 56, 8, {0,0,0}, .45)
        T.text(hoverInfo, PX + 16, PY + PH + 16, "body", 15, T.muted, PW - 32)
    end
    if ov then return end
    -- botones de abajo
    T.button(app, "o_reset", "Restablecer", 56, 600, 236, 46, function()
        for k, v in pairs(DEFAULTS) do o[k] = v end
        app:applyWindow(); app:save(); app:notify("Opciones restablecidas.", T.gold)
end, {style="danger", size=16})
    if S.back == "combat" and app.data.run and app.data.run.fight then
        T.button(app, "o_back", "Volver al duelo", 56, 656, 236, 46, function() app:go("combat") end, {style="gold"})
    end
end

-- Abre los Ajustes como capa encima de la escena actual (partidas online): app.modal, sin cambiar de escena.
-- Escape, clic derecho o «Volver a la partida» la cierran y devuelven el modal que hubiera antes.
function S.openOverlay(app)
    if S.overlay then return end
    local prev = app.modal
    S.enter(app, {keep = true})
    S.overlay = {prev = prev}
    app.modal = {sticky = true, music = false, outside = function() S.closeOverlay(app) end, draw = function() S.draw(app) end}
end

function S.closeOverlay(app)
    local ov = S.overlay
    if not ov then return end
    S.overlay = nil
    S.drag = nil
    app.modal = ov.prev
    app:play("tap")
end

return S
