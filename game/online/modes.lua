-- Registro mínimo de accesos de Vesperal Online (versión de la rama o2-tienda).
--
-- NOTA PARA LA FUSIÓN: el agente del menú online tiene su propio online/modes.lua, completo (modos de juego: duelo,
-- cooperativo, relevos, todos contra todos y torneos). Al fusionar hay que QUEDARSE CON EL SUYO y copiarle solo el
-- bloque «accesos» de abajo (o llamar a M.acceso("shop", ...)). Este archivo existe únicamente para que la tienda
-- tenga su entrada registrada en esta rama.
--
-- Un acceso es un botón del menú online que abre una escena que no es un modo de partida.
--   id    : nombre corto del acceso
--   label : texto del botón (en español; el inglés está en lang_en_online.lua)
--   icon  : nombre de un icono que YA existe en art/iconos (T.icon)
--   scene : escena que se abre con app:go(scene, {back = "online_menu"})
-- OJO: la tienda online se registra como «online_shop» (el archivo es online/scenes/shop.lua) porque la escena
-- «shop» ya es la tienda de las expediciones. El botón «Tienda» del menú online debe abrir «online_shop».
local M = {}

M.accesos = {}
M.orderAccesos = {}

function M.acceso(id, def)
    if not M.accesos[id] then M.orderAccesos[#M.orderAccesos + 1] = id end
    M.accesos[id] = def
    return def
end

M.acceso("shop", {label = "Tienda", icon = "bag", scene = "online_shop"})

return M
