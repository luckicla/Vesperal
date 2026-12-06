-- Inglés de los torneos (game/lang_en_torneos.lua). Se registra solo con Lang.add al cargar este módulo, así no hace falta
-- tocar idioma.lua ni lang_en_online.lua. Cada módulo de torneos hace require("online.i18n_torneos").
local M = {}
local done = false
function M.tr(s) return require("idioma").tr(s) end
-- Plantilla traducida con valores: M.f("Ronda %d de %d", 2, 5). La plantilla va entera en el diccionario.
function M.f(fmt, ...) return string.format(require("idioma").tr(fmt), ...) end
function M.load()
    if done then return end
    done = true
    local ok, t = pcall(require, "lang_en_torneos")
    if ok and type(t) == "table" then pcall(function() require("idioma").add("en", t) end) end
end
M.load()
return M
