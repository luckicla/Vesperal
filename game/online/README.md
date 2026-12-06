# game/online: capa online de Vesperal

Implementa el cliente de `ONLINE.md` (el contrato manda sobre todo lo demás). Fase 1: red, sesión,
API, presencia, sincronización con el juego normal, pantalla de login y menú online provisional.
Las pantallas de cada modo las harán otros agentes sobre esta base.

## Archivos

| Archivo | Para qué |
|---|---|
| `build.lua` | `ONLINE_BUILD` (false = juego normal; true = arranca en la escena `online_menu`). |
| `config.lua` | `URL` y `ANON_KEY` (clave **publishable** `sb_publishable_...`, pública y no JWT; ya rellenas con el proyecto de Vesperal Online) y lectura de `VESPERAL_SUPABASE_URL` / `VESPERAL_SUPABASE_KEY`. La clave va solo en la cabecera `apikey`; `Authorization: Bearer` lleva únicamente el `access_token` del usuario. La secreta (`sb_secret_...`) jamás va en el juego (se rechaza). Solo hay inicio de sesión con correo y contraseña: sin OAuth. Vacías = todo lo online queda apagado. |
| `json.lua` | `decode` (usa el de `mods.lua`), `encode`, `null`, `array({})`, `try(texto)`. |
| `net.lua` | HTTPS asíncrono con cola, reintentos y tiempos máximos. |
| `auth.lua` | Sesión: archivo del launcher, renovación, login por correo, cierre. |
| `api.lua` | Todas las RPC y Edge Functions del contrato, con callbacks. |
| `presence.lua` | Heartbeat cada 15 s. |
| `sync.lua` | Sincronización con el juego normal (estado, cola de pendientes, compras del Bazar, expediciones). |
| `ui.lua` | Avatar, punto de estado, ficha de conexión y texto de usuario sin traducir. |
| `scenes/login.lua`, `scenes/online_menu.lua` | Escenas actuales. |
| `init.lua` | `require("online")`: registro de escenas y arranque. |
| `../lang_en_online.lua` | Inglés de todos los textos de esta carpeta (ya está en la lista de `idioma.lua`). |

Enganches en el resto del juego (todos mínimos y con `pcall`): `main.lua` (registro de escenas, arranque,
`love.update`), `save.lua` (avisa a `sync.onSave` tras guardar), `scenes/menu.lua` (ficha de conexión),
`scenes/summary.lua` (`onRunPaid`) y `scenes/bazaar.lua` (solo la compra).

## Red (`net.lua`)

- LÖVE 12: `require("https")` (lua-https) dentro de un hilo. LÖVE 11.5 de escritorio: `curl` en un hilo
  (la configuración y el token pasan por la entrada estándar; en Windows, por un archivo temporal sin
  ventana de consola, creado con CreateProcess, que se borra al terminar). Android/iOS sin ninguna de las dos:
  `Net.available() == false` y toda petición falla al instante con `err = "unavailable"`.
- `Net.request{method, path | url, json | body, headers, token, timeout, retries, raw, cb}`. El callback recibe
  `res = {ok, status, body, json, err, code, attempts}`. Para el resto de agentes, usad `api.lua`, no `net.lua`.
- Los reintentos (`retries`) solo se piden en lecturas e idempotentes; las compras y acciones no se repiten solas.
- `Net.reachable` (true/false/nil) y `Net.available()` alimentan el punto de estado.

## Llamar al servidor (`api.lua`)

```lua
local Api = require("online.api")

-- Todas: Api.<rpc>(arg1, arg2, ..., callback)  (argumentos en el orden del contrato; los nil se omiten)
Api.search_users("lu", 8, function(ok, data, err)
    if ok then for _, u in ipairs(data) do ... end
    else print(err.status, err.code, err.message) end   -- status 0 = sin conexión
end)
Api.room_create("duel", {best_of = 3, turn_seconds = 60}, 0, 2, function(ok, room) ... end)
Api.heartbeat("lobby", nil, room_id, function(ok) end)
Api.match_poll(match_id, since, cb)            -- Edge Function match, op "poll"
Api.match_act(match_id, version, action, cb)   -- Edge Function match, op "act"
Api.tournament_advance(tournament_id, cb)
Api.rpc("nombre", {param = valor}, cb)         -- cualquier RPC por nombre (parámetros con nombre)
Api.edge("nombre", {...}, cb)                  -- cualquier Edge Function
```

