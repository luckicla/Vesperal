-- Selector de modos del menú de Vesperal Online (lo abre Jugar en scenes/menu.lua, vía online/mainmenu.lua).
-- No tapa la pantalla: se despliega en la propia columna de botones del menú, cayendo desde Jugar, mientras la
-- rejilla del menú se aparta. Dos vistas:
--   «modes»: arriba, destacadas, las PARTIDAS RÁPIDAS (entrar ya en cola: duelo rápido y clasificatoria, todo modo con
--            cola); debajo, un botón por modo (icono, nombre y jugadores; la descripción en la ayuda emergente) y «Volver».
--   «mode»:  el modo elegido arriba (en el sitio de Jugar) y sus entradas, con la partida rápida la primera: partida
--            rápida (ranked: buscar rival), crear sala (con el número de jugadores) y unirse con código. Torneos abre
--            directamente su escena.
-- Esc vuelve un paso atrás y un clic fuera de la columna lo pliega.
--   local MP = require("online.modepanel")
--   MP.reset(app) ; MP.toggle(app) ; MP.view() ; MP.layout(...) ; MP.draw(app) ; MP.drawHeader(...) ; MP.mousepressed/keypressed/textinput
require("online.i18n")
local utf8 = require("utf8")
local T = require("ui.theme")
local Api = require("online.api")
local Err = require("online.errors")
local Modes = require("online.modes")
local I = require("online.i18n")
local Z = require("ui.sello")

-- Botón con la piel NUEVA del menú (art/ui/intro/botones). Acepta las opciones de T.button: style "gold" = marco con un toque cálido,
-- "ghost" = botón pequeño; content/icon/size/disabled/pulse se pasan tal cual.
local WARM = {1, .86, .62}
local function ZB(app, id, label, x, y, w, h, fn, o)
    o = o or {}
    local kind = (o.style == "ghost" or w < 150) and "peq" or "normal"
    return Z.button(app, id, label, x, y, w, h, fn, {kind = kind, size = o.size, icon = o.icon, font = o.font, content = o.content,
        disabled = o.disabled, pulse = o.pulse, selected = o.selected, tint = o.style == "gold" and WARM or nil})
end
local g = love.graphics

local MP = {}

local st = {view = "main", prev = "main", tv = -9, mode = nil, code = "", focus = false, players = nil, busy = nil}
local geo = {x = 84, w = 556, y = 270, gy = 352, mob = false}
local DUR = .24

local function ease(t) t = math.max(0, math.min(1, t)); return 1 - (1 - t) ^ 3 end

local function setFocus(app, on)
    st.focus = on
    pcall(love.keyboard.setKeyRepeat, on)
    if app.mobile then pcall(love.keyboard.setTextInput, on) end
end

local function setView(app, v)
    if v == st.view then return end
    if st.focus then setFocus(app, false) end
    st.prev, st.view, st.tv = st.view, v, app.t
end

function MP.view() return st.view end

-- Al entrar en el menú: plegado y sin animación.
function MP.reset(app)
    if st.focus then setFocus(app, false) end
    st.view, st.prev, st.tv, st.busy, st.code = "main", "main", -9, nil, ""
end

function MP.toggle(app)
    if st.view == "main" then setView(app, "modes") else setView(app, "main") end
end

-- Geometría de la columna del menú (la pasa mainmenu.lua en cada fotograma).
function MP.layout(x, w, y, gy, mob)
    geo.x, geo.w, geo.y, geo.gy, geo.mob = x, w, y, gy, mob
    geo.cw = (w - (mob and 22 or 14)) / 2
    geo.gap = mob and 22 or 14
    geo.rowH, geo.btnH, geo.minorH = mob and 76 or 60, mob and 60 or 50, mob and 48 or 40
    geo.minorY = gy + 3 * geo.rowH + (mob and 10 or 8)
end

