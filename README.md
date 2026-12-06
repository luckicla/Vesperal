# Vesperal

Roguelike de cartas de fantasía en pixel art, con baraja de póker de apoyo. Hecho con [LÖVE 11.5](https://love2d.org).

Un juego de **FerenJoy**.

## Jugar desde el código

1. Instala LÖVE 11.5.
2. Arrastra la carpeta `game` encima de `love.exe` (o ejecuta `love game`).

## Estructura

- `game/` — el juego (Lua): escenas, lógica, cartas, arte, música y sonidos.
- `game/art/` — imágenes (cada carpeta tiene un `LEEME.txt` con lo que va dentro).
- `game/PROMPTS-*.txt` — encargos para generar arte nuevo.
- `.github/workflows/release.yml` — crea las versiones descargables.

## Publicar una versión nueva

1. Cambia el número en `game/version.lua` (por ejemplo `return "0.9.2"`).
2. Sube el cambio a `main`.

GitHub Actions empaqueta el juego y crea la release `v0.9.2` con `Vesperal-Windows.zip` (listo para jugar) y `Vesperal.love`.
También se puede lanzar a mano desde la pestaña **Actions → Release → Run workflow**.

## Actualizaciones

Al abrir el juego, pregunta a GitHub por la última release. Si hay una más nueva que la instalada,
el menú muestra «Nueva versión … · Descargar». (Para que funcione sin iniciar sesión, las releases
tienen que ser visibles: repositorio público, o un repositorio público solo para las releases.)