- El callback es siempre `cb(ok, data, err)`; `err = {status, code, message}`. Códigos locales:
  `no_session`, `unavailable`, `unconfigured`, `network` (status 0). Como cuarto argumento llega la respuesta
  cruda (`cb(ok, data, err, res)`), por si hace falta `res.status` o `res.body`.
- El token se renueva solo (y se repite una vez si el servidor contesta 401). No hay que tocar tokens nunca.
- `Api.available()`: hay URL, sesión y red posible. Úsalo para desactivar botones en vez de esperar un error.
- Las respuestas de una RPC que devuelve una fila pueden llegar como objeto o como lista de una fila (PostgREST):
  comprobad ambos casos.
- Tablas con acceso propio y Storage: `Api.update_profile{display_name, avatar_path}`, `Api.avatar_upload(png, cb)`,
  `Api.avatar_download(avatar_path, cb)`.
- Compras con `buy_item`: el id se arma con `Api.itemId(kind, id)` (`"deck:ascuas"`, `"poker_deck:fuego"`). Si el servidor
  usa otro formato, se cambia solo ahí.
- Polling (contrato): partida cada 1 s, sala cada 3 s, presencia cada 15 s. Cada pantalla lleva su propio temporizador con
  `dt` en su `update`; no lanzar una petición nueva mientras otra de la misma pantalla siga en curso.

## Sesión (`auth.lua`)

- `Auth.loggedIn()`, `Auth.userId()`, `Auth.username()`, `Auth.email()`, `Auth.source()` (`"launcher"`/`"local"`),
  `Auth.on(function(evento, info) end)` con los eventos `login`, `refresh`, `logout`, `expired`, `profile`.
- Con launcher: se lee `VESPERAL_SESSION_FILE`, se borra y la sesión vive solo en memoria. En el juego suelto
  (Android), `Auth.signIn/signUp/signOut`; la sesión se guarda en `online_session.dat` (ofuscada, fuera de `perfil.dat`).
- Sesión del launcher renovada: el juego escribe la sesión nueva en `<VESPERAL_SESSION_FILE>.out.json` (mismo JSON del
  contrato: `access_token, refresh_token, expires_at, user{id, username}, url, anon_key`; permisos 600 en Linux/macOS; se escribe
  en un temporal y se renombra) para que el launcher la adopte y no renueve el mismo `refresh_token` por su cuenta.
- Los tokens nunca se imprimen ni se guardan en `perfil.dat`. No los añadáis a ningún registro ni a `app.data`.
- Probar sin launcher: `VESPERAL_SUPABASE_URL`, `VESPERAL_SUPABASE_KEY` y un archivo con
  `{"access_token":..,"refresh_token":..,"expires_at":..,"user":{"id":..,"username":..}}` en `VESPERAL_SESSION_FILE`.

## Presencia (`presence.lua`)

Automática: el juego normal envía `where = "offline"` con un texto según la escena. Las pantallas online la fijan:

```lua
local Presence = require("online.presence")
-- al entrar en la pantalla (o registrándola una vez en el arranque):
Presence.registerScene("lobby", "lobby", "En una sala")            -- where fijo
Presence.registerScene("online_menu", "online", function(app) return "En el menú online" end)
-- o, en partida, con la sala:
Presence.set("match", "En una partida", room_id)   -- se envía enseguida si cambió
Presence.clear()                                    -- al salir: vuelve a lo automático
```

`where`: `offline` | `online` | `lobby` | `match`. `detail` va en español (se traduce al ver la lista: añadid cada texto nuevo
a `lang_en_online.lua`).

## Sincronización (`sync.lua`)

- Al iniciar sesión: `get_my_state()` sustituye oro, colección (y `foils`/`fullarts`), inventario (barajas, barajas de póker,
  mazo), ajustes (salvo los propios del dispositivo: `display`, `window`, `fullscreen`, `vsync`, `fps`) y la foto de perfil
  (`perfil.png`). Las estadísticas offline no se tocan. Antes de la primera sustitución se guarda `online_backup_<uid>.dat`.
- Primera vez con una cuenta vacía: si `get_my_state` trae la colección vacía y esta cuenta no se ha importado antes, se llama
  a `import_local_profile(collection, gold, decks)` (colección local como filas `{card_id, count, foils, fullarts}`, el oro local y
  `{decks, pokerDecks, mazo}`) ANTES de sustituir nada, y se vuelve a leer `get_my_state`. Un error 4xx («ya importado») también
  cierra el paso. La marca `online_import_<uid>.dat` evita repetirlo y `online_backup_<uid>.dat` conserva el perfil local.