-- Cuánto se ha apartado la rejilla principal del menú (0 en su sitio, 1 fuera). Al abrir se aparta enseguida; al
-- plegar vuelve cuando el selector ya casi se ha desvanecido (nunca se ven las dos cosas mezcladas).
function MP.mainOut(app)
    if not app.data.options.motion then return st.view == "main" and 0 or 1 end
    if st.view ~= "main" then return st.prev == "main" and ease((app.t - st.tv) / (DUR * .6)) or 1 end
    return 1 - ease((app.t - st.tv - DUR * .45) / DUR)
end

local function playersText(d)
    local p = d.players or {min = d.min or 2, max = d.max or 2}
    if p.min == p.max then return I.f("%d jugadores", p.min) end
    return I.f("%d a %d jugadores", p.min, p.max)
end

-- Acciones -----------------------------------------------------------------------------------------------------------------
local function unwrap(data)
    if type(data) == "table" and data.room == nil and type(data[1]) == "table" then return data[1] end
    return data
end

local function createRoom(app)
    if st.busy then return end
    st.busy = "create"
    Api.room_create(st.mode, Modes.defaultRules(st.mode), 0, Modes.maxPlayers(st.mode, st.players), function(ok, data, err)
        st.busy = nil
        if not ok then app:notify(Err.text(err, "No se pudo crear la sala."), T.red); return end
        app:go("lobby", {state = unwrap(data), back = "menu"})
    end)
end

local function joinRoom(app)
    if st.busy then return end
    if #st.code ~= 6 then app:notify("El código tiene 6 letras.", T.red); return end
    st.busy = "join"
    setFocus(app, false)
    Api.room_join(st.code, function(ok, data, err)
        st.busy = nil
        if not ok then app:notify(Err.text(err, "No se pudo entrar en la sala."), T.red); return end
        app:go("lobby", {state = unwrap(data), back = "menu"})
    end)
end

-- Partida rápida y ranked: la pantalla de búsqueda de rival (cola, espera animada y entrada a la partida).
local function startQueue(app)
    local d = Modes.get(st.mode)
    if st.busy or not d or not d.queue then return end
    if d.queueScene and Modes.hasScene(d.queueScene) then
        setFocus(app, false)
        app:go(d.queueScene, {mode = d.queue, back = "menu"})
    end
end

local function pick(app, d)
    if not Modes.available(d) then return end
    -- torneos: su escena trae la lista, la creación, la inscripción y el cuadro
    if d.hub and Modes.hasScene(d.hub) then app:go(d.hub, {back = "menu"}); return end
    st.mode, st.code, st.busy = d.id, "", nil
    st.players = Modes.maxPlayers(d.id)
    setView(app, "mode")
end

-- Entrada ------------------------------------------------------------------------------------------------------------------------
function MP.textinput(app, text)
    if st.view ~= "mode" or not st.focus or st.busy then return false end
    local c = st.code
    for _, cp in utf8.codes(text) do
        local ch = utf8.char(cp):upper()
        if ch:match("^[A-Z]$") and #c < 6 then c = c .. ch end
    end
    st.code = c
    return true
end

