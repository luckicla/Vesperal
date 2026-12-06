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
end
M.load()
return M
