# game/online: capa online de Vesperal

Implementa el cliente de `ONLINE.md` (el contrato manda sobre todo lo demás). Fase 1: red, sesión,
API, presencia, sincronización con el juego normal, pantalla de login y menú online.
Fase 2 (menú): menú online, sala previa, amigos, perfil y clasificación dentro del juego. Las pantallas de cada modo las hacen otros agentes y se enganchan en el registro de modos (ver «Modos»).

## Archivos

| Archivo | Para qué |
|---|---|
| `build.lua` | `ONLINE_BUILD` (marca de compilación; el modo lo decide `appmode.lua`). |
| `config.lua` | `URL` y `ANON_KEY` (clave **publishable** `sb_publishable_...`, pública y no JWT; ya rellenas con el proyecto de Vesperal Online) y lectura de `VESPERAL_SUPABASE_URL` / `VESPERAL_SUPABASE_KEY`. La clave va solo en la cabecera `apikey`; `Authorization: Bearer` lleva únicamente el `access_token` del usuario. La secreta (`sb_secret_...`) jamás va en el juego (se rechaza). El acceso es con nombre de usuario (o correo) y contraseña: sin OAuth. Vacías = todo lo online queda apagado. |
| `json.lua` | `decode` (usa el de `mods.lua`), `encode`, `null`, `array({})`, `try(texto)`. |
| `net.lua` | HTTPS asíncrono con cola, reintentos y tiempos máximos. |
| `auth.lua` | Sesión: archivo del launcher, renovación, login por nombre o correo (el nombre se convierte en un correo interno `<nombre>@u.vesperal.invalid`; si la cuenta tiene correo real se usa la RPC `login_email`), registro solo con nombre y contraseña, `nameAvailable` (RPC `username_available`), `setEmail` (RPC `set_account_email`) y cierre. |
| `api.lua` | Todas las RPC y Edge Functions del contrato, con callbacks. |
| `presence.lua` | Latido: RPC `pulse` (servidor 0046) cada 30 s (10 s con el panel de amigos a la vista) que trae también amigos, invitaciones y trueques solo si cambian; con un servidor viejo, `heartbeat` cada 15 s. En partida no late: la consulta larga de la partida renueva la presencia. Medición de peticiones: `tools/integra-test/t_peticiones.lua`. |
| `sync.lua` | Sincronización con el juego normal (estado, cola de pendientes, compras del Bazar, expediciones) y de los mazos propios de Vesperal Online (`save_online_decks`). |
| `ui.lua` | Avatar, punto de estado, ficha de conexión (`UI.chip`, solo en las pantallas de Vesperal Online) y texto de usuario sin traducir. |
| `scenes/login.lua` | Pantalla de login. |
| `mainmenu.lua` | Menú de Vesperal Online: es `scenes/menu.lua` (el del juego) con su columna online: Jugar, Bazar, Tienda, Álbum, Amigos, Clasificación, Mi cuenta, Opciones y Salir; logotipo `art/ui/logo_online.png`. Escena `menu`. |
| `scenes/lobby.lua` | Sala previa común a todos los modos (jugadores, normas, código, invitar, expulsar, cuenta atrás). |
| `loadout.lua` | Mazo y baraja de póker de cada jugador en la sala (servidor 0037, `room_set_loadout`): chip en cada fila (caja de su baraja de póker, tipo de mazo y cartas), panel «Elegir mazo» encima de la sala (mazo online guardado, mazo temporal, barajas compradas) y editor del mazo temporal con las normas de la sala (10-17 cartas, copias, rareza máxima; «Guardar también como mi mazo»). Bloqueado con aviso si el anfitrión fija mazo o baraja. Lo usan la sala previa y la inscripción de torneos. Prueba: `tools/integra-test/t_sala_mazos.lua`. |
| `versus.lua` | Presentación «VS» común antes de cada partida online (duelo rápido, clasificatoria, duelo de sala, torneo, cooperativo, relevos y todos contra todos): fichas de perfil (`Cos.profileCard`: retrato con marco, nombre, placa, emblema, título, liga y puntuación) que entran con fuerza, «VS» (`art/ui/vs.png`; sin él, uno provisional con la letra de títulos) con temblor, destello, onda y chispas, los retratos vuelan a su sitio en la mesa y cuenta atrás 3-2-1. Disposición: duelo y equipos a dos columnas (tu lado a la izquierda; en el cooperativo, el grupo contra el guardián del mapa), todos contra todos en triángulo (3), rombo (4) o elipse (5+). Saltable con clic / Espacio tras 1 s; sin movimiento, fundidos. Bloquea la entrada y los eventos de la escena mientras dura (el servidor da 4 s más en el primer plazo: `supabase/functions/_shared/intro.ts`). Una vez por partida (no al reconectar). Prueba: `tools/integra-test/t_versus.lua [shots]`. |
| `waitscreen.lua` | Pantalla de espera común (logo del modo, texto con puntitos y tiempo) con el botón **«Cancelar»** común (`onCancel`: rojo, debajo del tiempo; en la versión compacta, a la derecha o debajo), `W.escape` (Escape pulsa «Cancelar») y `W.confirm` (confirmación al abandonar una partida ya creada). |
| `scenes/friends.lua`, `scenes/profile.lua`, `scenes/leaderboard.lua` | Amigos, perfil (propio o ajeno) y clasificación. |
| `modes.lua` | Registro de modos (una tabla modo -> definición) y de normas editables. Ver «Modos». |
| `modepanel.lua` | Selector de modos de Jugar, desplegado en la columna del menú: arriba y destacadas las **partidas rápidas** (todo modo con cola: Duelo rápido y Clasificatoria entran ya en la cola), debajo los modos y, por modo, partida rápida (la primera), crear sala y unirse con código. |
| `social.lua` | Estado social compartido: amigos, solicitudes, invitaciones, búsqueda, sala actual. |
| `friendspanel.lua` | Panel de amigos reutilizable (búsqueda, lista, solicitudes, invitar). |
| `notices.lua` | Avisos de invitación (con Aceptar / Rechazar) sobre cualquier pantalla. |
| `avatars.lua` | Fotos de otros jugadores (descarga con caché; inicial si no hay foto). |
| `errors.lua`, `i18n.lua` | Textos de error del servidor en español; `I.tr` / `I.f` para frases compuestas. |
| `../lang_en_online_menu.lua` | Inglés de todo lo anterior (se carga con `Lang.add`). |
| `match_client.lua`, `match_ui.lua` | Cliente de partida reutilizable (sondeo, acciones, reconexión, plazo) y piezas de interfaz de partida (ligas, fotos, textos de error). |
| `scenes/match_duel.lua`, `match_result.lua`, `ranked_queue.lua`, `duel.lua` | Duelo y clasificatoria 1 contra 1: partida, resultado y cola. |
| `scenes/login.lua` | Escena actual. |
| `scenes/coop_game.lua` (alias `scenes/coop.lua`) | Partida cooperativa (ver «Modo cooperativo»). |
| `coop_client.lua`, `coop_ui.lua`, `coop_map.lua`, `coop_fight.lua`, `coop_stop.lua` | Cliente de red de la partida, piezas comunes, mapa con voto, combate y paradas (botín, hoguera, tienda, suceso, final). |
| `modes.lua` | Registro de modos. **Versión mínima de la rama o2-coop**: al fusionar, quedarse con el del menú online. |
| `scenes/login.lua`, `scenes/relay.lua` | Escenas actuales (relevos: ver «Modo relevos»). |
| `scenes/ffa.lua`, `ffa_client.lua`, `modes.lua` | Modo todos contra todos y registro de modos (ver la sección más abajo). |
| `shop.lua` | Modelo de la tienda online: `get_shop` + cosméticos míos, hora del servidor y cuentas atrás, `buy` (buy_offer / buy_item), `openPack` (open_pack_online), `equip`, `cosmeticsOf(ids)` (get_cosmetics, caché de 60 s). |
| `cosmetics.lua` | Cosméticos de perfil: rutas y carga de `game/art/cosmeticos/<tipo>/<id>.png`, avatar con marco, dorso, emblema, fondo y ficha de perfil con vista previa. `Cos.EXPECTED` lista el arte que se espera. |
| `scenes/shop.lua` | La tienda (carrusel de carteles, ofertas, cosméticos, lotes). Escena **`online_shop`** (ver abajo). |
| `scenes/shop.lua` | La tienda: tira HORIZONTAL con 19 secciones (destacado, ofertas, lotes, temporada y 11 tipos de cosméticos), cabeceras pegadas, pestañas, minimapa y panel de detalle con vista previa. Se desplaza con rueda, arrastre, teclado y botones laterales, con inercia. Escena **`online_shop`** (ver abajo). |
| `cosfx.lua` | Efectos de entrada y de victoria (recetas con `ui/fx.lua`), vista previa en la tienda, efecto en vivo (`Cosfx.entry/victory`, enganchado en `online/init.lua` y `scenes/match_result.lua`). |
| `cosdata.lua`, `../lang_en_tienda.lua` | Generados desde el catálogo 0026 del servidor: arte existente por id, lista de PNG propios esperados e inglés del catálogo y de la tienda. No editar a mano. |
| `modes.lua` | Registro mínimo de accesos (`M.acceso`): solo «Tienda». Al fusionar con el `modes.lua` del menú online, quedarse con el del menú y copiarle ese bloque. |
| `avatar_sync.lua` | La foto del juego (`perfil.png`) es la foto online: se sube al cambiarla, se borra al quitarla y se descarga en un ordenador sin foto (compara por hash; reintenta sin red). |
| `overlay.lua` | Panel de amigos superpuesto (Shift derecho en cualquier pantalla de Vesperal Online; no existe en el juego normal): invitar a tu sala o crear una de duelo, unirse, solicitudes. |
| `init.lua` | `require("online")`: registro de escenas y arranque. |
| `../lang_en_online.lua` | Inglés de todos los textos de esta carpeta (ya está en la lista de `idioma.lua`). |