function MP.keypressed(app, key)
    if st.view == "main" then return false end
    if key == "escape" then
        if st.focus then setFocus(app, false)
        elseif st.view == "mode" then setView(app, "modes")
        else setView(app, "main") end
        return true
    end
    if st.focus then
        if key == "backspace" then st.code = st.code:sub(1, #st.code - 1)
        elseif key == "return" or key == "kpenter" then joinRoom(app)
        elseif key == "v" and love.keyboard.isDown("lctrl", "rctrl", "lgui", "rgui") then
            local ok, clip = pcall(love.system.getClipboardText)
            if ok and clip then MP.textinput(app, (clip:gsub("[%s%-]+", ""))) end
        end
        return true
    end
    return true
end

-- Clic fuera de la columna: se pliega (y el clic no hace nada más).
function MP.mousepressed(app, x, y, b)
    if st.view == "main" then return false end
    if st.focus and geo.field and not T.inside(geo.field.x, geo.field.y, geo.field.w, geo.field.h, x, y) then setFocus(app, false) end
    local top, bottom = geo.y - 10, math.max(geo.minorY + geo.minorH, geo.modesBottom or 0) + 10
    if b == 1 and not st.busy and not T.inside(geo.x - 16, top, geo.w + 32, bottom - top, x, y) then
        setView(app, "main")
        return true
    end
    return false
end

-- Dibujo -----------------------------------------------------------------------------------------------------------------------------
-- Aparición escalonada: cada pieza cae desde el botón Jugar hasta su sitio.
local function drop(app, i, by)
    if st.fade then return by, st.fade end
    -- cada botón aparece en su sitio (un pequeño descenso de 14 px y fundido), escalonado: antes salían todos desde el
    -- botón «Jugar» y cruzaban por encima de los demás
    local k = app.data.options.motion and ease((app.t - st.tv - (i - 1) * .035) / DUR) or 1
    return by - (1 - k) * 14, k
end

local function tip(app, title, body, by)
    T.tooltip(app, title, body, {x = geo.x + geo.w + 18, y = by, w = 300})
end

-- Partidas rápidas: los modos con cola (entrada «quick»), en el orden del registro.
local function quickList()
    local out = {}
    for _, d in ipairs(Modes.list()) do
        local has = false
        for _, e in ipairs(d.entries or {}) do if e == "quick" then has = true end end
        if has and d.queue and d.quickTop ~= false then out[#out + 1] = d end
    end
    return out
end
MP.quickList = quickList

local function quickOk(d) return d.queueScene and Modes.hasScene(d.queueScene) end

local function startQuick(app, d)
    if st.busy or not quickOk(d) then return end
    setFocus(app, false)
    app:go(d.queueScene, {mode = d.queue, back = "menu"})
end

-- Mosaico de modos. Fila 1: Duelo rápido (grande, a la izquierda) con Clasificatoria y Duelo apilados a la derecha; fila 2: Ranked,
-- Cooperativo y Relevos; fila 3: Todos contra todos y Torneos; y «Volver» pequeño y centrado. Rápidas en rojo, salas en violeta.
-- Las pieles nunca se deforman: Z.button dibuja las caperuzas a escala uniforme (la de la altura elegida) y solo estira el centro liso;
-- cada baldosa usa la piel que le toca (grande / normal / pequeña) y la altura sale de unos pocos tamaños fijos.
local RED = Z.HUE.red           -- tono del recoloreado (ui/sello.lua: opts.recolor)
local VIOLET = Z.HUE.violet

-- Icono centrado sobre la etiqueta (y subtítulo opcional) dentro del hueco interior del botón.
local function tileContent(d, label, sub, isz, fsz)
    -- icono a la izquierda; a su derecha el nombre (y debajo la línea pequeña si la hay); todo centrado en el hueco liso
    return function(x, y, w, h, txt)
        if isz == 0 then
            -- sin icono (salas): solo el nombre, centrado
            local fs = fsz
            while fs > 12 and T.width(label, "ui", fs) > w - 4 do fs = fs - 1 end
            T.shadowText(label, x, y + h / 2 - 3 - fs * .62, "ui", fs, txt, w, "center")
            return
        end
        local ir = math.max(isz, 11)
        local fs = fsz
        local function gwOf(f) return ir * 2 + 10 + math.max(T.width(label, "ui", f), sub and T.width(sub, "ui", 13) or 0) end
        while fs > 12 and gwOf(fs) > w - 4 do fs = fs - 1 end
        local gw = gwOf(fs)
        local gx, cy = x + (w - gw) / 2, y + h / 2 - 3
        T.icon(d.icon or "question", gx + ir + 1, cy + 1, ir, {0, 0, 0}, .35)
        T.icon(d.icon or "question", gx + ir, cy, ir, txt)
        local tx = gx + ir * 2 + 10
        if sub then
            T.shadowText(label, tx, cy - fs * .95, "ui", fs, txt)
            T.text(sub, tx, cy + fs * .2, "ui", 13, txt, nil, nil, .8)
        else
            T.shadowText(label, tx, cy - fs * .62, "ui", fs, txt)
        end
    end
end

local function drawModes(app)
    local mob = geo.mob
    local gap = mob and 10 or 8
    local sm, md, vh = mob and 56 or 50, mob and 62 or 56, mob and 40 or 36
    local total = (2 * sm + gap) + gap + md + gap + md + gap + vh
    local avail = 636 - geo.gy   -- la barra de datos del menú empieza hacia y=645
    local f = total > avail and avail / total or 1      -- escala uniforme de las alturas si no cabe (la piel sigue proporcionada)
    sm, md, vh, gap = math.floor(sm * f), math.floor(md * f), math.floor(vh * f), math.floor(gap * f)
    local hero = 2 * sm + gap
    local qs = quickList()
    -- salas: todo menos el duelo (va primero, con su icono) y Ranked (solo tiene búsqueda: es el botón grande de arriba)
    local rooms, duel = {}, Modes.get("duel")
    for _, d in ipairs(Modes.list()) do if d ~= duel and d.id ~= "ranked" then rooms[#rooms + 1] = d end end
    if duel then table.insert(rooms, 1, duel) end
    local idx = 0
    local function slot(id, d, label, sub, kind, tint, isz, fsz, bx, by0, bw, bh, fn, ok, tipTitle, tipBody, pulse)
        idx = idx + 1
        local by, k = drop(app, idx, by0)
        local old = T.gAlpha
        T.gAlpha = old * k
        local over = Z.button(app, id, "", bx, by, bw, bh, fn, {kind = kind, recolor = tint, disabled = not ok, pulse = pulse,
            content = tileContent(d, label, sub, isz, fsz)})
        T.gAlpha = old
        if over or (not ok and T.inside(bx, by, bw, bh, app.mx, app.my) and not app.blockHover) then tip(app, tipTitle, tipBody, by) end
    end
    local function quickSlot(d, kind, bx, by0, bw, bh)
        local ok = quickOk(d)
        local label = d.quickLabel or d.label
        slot("mq_" .. d.id, d, label, d.quickSub or "Rival al instante", kind, RED, 14, 21,
            bx, by0, bw, bh, function() startQuick(app, d) end, ok, label, d.quickDesc or d.desc or "", ok)
    end
    local function roomSlot(d, bx, by0, bw, bh)
        local avail2 = Modes.available(d)
        local withIcon = d == duel          -- el duelo con su icono; el resto de salas solo con el nombre
        slot("mm_" .. d.id, d, d.label, nil, "normal", VIOLET, withIcon and 10 or 0, 16, bx, by0, bw, bh, function() pick(app, d) end, avail2,
            d.label, avail2 and d.desc or "No se ha podido cargar este modo.")
    end
    -- fila 1: los dos grandes, Duelo rápido y Ranked, centrados
    local y1 = geo.y and geo.gy or geo.gy
    local nq = math.min(2, #qs)
    if nq > 0 then
        local hw = math.floor((geo.w - gap * (nq - 1)) / nq)
        for i = 1, nq do quickSlot(qs[i], "grande", geo.x + (i - 1) * (hw + gap), y1, hw, hero) end
    end
    -- filas 2 y 3: las salas, 3 y 2 iguales
    local y2 = y1 + hero + gap
    local function row(first, n, y, h)
        local cnt = math.min(n, #rooms - first + 1)
        if cnt <= 0 then return end
        local w = math.floor((geo.w - gap * (cnt - 1)) / cnt)
        for i = 1, cnt do roomSlot(rooms[first + i - 1], geo.x + (i - 1) * (w + gap), y, w, h) end
    end
    row(1, 3, y2, md)
    local y3 = y2 + md + gap
    local nrest = #rooms - 3
    row(4, math.max(2, math.min(3, nrest)), y3, md)
    local backY = y3 + md + gap + 2
    geo.modesBottom = backY + vh
    local by, k = drop(app, idx + 1, backY)
    local old = T.gAlpha
    T.gAlpha = old * k
    local bw = math.floor(geo.w * .34)
    Z.button(app, "mm_back", "Volver", geo.x + (geo.w - bw) / 2, by, bw, vh, function() setView(app, "main") end, {kind = "peq", size = 17})
    T.gAlpha = old
end

-- Selector de jugadores (la mitad derecha de la fila «Crear sala»).
local function stepper(app, d, x, y, w, h)
    local p = d.players or {min = 2, max = 2, default = 2}
    local step = p.step or 1
    local face = h - 5
    T.rrect(x, y, w, face, 9, {.05,.04,.08}, .85)
    T.rrect(x + .5, y + .5, w - 1, face - 1, 9, T.line, 1, "line")
    if p.max <= p.min then
        T.text(playersText(d), x, y + face / 2 - 10, "ui", 16, T.paper, w, "center")
        return
    end
    local bs = face - 10
    ZB(app, "mp_pl_m", "<", x + 5, y + 5, bs, bs + 2, function() st.players = math.max(p.min, st.players - step) end,
        {style = "ghost", size = 18, font = "bold", disabled = st.players <= p.min})
    ZB(app, "mp_pl_p", ">", x + w - 5 - bs, y + 5, bs, bs + 2, function() st.players = math.min(p.max, st.players + step) end,
        {style = "ghost", size = 18, font = "bold", disabled = st.players >= p.max})
    local tx, tw = x + bs + 10, w - 2 * bs - 20
    T.text(tostring(st.players), tx, y + 3, "bold", 20, T.gold, tw, "center")
    local sub = p.perTeam and I.f("%d por equipo", math.floor(st.players / 2)) or "jugadores"
    T.text(sub, tx, y + 26, "ui", 12, T.muted, tw, "center")
end

local function codeField(app, x, y, w, h)
    local face = h - 5
    geo.field = {x = x, y = y, w = w, h = face}
    local over = T.inside(x, y, w, face, app.mx, app.my) and not app.blockHover
    st.fa = (st.fa or 0) + (((st.focus and 1) or (over and .5 or 0)) - (st.fa or 0)) * math.min(1, app.dt * 14)
    T.rrect(x, y, w, face, 9, {.05,.04,.08}, .95)
    T.rrect(x + .5, y + .5, w - 1, face - 1, 9, T.mix(T.line, T.gold, st.fa), 1, "line")
    if st.code == "" and not st.focus then
        T.text("Código de 6 letras", x, y + face / 2 - 10, "ui", 16, T.faint, w, "center")
    else
        local nt = T.noOutline; T.noOutline = true
        local onw = T.noWave; T.noWave = true
        T.spaced(st.code, x + 8, y + face / 2 - 13, "display", 22, T.paper, w - 16, "center", .3)
        T.noWave = onw
        T.noOutline = nt
        if st.focus and (not app.data.options.motion or math.floor(app.t * 2) % 2 == 0) then
            local tw = st.code == "" and 0 or (T.width(st.code, "display", 22) + .3 * 22 * (#st.code - 1))
            T.color(T.gold); g.rectangle("fill", x + w / 2 + tw / 2 + 4, y + face / 2 - 13, 2, 26)
        end
    end
    T.hit(app, x, y, w, face, function() if not st.busy then setFocus(app, true) end end)
end

local function drawMode(app)
    local d = Modes.get(st.mode)
    if not d then return end
    geo.field = nil
    local cw, h = geo.cw, geo.btnH
    local x2 = geo.x + cw + geo.gap
    local row = 0
    local only = #(d.entries or {}) == 1
    -- la partida rápida, si la hay, la primera (arriba y destacada); luego crear sala y unirse
    local entries = {}
    for _, e in ipairs(d.entries or {}) do if e == "quick" then entries[#entries + 1] = e end end
    for _, e in ipairs(d.entries or {}) do if e ~= "quick" then entries[#entries + 1] = e end end
    for _, e in ipairs(entries) do
        row = row + 1
        local by, k = drop(app, row, geo.gy + (row - 1) * geo.rowH)
        local old = T.gAlpha
        T.gAlpha = old * k
        if e == "create" then
            local hasQuick = entries[1] == "quick"
            ZB(app, "mp_create", st.busy == "create" and I.tr("Creando la sala") .. "..." or "Crear sala", geo.x, by, cw, h,
                function() createRoom(app) end, {style = hasQuick and "normal" or "gold", size = 20, icon = "deck", disabled = st.busy ~= nil})
            stepper(app, d, x2, by, cw, h)
        elseif e == "join" then
            codeField(app, geo.x, by, cw, h)
            ZB(app, "mp_join", st.busy == "join" and I.tr("Entrando en la sala") .. "..." or "Unirse", x2, by, cw, h,
                function() joinRoom(app) end, {size = 20, icon = "amigos", disabled = st.busy ~= nil or #st.code ~= 6})
        elseif e == "quick" then
            local ranked = d.queue == "ranked"
            local group = d.quickTop == false
            local ok = d.queueScene and Modes.hasScene(d.queueScene)
            local over = ZB(app, "mp_queue", ranked and "Buscar rival" or (group and "Partida rápida" or "Partida rápida"), geo.x, by, geo.w, h,
                function() startQueue(app) end, {style = "gold", size = 20, icon = d.icon or "swords", disabled = st.busy ~= nil or not ok,
                pulse = ok and st.busy == nil})
            if over then
                tip(app, ranked and "Buscar rival" or "Partida rápida",
                    ranked and "Rival de tu nivel. Puntuación Elo, sin apuesta."
                    or (group and d.quickDesc) or "Te emparejamos con otro jugador al instante.", by)
            end
        end
        T.gAlpha = old
    end
    local by, k = drop(app, row + 1, geo.minorY)
    local old = T.gAlpha
    T.gAlpha = old * k
    ZB(app, "mp_back", "Volver", geo.x, by, geo.w, geo.minorH, function() setView(app, "modes") end,
        {style = "ghost", size = 17, disabled = st.busy ~= nil})
    T.gAlpha = old
end

-- Cabecera del modo elegido, en el sitio del botón Jugar.
function MP.drawHeader(app, x, y, w, h)
    local d = Modes.get(st.mode)
    if not d then return end
    local k = app.data.options.motion and ease((app.t - st.tv) / DUR) or 1
    local old = T.gAlpha
    T.gAlpha = old * (.4 + .6 * k)
    local face = h - 5
    T.panel(x, y, w, face, {gold = true, r = 10})
    T.icon(d.icon or "question", x + 40, y + face / 2, 19, T.gold)
    local pt = playersText(d)
    local pw = T.width(pt, "ui", 16)
    T.text(d.label, x + 72, y + face / 2 - 18, "display", 28, T.gold, w - 72 - pw - 40)
    T.text(pt, x + w - 24 - pw, y + face / 2 - 10, "ui", 16, T.muted, pw + 4)
    T.gAlpha = old
    if T.inside(x, y, w, face, app.mx, app.my) and not app.blockHover and not app.modal then tip(app, d.label, d.desc or "", y) end
end

-- Lo que se ve del selector: la vista actual cayendo desde Jugar, o la anterior desvaneciéndose al plegarse.
function MP.draw(app)
    if st.view == "modes" then drawModes(app)
    elseif st.view == "mode" then drawMode(app)
    elseif st.prev ~= "main" and app.data.options.motion and app.t - st.tv < DUR * .5 then
        local n0, block = #app.hits, app.blockHover
        app.blockHover = true
        st.fade = 1 - ease((app.t - st.tv) / (DUR * .5))
        local ok, err = pcall(st.prev == "mode" and drawMode or drawModes, app)
        st.fade = nil
        app.blockHover = block
        for i = #app.hits, n0 + 1, -1 do app.hits[i] = nil end
        if not ok then error(err, 0) end
    end
end

return MP
