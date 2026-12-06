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
| `scenes/login.lua`, `scenes/online_menu.lua`, `scenes/relay.lua` | Escenas actuales (relevos: ver «Modo relevos»). |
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

## Modo relevos (`scenes/relay.lua`)

Dos equipos, una mesa de duelo 1 contra 1 por pareja (mínimo 4 jugadores, de 2 a 6 por equipo). Tras cada ronda las
mesas giran con una animación y cada jugador continúa la partida que dejó su compañero (hereda tablero, mano, maná,
vida, mazo y baza de póker de esa silla). El servidor lo lleva todo (`supabase/functions/_shared/relay_engine.ts`); el
cliente solo pinta la vista y envía acciones.

| Archivo | Para qué |
|---|---|
| `scenes/relay.lua` | Escena: orquesta tu mesa a pantalla completa, la vista general, la rotación, el aviso «Heredas esta partida» y el resultado. Entrada: `app:go("relay", {room_id, match_id, members, state, room, back})` (lo que pasa `Modes.open` de la sala previa; si falta algo lo pide con `room_state`). `Tab` alterna mesa/vista general. |
| `relay_client.lua` | Adaptador sobre `api.lua` (`match_poll` cada 1 s, `match_act` con reintento de `version_mismatch`). No existe `match_client.lua` en esta rama: si llega, esta escena solo necesita `viewSeq`, `view`, `drain()`, `act()`, `remaining(i)`, `pending()`, `update(dt)`, `fails`. |
| `relay_table.lua` | Tu mesa (mismo aspecto y controles que el combate: arrastrar cartas, baza de póker, `Espacio` termina el turno). Reimplementa el dibujo del combate sobre la vista del servidor porque aquí no hay `driver.lua`. |
| `relay_overview.lua` | Todas las mesas en pequeño (con estado, reloj y quién juega), banquillo y animación de rotación (los retratos viajan de silla en silla). |
| `relay_hud.lua` | Retratos, nombres de equipo y marcador según la condición (`team_hp` barras de vida, `rounds` rondas ganadas, `last_table` mesas en pie). |
| `modes.lua` | Registro mínimo de modos de esta rama. **Al fusionar, quedarse con el `modes.lua` del menú online** (mismo subconjunto de API). |
| `modes_relay.lua` | Entrada de relevos en el registro y sus normas editables; `init.lua` lo carga. |

Normas editables de la sala (las valida el servidor): `win` (`team_hp`, `rounds`, `last_table`), `team_hp` (20-400), `rounds`
(1-20), `round_turns` (turnos por silla y ronda, 1-4, por defecto 2), `rotation` (`auto`, `fixed`, `random`), `turn_seconds`,
`bet`. Tamaño de los equipos: `max_players = 2 x jugadores por equipo` al crear la sala (`players.perTeam`, `step = 2`).
La sala previa abre la escena con el nombre `relay` (campo `scene` del modo).

Decisiones de diseño: la ronda dura `round_turns` turnos por silla (cada mesa juega a su ritmo y espera a las demás; el
servidor gira cuando todas terminan o vence el plazo, con 8 s de margen para la animación). Lo que se hereda es la silla
entera. Con 2 mesas gira un equipo por ronda (siempre cambias de rival); con 3 o más el giro es cíclico o al azar sin repetir
pareja. Con `last_table` las mesas caídas mandan a sus jugadores al banquillo y vuelven a entrar al girar si hay sitio.
Empate: las apuestas se devuelven. Quien deja pasar 2 plazos seguidos pasa a turnos de 6 s.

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

## Compilación Vesperal Online

Poner `ONLINE_BUILD = true` en `build.lua`: el juego arranca en `online_menu` (hoy un panel provisional con JUGAR
desactivado y «Próximamente»; el agente del menú online lo rehace) y la ventana se titula «Vesperal Online».