Enganches en el resto del juego (todos mínimos y con `pcall`): `main.lua` (registro de escenas, arranque,
`love.update`), `save.lua` (avisa a `sync.onSave` tras guardar), 
`scenes/summary.lua` (`onRunPaid`) y `scenes/bazaar.lua` (solo la compra).

## Dos juegos, un ejecutable (`appmode.lua`, `app.mode`)

Al arrancar, `main.lua` decide `app.mode`: `"online"` si el launcher abre la ficha de Vesperal Online (`VESPERAL_START=online`) y
`"offline"` en cualquier otro caso (exe abierto a mano, Android, otra ficha). Son dos juegos que solo comparten los datos
personales (colección, oro, mazos, ajustes, foto), que ya se guardan en la misma carpeta y se sincronizan con el servidor.

- **Vesperal (offline):** ninguna escena online se registra (no se puede llegar a ellas) y no se instala el panel de amigos
  (Shift derecho), los avisos de invitación, la ficha de conexión del menú ni el botón de amigos del móvil. Por debajo sigue la
  sincronización silenciosa si hay sesión del launcher (`sync.lua`, `avatar_sync.lua`) y la presencia «juego normal»
  (`presence.lua`). Sesión caducada y errores de red no se muestran. El menú y el combate dibujan exactamente lo mismo que en la
  1.0.27 menos la ficha (`tools/integra-test/t_offline_menu_rec.lua`, `t_offline_rec.lua`).
  Las frases en inglés de `lang_en_online.lua` no pisan las del juego normal (`idioma.lua`).
