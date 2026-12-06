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

```
git tag v0.9.1
git push origin v0.9.1
```

GitHub Actions empaqueta el juego y crea una release con `Vesperal-Windows.zip` (listo para jugar) y `Vesperal.love`.
