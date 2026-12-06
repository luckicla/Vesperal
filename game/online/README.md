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
| `match_client.lua`, `match_ui.lua` | Cliente de partida reutilizable (sondeo, acciones, reconexión, plazo) y piezas de interfaz de partida (ligas, fotos, textos de error). |
| `scenes/match_duel.lua`, `match_result.lua`, `ranked_queue.lua`, `duel.lua` | Duelo y clasificatoria 1 contra 1: partida, resultado y cola. |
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

## Cliente de partida (`match_client.lua`) y duelo 1 contra 1

`match_client.lua` habla con la Edge Function `match` (`poll` / `act`) y se ocupa de lo pesado, para que la pantalla de cada modo
(duelo, clasificatoria, y más adelante cooperativo, relevos o todos contra todos) solo tenga que pintar y enviar acciones.

```lua
local MC = require("online.match_client")
local mc = MC.new{match_id = id, mode = "duel", fresh = true,       -- fresh=false: reconexión (solo se toma el estado actual)
    on_items    = function(items, mc) end,         -- eventos nuevos, en orden: {seq, kind, data, s}
    on_view     = function(view, meta, mc) end,    -- vista autoritativa de cada respuesta (ya filtrada para ti)
    on_status   = function(status, mc) end,        -- "connecting" | "playing" | "reconnecting" | "finished" | "error"
    on_finished = function(result, mc) end,        -- una vez, cuando ya se entregaron todos los eventos
    on_error    = function(code, mc) end}          -- errores sin remedio (no_member, match_not_found...)
mc:start()                                         -- y en cada fotograma: mc:update(dt)
mc:act({type = "end_turn"}, function(ok, code, data) end)   -- una acción a la vez; la respuesta ya trae eventos y vista
mc:surrender(cb)                                   -- vale aunque no sea tu turno (mejor de 3 o 5: toda la serie)
```

- **Sondeo con versión.** Pide `since` = último evento entregado y nunca entrega uno dos veces ni desordenado. Cada 1 s (2 s en tu turno,
  porque las respuestas a tus acciones ya traen todo). Las acciones llevan la versión que ves: si el servidor contesta `version_mismatch`
  (o cualquier 409/400 con resincronización) el cuerpo trae vista y eventos y se aplican solos; después de un error la pantalla ya está al día.
- **Reconexión.** Tras un fallo de red reintenta con espera creciente (1, 2, 4, 8 s) y `status = "reconnecting"` (`mc:offlineFor()` = segundos
  sin respuesta). Al volver recoge lo que se perdió. Una pantalla nueva abierta con `fresh = false` usa `since = -1`: solo recibe la
  vista actual (sin repetir la partida). Sin `match_id` se puede buscar con `Api.my_active_match(cb)`.
- **Plazo del turno.** `mc:remaining()` = segundos que quedan al jugador que debe actuar (reloj del servidor + reloj propio, sin saltos);
  `mc:myTurn()`; `mc:reacting()` (ventana de instantáneos del turno rival, `view.options.react`).
- **Datos.** `mc.view` (vista), `mc.meta` (`turn_user`, `deadline`, `finished`, `result`, `version`), `mc.context` (sala, normas y jugadores:
  nombre, foto, puntuación y liga; llega con el primer sondeo), `mc.you` (tu lado en el servidor, `"p"` o `"e"`), `mc.result`.
- **Presencia del rival (opcional).** `watch = {user_id}`: cada 8 s lee su presencia; `mc:isAway(user_id)` es true tras dos lecturas sin
  estar en partida.
- Utilidades: `MC.lanes(mapa)` (carriles `{["1"]=unidad|false}` a tabla numérica), `MC.normalize`, `MC.parseTime`.

**Contrato de eventos del duelo** (ver `supabase/README.md` del servidor). Cada evento trae `s`: lo que cambió en el tablero PÚBLICO desde
el evento anterior (vida, escudo, maná, carriles, artefactos, contadores de cartas, ronda y turno); `wait` son las pausas del motor;
`priv` son cambios de tu mano y tu mano de póker (solo los recibes tú); `game_start`, `game_end`, `match_end`, `react_start`, `react_end` y
`timeout` son de la serie. La mano del rival nunca llega: son cartas boca abajo.

**Escenas** (registradas en `init.lua`; todas con `Presence` y textos en `lang_en_duelo.lua`):

| Escena | Para qué | Argumentos |
|---|---|---|
| `match_duel` (alias `duel`) | Partida 1 contra 1. Reutiliza `scenes/combat.lua` (dibujado, interacción y efectos idénticos) con un conductor | `{match_id, room_id, mode = "duel"\|"ranked", back, fresh}`; sin `match_id` busca la activa. Es la escena que abre `modes.open` del registro de modos (el nombre `duel` es el que busca) |
| `match_result` | Ganador, marcador de la serie, cambio de puntuación animado con liga y apuesta ganada o perdida | `{match_id, mode, result, you, context, wins = {me, foe}, best_of, back}` (sin `result` lo pide con `Api.match_result`) |
| `ranked_queue` | Búsqueda de rival con animación y cancelar; al emparejar abre `match_duel` | `{mode = "ranked"\|"duel", back}` |

**Cómo encaja con el combate.** `scenes/combat.lua` tiene un gancho opcional `D` (conductor, `nil` en el juego normal, que sigue igual):
`Combat.enterOnline(app, driver)` con `driver = {run, f, foe, play, swap, revert, pokerPlay, endTurn, pass, busy, pause, pre, kindName}`.
El estado `f` lo reconstruye `match_duel` con los eventos (en orden, dentro de la corrutina del combate, con las mismas pausas) y se
reconcilia con la vista del servidor cuando acaba cada animación. Otro modo de partida con tablero (coop, relevos, FFA) puede usar
`MC` + el mismo conductor, cambiando solo cómo se traducen los eventos y la vista.

**Pruebas.** El servidor graba partidas completas del motor real y el cliente las reproduce en `match_duel` con `love` simulado
(sin desajustes en ninguno de los dos lados); ver `supabase/tests` del servidor y la nota del informe.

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

## Compilación Vesperal Online

Poner `ONLINE_BUILD = true` en `build.lua`: el juego arranca en `online_menu` (hoy un panel provisional con JUGAR
desactivado y «Próximamente»; el agente del menú online lo rehace) y la ventana se titula «Vesperal Online».