- **Vesperal Online:** ventana «Vesperal Online» con `art/vesperal-online-icon.png` (`app:applyBranding`), pantalla inicial = menú
  online (o inicio de sesión), sin menú normal ni expediciones (esas escenas no se registran: `Mode.EXPEDITION`) y `app:go("menu")`
  lleva al menú online. Álbum, Mazo y Opciones se abren desde el pie del menú online y vuelven a él. «Volver» (Esc) y «Salir del
  juego» abren la confirmación de salir de tres pasos del menú principal (`scenes/menu.lua: quitModal`) y cierran el juego.
- `app.go/switch` redirigen a la pantalla de inicio del modo cualquier escena que no exista en él (`route` en `main.lua`), así que
  nunca falla un `app:go` perdido. Si la capa online no carga, Vesperal Online se abre como el juego normal.
- Prueba: `tools/integra-test/t_arranque.lua` (escenas alcanzables en cada modo, título, icono, Shift derecho, sin red).

## Mazos propios de Vesperal Online (`logic/mazo.lua`, `sync.lua`)

Colección, oro, ajustes, foto y barajas compradas son de la cuenta (compartidos). El **mazo de 17 cartas** y la **baraja elegida**
(héroe y póker) de Vesperal Online son propios y no se comparten con el juego normal.

- Local: `d.online = {mazo, mazoOff, deck, poker}` (en `perfil.dat`). Un único acceso: `Mz.data(app)` devuelve el perfil
  en el juego normal (todo igual que siempre) y `d.online` en Vesperal Online. `d.online` hereda por metatabla el resto del perfil
  (colección, foils...), así `Mz.add/remove/auto/ensure/available/pool` sirven tal cual para los dos. La primera vez es una **copia**
  del mazo actual (sin cartas de mods) y a partir de ahí es independiente. Las cartas de mods no entran en el mazo online
  (`Mz.available` da 0): el servidor solo conoce las del juego. `Mz.ensure` devuelve cuántas cartas quitó por no tenerlas.
