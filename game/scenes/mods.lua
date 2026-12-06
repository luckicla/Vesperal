-- Pantalla Mods: lista de mods a la izquierda (interruptor, errores) y, a la derecha, la ficha del
-- mod elegido: banner, descripción, etiquetas, capturas, qué añade y qué no, requisitos y avisos.
-- Los cambios de activación se aplican al momento (recarga segura en mods.lua).
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local V = require("ui.cardview")
local C = require("data.cards")
local Mods = require("mods")
local Lang = require("idioma")
local g = love.graphics
local S = {}
local L = Lang.tr

local LX, LY, LW, LH = 40, 108, 388, 540      -- panel izquierdo (lista)
local RX, RY, RW, RH = 444, 108, 796, 540     -- panel derecho (ficha)
local LIST = {x=52, y=120, w=364, h=346}
local PAGE = {x=458, y=120, w=752, h=448}
local ROW_H, ROW_IN = 80, 72
local BANNER_W, BANNER_H = 432, 243           -- 16:9
local CARD_W = 84
local TYPE_NAMES = C.typeNames or {}

local function clamp(v, a, b) return math.max(a, math.min(b, v)) end
local function newScroll() return {pos=0, target=0, max=0} end

function S.enter(app, args)
    S.back = args and args.back
    S.scrL, S.scrP = newScroll(), newScroll()
    S.drag = nil
    S.shot = {}
    S.sw = {}
    S.cache = nil
    S.lastSel = nil
    S.hoverCard = nil
end

-- Estado visible de un mod: error, activo, desactivado o pendiente de aplicar.
local function stateOf(app, e)
    if e.status == "error" then return "error" end
    local on = Mods.isOn(app.data, e)
    local loaded = Mods.active[e.id] == true
    if on and loaded then return "on" end
    if on then return "pending_on" end
    if loaded then return "pending_off" end
    return "off"
end

local STATE_TEXT = {
    error = {"Error", T.red},
    on = {"Activo", T.green},
    off = {"Desactivado", T.muted},
    pending_on = {"Se activará al volver al menú", T.gold},
    pending_off = {"Se desactivará al volver al menú", T.gold},
}

local function selected()
    for _, e in ipairs(Mods.list) do if e.file == S.selFile then return e end end
    S.selFile = Mods.list[1] and Mods.list[1].file or nil
    return Mods.list[1]
end

-- Sale de la pantalla (vuelve al menú o a Opciones) aplicando lo pendiente.
local function leave(app)
    if Mods.dirty then
        local ok = pcall(Mods.reload, app)
        if not ok then app:notify("No se pudieron recargar los mods.", T.red) end
        app:save()
    end
    app:go(S.back or "menu")
end

-- Activa o desactiva un mod y recarga al momento (así se ven sus cartas en la ficha).
local function setOn(app, e, on)
    Mods.setEnabled(app.data, e, on)
    local ok = pcall(Mods.reload, app)
    if not ok then app:notify("No se pudieron recargar los mods.", T.red) end
    app:save()
    app:play(on and "confirm" or "tap")
    app:notify(on and "Mod activado." or "Mod desactivado.", on and T.green or T.muted)
end

-- Ventana de confirmación para quitar un mod.
local function confirmRemove(app, e)
    app.modal = {
        outside = function() app.modal = nil end,
        draw = function()
            T.fill({.02,.01,.03}, .75)
            local w = 480
            local body = "Se borrará de la carpeta de mods. Tus cartas y tu partida no se tocan."
            local nb, lb = T.lines(body, "body", 17, w - 60)
            local h = 30 + 40 + 30 + 14 + nb * lb + 30 + 48 + 26
            local x0, y0 = T.W / 2 - w / 2, math.floor(T.H / 2 - h / 2)
            T.panel(x0, y0, w, h, {gold=true})
            T.text("¿Quitar este mod?", x0, y0 + 26, "display", 28, T.gold, w, "center")
            T.text(e.name or e.file, x0 + 30, y0 + 74, "bold", 18, T.paper, w - 60, "center")
            T.text(body, x0 + 30, y0 + 110, "body", 17, T.paper, w - 60, "center")
            local by = y0 + 110 + nb * lb + 30
            T.button(app, "md_no", "Cancelar", T.W / 2 - 210, by, 200, 48, function() app.modal = nil end, {style="ghost", size=16})
            T.button(app, "md_yes", "Quitar", T.W / 2 + 10, by, 200, 48, function()
                app.modal = nil
                Mods.remove(e)
                pcall(Mods.reload, app)
                S.selFile = nil
                app:save()
                app:notify("Mod quitado.", T.gold)
            end, {style="danger", size=16})
        end,
    }
end