- Cola `online_queue.dat`: expediciones (`submit_offline_run`), ajustes e inventario pendientes. Mientras haya algo sin
  enviar no se sustituye el perfil local. Se reintenta cada 20 s.
- `Sync.pull(cb)`, `Sync.pullSoon(seg)`, `Sync.state` (`idle|loading|ok|pending|error`), `Sync.pending()`,
  `Sync.cosmetics` (inventory.cosmetics del servidor, solo en memoria), `Sync.synced`.
- Bazar con sesión: `Sync.buyPack(app, pack, onCards)` y `Sync.buyItem(app, kind, item, fn)` (devuelven `false` si no hay sesión
  y el Bazar compra en local como siempre).
- Si una pantalla cambia el oro u otro dato del servidor con una RPC, debe llamar a `Sync.pullSoon()` después.

### Formatos que el cliente ASUME (el contrato no los fija; el servidor debe cumplirlos o se cambian en `sync.lua`)

- `get_my_state()` → objeto (o lista de una fila) `{gold, collection, inventory, settings, profile}`:
  - `collection`: lista de `{card_id, count, foils, fullarts}` (también vale un mapa `id -> count`).
  - `inventory`: `{decks = {decks = {id=true}, pokerDecks = {id=true}, mazo = {ids}}, cosmetics = {...}}`.
  - `settings`: `{data = {...opciones...}}` (o las opciones directamente).
  - `profile`: `{username, display_name, avatar_path, frame_item, title_item}`.
  - Una cuenta nueva llega con la colección vacía: el cliente la rellena con `import_local_profile`. Después de sustituir, el
    cliente repone las 26 cartas del regalo inicial si faltan.
- `save_inventory(decks)` recibe esa misma estructura (`{decks, pokerDecks, mazo}`); `save_settings(data)` las opciones.
- `buy_pack(pack_id)` → `{cards = [{id, foil, full, gold?}], gold = <oro final>}` (también vale una lista de cartas sin `gold`).
- `buy_item(item_id)` con `item_id = "deck:<id>"` o `"poker_deck:<id>"`.
- `submit_offline_run(run_id, rewards)` con `rewards = {gold, won, act, mode, deck, difficulty, duels, elites, bosses, cards = [ids], seed_fixed, game_version}`.
- Avatar: `avatar_path = "avatars/<uid>.png"` en Storage (bucket `avatars`, objeto `<uid>.png`), descargado con
  `/storage/v1/object/authenticated/avatars/<objeto>`.

## Añadir una escena online

1. Crea `game/online/scenes/<nombre>.lua` con la misma forma que las escenas del juego (`enter`, `update`, `draw`,
   `mousepressed`, `keypressed`, `textinput`...). Usa `T.panel`, `T.button`, `T.text`, `ui.backdrop` y solo arte de `game/art/`.
2. Añade el nombre a `Online.SCENES` en `init.lua` (así `main.lua` la registra sola).
3. Navega con `app:go("<nombre>", args)`; si hace falta presencia propia, `Presence.registerScene(...)`.
4. Textos en español en el código y su inglés en `game/lang_en_online.lua` (frase entera como clave).
5. Animaciones suaves y respetando `app.data.options.motion` (mirad `scenes/login.lua`: entrada con easing, foco de campos con interpolación).
6. Nada se solapa: calculad alturas con `T.lines`, reservad zonas fijas para mensajes de error.
7. Los nombres de usuario y correos se pintan con `UI.userText(...)` (sin traducir) y `UI.fit(...)` para recortarlos.
8. Para la ficha de conexión en otra pantalla: `require("online.ui").chip(app)`.

## Torneos (`scenes/tournament.lua`)

Escena `tournament`: lista de torneos abiertos y los míos, crear torneo (formato, sembrado, plazas, cuota, mejor de, reparto, plazo
para presentarse, público o privado), sala de inscripción (listo, código, empezar) y cuadro en vivo con los cinco formatos
(`single_elim`, `double_elim`, `round_robin`, `swiss`, `groups_then_elim`). El servidor (`supabase/functions/tournament`, migración
`0014_torneos.sql`) decide todo; el cliente solo pide y enseña.

