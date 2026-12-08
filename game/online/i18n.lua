-- Inglés del menú online, la sala previa, los amigos y el perfil (game/lang_en_online_menu.lua).
-- Se registra solo con Lang.add al cargar este módulo: así no hace falta tocar idioma.lua ni
-- lang_en_online.lua (menos conflictos entre partes). Cada módulo de esta parte hace require("online.i18n").
local M = {}
local done = false
-- Traduce una frase (con el idioma actual del juego).
function M.tr(s) return require("idioma").tr(s) end
-- Plantilla traducida con valores: M.f("Faltan jugadores (%d/%d).", 1, 2). La plantilla va entera en el diccionario.
function M.f(fmt, ...) return string.format(require("idioma").tr(fmt), ...) end
function M.load()
    if done then return end
    done = true
    local ok, t = pcall(require, "lang_en_online_menu")
    if ok and type(t) == "table" then pcall(function() require("idioma").add("en", t) end) end
    -- inventario y fichas de jugador (online/scenes/inventory.lua, online/profileview.lua)
    local ok2, t2 = pcall(require, "lang_en_inventario")
    if ok2 and type(t2) == "table" then pcall(function() require("idioma").add("en", t2) end) end
    -- trueques, sus botones y el tutorial del bufón (online/scenes/trade.lua, trades.lua, online/tutorial.lua)
    local ok3, t3 = pcall(require, "lang_en_trueques")
    if ok3 and type(t3) == "table" then pcall(function() require("idioma").add("en", t3) end) end
end
M.load()
return M