- Álbum (pestañas Mazo y Barajas): en online edita `d.online`; en Barajas hay «Usar en Vesperal Online» para elegir la baraja de póker.
- Servidor (0025): `inventory.online_decks` `{mazo, deck, poker}`; `get_my_state().inventory.online`; `save_online_decks(decks)`
  (mismas reglas que `save_inventory`; no toca los del juego normal). `save_inventory` y `inventory.decks.mazo` siguen siendo los del juego normal.
  Todas las partidas online (duelo, clasificatoria, cooperativo, relevos, todos contra todos y torneos) leen el mazo de `_member_spec`, que ahora usa el online.
- `sync.lua`: los mazos online viajan en su propia cola (`online_decks`) y firma; el servidor manda: al sincronizar sustituye `d.online`
  (también desde el juego normal, para tenerlos al abrir Vesperal Online). Si el servidor no los tiene aún y hay copia local, se suben.
  Si la colección nueva obliga a quitar cartas del mazo online, se avisa («Tu mazo online tenía cartas que ya no tienes») y se sube el corregido.
- Pruebas: `tools/integra-test/t_mazos_online.lua` (offline no cambia, copia inicial, independencia en los dos sentidos, otro ordenador,
  colección compartida) y `t_capturas_mazos.lua` (réplicas del Álbum).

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
  (Android), `Auth.signIn(nombre_o_correo, clave, cb)`, `Auth.signUp(nombre, clave, correo_opcional, cb)`, `Auth.nameAvailable(nombre, cb)`, `Auth.setEmail(correo, clave, cb)`, `Auth.signOut`; la sesión se guarda en `online_session.dat` (ofuscada, fuera de `perfil.dat`).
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
Presence.registerScene("friends", "online", function(app) return "Mirando sus amigos" end)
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
- **Consulta larga y presencia.** Con long-polling se pide `wait = 45` (un servidor que solo acepte 25 responde a los 25). Si se pierde la
  respuesta de una acción, `mc:resync()` hace una consulta corta en paralelo (la larga no despierta por cambios propios). La presencia del
  rival (`watch`, `get_profile`) solo se mira cuando su turno lleva 20 s sin novedades (antes, cada 8 s toda la partida).
- **Juego optimista (`scenes/match_duel.lua`, también en relevos).** La jugada propia (carta, deshacer, baza) se ensaya sobre una copia
  del tablero con `logic/fight.lua`; si no roba, baraja, tira dados, toca la mano del rival ni acaba el duelo, se anima ya sobre el
  tablero y la acción sale a la vez. Los eventos del servidor se casan por firma (tipo, lado, carril, cantidad, carta) y no se repiten;
  si el servidor rechaza o cuenta otra cosa, lo que queda en cola se aplica sin animar y se toma su vista (la carta vuelve a la mano con
  aviso). Lo no predecible solo adelanta la carta hacia su destino (`Combat._pending`). Tras acciones predichas se pueden encadenar
  más (salen de una en una). Necesita los contadores `sim` y `uid` de la vista (servidor nuevo); con uno viejo predice a partir del
  primer `turn` visto y no predice jugadas que creen cartas nuevas. `S.OPTIMISTIC = false` lo apaga. Prueba: `tools/integra-test/t_optimista.lua`.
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
`Combat.enterOnline(app, driver)` con `driver = {run, f, foe, play, swap, revert, pokerPlay, endTurn, pass, undo, busy, pause, pre, kindName}` (`undo(uid)`: devolver a la mano la última carta jugada este turno, acción `undo` del servidor; regla en `logic/fight.lua`, `F.undo`).
El estado `f` lo reconstruye `match_duel` con los eventos (en orden, dentro de la corrutina del combate, con las mismas pausas) y se
reconcilia con la vista del servidor cuando acaba cada animación. Otro modo de partida con tablero (coop, relevos, FFA) puede usar
`MC` + el mismo conductor, cambiando solo cómo se traducen los eventos y la vista.

**Rival automático (bots, migraciones 0027 y 0042 del servidor).** Si no aparece nadie en la cola, el servidor empareja con un bot tras una espera que depende de la gente conectada (7 s con el servidor vacío, hasta 24 s con mucha gente).
El cliente no cambia nada del flujo: la cola llega a `matched` y se abre `match_duel`. El bot sale en `context.players` con su nombre,
`avatar_path = nil` y `avatar_art` (un retrato que ya existe en `art/retratos/`): `MU.avatarPath(uid, avatar_path, avatar_art)` lo usa
(`MU.artAvatar` solo acepta `art/retratos/*.png` que existan). Sus turnos llegan como los de cualquier rival. En `match_result`, con
`result.vs_bot` sale «Rival automático: esta partida no cambia tu puntuación.» (no mueve Elo ni oro). Prueba:
`tools/integra-test/t_bots.lua` (`SRV=<repo servidor> texlua t_bots.lua [shots]`).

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