| Archivo | Para qué |
|---|---|
| `scenes/tournament.lua` | Flujo y pantallas: lista, crear, sala, cuadro, «te toca», campeón. |
| `tourney_model.lua` | Lógica pura: nombres de ronda, camino de un jugador, estado, diferencias entre cuadros (`diff`), reparto del bote, estimaciones. |
| `tourney_layout.lua` | Lógica pura: posición de cada partida y de las líneas (cuadro simple, doble con ganadores/perdedores/gran final, eliminatoria). |
| `tourney_draw.lua` | Cuadro animado: cámara (rueda = zoom, arrastrar = mover, teclas `+ - 0 M` y flechas), líneas que se encienden, retratos que viajan, mi camino en dorado, ayuda al pasar el ratón. |
| `tourney_lists.lua` | Tablas de clasificación (liguilla, suizo, grupos) y jornadas con sus partidas, con desplazamiento. |
| `tourney_ui.lua` | Fichas, contadores, campo de texto, interruptor y cabecera. |
| `i18n_torneos.lua` + `../lang_en_torneos.lua` | Inglés (se registra solo con `Lang.add`). |
| `modes.lua` | Registro de modos MÍNIMO de esta rama (solo `tournament`); al fusionar vale el del menú (ver abajo). |

Se abre con `app:go("tournament")` (lista) o `app:go("tournament", {room_id = ..., tournament_id = ..., back = "online_menu"})`
(la sala previa del menú lo hace con `Modes.open`, que pasa `state.tournament_id`). RPC usadas (por `Api.rpc`, sin tocar `api.lua`):
`tournament_list_open`, `tournament_mine`, `tournament_create`, `tournament_join`, `tournament_start`, `tournament_get`,
`tournament_checkin`, `room_state`, `room_set_ready`, `room_leave` y la Edge Function `tournament` (`Api.tournament_advance`).

**Registro de modos.** `modes.lua` define `tournament` con `players = {min = 4, max = 32, default = 8}` (plazas), `rules = {format,
seeding, best_of}`, `fields = {"format", "seeding", "best_of", "bet"}` (cuota = `bet`), `scene = {"tournament"}` y `hub = "tournament"`.
La escena vuelve a llamar a `define("tournament", ...)` al cargarse, así que funciona con cualquiera de los dos `modes.lua`.
`hub` avisa al menú de que este modo trae su propia lista y creación: lo ideal es que su tarjeta haga `app:go("tournament")`
en vez de crear una sala genérica (la sala genérica también funciona, pero sin nombre, plazo ni reparto).

**Avance automático.** No hay cron: el cliente llama a `tournament_get` cada 4 s (2,5 s si tiene partida) y, si responde `stale`
(partida terminada o plazo vencido), a la Edge Function `tournament` con `op = "advance"`; además la empuja cada 20 s. Cualquier
cliente del torneo sirve (el servidor serializa con `advancing_at` y `rev`).

**Entrar a mi partida (duelo).** El botón «Entrar a mi partida» llama a `tournament_checkin(match_id)` y abre la primera escena
que exista de `duel`, `online_duel`, `match_duel` (con `Online.hasScene`; si no existe, avisa y NO se presenta):

    app:go(<escena de duelo>, {mode = "duel", match_id = M, my_match_id = M, tournament = true, tournament_id = T,
        tournament_room = R, opponent = <user_id del rival>, back = "tournament",
        back_args = {tournament_id = T, room_id = R, back = "online_menu"}})

Al terminar la partida, la escena de duelo debe volver con `app:go(args.back, args.back_args)`: el torneo se reanuda solo, el
cuadro se actualiza con animación y el ganador sigue (o se enseña la pantalla de campeón). Si el jugador no entra antes de `show_by`
(plazo de presentación), el servidor da la partida al rival.

**Pruebas y capturas** (sin LÖVE, desde la raíz del repositorio): `texlua tools/torneos-test/test_model.lua` (modelo y diseño con
cuadros del motor real), `texlua tools/torneos-test/test_scene.lua` (escena con servidor de mentira: crear, inscribirse, empezar,
avance, animación, duelo, campeón), `texlua tools/torneos-test/lint_i18n.lua` (frases sin traducir),
`sh tools/torneos-test/shots.sh [escenario...]` (imágenes en `/tmp/o2-torneos-*.png` con `love_stub.lua` + Chrome; el fondo animado se
sustituye por un degradado). Los cuadros de ejemplo salen de `node tools/torneos-test/gen_fixtures.mts`.

## Compilación Vesperal Online

Poner `ONLINE_BUILD = true` en `build.lua`: el juego arranca en `online_menu` (hoy un panel provisional con JUGAR
desactivado y «Próximamente»; el agente del menú online lo rehace) y la ventana se titula «Vesperal Online».