-- Captura a pantalla completa, con flechas.
local function openZoom(app, e, i)
    local shots = e.shots or {}
    if #shots == 0 then return end
    local idx = clamp(i, 1, #shots)
    local function step(d) idx = (idx - 1 + d) % #shots + 1; S.shot[e.file] = idx end
    app.modal = {
        outside = function() app.modal = nil end,
        wheel = function(_, dy) step(dy > 0 and -1 or 1) end,
        draw = function()
            T.fill({.01,.005,.02}, .93)
            local img = T.image(shots[idx])
            local maxW, maxH = 1160, 590
            if img then
                local iw, ih = img:getDimensions()
                local sc = math.min(maxW / iw, maxH / ih)
                local w, h = iw * sc, ih * sc
                local x, y = (T.W - w) / 2, 60 + (maxH - h) / 2
                T.rrect(x - 6, y - 6, w + 12, h + 12, 4, {.03,.02,.05})
                T.rrect(x - 3, y - 3, w + 6, h + 6, 3, T.goldDk)
                T.color({1,1,1}); g.draw(img, x, y, 0, sc, sc)
            else
                T.text("No se pudo leer la imagen.", 0, 340, "ui", 20, T.muted, T.W, "center")
            end
            T.text((e.name or "") .. "  ·  " .. idx .. " / " .. #shots, 0, 20, "display", 24, T.gold, T.W, "center")
            if #shots > 1 then
                T.button(app, "mz_prev", "<", 24, 330, 56, 64, function() step(-1) end, {style="ghost", size=28})
                T.button(app, "mz_next", ">", T.W - 80, 330, 56, 64, function() step(1) end, {style="ghost", size=28})
            end
            T.button(app, "mz_close", "Cerrar", T.W / 2 - 80, 660, 160, 44, function() app.modal = nil end, {style="ghost", size=17})
        end,
    }
end

-- Carta de la ficha en grande, con las ayudas de sus palabras clave (también para pantallas táctiles).
local function openCard(app, id)
    if not C.byId[id] then return end
    app.modal = {
        outside = function() app.modal = nil end,
        draw = function()
            T.fill({.01,.005,.02}, .88)
            local w = 330
            local cx = T.W / 2 - 230
            V.card(id, false, cx, 330, w, {glow=C.suits[C.byId[id].suit].color, glowPulse=.6})
            V.keywordHelp(id, cx + w / 2 + 40, 130, 400, nil, 640)
            T.button(app, "mc_close", "Cerrar", T.W / 2 - 80, 660, 160, 44, function() app.modal = nil end, {style="ghost", size=17})
        end,
    }
end

-- ============================================================================
-- Piezas de dibujo ----------------------------------------------------------
-- ============================================================================
local function chip(x, y, text, col, size)
    size = size or 13
    text = L(text)
    local w = T.width(text, "ui", size) + 16
    T.rrect(x, y, w, size + 9, 7, T.mix(col, {0,0,0}, .72), .95)
    T.rrect(x + .5, y + .5, w - 1, size + 8, 7, col, .6, "line")
    T.text(text, x + 8, y + 3, "ui", size, col)
    return w
end

-- Varias etiquetas en línea que saltan de renglón. Devuelve la y de debajo.
local function chipFlow(x, y, w, items, size)
    size = size or 13
    local cx = x
    for _, it in ipairs(items) do
        local tw = T.width(L(it[1]), "ui", size) + 16
        if cx > x and cx + tw > x + w then cx = x; y = y + size + 15 end
        cx = cx + chip(cx, y, it[1], it[2], size) + 6
    end
    return y + size + 15
end

local function modColor(e)
    local s = e.id or e.file or "mod"
    local h = 0
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 997 end
    return C.suits[h % 4 + 1].color
end

local function frameBox(x, y, w, h, hot)
    T.rrect(x - 3, y - 3, w + 6, h + 6, 3, {.03,.02,.05})
    T.rrect(x - 1, y - 1, w + 2, h + 2, 2, hot and T.gold or T.goldDk)
    T.rrect(x, y, w, h, 0, {.04,.03,.06})
end

local function sectionTitle(app, text, x, y, w)
    T.text(text, x, y, "display", 22, T.gold, w)
    T.divider(x, y + 32, w, T.goldDk, .7)
    return y + 44
end

local function bullet(x, y, w, text, col, size)
    size = size or 14
    T.color(col, .9); g.rectangle("fill", x, y + 6, 5, 5)
    T.text(text, x + 14, y, "ui", size, col, w - 14)
    local n, lh = T.lines(text, "ui", size, w - 14)
    return y + n * lh + 4
end

-- Interruptor pixelado (anim = 0..1).
local function drawSwitch(x, y, a, disabled)
    local w, h = 52, 26
    T.rrect(x - 2, y - 2, w + 4, h + 4, 14, {.03,.02,.05})
    T.rrect(x, y, w, h, 13, disabled and {.14,.12,.17} or T.mix({.17,.12,.24}, {.20,.62,.34}, a))
    T.vgrad(x + 3, y + 2, w - 6, h * .5, {1,1,1}, .12)
    local kx = x + 13 + (w - 26) * a
    T.color({0,0,0}, .4); g.circle("fill", kx + 1, y + h / 2 + 2, 10, 16)
    T.color(disabled and {.45,.42,.5} or T.mix({.8,.76,.84}, {1,.96,.88}, a)); g.circle("fill", kx, y + h / 2, 10, 16)
    T.color({1,1,1}, .35); g.circle("fill", kx - 3, y + h / 2 - 3, 3, 8)
end

-- Barra de desplazamiento fina a la derecha de una zona.
local function scrollBar(sc, x, y, h)
    if sc.max <= 0 then return end
    T.rrect(x, y, 6, h, 3, {0,0,0}, .35)
    local th = math.max(28, h * h / (h + sc.max))
    local ty = y + (h - th) * (sc.pos / sc.max)
    T.rrect(x, ty, 6, th, 3, T.goldDk, .95)
end

-- Recorta las zonas clicables que se añadieron desde `from` a la región visible (o las quita).
local function clipHits(app, from, reg)
    for i = #app.hits, from + 1, -1 do
        local h = app.hits[i]
        local y0, y1 = math.max(h.y, reg.y), math.min(h.y + h.h, reg.y + reg.h)
        local x0, x1 = math.max(h.x, reg.x), math.min(h.x + h.w, reg.x + reg.w)
        if y1 <= y0 or x1 <= x0 then table.remove(app.hits, i)
        else h.y, h.h, h.x, h.w = y0, y1 - y0, x0, x1 - x0 end
    end
end

local function regionHover(app, reg)
    return not app.modal and not app.blockHover and T.inside(reg.x, reg.y, reg.w, reg.h, app.mx, app.my)
end

-- ============================================================================
-- Lista de mods ------------------------------------------------------------
-- ============================================================================
local function drawRow(app, e, x, y, w, h, isSel, hover)
    local key = e.id or e.file
    local hot = hover and T.inside(x, y, w, h, app.mx, app.my)
    T.panel(x, y, w, h, {r=10, fill=isSel and {.18,.12,.20} or {.10,.07,.13}, border=isSel and T.gold or (hot and T.goldDk or T.line)})
    local err = e.status == "error"
    -- icono
    local ix, iy = x + 10, y + 10
    T.rrect(ix - 2, iy - 2, 56, 56, 6, {.02,.01,.03})
    T.rrect(ix, iy, 52, 52, 4, {.05,.04,.08})
    local img = e.icon and T.image(e.icon)
    if img then T.drawCover(img, ix, iy, 52, 52, err and .5 or 1)
    else T.icon("mods", ix + 26, iy + 26, 18, T.faint) end
    -- aviso de errores / avisos sobre el icono
    if err or #e.warnings > 0 then
        local col = err and T.red or T.gold
        local bx, by = ix + 46, iy + 46
        T.color({.03,.02,.05}); g.circle("fill", bx, by, 11, 16)
        T.color(col); g.circle("fill", bx, by, 9, 16)
        T.text("!", bx - 9, by - 9, "bold", 15, {.1,.04,.04}, 18, "center")
    end
    local tx, tw = x + 72, w - 72 - 70
    -- nombre (se encoge hasta caber)
    local name = e.name or e.file
    local size = 19
    while size > 13 and T.width(name, "display", size) > tw do size = size - 1 end
    T.text(name, tx, y + 8, "display", size, err and T.red or T.paper, tw)
    local meta = (e.author and e.author or "") .. ((e.author and e.version) and " · " or "") .. (e.version and ("v" .. e.version) or "")
    if meta ~= "" then T.text(meta, tx, y + 32, "ui", 13, T.muted, tw) end
    local st = STATE_TEXT[stateOf(app, e)]
    local line = L(st[1])
    if not err and #e.warnings > 0 then line = line .. " · " .. #e.warnings .. " " .. L(#e.warnings == 1 and "aviso" or "avisos") end
    T.text(line, tx, y + 50, "ui", 13, st[2], tw + 60)
    -- interruptor
    local on = Mods.isOn(app.data, e)
    S.sw[key] = (S.sw[key] or (on and 1 or 0))
    S.sw[key] = S.sw[key] + ((on and 1 or 0) - S.sw[key]) * math.min(1, app.dt * 14)
    if err then
        T.icon("x", x + w - 40, y + h / 2, 11, T.red)
    else
        drawSwitch(x + w - 66, y + h / 2 - 13, S.sw[key], false)
    end
    -- zonas: la fila selecciona; el interruptor activa o desactiva (va después, con prioridad)
    T.hit(app, x, y, w, h, function() S.selFile = e.file end)
    if not err then
        T.hit(app, x + w - 76, y + 8, 76, h - 16, function() S.selFile = e.file; setOn(app, e, not Mods.isOn(app.data, e)) end)
    end
end

local function drawList(app, sel)
    local list = Mods.list
    T.panel(LX, LY, LW, LH, {fill={.07,.05,.10}})
    local sc = S.scrL
    sc.max = math.max(0, #list * ROW_H - LIST.h + 4)
    local hover = regionHover(app, LIST)
    local h0 = #app.hits
    U.scissorVirtual(LIST.x - 3, LIST.y, LIST.w + 6, LIST.h)
    local rowW = LIST.w - (sc.max > 0 and 14 or 4)
    for i, e in ipairs(list) do
        local y = LIST.y + (i - 1) * ROW_H - sc.pos + 2
        if y + ROW_IN > LIST.y - 4 and y < LIST.y + LIST.h then drawRow(app, e, LIST.x + 2, y, rowW, ROW_IN, sel == e, hover) end
    end
    g.setScissor()
    clipHits(app, h0, LIST)
    scrollBar(sc, LIST.x + LIST.w - 8, LIST.y + 2, LIST.h - 4)
    if #list == 0 then
        T.text("No hay mods instalados.", LIST.x + 10, LIST.y + 120, "display", 22, T.muted, LIST.w - 20, "center")
    end
    -- instalar: zona para soltar archivos, carpeta y ejemplo
    local dy = 480
    local pulse = math.sin(app.t * 2.4) * .5 + .5
    T.rrect(LIST.x, dy, LIST.w, 58, 8, {.05,.035,.08}, .9)
    -- borde de rayas (pixel): invita a soltar un archivo
    T.color(T.gold, .35 + .25 * pulse)
    for k = 0, LIST.w - 8, 14 do
        g.rectangle("fill", LIST.x + 4 + k, dy + 1, 8, 2); g.rectangle("fill", LIST.x + 4 + k, dy + 55, 8, 2)
    end
    for k = 0, 50, 14 do
        g.rectangle("fill", LIST.x + 1, dy + 4 + k, 2, 8); g.rectangle("fill", LIST.x + LIST.w - 3, dy + 4 + k, 2, 8)
    end
    T.icon("mods", LIST.x + 30, dy + 29, 14, T.gold, .8)
    T.text(app.mobile and "Abre un archivo .vesmod con el juego" or "Suelta aquí un archivo .vesmod", LIST.x + 56, dy + 8, "ui", 15, T.paper, LIST.w - 66)
    T.text(app.mobile and "para instalarlo." or "(o un .zip, o una carpeta con mod.json)", LIST.x + 56, dy + 31, "ui", 12, T.muted, LIST.w - 66)
    T.hit(app, LIST.x, dy, LIST.w, 58, function()
        app:notify(app.mobile and "Abre un archivo .vesmod con el juego para instalarlo." or "Suelta un archivo .vesmod (o una carpeta) sobre la ventana para instalarlo.", T.gold)
    end)
    local by = 548
    local half = (LIST.w - 8) / 2
    if not app.mobile then
        T.button(app, "md_folder", "Carpeta de mods", LIST.x, by, half, 42, function()
            local ok = Mods.openFolder()
            if not ok then app:notify("No se pudo abrir la carpeta.", T.red) end
        end, {style="ghost", size=15, icon="book"})
    end
    local ex = app.mobile and LIST.x or (LIST.x + half + 8)
    T.button(app, "md_example", "Mod de ejemplo", ex, by, app.mobile and LIST.w or half, 42, function()
        local ok, msg = Mods.installExample()
        if ok then
            pcall(Mods.reload, app)
            S.selFile = msg
            app:save()
            app:play("confirm")
            app:notify("Mod de ejemplo instalado.", T.gold)
        else
            app:notify(msg, T.red)
        end
    end, {style=#list == 0 and "gold" or "ghost", size=15, icon="star", pulse=#list == 0})
    if not app.mobile then
        local dir = love.filesystem.getSaveDirectory() .. "/" .. Mods.DIR
        T.text(dir, LIST.x, 598, "ui", 11, T.faint, LIST.w)
    end
end

-- ============================================================================
-- Ficha del mod ------------------------------------------------------------
-- ============================================================================
local function drawBanner(app, e, x, y, w, h)
    frameBox(x, y, w, h)
    local img = e.banner and T.image(e.banner)
    if img then
        T.drawCover(img, x, y, w, h)
        T.vgrad(x, y + h - 60, w, 60, {0,0,0}, .55, true)
    else
        -- sin banner: fondo con el color del mod, su icono y estrellitas
        local col = modColor(e)
        T.rrect(x, y, w, h, 0, T.mix(col, {0,0,0}, .8))
        T.vgrad(x, y, w, h * .7, col, .32)
        T.glow(x + w / 2, y + h / 2, 150, col, .22 + .06 * math.sin(app.t * 2))
        for k = 1, 9 do
            local sx = x + ((k * 83) % (w - 40)) + 20
            local sy = y + ((k * 47) % (h - 40)) + 20
            T.star(sx, sy, 3 + (k % 3) * 2, T.paper, .15 + .25 * (math.sin(app.t * 1.5 + k) * .5 + .5))
        end
        local icon = e.icon and T.image(e.icon)
        if icon then
            T.rrect(x + w / 2 - 54, y + h / 2 - 54, 108, 108, 4, {0,0,0}, .5)
            T.drawCover(icon, x + w / 2 - 50, y + h / 2 - 50, 100, 100)
        else T.icon("mods", x + w / 2, y + h / 2, 56, T.paper, .5) end
    end
    local st = STATE_TEXT[stateOf(app, e)]
    chip(x + 8, y + 8, st[1], st[2], 13)
end

local function drawRequirementState(st)
    if st == "ok" then return "instalado y activo", T.green end
    if st == "off" then return "instalado, pero desactivado", T.gold end
    return "no instalado", T.red
end

local function packRows(app, items, x, y, w, loaded)
    for _, p in ipairs(items) do
        local rh = 68
        T.rrect(x, y, w, rh - 6, 8, {.05,.035,.08}, .8)
        local img = p.pack and Mods.packImage(p.pack, "front")
        local ih = 54
        if img then
            local iw0, ih0 = img:getDimensions()
            local sc = ih / ih0
            T.color({1,1,1}); g.draw(img, x + 10, y + 3, 0, sc, sc)
        else T.icon("bag", x + 28, y + 30, 16, T.faint) end
        T.text(p.name, x + 74, y + 6, "bold", 17, T.paper, w - 220)
        T.text(L("Precio") .. " " .. tostring(p.price) .. "  ·  " .. tostring(p.count) .. " " .. L("cartas"), x + 74, y + 32, "ui", 14, T.muted, w - 90)
        T.icon("coin", x + w - 26, y + 24, 9, T.gold)
        y = y + rh
    end
    return y
end

local function bossRows(app, items, x, y, w)
    for _, b in ipairs(items) do
        local rh = 78
        T.rrect(x, y, w, rh - 6, 8, {.05,.035,.08}, .8)
        local kind = b.kind == "boss" and "boss" or b.kind == "elite" and "elite" or nil
        local en = b.enemy
        if en then
            V.roundPortrait(x + 44, y + 38, 20, kind and {.80,.62,.20} or {.72,.26,.26}, en.portrait, en.art, 1, kind or "dot")
        else
            T.icon("skull", x + 44, y + 38, 18, T.faint)
        end
        T.text(b.name, x + 92, y + 6, "bold", 17, T.paper, w - 110)
        if b.title and b.title ~= "" then T.text(b.title, x + 92, y + 28, "ui", 13, T.muted, w - 110) end
        local kindName = b.kind == "boss" and "Guardián" or b.kind == "elite" and "Élite" or "Duelo"
        local parts = {L(kindName)}
        if b.hp then parts[#parts+1] = L("Vida") .. " " .. tostring(b.hp) end
        parts[#parts+1] = L("Acto") .. " " .. tostring(b.act or 1)
        if en and en.music then parts[#parts+1] = L("Música propia") end
        T.text(table.concat(parts, "  ·  "), x + 92, y + 48, "ui", 13, T.blue, w - 110)
        y = y + rh
    end
    return y
end

local function runRows(app, items, x, y, w)
    for _, r in ipairs(items) do
        local desc = r.description or ""
        local n, lh = 0, 0
        if desc ~= "" then n, lh = T.lines(desc, "body", 14, w - 28) end
        local rh = 54 + n * lh
        T.rrect(x, y, w, rh - 6, 8, {.05,.035,.08}, .8)
        T.text(r.name, x + 14, y + 6, "bold", 17, T.paper, w - 28)
        T.text(tostring(r.acts) .. " " .. L("actos") .. "  ·  " .. L("mazo de") .. " " .. tostring(r.deck) .. " " .. L("cartas") .. "  ·  " .. L("Vida") .. " " .. tostring(r.hp),
            x + 14, y + 28, "ui", 13, T.blue, w - 28)
        if desc ~= "" then T.text(desc, x + 14, y + 48, "body", 14, T.muted, w - 28) end
        y = y + rh
    end
    return y
end

-- Miniaturas de las cartas del mod (con su estilo). Al pasar el ratón se ven en grande; al pulsar, a pantalla completa.
local function cardGrid(app, items, x, y, w, hoverOk)
    local cw = CARD_W
    local ch = cw * V.CH / V.CW
    local cellW, cellH = cw + 14, ch + 34
    local cols = math.max(1, math.floor((w + 14) / cellW))
    for i, c in ipairs(items) do
        local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
        local cx, cy = x + col * cellW + cw / 2, y + row * cellH + ch / 2
        local vis = cy + ch / 2 > PAGE.y - 20 and cy - ch / 2 < PAGE.y + PAGE.h + 20
        if vis then
            local hot = hoverOk and T.inside(cx - cw / 2, cy - ch / 2, cw, ch, app.mx, app.my)
            if hot then S.hoverCard = c.id end
            V.card(c.id, false, cx, cy - (hot and 3 or 0), cw, {shadow=true, glow=hot and T.gold or nil, glowPulse=.5})
            T.text(c.name, cx - cw / 2 - 5, cy + ch / 2 + 6, "ui", 11, hot and T.gold or T.muted, cw + 10, "center")
            T.hit(app, cx - cw / 2, cy - ch / 2, cw, ch + 26, function() openCard(app, c.id) end)
        end
    end
    local rows = math.ceil(#items / cols)
    return y + rows * cellH
end

local function cardLines(app, items, x, y, w)
    local col2 = x + math.floor(w / 2)
    local half = math.floor(w / 2) - 10
    for i, c in ipairs(items) do
        local cx = (i % 2 == 1) and x or col2
        local suit = C.suits[c.suit]
        local desc = L(TYPE_NAMES[c.type] or "Carta") .. (suit and (" · " .. L(suit.name)) or "") .. (c.token and (" · " .. L("Ficha")) or "")
        T.suitIcon(c.suit or 4, cx + 8, y + 9, 7, suit and suit.color or T.faint)
        T.text(c.name, cx + 22, y, "ui", 14, T.paper, half - 22)
        T.text(desc, cx + 22, y + 17, "ui", 12, T.muted, half - 22)
        if i % 2 == 0 or i == #items then y = y + 40 end
    end
    return y
end

local function drawPage(app, e)
    local sc = S.scrP
    local key = e.file
    local loaded = Mods.active[e.id or ""] == true
    if not S.cache or S.cache.e ~= e or S.cache.loaded ~= loaded then
        local okC, contents = pcall(Mods.contents, e)
        local okR, req = pcall(Mods.requirements, e)
        S.cache = {e=e, loaded=loaded, contents=okC and contents or {cards={}, packs={}, bosses={}, runs={}}, req=okR and req or {mods={}, missing={}}}
    end
    local ct, req = S.cache.contents, S.cache.req
    local pos = sc.pos
    local PX, PW = PAGE.x, PAGE.w
    local top = PAGE.y - pos
    local hover = regionHover(app, PAGE)
    local h0 = #app.hits
    U.scissorVirtual(PAGE.x - 4, PAGE.y, PAGE.w + 8, PAGE.h)

    local bx = PX + 6
    local cw = PW - 22                       -- ancho útil
    local cy = 6
    -- 1. banner y datos
    drawBanner(app, e, bx, top + cy, BANNER_W, BANNER_H)
    local rx = bx + BANNER_W + 22
    local rw = PX + PW - 14 - rx
    local ry = top + cy
    local err = e.status == "error"
    local name = e.name or e.file
    T.text(name, rx, ry, "display", 28, err and T.red or T.gold, rw)
    local n, lh = T.lines(name, "display", 28, rw)
    ry = ry + n * lh + 4
    if e.author then T.text(L("Autor:") .. " " .. e.author, rx, ry, "ui", 15, T.paper, rw); ry = ry + 22 end
    if e.version then T.text(L("Versión") .. " " .. e.version, rx, ry, "ui", 15, T.muted, rw); ry = ry + 22 end
    ry = ry + 4
    if e.tags and #e.tags > 0 then
        local items = {}
        for _, t in ipairs(e.tags) do items[#items+1] = {t, T.violet} end
        ry = chipFlow(rx, ry, rw, items, 13) + 2
    end
    if e.website then
        local url = e.website
        T.text(url, rx, ry, "ui", 12, T.faint, rw)
        local nn, ll = T.lines(url, "ui", 12, rw)
        ry = ry + nn * ll + 4
        T.button(app, "md_web", "Abrir web", rx, ry, 130, 34, function()
            local ok = pcall(love.system.openURL, url)
            if not ok then app:notify("No se pudo abrir el enlace.", T.red) end
        end, {style="ghost", size=14, icon="eye"})
        ry = ry + 44
    end
    cy = cy + math.max(BANNER_H, ry - (top + cy)) + 18

    -- 2. descripción
    local desc = e.description or ""
    local dh
    if desc ~= "" then
        local dn, dl = T.lines(desc, "body", 16, cw - 28)
        dh = dn * dl + 22
        T.rrect(bx, top + cy, cw, dh, 10, {.05,.035,.08}, .85)
        T.rrect(bx + .5, top + cy + .5, cw - 1, dh - 1, 10, T.line, .5, "line")
        T.text(desc, bx + 14, top + cy + 11, "body", 16, T.paper, cw - 28)
    else
        dh = 36
        T.text("Este mod no trae descripción.", bx + 6, top + cy + 8, "ui", 15, T.faint, cw)
    end
    cy = cy + dh + 20

    -- 3. capturas
    local shots = e.shots or {}
    if #shots > 0 then
        local y = sectionTitle(app, L("Capturas") .. " (" .. #shots .. ")", bx, top + cy, cw)
        local idx = clamp(S.shot[key] or 1, 1, #shots)
        S.shot[key] = idx
        frameBox(bx, y, BANNER_W, BANNER_H, false)
        local img = T.image(shots[idx])
        if img then T.drawCover(img, bx, y, BANNER_W, BANNER_H)
        else T.text("No se pudo leer la imagen.", bx, y + 100, "ui", 15, T.muted, BANNER_W, "center") end
        T.vgrad(bx, y + BANNER_H - 40, BANNER_W, 40, {0,0,0}, .6, true)
        T.text(idx .. " / " .. #shots, bx + 12, y + BANNER_H - 28, "ui", 14, T.paper)
        T.text("Pulsa para ampliar", bx + BANNER_W - 160, y + BANNER_H - 28, "ui", 13, T.gold, 148, "right")
        T.hit(app, bx, y, BANNER_W, BANNER_H, function() openZoom(app, e, idx) end)
        if #shots > 1 then
            T.button(app, "md_shot_prev", "<", bx + 8, y + BANNER_H / 2 - 22, 40, 44, function() S.shot[key] = (idx - 2) % #shots + 1 end, {style="ghost", size=22})
            T.button(app, "md_shot_next", ">", bx + BANNER_W - 48, y + BANNER_H / 2 - 22, 40, 44, function() S.shot[key] = idx % #shots + 1 end, {style="ghost", size=22})
        end
        -- tiras con todas las capturas
        local tx0, tw, th = bx + BANNER_W + 22, 96, 54
        local cols = math.max(1, math.floor((rw + 8) / (tw + 8)))
        for i, p in ipairs(shots) do
            local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
            local x, yy = tx0 + col * (tw + 8), y + row * (th + 8)
            local sel = i == idx
            frameBox(x, yy, tw, th, sel)
            local im = T.image(p)
            if im then T.drawCover(im, x, yy, tw, th, sel and 1 or .6) end
            T.hit(app, x, yy, tw, th, function() S.shot[key] = i end)
        end
        cy = (y - top) + BANNER_H + 22
    end

    -- 4. qué añade
    local y = sectionTitle(app, "Qué añade", bx, top + cy, cw)
    local counts = {
        {"Cartas", #ct.cards, T.paper}, {"Sobres", #ct.packs, T.gold}, {"Jefes", #ct.bosses, T.red}, {"Expediciones", #ct.runs, T.blue},
    }
    local items, none = {}, {}
    for _, c in ipairs(counts) do
        if c[2] > 0 then items[#items+1] = {L(c[1]) .. " " .. c[2], c[3]} else none[#none+1] = L(c[1]) end
    end
    if #items == 0 then
        T.text(err and "No se pudo leer el contenido de este mod." or "Este mod no añade contenido jugable.", bx + 4, y, "ui", 15, T.muted, cw)
        y = y + 28
    else
        y = chipFlow(bx + 2, y, cw, items, 15) + 8
    end
    if #ct.cards > 0 then
        T.text(L("Cartas") .. " (" .. #ct.cards .. ")", bx + 2, y, "bold", 17, T.paper, cw)
        y = y + 28
        if ct.loaded then
            y = cardGrid(app, ct.cards, bx + 2, y, cw - 4, hover)
        else
            T.text("Activa el mod para ver sus cartas con su estilo.", bx + 2, y, "ui", 13, T.gold, cw)
            y = cardLines(app, ct.cards, bx + 2, y + 22, cw - 4)
        end
        y = y + 8
    end
    if #ct.packs > 0 then
        T.text(L("Sobres") .. " (" .. #ct.packs .. ")", bx + 2, y, "bold", 17, T.gold, cw)
        y = packRows(app, ct.packs, bx, y + 28, cw, ct.loaded) + 8
    end
    if #ct.bosses > 0 then
        T.text(L("Jefes y rivales") .. " (" .. #ct.bosses .. ")", bx + 2, y, "bold", 17, T.red, cw)
        y = bossRows(app, ct.bosses, bx, y + 28, cw) + 8
    end
    if #ct.runs > 0 then
        T.text(L("Expediciones") .. " (" .. #ct.runs .. ")", bx + 2, y, "bold", 17, T.blue, cw)
        y = runRows(app, ct.runs, bx, y + 28, cw) + 8
    end
    cy = (y - top) + 14

    -- 5. qué no añade y requisitos
    y = sectionTitle(app, "Qué no añade y requisitos", bx, top + cy, cw)
    if #none > 0 and #items > 0 then
        T.text(L("No añade:") .. " " .. table.concat(none, ", "), bx + 4, y, "ui", 15, T.muted, cw)
        y = y + 26
    end
    T.text("Requisitos", bx + 2, y, "bold", 16, T.paper, cw)
    y = y + 26
    if #req.mods == 0 and #req.missing == 0 then
        y = bullet(bx + 4, y, cw - 8, "No necesita ningún otro mod.", T.green, 14)
    end
    for _, r in ipairs(req.mods) do
        local txt, col = drawRequirementState(r.state)
        y = bullet(bx + 4, y, cw - 8, L("Necesita el mod") .. " «" .. (r.name or r.id) .. "»: " .. L(txt), col, 14)
    end
    for _, m in ipairs(req.missing) do
        local txt = L(m.what) .. " «" .. m.ref .. "» " .. L(m.why) .. (m.mod and (" «" .. m.mod .. "»") or "") .. "."
        y = bullet(bx + 4, y, cw - 8, txt, T.gold, 14)
    end
    y = y + 6
    T.text("Errores y avisos", bx + 2, y, "bold", 16, T.paper, cw)
    y = y + 26
    local any = false
    for _, msg in ipairs(e.errors) do y = bullet(bx + 4, y, cw - 8, msg, T.red, 14); any = true end
    for _, msg in ipairs(e.warnings) do y = bullet(bx + 4, y, cw - 8, msg, T.gold, 14); any = true end
    if not any then y = bullet(bx + 4, y, cw - 8, "Sin errores ni avisos.", T.green, 14) end
    cy = (y - top) + 10

    g.setScissor()
    clipHits(app, h0, PAGE)
    sc.max = math.max(0, cy - PAGE.h)
    scrollBar(sc, RX + RW - 14, PAGE.y + 2, PAGE.h - 4)
end

-- Sin ningún mod: primeros pasos.
local function drawOnboarding(app)
    local x, w = RX + 40, RW - 80
    T.text("Todavía no hay mods", x, RY + 36, "display", 34, T.gold, w, "center")
    T.text("Los mods añaden cartas, sobres, rivales y expediciones nuevas. Instalar uno es fácil:", x, RY + 86, "body", 17, T.paper, w, "center")
    local steps = {
        {"Suelta un archivo .vesmod sobre la ventana.", "También vale un .zip o una carpeta con su mod.json."},
        {"O copia el mod a la carpeta de mods.", app.mobile and "En el móvil, abre el archivo .vesmod con el juego." or "El botón «Carpeta de mods» la abre por ti."},
        {"O prueba el mod de ejemplo.", "Trae cartas con estilo propio, un sobre, un jefe y una expedición."},
    }
    for i, st in ipairs(steps) do
        local y = RY + 150 + (i - 1) * 100
        T.rrect(x, y, w, 84, 10, {.05,.035,.08}, .85)
        T.rrect(x + .5, y + .5, w - 1, 83, 10, T.line, .5, "line")
        T.color(T.gold, .9); g.circle("fill", x + 42, y + 42, 22, 24)
        T.text(tostring(i), x + 20, y + 24, "display", 28, {.1,.05,.02}, 44, "center")
        T.text(st[1], x + 84, y + 14, "bold", 19, T.paper, w - 110)
        T.text(st[2], x + 84, y + 44, "ui", 15, T.muted, w - 110)
    end
end

local function drawDetail(app, sel)
    T.panel(RX, RY, RW, RH, {fill={.07,.05,.10}, gold=true})
    if not sel then
        if #Mods.list == 0 then drawOnboarding(app)
        else T.text("Elige un mod de la lista.", RX, RY + 220, "ui", 18, T.muted, RW, "center") end
        return
    end
    drawPage(app, sel)
    -- barra de acciones
    T.color(T.goldDk, .5); g.rectangle("fill", RX + 20, 576, RW - 40, 1)
    local on = Mods.isOn(app.data, sel)
    local err = sel.status == "error"
    T.button(app, "md_toggle", on and "Desactivar" or "Activar", RX + 24, 588, 200, 48, (not err) and function()
        setOn(app, sel, not on)
    end or nil, {style=on and "ghost" or "gold", size=18, icon=on and "x" or "star"})
    T.button(app, "md_remove", "Quitar mod", RX + 240, 588, 170, 48, function() confirmRemove(app, sel) end,
        {style="danger", size=16})
    T.text(err and "Este mod tiene errores y no se puede activar." or "Los cambios se aplican al momento.", RX + 430, 596, "ui", 14,
        err and T.red or T.faint, RW - 460)
end

-- Ficha pequeña del cartel grande al pasar el ratón por una carta (se pinta encima de todo).
local function drawHoverCard(app)
    local id = S.hoverCard
    if not id or app.modal or not C.byId[id] then return end
    local w = 250
    local cx, cy = LX + LW / 2, 128 + w * 1.4 / 2
    T.rrect(cx - w / 2 - 14, cy - w * .7 - 14, w + 28, w * 1.4 + 28, 16, {.02,.01,.04}, .82)
    V.card(id, false, cx, cy, w, {glow=C.suits[C.byId[id].suit].color, glowPulse=.6})
    local ky = cy + w * .7 + 24
    if ky < 600 then V.keywordHelp(id, cx - w / 2, ky, w, nil, 640) end
end

function S.draw(app)
    B.draw(app, "menu", .3)
    if Mods.lastInstalled then S.selFile = Mods.lastInstalled; Mods.lastInstalled = nil end
    S.hoverCard = nil
    local sel = selected()
    local key = sel and sel.file
    if key ~= S.lastSel then S.lastSel = key; S.scrP.pos, S.scrP.target = 0, 0; S.cache = nil end
    -- arrastrar con el ratón o el dedo para desplazar la lista o la ficha
    local d = S.drag
    if d then
        if not love.mouse.isDown(1) then S.drag = nil
        else
            local dy = app.my - d.y0
            if math.abs(dy) > 10 then d.moved = true end
            if d.moved then d.sc.target = clamp(d.start - dy, 0, d.sc.max); d.sc.pos = d.sc.target end
        end
    end
    for _, sc in ipairs({S.scrL, S.scrP}) do
        sc.target = clamp(sc.target, 0, sc.max)
        if not (d and d.moved and d.sc == sc) then
            sc.pos = sc.pos + (sc.target - sc.pos) * math.min(1, app.dt * 14)
            if math.abs(sc.target - sc.pos) < .3 then sc.pos = sc.target end
        end
    end
    -- cabecera
    T.text("Mods", 56, 30, "display", 42, T.gold)
    T.text("Elige qué mods están activos, mira qué añaden y cómo se ven.", 58, 82, "ui", 16, T.muted, 900)
    local n, act = Mods.installedCount(), Mods.activeCount()
    if n > 0 then
        local label = act .. " / " .. n .. " " .. L("activos")
        T.text(label, 780, 50, "ui", 17, act > 0 and T.green or T.faint, 300, "right")
    end
    T.button(app, "hdr_back", "Volver", 1110, 38, 130, 42, function() leave(app) end, {style="ghost", size=17})
    if Mods.fatal then
        T.text("Error al cargar los mods: " .. Mods.fatal, 58, 98, "ui", 12, T.red, 1000)
    end
    drawList(app, sel)
    drawDetail(app, sel)
    drawHoverCard(app)
end

function S.wheelmoved(app, dx, dy)
    local sc = regionHover(app, LIST) and S.scrL or S.scrP
    sc.target = clamp(sc.target - dy * 70, 0, sc.max)
    return true
end

-- La pulsación sobre la lista o la ficha empieza un posible arrastre; si no se mueve, al soltar es un clic.
function S.mousepressed(app, x, y, b)
    if b ~= 1 then return false end
    if T.inside(LIST.x, LIST.y, LIST.w, LIST.h, x, y) then S.drag = {sc=S.scrL, y0=y, start=S.scrL.target, moved=false}; return true end
    if T.inside(PAGE.x, PAGE.y, PAGE.w, PAGE.h, x, y) then S.drag = {sc=S.scrP, y0=y, start=S.scrP.target, moved=false}; return true end
    return false
end

function S.mousereleased(app, x, y, b)
    if b ~= 1 then return end
    local d = S.drag
    S.drag = nil
    if d and not d.moved then app.clickHits(x, y) end
end

function S.keypressed(app, key)
    if key == "escape" then leave(app); return true end
    local sel = selected()
    if sel and sel.shots and #sel.shots > 1 then
        local i = S.shot[sel.file] or 1
        if key == "left" then S.shot[sel.file] = (i - 2) % #sel.shots + 1; return true end
        if key == "right" then S.shot[sel.file] = i % #sel.shots + 1; return true end
    end
    if key == "up" then S.scrP.target = clamp(S.scrP.target - 80, 0, S.scrP.max); return true end
    if key == "down" then S.scrP.target = clamp(S.scrP.target + 80, 0, S.scrP.max); return true end
end

return S