## Modo cooperativo

Escena `coop_game` (también registrada como `coop`, que es el nombre que busca el `modes.lua` del menú). La abre la sala
previa con `app:go("coop_game", {match_id, room | room_id, members | state.members, back = "menu"})`.

- **Red** (`coop_client.lua`): un solo cliente por partida. `poll {since}` cada 1,1 s (2,2 s tras un rato sin cambios, 5 s si
  la ventana no tiene foco) y `act {version, action}` con cola de una acción; el servidor manda la vista ya hecha para
  este jugador (`view`) y los eventos para animarla. Un 409 trae la vista actual y se adopta sin más. Sin conexión:
  `status = "reconnecting"`/`"stale"`, aviso arriba y reintentos; al volver, el siguiente poll recupera todo.
  La vista manda siempre: los eventos solo se usan para animar (con retardos legibles, no en el mismo fotograma).
- **Acciones**: `vote{row}`, `play{index,uid,target}`, `poker_swap{idx}`, `poker_play`, `poker_revert`, `pass{index,to,uid}`,
  `end_turn`, `loot_card{index}` (0 = saltar), `loot_relic{id}`, `rest_do{option,card}`, `rest_pick{index}`,
  `buy{kind,index|card}`, `shop_done`, `event_vote{index}`, `event_sub{index}`, `event_continue`, `abandon`, `resume`.
- **Pantallas**: mapa con voto por burbujas (`coop_map`), mesa de combate (`coop_fight`: la misma que el duelo más una
  columna de placas con los compañeros; pulsar una placa mira su mesa; «Pasar esta carta» y luego una placa), botín con orden
  de reliquias, hoguera (reutiliza `scenes/rest` con una aplicación proxy), tienda, suceso votado y final (`coop_stop`).
- Solo se usa arte que ya existe en `game/art/`; los avatares de los compañeros se bajan con `Api.avatar_download`
  (necesitan `avatar_path` en `members`).
- Pruebas sin LÖVE: `scripts/coop-preview/` en el repositorio del servidor (generador de vistas reales, cliente falso de
  LÖVE y renderizador PIL; ver su cabecera) y `scripts/test-coop-client.lua`.
## Modo relevos (`scenes/relay.lua`)

Dos equipos, una mesa de duelo 1 contra 1 por pareja (mínimo 4 jugadores, de 2 a 6 por equipo). Tras cada ronda las
mesas giran con una animación y cada jugador continúa la partida que dejó su compañero (hereda tablero, mano, maná,
vida, mazo y baza de póker de esa silla). El servidor lo lleva todo (`supabase/functions/_shared/relay_engine.ts`); el
cliente solo pinta la vista y envía acciones.

| Archivo | Para qué |
|---|---|
| `scenes/relay.lua` | Escena: orquesta tu mesa a pantalla completa, la vista general, la rotación, el aviso «Heredas esta partida» y el resultado. Entrada: `app:go("relay", {room_id, match_id, members, state, room, back})` (lo que pasa `Modes.open` de la sala previa; si falta algo lo pide con `room_state`). `Tab` alterna mesa/vista general. |
| `relay_client.lua` | Adaptador sobre `api.lua` (`match_poll` cada 1 s, `match_act` con reintento de `version_mismatch`). No existe `match_client.lua` en esta rama: si llega, esta escena solo necesita `viewSeq`, `view`, `drain()`, `act()`, `remaining(i)`, `pending()`, `update(dt)`, `fails`. |
| `relay_duel.lua` | Adaptador de relevos para la escena de duelo online: tu mesa se juega con `scenes/match_duel.lua` + `scenes/combat.lua` (el mismo combate del juego). |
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
## Modo todos contra todos (FFA)

Partida de 3 a 8 jugadores: `scenes/ffa.lua` (pantalla), `ffa_client.lua` (adaptador sobre `api.lua`) y `modes.lua` (registro
de modos). Las reglas están en `game/logic/ffa.lua` (el mismo archivo lo usa el servidor, ver `supabase/README.md`).

- **Abrir la partida** (lo hace la sala cuando `room_start` crea la partida de un `ffa`):
  `Modes.open(app, "ffa", {match_id = ..., room_id = ..., members = {{user_id, username, display_name, avatar_path}, ...}, back = "menu"})`.
  Sin `members`, la escena los pide con `Api.room_state(room_id)`; las fotos se bajan con `Api.avatar_download` (si falta, retrato por defecto).
