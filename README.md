<p align="center"><img src=".github/readme/logo.webp" width="640" alt="Vesperial"></p>

<p align="center"><b>Roguelike de cartas de fantasía en pixel art, con una baraja de póker de apoyo.</b></p>

<p align="center">
  <a href="https://luckicla.github.io/Vesperal-Launcher/"><b>Web del juego</b></a> ·
  <a href="https://github.com/luckicla/Vesperal-Launcher/releases/latest/download/Vesperal-Launcher-Setup.exe">Windows</a> ·
  <a href="https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Android.apk">Android</a> ·
  <a href="https://github.com/luckicla/Vesperal-Launcher/releases/latest/download/Vesperal-Launcher-Mac-arm64.dmg">Mac</a> ·
  <a href="https://github.com/luckicla/Vesperal-Launcher/releases/latest/download/Vesperal-Launcher-Linux-x86_64.AppImage">Linux</a>
</p>

<p align="center">
  <img src=".github/readme/carta-juicio.png" width="160">
  <img src=".github/readme/carta-hurto.png" width="160">
  <img src=".github/readme/carta-fenix.png" width="160">
  <img src=".github/readme/carta-kraken.png" width="160">
</p>

## Descargar

En ordenador, Vesperal se instala y se actualiza con **[Vesperal Launcher](https://github.com/luckicla/Vesperal-Launcher)**, que además gestiona los mods y trae el taller para diseñar cartas.

| Plataforma | Archivo |
|---|---|
| Windows | [Vesperal-Launcher-Setup.exe](https://github.com/luckicla/Vesperal-Launcher/releases/latest/download/Vesperal-Launcher-Setup.exe) |
| macOS (Apple Silicon) | [Vesperal-Launcher-Mac-arm64.dmg](https://github.com/luckicla/Vesperal-Launcher/releases/latest/download/Vesperal-Launcher-Mac-arm64.dmg) |
| macOS (Intel) | [Vesperal-Launcher-Mac-x64.dmg](https://github.com/luckicla/Vesperal-Launcher/releases/latest/download/Vesperal-Launcher-Mac-x64.dmg) |
| Linux | [Vesperal-Launcher-Linux-x86_64.AppImage](https://github.com/luckicla/Vesperal-Launcher/releases/latest/download/Vesperal-Launcher-Linux-x86_64.AppImage) |
| Android | [Vesperal-Android.apk](https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Android.apk) |

Los mods siguen el formato de [MODS.md](MODS.md). El taller para diseñar mods va dentro del launcher.

---|---|
| Windows (recomendado) | [Vesperal-Instalar.exe](https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Instalar.exe) |
| Android | [Vesperal-Android.apk](https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Android.apk) |
| macOS | [Vesperal-Mac.zip](https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Mac.zip) |
| Linux | [Vesperal-Linux.AppImage](https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Linux.AppImage) |
| Windows portátil | [Vesperal-Windows.zip](https://github.com/luckicla/Vesperial/releases/latest/download/Vesperal-Windows.zip) |

En Windows, Mac y Linux el juego se actualiza solo: al abrirlo busca la última versión, la descarga y se aplica al reiniciar.

## Publicar una versión

Vesperal y Vesperal Online se publican **por separado** (comparten el código y los datos personales, no las versiones):

| Qué | Qué se cambia en `main` | Release que sale |
|---|---|---|
| Vesperal (juego normal) | `game/version.lua` | `v<versión>` (Windows, instalador, Mac, Linux, Android, `Vesperal.love`), marcada como la última |
| Vesperal Online | `game/online_version.lua` | `online-v<versión>` (`Vesperal-Online-Windows.zip`, `Vesperal-Online-Mac.zip`, `Vesperal-Online-Linux.AppImage`), nunca marcada como la última |

La release de Vesperal Online no se enlaza desde `/releases/latest`: esa dirección es siempre el juego normal. El launcher instala y actualiza cada uno con su ficha. Detalles en [ONLINE.md](ONLINE.md).

---

Un juego de **luckicla** · Hecho con [LÖVE](https://love2d.org)
