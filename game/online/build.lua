-- Compilación de Vesperal Online (ver ONLINE.md, sección 1).
-- Con ONLINE_BUILD = true el juego se compila como Vesperal Online (el modo lo decide appmode.lua al arrancar).
-- El juego normal se publica con false: la misma capa online sirve para amigos,
-- presencia y sincronización si hay sesión.
return {
    ONLINE_BUILD = false,
}