- **Cliente** (`ffa_client.lua`): `Client.new(match_id)`; `c:update(dt)` consulta cada 1 s (nunca dos a la vez, con espera creciente
  tras un fallo de red); `c:send(action, cb)` manda una acción con la versión actual (`cb(ok, code, mensaje)`; en un 409 aplica solo la
  vista nueva del servidor y devuelve `version_mismatch`); `c:takeEvents()` entrega cada evento una sola vez (se descarta el
  historial de la primera respuesta y los repetidos por `seq`); `c:remaining()` = segundos del turno según el plazo del servidor.
  `view.sides[i].lanes` llega como tabla por carril (`laneList` conserva la lista). En pruebas se pasa `{transport = {poll, act}}`.
- **Acciones** (todas llevan `foe` = número del jugador al que apuntas): `play {index, uid, target}`, `poker_swap {idx}`, `poker_play`,
  `poker_revert`, `end_turn`, `surrender`. Los objetivos de cada carta salen de `view.options` (`"p"` = tú, `"e"` = el rival apuntado).
- **Pantalla**: arriba una ficha por rival (retrato, nombre, vida, mano, bajas y sus 4 carriles); pulsa una ficha, Tab o las flechas
  para cambiar a quién apuntas (con `target = "ring"` no se elige). El centro es la mesa del combate: la del rival apuntado y la tuya,
  con los mismos objetivos dorados, arrastrar y soltar y póker. Izquierda: rival apuntado (su retrato es el objetivo de los
  hechizos al héroe), guardia y registro; derecha: ronda, turno, plazo, bote, fin de turno y baza. Al caer alguien su ficha se
  apaga con animación; si caes tú sigues viendo la partida; al final sale la clasificación con el reparto del bote.
- **Presencia**: `where = "match"` con `room_id` mientras dura la escena.
- **Solo hay arte que ya existía** (`art/iconos`, `art/retratos/jugador.png`, fotos de perfil, cartas): no se ha creado ningún sprite.
- **Pruebas**: `texlua scripts/test-ffa-client.lua <game>` (en el repo del servidor) usa `api.lua`/`net.lua` reales contra un servidor falso
  con el motor FFA de verdad.

### Registro de modos (`modes.lua`)

Versión mínima para que la sala sepa qué escena abre cada modo y qué reglas puede editar el anfitrión:
`Modes.register{id, name, desc, icon, min_players, max_players, bet, scene, rules = {{key, label, kind = "stepper"|"toggle"|"choice",
min, max, step, default, suffix, options, help}}}`, `Modes.get(id)`, `Modes.list()`, `Modes.defaultRules(id)`, `Modes.cleanRules(id, rules)`
y `Modes.open(app, id, params)`. Hoy solo trae la entrada `ffa`; la parte del menú puede ampliar este archivo con el resto de
modos o sustituirlo conservando esas funciones.
## Tienda online y cosméticos de perfil

- **Escena `online_shop`.** El archivo es `scenes/shop.lua`, pero ya existe la escena `shop` (tienda de las expediciones), así que
  `Online.SCENE_NAMES = {shop = "online_shop"}` la registra con otro nombre. Se abre con
  `app:go("online_shop", {tab = "home" | "offers" | "frame" | "title" | "card_back" | "emblem" | "background" | "bundle", back = "menu"})`.
  `app:go("online_shop", {tab = <id de sección>, select = <id de objeto>, back = "menu"})`. Secciones: `featured`, `daily`, `weekly`, `bundle`, `season`, `frame`, `title`, `card_back`, `poker_back`, `poker_deck`, `deck`, `emblem`, `background`, `nameplate`, `foil_style`, `entry_fx`, `win_fx`, `phrase`, `bazaar` (los antiguos `home`, `offers` y `bundle` siguen valiendo).
  El botón «Tienda» del menú online tiene que abrir **`online_shop`**, no `shop`.
