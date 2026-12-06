-- Pantalla Mods: lista de mods instalados, activarlos o desactivarlos, ver errores e instalar.
-- Los cambios de activación se aplican al volver al menú (recarga segura en mods.lua).
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local Mods = require("mods")
local g = love.graphics
local S = {}

local ROW_H, ROWS = 80, 6

function S.enter(app)
    S.scroll = 0
end

function S.wheelmoved(app, dx, dy)
    S.scroll = (S.scroll or 0) - dy
    return true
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

function S.draw(app)
    B.draw(app, "menu", .3)
    U.header(app, "Mods", "Cartas, sobres, rivales y expediciones nuevas. Los cambios se aplican al volver al menú.")
    local list = Mods.list
    local px, py, pw, ph = 56, 130, 560, 500
    T.panel(px, py, pw, ph, {fill={.07,.05,.10}})
    if Mods.fatal then
        T.text("Error al cargar los mods: " .. Mods.fatal, px + 20, py + 12, "ui", 14, T.red, pw - 40)
    end
    if #list == 0 then
        T.text("No hay mods instalados.", px + 20, py + 150, "display", 26, T.paper, pw - 40, "center")
        T.text("Suelta un archivo .vesmod sobre la ventana, instala el mod de ejemplo o copia el mod a la carpeta de mods.",
            px + 40, py + 200, "body", 17, T.muted, pw - 80, "center")
    end
    -- lista con desplazamiento
    S.scroll = math.max(0, math.min(math.floor(S.scroll or 0), math.max(0, #list - ROWS)))
    local over = #list > ROWS
    local rw = over and pw - 56 or pw - 24
    local sel = selected()
    for i = 1, math.min(ROWS, #list - S.scroll) do
        local e = list[i + S.scroll]
        local x, y = px + 12, py + 12 + (i - 1) * ROW_H
        local isSel = sel == e
        local hot = T.inside(x, y, rw, ROW_H - 8, app.mx, app.my)
        T.panel(x, y, rw, ROW_H - 8, {r=10, fill=isSel and {.18,.12,.20} or {.10,.07,.13}, border=isSel and T.gold or (hot and T.goldDk or T.line)})
        local img = e.icon and T.image(e.icon)
        T.rrect(x + 8, y + 8, 56, 56, 6, {.04,.03,.06})
        if img then T.drawCover(img, x + 8, y + 8, 56, 56)
        else T.icon("deck", x + 36, y + 36, 20, T.faint) end
        T.text(e.name or e.file, x + 76, y + 8, "display", 20, e.status == "error" and T.red or T.paper, rw - 90)
        local meta = (e.version and ("v" .. e.version) or "") .. ((e.version and e.author) and " · " or "") .. (e.author or "")
        local st = STATE_TEXT[stateOf(app, e)]
        T.text(st[1], x + 76, y + 34, "ui", 14, st[2], rw - 90)
        if meta ~= "" then T.text(meta, x + 76, y + 50, "ui", 13, T.muted, rw - 90) end
        T.hit(app, x, y, rw, ROW_H - 8, function() S.selFile = e.file end)
    end
    if over then
        T.button(app, "md_up", "^", px + pw - 40, py + 12, 28, 44, function() S.scroll = S.scroll - 1 end, {style="ghost", size=16, disabled=S.scroll <= 0})
        T.button(app, "md_dn", "v", px + pw - 40, py + ph - 56, 28, 44, function() S.scroll = S.scroll + 1 end,
            {style="ghost", size=16, disabled=S.scroll >= #list - ROWS})
    end

    -- detalle del mod elegido
    local dx, dw = 640, 600
    T.panel(dx, py, dw, ph, {fill={.07,.05,.10}, gold=true})
    if sel then
        local st = STATE_TEXT[stateOf(app, sel)]
        T.text(sel.name or sel.file, dx + 26, py + 16, "display", 30, sel.status == "error" and T.red or T.gold, dw - 52)
        local meta = (sel.version and ("Versión " .. sel.version) or "") .. ((sel.version and sel.author) and " · " or "") .. (sel.author and ("Autor: " .. sel.author) or "")
        local y = py + 60
        if meta ~= "" then T.text(meta, dx + 28, y, "ui", 15, T.muted, dw - 56); y = y + 22 end
        T.text(st[1], dx + 28, y, "ui", 15, st[2], dw - 56)
        y = y + 26
        if sel.description and sel.description ~= "" then
            T.text(sel.description, dx + 28, y, "body", 16, T.paper, dw - 56)
            local n, lh = T.lines(sel.description, "body", 16, dw - 56)
            y = y + n * lh + 8
        end
        local sum = Mods.summary(sel)
        if sum ~= "" then T.text(sum, dx + 28, y, "ui", 15, T.blue, dw - 56); y = y + 26 end
        -- errores y avisos
        local bottom = py + ph - 80
        T.divider(dx + 26, y, dw - 52, T.goldDk, .6)
        y = y + 10
        local shown = false
        for _, msg in ipairs(sel.errors) do
            local n, lh = T.lines(msg, "ui", 14, dw - 70)
            if y + n * lh > bottom then T.text("…", dx + 28, y, "ui", 14, T.red); break end
            T.text("• " .. msg, dx + 28, y, "ui", 14, T.red, dw - 56)
            y = y + n * lh + 4
            shown = true
        end
        for _, msg in ipairs(sel.warnings) do
            local n, lh = T.lines(msg, "ui", 14, dw - 70)
            if y + n * lh > bottom then T.text("…", dx + 28, y, "ui", 14, T.gold); break end
            T.text("• " .. msg, dx + 28, y, "ui", 14, T.gold, dw - 56)
            y = y + n * lh + 4
            shown = true
        end
        if not shown then T.text("Sin errores ni avisos.", dx + 28, y, "ui", 14, T.faint, dw - 56) end
        -- botones
        local on = Mods.isOn(app.data, sel)
        T.button(app, "md_toggle", on and "Desactivar" or "Activar", dx + 26, py + ph - 64, 190, 48, sel.status ~= "error" and function()
            Mods.setEnabled(app.data, sel, not on)
            app:save()
            app:play("tap")
        end or nil, {style=on and "ghost" or "gold", size=18})
        T.button(app, "md_remove", "Quitar mod", dx + dw - 216, py + ph - 64, 190, 48, function() confirmRemove(app, sel) end,
            {style="danger", size=16})
    elseif #list > 0 then
        T.text("Elige un mod de la lista.", dx, py + 200, "ui", 18, T.muted, dw, "center")
    end

    -- barra inferior: carpeta, ejemplo e importar
    local by = 650
    if not app.mobile then
        T.button(app, "md_folder", "Abrir carpeta de mods", 56, by, 260, 46, function()
            local ok = Mods.openFolder()
            if not ok then app:notify("No se pudo abrir la carpeta.", T.red) end
        end, {style="ghost", size=16})
    end
    local x2 = app.mobile and 56 or 332
    T.button(app, "md_example", "Instalar mod de ejemplo", x2, by, 280, 46, function()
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
    end, {style="ghost", size=16})
    T.text(app.mobile and "Abre un archivo .vesmod con el juego para instalarlo." or "Suelta un archivo .vesmod (o una carpeta) sobre la ventana para instalarlo.",
        x2 + 300, by + 4, "ui", 14, T.faint, 1240 - x2 - 300)
    if not app.mobile then
        local dir = love.filesystem.getSaveDirectory() .. "/" .. Mods.DIR
        T.text(dir, x2 + 300, by + 24, "ui", 12, T.faint, 1240 - x2 - 300)
    end
end

function S.keypressed(app, key)
    if key == "escape" then app:go("menu"); return true end
end

return S
