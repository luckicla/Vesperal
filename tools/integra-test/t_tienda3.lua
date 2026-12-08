-- Arnés de la tienda horizontal (escena online_shop): carga, desplazamiento (rueda, arrastre, teclado, botones, pestañas),
-- selección, compra con confirmación, equipar, inglés, sin sesión y fuera de temporada. Capturas con «shots».
-- Uso: texlua t_tienda3.lua [shots]
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(5)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
app.data.oro = 5000
local LOGGED = true
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return LOGGED end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end}
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]
local DATA = dofile("./shopdata.lua")
local EQ = {frame = "frame:brasas", title = "title:vigia", card_back = "card_back:vesper"}
local calls = {}
Api.available = function() return true end
Api.get_shop = function(cb) cb(true, DATA) end
Api.get_cosmetics = function(ids, cb) cb(true, {[ME] = EQ}) end
local function byId(id) for _, it in ipairs(DATA.items) do if it.id == id then return it end end end
local function grant(it) it.owned = true end
Api.buy_item = function(id, cb)
    calls[#calls + 1] = "buy_item " .. id
    local it = byId(id); grant(it); app.data.oro = app.data.oro - it.price_today
    cb(true, {gold = app.data.oro, granted = {id}})
end
Api.buy_offer = function(id, price, cb)
    calls[#calls + 1] = "buy_offer " .. id .. " " .. tostring(price)
    local it = byId(id); grant(it); app.data.oro = app.data.oro - price
    local granted = {id}
    if it.kind == "bundle" then granted = {}; for _, c in ipairs(it.contents or {}) do granted[#granted + 1] = c.id; local ci = byId(c.id); if ci then ci.owned = true end end end
    cb(true, {gold = app.data.oro, granted = granted})
end
Api.equip_cosmetic = function(kind, id, cb)
    calls[#calls + 1] = "equip " .. kind .. " " .. tostring(id)
    EQ[kind] = id; cb(true, {equipped = EQ})
end

local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
assert(#On.errors == 0, "escenas online sin cargar: " .. table.concat(On.errors, "; "))
local shots = arg[1] == "shots"
local errors = {}
local S = require("online.scenes.shop")
local Ov = require("online.overlay")
Ov.install(app)
app.went = nil
-- como main.lua: la última zona registrada bajo el puntero gana
app.clickHits = function(x, y)
    for i = #app.hits, 1, -1 do
        local h = app.hits[i]
        if x >= h.x and x <= h.x + h.w and y >= h.y and y <= h.y + h.h then if h.fn then h.fn() end; return true end
    end
    return false
end
local T = require("ui.theme")
function app:confirmBuy(what, cost, fn)
    local prev = self.modal
    local function close() self.modal = prev end
    self:play("tap")
    self.modal = {
        outside = close,
        draw = function()
            T.fill({.02,.01,.03}, .7)
            local w = 460
            local q = "¿Comprar " .. what .. "?"
            local nb, lb = T.lines(q, "display", 24, w - 60)
            local h = 32 + nb * lb + 14 + 26 + 30 + 48 + 26
            local x0, y0 = T.W / 2 - w / 2, math.floor(T.H / 2 - h / 2)
            T.panel(x0, y0, w, h, {gold=true})
            T.text(q, x0 + 30, y0 + 28, "display", 24, T.gold, w - 60, "center")
            local cy = y0 + 28 + nb * lb + 14
            local cw = T.width(cost, "bold", 20) + 30
            T.icon(cost:find("fichas") and "chip" or "coin", T.W / 2 - cw / 2 + 9, cy + 13, 10, T.gold)
            T.text(cost, T.W / 2 - cw / 2 + 26, cy, "bold", 20, T.gold)
            local by = cy + 26 + 30
            T.button(self, "cb_no", "Cancelar", T.W / 2 - 200, by, 190, 48, close, {style="ghost", size=16})
            T.button(self, "cb_yes", "Comprar", T.W / 2 + 10, by, 190, 48, function() close(); fn() end, {style="gold", size=17})
        end,
    }
end


function app:go(name, args) self.went = {name, args} end
local function frames(n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        app.mx, app.my = mx or app.mx or 640, my or app.my or 360
        local ok, err = pcall(S.update, app, 1/30); if not ok then errors[#errors + 1] = "update: " .. tostring(err) end
        pcall(Ov.update, app, 1/30)
        REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
        local ok2, err2 = xpcall(S.draw, debug.traceback, app)
        if not ok2 then errors[#errors + 1] = "draw: " .. tostring(err2) end
        if app.modal then local ok3, e3 = pcall(app.modal.draw, app); if not ok3 then errors[#errors + 1] = "modal: " .. tostring(e3) end end
    end
end
local function shot(name)
    if not shots then return end
    REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
    pcall(S.draw, app)
    if app.modal then pcall(app.modal.draw, app) end
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    print("captura /tmp/" .. name .. ".png")
end
local function click(label)
    for i = #app.hits, 1, -1 do local h = app.hits[i]; if h.id == label or h.label == label then h.fn(); return true end end
    return false
end
local function check(cond, msg) if not cond then errors[#errors + 1] = "FALLO: " .. msg end end
local function press(x, y) app.mx, app.my = x, y; return S.mousepressed(app, x, y, 1) end
local function release(x, y) app.mx, app.my = x, y; return S.mousereleased(app, x, y, 1) end
local function hitAt(x, y) for i = #app.hits, 1, -1 do local h = app.hits[i]; if x >= h.x and x <= h.x + h.w and y >= h.y and y <= h.y + h.h then return h end end end

S.enter(app, {back = "online_menu"})
frames(40)
check(S.total > 3000, "la tira debería ser larga (total=" .. tostring(S.total) .. ")")
print(string.format("secciones=%d ancho_total=%d pestañas=%d", #S.secs, S.total, #S.tabs))
for i, s in ipairs(S.secs) do print(string.format("  %2d %-12s x=%5d w=%5d celdas=%d", i, s.def.id, s.x, s.w, #s.cells)) end
shot("tienda3-1-destacado")

-- rueda vertical -> horizontal con inercia
local p0 = S.pos
S.wheelmoved(app, 0, -3)
frames(40)
check(S.pos > p0 + 300, "la rueda debe avanzar la tira (" .. p0 .. " -> " .. S.pos .. ")")
local p1 = S.pos
S.wheelmoved(app, 0, 3)
frames(40)
check(S.pos < p1 - 300, "la rueda hacia atrás debe retroceder")
-- botones laterales
local pb = S.pos
check(click("st_next"), "botón siguiente")
frames(40)
check(S.pos > pb + 300, "botón siguiente avanza")
check(click("st_prev"), "botón anterior")
frames(40)
-- teclado
S.target = 0; frames(60)
S.keypressed(app, "right"); frames(30)
check(S.pos > 100, "flecha derecha avanza (" .. S.pos .. ")")
S.keypressed(app, "end"); frames(120)
check(math.abs(S.pos - (S.total - 1152)) < 2, "Fin llega al final (" .. S.pos .. " de " .. (S.total - 1152) .. ")")
shot("tienda3-9-final")
S.keypressed(app, "home"); frames(120)
check(S.pos < 2, "Inicio vuelve al principio")
-- arrastre
press(600, 300); frames(2, 600, 300)
DOWN = true; love.mouse.isDown = function() return DOWN end
app.mx = 300; frames(4, 300, 300)
check(S.dragging, "arrastrando")
DOWN = false; release(300, 300)
frames(30)
check(S.pos > 250, "el arrastre mueve la tira (" .. S.pos .. ")")
check(S.sel ~= nil, "hay un objeto seleccionado")
-- pestañas: saltar a Marcos
S.target = 0; frames(60)
check(click("tab_frame"), "pestaña Marcos")
frames(80)
local iFrame; for i, s in ipairs(S.secs) do if s.def.id == "frame" then iFrame = i end end
check(math.abs(S.pos - (S.secs[iFrame].x - 2)) < 3, "la pestaña salta a su sección (" .. S.pos .. " vs " .. S.secs[iFrame].x .. ")")
shot("tienda3-2-marcos")
-- recorre todas las secciones y captura algunas
local want = {title = 1, card_back = 1, poker_back = 1, emblem = 1, background = 1, nameplate = 1, entry_fx = 1, win_fx = 1, phrase = 1, bundle = 1, daily = 1, weekly = 1, season = 1, bazaar = 1}
-- Tienda solo estética (0040): ni mazos de duelo, ni barajas de póker, ni estilos de foil, aunque el servidor (o la caché) los mande
local RETIRED = {deck = true, poker_deck = true, foil_style = true}
for _, s in ipairs(S.secs) do
    check(not RETIRED[s.def.id], "sección retirada en la Tienda: " .. s.def.id)
    for _, c in ipairs(s.cells) do
        local it = c.it
        check(not (it and RETIRED[it.kind]), "objeto retirado en la Tienda: " .. tostring(it and it.id) .. " (" .. s.def.id .. ")")
        if it and it.kind == "bundle" then
            for _, x in ipairs(it.data and it.data.items or {}) do check(not RETIRED[x:match("^([%w_]+):") or ""], "lote con algo retirado: " .. it.id) end
        end
    end
end
for i, s in ipairs(S.secs) do
    jumpOK = true
    S.target = math.max(0, math.min(S.total - 1152, s.x - 2)); frames(60)
    if want[s.def.id] then shot("tienda3-sec-" .. s.def.id) end
end
-- hover sobre una tarjeta y vista previa
S.target = 0; frames(60)
-- seleccionar el primer objeto de Marcos con clic real
S.target = S.secs[iFrame].x - 2; frames(60)
frames(2, 200, 300)
local h = hitAt(200, 300); check(h ~= nil, "hay zona clicable de tarjeta")
if h then h.fn() end
frames(10, 200, 300)
check(S.sel and S.sel:match("^frame:"), "seleccionó un marco: " .. tostring(S.sel))
shot("tienda3-3-seleccion")
-- comprar un marco: confirmación + animación
local target
for _, c in ipairs(S.secs[iFrame].cells) do if not c.it.owned and Shop_available ~= false then target = c.it; break end end
S.sel = target.id; frames(10)
local gold0 = app.data.oro
check(click("dock_act"), "botón de acción")
frames(5)
check(app.modal ~= nil, "debe abrirse la confirmación")
shot("tienda3-4-confirmar")
check(click("cb_yes"), "confirmar compra")
frames(20)
check(calls[#calls] and calls[#calls]:match("^buy"), "se llamó a comprar: " .. tostring(calls[#calls]))
check(app.data.oro < gold0, "se cobró el oro")
check(app.modal ~= nil, "aparece la ventana ¡Es tuyo!")
frames(30)
shot("tienda3-5-compra")
check(click("rv_equip"), "equipar desde la ventana")
frames(10)
check(EQ.frame == target.id, "queda equipado el marco comprado")
check(app.modal == nil, "se cierra la ventana")
frames(10); shot("tienda3-6-equipado")
-- quitar
S.sel = target.id; frames(5)
check(click("dock_act"), "quitar"); frames(5)
check(EQ.frame == nil, "se quita el marco")
-- lote
local ib; for i, s in ipairs(S.secs) do if s.def.id == "bundle" then ib = i end end
S.target = S.secs[ib].x - 2; frames(60)
local bun = S.secs[ib].cells[1].it
S.sel = bun.id; frames(10)
shot("tienda3-7-lote")
check(click("dock_act"), "comprar lote"); frames(3)
check(click("cb_yes"), "confirmar lote"); frames(20)
check(calls[#calls]:match("^buy_offer bundle"), "lote por buy_offer: " .. calls[#calls])
click("rv_ok"); frames(10)
-- el cartel del Bazar lleva al Bazar
S.target = S.secs[2].x - 2; frames(60)
local ok = false
for i = #app.hits, 1, -1 do local h = app.hits[i]; if h.id and h.id:match("^bz_go") then h.fn(); ok = true; break end end
check(ok and app.went and app.went[1] == "bazaar", "el cartel del Bazar abre el Bazar")
app.went = nil
-- Escape vuelve
S.keypressed(app, "escape"); check(app.went and app.went[1] == "online_menu", "Esc vuelve")
-- efectos: seleccionar uno de entrada y de victoria
for _, id in ipairs({"entry_fx", "win_fx"}) do
    for i, s in ipairs(S.secs) do if s.def.id == id then
        S.target = s.x - 2; frames(60); S.sel = s.cells[1].it.id; frames(12); shot("tienda3-fx-" .. id); frames(100)
    end end
end
-- inglés
pcall(Lang.set, "en"); app.data.options.language = "en"
-- recoge lo que se dibuja sin traducir al inglés (frases de la tienda y nombres del catálogo)
local untranslated, outputs = {}, {}
local origTr = Lang.tr
Lang.tr = function(s)
    local r = origTr(s)
    if type(s) == "string" then
        if r ~= s then outputs[r] = true
        elseif s:find("%a%a") and not s:find("^[%d%s%p]+$") then untranslated[s] = true end
    end
    return r
end
S.enter(app, {back = "online_menu"}); frames(40)
for i, sec in ipairs(S.secs) do
    S.target = math.max(0, math.min(S.total - 1152, sec.x - 2)); frames(40)
    for _, k in ipairs({1, math.ceil(#sec.cells / 2), #sec.cells}) do
        local c = sec.cells[k]
        if c and c.it then S.sel = c.it.id; frames(3) end
    end
end
S.target = 0; frames(40)
local list = {}
for s in pairs(untranslated) do if not outputs[s] and not s:find("^Ahorras %d+$") and not s:find("^Ends in") then list[#list + 1] = s end end
table.sort(list)
for _, s in ipairs(list) do print("SIN TRADUCIR: " .. s) end
Lang.tr = origTr
S.enter(app, {back = "online_menu"}); frames(40)
shot("tienda3-8-ingles")
S.target = S.secs[iFrame].x - 2; frames(60)
shot("tienda3-8b-ingles-marcos")
pcall(Lang.set, "es"); app.data.options.language = "es"
-- sin sesión
LOGGED = false; S.enter(app, {}); frames(10); shot("tienda3-0-sinsesion"); LOGGED = true
-- sin movimiento
app.data.options.motion = false
S.enter(app, {}); frames(10); S.wheelmoved(app, 0, -2); frames(2)
check(S.pos == S.target, "sin animaciones la tira salta directa")
app.data.options.motion = true

-- efectos equipados en la partida: entrada y victoria en vivo
do
    local Shop = require("online.shop"); local Cosfx = require("online.cosfx")
    Shop.mineData = {entry_fx = "entry_fx:brasas", win_fx = "win_fx:confeti"}
    Cosfx.reset()
    check(Cosfx.entry(app) == true, "el efecto de entrada equipado se lanza")
    for _ = 1, 30 do Cosfx.liveUpdate(app, 1/30); local ok, e = pcall(Cosfx.liveDraw, app); if not ok then errors[#errors + 1] = "liveDraw: " .. tostring(e) end end
    check(Cosfx.victory(app) == true, "el efecto de victoria equipado se lanza")
    app.data.options.motion = false
    check(Cosfx.entry(app) == false, "sin animaciones no se lanza")
    app.data.options.motion = true
    Shop.mineData = {}
    check(Cosfx.entry(app) == false, "sin efecto equipado no se lanza")
    -- (0040) el estilo de foil ya no es un cosmético: no hay foil «por defecto» que salga de lo equipado
    check(require("ui.cardview").defaultFoil == nil, "sin gancho de foil por defecto (cada copia foil tiene su estilo)")
    Shop.mineData = nil
end

print(string.format("tienda3: errores=%d llamadas=%d", #errors, #calls))
local seen = {}
for _, e in ipairs(errors) do if not seen[e] then seen[e] = true; print("  " .. e) end end
assert(#errors == 0, "hay errores en la tienda")
print("TIENDA3 OK")