- **Qué hay.** Una tira horizontal larga con 19 secciones (Destacado con cartel grande, Ofertas del día y de la semana con cuenta atrás, Lotes, Temporada, Marcos,
  Títulos, Dorsos de carta y de póker, Barajas de póker, Mazos, Emblemas, Fondos, Placas de nombre, Estilos de foil, Efectos de entrada y de victoria, Frases de sala y el cartel del Bazar). Tarjetas de varios tamaños;
  se recorre con la rueda (la vertical también), arrastrando, con las flechas / Inicio / Fin / Re Pág / Av Pág / Tab y con los botones laterales, con inercia suave. Las cabeceras de sección quedan pegadas al borde izquierdo mientras su sección está a la vista;
  las pestañas de arriba y el minimapa de abajo saltan a cada sección. El panel inferior enseña el objeto que tocas (o el seleccionado) puesto en tu perfil (dorsos, foil y efectos tienen su propia vista previa; los efectos se repiten solos y hay botón «Repetir»).
  Los sobres no se venden en la tienda: solo hay carteles que llevan al Bazar. Comprar pide confirmación (`app:confirmBuy`) y termina con una animación «¡Es tuyo!» (con «Equipar ahora»); los cosméticos se equipan con `equip_cosmetic`. Fuera de temporada, el objeto sale atenuado y sin botón de compra.
- **Efectos de partida.** `cosfx.lua`: el efecto de entrada equipado sale al sentarte a una partida (`Online.update`, al pasar a una escena de `MATCH_SCENES`) y el de victoria al ganar (`match_result`). Los estilos de foil ya no son cosméticos: cada copia foil tiene el suyo (`data/foilstyles.lua`). Con «sin animaciones» no se lanzan.
- **Pruebas.** `tools/integra-test/t_tienda3.lua` (rueda, arrastre, teclado, pestañas, compra, equipar, lote, Bazar, inglés, sin sesión, efectos): `SRV=<repo servidor> texlua t_tienda3.lua [shots]`; el escaparate de prueba (`shopdata.lua`) sale de `get_shop()` de la migración 0026.
- **Autoridad del servidor.** El cliente solo enseña lo que manda `get_shop()` y envía `expected_price`; el servidor cobra, entrega y
  responde `price_changed`/`not_in_offer` si algo cambió (la tienda se vuelve a leer sola). Oro, barajas y cosméticos se actualizan con lo que devuelve el servidor.
- **Bazar online.** `scenes/bazaar.lua` admite `app:go("bazaar", {online = true, back = "online_shop", tab = "packs"})`: mismos sobres y
  la misma apertura 3D, pero el precio es el de hoy (con etiqueta de oferta) y el sobre lo abre el servidor (`open_pack_online`). Sin `online = true`
  el Bazar funciona exactamente igual que siempre (sigue usando `Sync.buyPack` si hay sesión).
- **Arte.** No se dibuja nada por código. Cada cosmético busca `game/art/cosmeticos/<carpeta>/<id>.png` (`marcos`, `dorsos`, `dorsos_poker`, `placas`, `emblemas`, `fondos`;
  títulos, frases, estilos de foil y efectos son texto o efectos del motor, sin PNG) con el id sin el prefijo (`frame:oro_viejo` -> `marcos/oro_viejo.png`). Si falta el PNG:
  marcos y dorsos enseñan el nombre y el borde de avatar / dorso de carta que ya existen; emblemas y fondos usan iconos y escenas que ya existen
  (ver `Cos.EXISTING`, generado en `cosdata.lua`). `Cos.EXPECTED` es la lista exacta de lo que falta por dibujar (83 PNG; la descripción de cada uno está en el documento de imágenes que se pide a ChatGPT).
  Formato: marcos cuadrados con el hueco central transparente (~76 %), dorsos 5:7, emblemas cuadrados, fondos 16:9.
- **Perfil público.** Los cosméticos equipados de otros jugadores se leen con `Shop.cosmeticsOf(ids, cb)` (`get_cosmetics`, hasta 50 ids). Quien
  pinte un perfil o una sala (amigos, sala previa, partida) puede usar `Cos.avatar`, `Cos.cardBack`, `Cos.emblem` y `Cos.profileCard`.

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

## Modos: cómo engancharse

El selector de modos del menú, la sala previa y la cola leen todo de `online/modes.lua`. Cada modo (`duel`, `ranked`, `coop`,
`relay`, `ffa`, `tournament`) tiene ya su definición (nombre, descripción, icono existente, límites de jugadores,
qué abre: crear sala / código / cola, normas por defecto y qué normas edita el anfitrión). Un modo sin escena
que no se puede cargar sale con su botón desactivado y el error queda en `Online.errors`, en la consola y en
`online_errores.log` (carpeta de guardado). No existe el rótulo «En preparación».

**Para activar un modo** (tu escena de partida):

1. Crea `game/online/scenes/<nombre>.lua` y añade `<nombre>` a `Online.SCENES` en `init.lua`.
2. Si `<nombre>` es uno de estos, el modo se activa solo: `duel` (también lo usa `ranked`), `coop`, `relay`, `ffa`,
   `tournament` (también valen los alias `online_<modo>`). Con otro nombre:
   `require("online.modes").define("coop", {scene = "mi_escena"})`.
3. La sala previa te abre con `app:go(nombre, args)`, `args = {mode, room, members, state, match_id, tournament_id,
   my_match_id, room_id, back = "menu"}`; `state` es lo que devuelve `room_state` (ya en `playing`;
   el servidor ha cobrado el escrow en `room_start`). La cola de Ranked y Duelo llega igual (sala ya en `playing`).
4. Presencia: la sala previa deja `Presence.set("match", ...)` puesto al empezar. Al salir de tu escena (final,
   abandono, error) llama a `require("online.presence").clear()` y vuelve con `app:go(args.back)`; no hay gancho
   de salida de escena, así que hay que limpiarlo en cada camino. Si tu escena es de torneo y quieres presencia
   propia, usa `Presence.set(where, detail, room_id)`.
5. Textos en español en el código y su inglés en tu propio `lang_en_*.lua`; se carga con
   `require("idioma").add("en", {...})` (ver `online/i18n.lua`). Para frases con números o nombres usa
   `I.f(fmt, ...)` (las palabras cortas solo se traducen si son el texto entero).

**Normas propias del modo** (aparecen en la sala previa, solo editables por el anfitrión):

```lua
local M = require("online.modes")
M.field("mi_norma", {label = "Mi norma", options = {{1, "Uno"}, {2, "Dos"}}, default = 1})  -- kind = "switch" para sí/no
M.define("relay", {fields = {"win", "rounds", "mi_norma"}, rules = {win = "team_hp", mi_norma = 1}})
```

`M.define(id, patch)` también crea modos nuevos (`label`, `desc`, `icon`, `players = {min, max, default, step, perTeam}`,
`entries = {"create","join","quick"}`, `queue = "<modo de cola>"`, `rules`, `fields`, `scene`). `icon` debe ser un
icono que ya exista en `art/iconos/`. El servidor es quien valida las normas (`room_update_rules`); la sala previa
solo muestra el error. `deck_rule = "draft"` no se ofrece porque el servidor aún lo rechaza.

**Amigos en tu escena**: `local FP = require("online.friendspanel"); local p = FP.new("miid")`; en `enter` llama a
`p:enter(app)`, en `draw` a `p:draw(app, x, y, w, h, ctx)` (`ctx = {room_id, members, inviteOnly, onJoin, onProfile}`)
y reenvía `mousepressed`, `mousereleased`, `textinput`, `keypressed`, `wheelmoved`. Los avisos de invitación
(`notices.lua`) salen solos sobre cualquier escena menos `combat`, `friends` y mientras `Presence.where == "match"`.
Para abrir un perfil: `app:go("profile", {user_id = id, back = "<tu escena>"})`.

No hay chat de frases fijas: el servidor no tiene RPC para ello. Si hiciera falta, iría en una migración
`server_patch/0009_menu.sql`; hoy esta parte no necesita ninguna.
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

Se abre con `app:go("tournament")` (lista) o `app:go("tournament", {room_id = ..., tournament_id = ..., back = "menu"})`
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
        back_args = {tournament_id = T, room_id = R, back = "menu"}})

Al terminar la partida, la escena de duelo debe volver con `app:go(args.back, args.back_args)`: el torneo se reanuda solo, el
cuadro se actualiza con animación y el ganador sigue (o se enseña la pantalla de campeón). Si el jugador no entra antes de `show_by`
(plazo de presentación), el servidor da la partida al rival.

**Pruebas y capturas** (sin LÖVE, desde la raíz del repositorio): `texlua tools/torneos-test/test_model.lua` (modelo y diseño con
cuadros del motor real), `texlua tools/torneos-test/test_scene.lua` (escena con servidor de mentira: crear, inscribirse, empezar,
avance, animación, duelo, campeón), `texlua tools/torneos-test/lint_i18n.lua` (frases sin traducir),
`sh tools/torneos-test/shots.sh [escenario...]` (imágenes en `/tmp/o2-torneos-*.png` con `love_stub.lua` + Chrome; el fondo animado se
sustituye por un degradado). Los cuadros de ejemplo salen de `node tools/torneos-test/gen_fixtures.mts`.

## Compilación Vesperal Online

El launcher abre el juego con `VESPERAL_START=online` (`appmode.lua`): arranca en el menú (`menu`, el del juego con la columna de
`mainmenu.lua`) o en el inicio de sesión, y la ventana se titula «Vesperal Online».
