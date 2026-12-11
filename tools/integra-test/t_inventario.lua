-- Arnés del inventario y de los perfiles públicos de Vesperal Online:
--   * el menú online tiene «Inventario» en lugar de «Mi cuenta» y el retrato de arriba a la izquierda (con el marco) abre Mi cuenta;
--   * el inventario enseña lo comprado por categorías, con vista previa, y equipa / quita (equip_cosmetic) y elige mazo y baraja;
--   * la ficha de otro jugador (online/profileview.lua) se abre desde la clasificación, la sala, el resultado y el panel de amigos,
--     con sus cosméticos (get_public_profile, 0035) y, si el servidor aún no la tiene, con get_profile + get_cosmetics.
-- Uso: SRV=<repo del servidor> texlua t_inventario.lua [shots]     (capturas en /tmp/inv-*.png)
dofile("./lovestub.lua")
dofile("./rec.lua")
math.randomseed(7)
local app = dofile("./appstub.lua")
REC.patch()
local FS = dofile("./fakeserver.lua")
local ME = FS.ME
local Lang = require("idioma")
pcall(Lang.set, "es")
app.data.options.language = "es"
app.data.oro = 3000
package.loaded["online.auth"] = {userId = function() return ME end, loggedIn = function() return true end, username = function() return "aria" end,
    on = function() end, setProfile = function() end, verifying = function() return false end, profile = function() return {username = "aria"} end,
    email = function() return "aria@correo.es" end, noEmail = function() return false end, source = function() return "launcher" end, signOut = function() end}
package.loaded["online.net"] = {reachable = true, available = function() return true end, update = function() end}
package.loaded["online.config"] = {ok = function() return true end}
package.loaded["online.sync"] = {state = "ok", synced = true, pullSoon = function() end, update = function() end, pending = function() return 0 end}
package.loaded["online.api"] = FS.api()
local Api = package.loaded["online.api"]

-- tienda: algunos objetos ya son míos
local DATA = dofile("./shopdata.lua")
local OWN = {"frame:brasas", "frame:laurel", "frame:umbral", "title:vigia", "title:recien_llegado", "nameplate:brasas", "nameplate:arcana",
    "emblem:llama", "emblem:corona", "background:hoguera", "background:torre_luna", "phrase:buena_baza", "card_back:brasas",
    "card_back:marea", "poker_back:dorada", "foil_style:holo", "entry_fx:brasas", "win_fx:confeti", "deck:ember", "poker_deck:dorada"}
local own = {}
for _, id in ipairs(OWN) do own[id] = true end
local byId = {}
for _, it in ipairs(DATA.items) do byId[it.id] = it; if own[it.id] then it.owned = true end end
local EQ = {frame = "frame:brasas", title = "title:vigia", nameplate = "nameplate:brasas", emblem = "emblem:llama", background = "background:hoguera"}
local calls = {}
Api.get_shop = function(cb) cb(true, DATA) end
Api.get_cosmetics = function(ids, cb)
    local out = {}
    for _, id in ipairs(ids) do out[id] = id == ME and EQ or {frame = "frame:umbral"} end
    cb(true, out)
end
Api.equip_cosmetic = function(kind, id, cb)
    calls[#calls + 1] = "equip " .. kind .. " " .. tostring(id)
    EQ[kind] = id; cb(true, {equipped = EQ})
end
-- perfil público (0035) de Selene: con fondo, marco, placa, emblema, título, frase, dorsos y efectos
local SELENE = {id = "u-b", username = "selene", display_name = "Selene", avatar_path = nil, is_bot = false, created_at = "2026-11-02T10:00:00Z",
    cosmetics = {frame = "frame:laurel", title = "title:rey_farol", nameplate = "nameplate:arcana", emblem = "emblem:corona",
        background = "background:torre_luna", phrase = "phrase:buena_baza", card_back = "card_back:marea", poker_back = "poker_back:dorada",
        foil_style = "foil_style:holo", entry_fx = "entry_fx:brasas", win_fx = "win_fx:confeti"},
    items = {["title:rey_farol"] = {id = "title:rey_farol", kind = "title", name = "Rey del farol", rarity = 3},
        ["phrase:buena_baza"] = {id = "phrase:buena_baza", kind = "phrase", name = "¡Buena baza!", rarity = 1}},
    stats = {rating = 1640, wins = 40, losses = 12, games = 52, win_pct = 77, league = "Oro", rank = 1},
    friendship = "accepted", is_friend = true, is_self = false, presence = {where = "lobby", room_id = "room-x"}}
local PUBLIC = true
Api.get_public_profile = function(uid, username, cb)
    calls[#calls + 1] = "get_public_profile " .. tostring(uid or username)
    if not PUBLIC then cb(false, nil, {status = 404, code = "PGRST202"}); return end
    if uid == "u-b" or username == "selene" then cb(true, SELENE)
    elseif uid == ME then cb(true, {id = ME, username = "aria", display_name = "Aria", cosmetics = EQ, items = {},
        stats = {rating = 1290, wins = 12, losses = 7, league = "Plata", rank = 2}, friendship = "none", is_self = true})
    else cb(true, {id = uid, username = tostring(uid), display_name = "Brisa", cosmetics = {frame = "frame:umbral"}, items = {},
        stats = {rating = 1100, wins = 3, losses = 3, league = "Plata"}, friendship = "none", presence = nil}) end
end
local legacyCalls = 0
Api.get_profile = function(uid, cb)
    legacyCalls = legacyCalls + 1
    cb(true, {id = uid, username = "corvo", display_name = "Corvo", frame_item = "frame:laurel", title_item = "title:vigia",
        stats = {rating = 1205, wins = 8, losses = 9, league = "Plata"}, friendship = "none", presence = {where = "offline"}})
end
Api.leaderboard = nil
Api.rpc = function(name, args, cb)
    if name == "leaderboard" then
        cb(true, {{rank = 1, id = "u-b", username = "selene", display_name = "Selene", rating = 1640, wins = 40, losses = 12, league = "Oro",
            cosmetics = SELENE.cosmetics},
            {rank = 2, id = ME, username = "aria", display_name = "Aria", rating = 1290, wins = 12, losses = 7, league = "Plata", cosmetics = EQ}})
    else cb(false, nil, {status = 0, code = "offline_test"}) end
end

local On = require("online")
app.scenes = {}
On.registerScenes(app.scenes)
for _, e in ipairs(On.errors) do print("error al registrar escena: " .. e) end
assert(#On.errors == 0, "escenas online sin cargar")
assert(app.scenes.online_inventory, "la escena online_inventory debe estar registrada")
local shots = arg[1] == "shots"
local errors = {}
local function check(cond, msg) if not cond then errors[#errors + 1] = "FALLO: " .. msg end end
local cur, curName
app.went = nil
function app:go(name, args) self.went = {name, args} end
local function enter(modname, args, sceneName)
    cur, curName = require(modname), sceneName or modname
    app.sceneName = sceneName or modname:match("[^.]+$")
    app.scene = cur
    app.went = nil
    app.modal = nil
    local ok, err = pcall(cur.enter, app, args)
    if not ok then errors[#errors + 1] = curName .. ".enter: " .. tostring(err) end
end
local Ov = require("online.overlay")
Ov.install(app)
local function draw()
    REC.reset(); app.hits = {}; app.blockHover = Ov.blocks()
    local ok, err = xpcall(cur.draw, debug.traceback, app)
    if not ok then errors[#errors + 1] = curName .. ".draw: " .. tostring(err) end
    if cur.overlay then pcall(cur.overlay, app) end
    local ok2, err2 = pcall(app.onlineDraw, app)
    if not ok2 then errors[#errors + 1] = "overlay.draw: " .. tostring(err2) end
    if app.modal then
        app.hits = {}
        local ok3, e3 = xpcall(app.modal.draw, debug.traceback, app)
        if not ok3 then errors[#errors + 1] = "modal: " .. tostring(e3) end
    end
end
local function frames(n, mx, my)
    for _ = 1, n do
        app.t = app.t + 1/30; CLOCK = app.t; app.dt = 1/30
        app.mx, app.my = mx or app.mx or 640, my or app.my or 360
        FS.now = FS.now + 1/30
        if cur.update then local ok, err = pcall(cur.update, app, 1/30); if not ok then errors[#errors + 1] = curName .. ".update: " .. tostring(err) end end
        pcall(Ov.update, app, 1/30)
        draw()
    end
end
local function shot(name)
    if not shots then return end
    draw()
    REC.dump("./" .. name .. ".log")
    os.execute("GAME=../../game python3 ./render.py ./" .. name .. ".log /tmp/" .. name .. ".png")
    os.remove("./" .. name .. ".log")
    print("captura /tmp/" .. name .. ".png")
end
local function click(id)
    for i = #app.hits, 1, -1 do local h = app.hits[i]; if h.id == id then h.fn(); return true end end
    return false
end
local function hasHit(prefix)
    for _, h in ipairs(app.hits) do if type(h.id) == "string" and h.id:sub(1, #prefix) == prefix then return h end end
end
local PV = require("online.profileview")
local Shop = require("online.shop")

-- 1. Menú: «Inventario» en la columna y el retrato (con marco) arriba a la izquierda
app.mode = "online"
enter("scenes.menu", {}, "menu")
frames(40)
check(hasHit("m_Inventario"), "el menú online debe tener el botón Inventario")
check(not hasHit("m_Mi cuenta"), "«Mi cuenta» ya no está en la columna del menú")
check(Shop.mine().frame == "frame:brasas", "el menú lee mis cosméticos (marco del retrato)")
assert(click("m_Inventario"), "pulsar Inventario")
check(app.went and app.went[1] == "online_inventory", "Inventario abre la escena online_inventory (" .. tostring(app.went and app.went[1]) .. ")")
app.went = nil
-- el retrato de arriba a la izquierda abre Mi cuenta (escena profile)
local chip
for _, h in ipairs(app.hits) do if h.x < 40 and h.y < 40 and h.w <= 80 then chip = h end end
check(chip ~= nil, "el retrato de arriba a la izquierda es pulsable")
if chip then chip.fn() end
check(app.went and app.went[1] == "profile", "el retrato abre Mi cuenta (" .. tostring(app.went and app.went[1]) .. ")")
shot("inv-menu")

-- 2. Inventario
local INV = require("online.scenes.inventory")
enter("online.scenes.inventory", {back = "menu"}, "online_inventory")
frames(30)
check(#INV._owned("frame") >= 3, "al menos 3 marcos comprados (" .. #INV._owned("frame") .. ")")
check(#INV._owned("deck") == 2, "mazo inicial + el comprado (" .. #INV._owned("deck") .. ")")
check(#INV._owned("poker_deck") == 2, "baraja clásica + la comprada")
check(#INV._owned("bundle") == 0, "los lotes no salen (su contenido sí)")
shot("inv-1-marcos")
-- equipar otro marco: dos pulsaciones (elegir y equipar) o el botón
assert(click("inv_item_frame:laurel"), "elegir el marco Laurel")
frames(10)
assert(click("inv_act"), "botón Equipar")
frames(10)
check(EQ.frame == "frame:laurel", "equipar un marco llama a equip_cosmetic (" .. tostring(EQ.frame) .. ")")
check(INV._equipped(app, "frame") == "frame:laurel", "el inventario ve el marco nuevo equipado")
-- quitarlo
assert(click("inv_act"), "botón Quitar")
frames(5)
check(EQ.frame == nil, "Quitar deja el marco vacío")
assert(click("inv_act"), "volver a equipar"); frames(5)
-- fondos (vista previa en la tarjeta de perfil)
assert(click("inv_cat_background"), "categoría Fondos")
frames(10)
assert(click("inv_item_background:torre_luna"), "elegir un fondo")
frames(15)
shot("inv-2-fondos")
assert(click("inv_act"), "equipar el fondo"); frames(5)
check(EQ.background == "background:torre_luna", "fondo equipado")
-- dorsos
assert(click("inv_cat_card_back"), "categoría Dorsos"); frames(10)
assert(click("inv_item_card_back:marea"), "elegir un dorso"); frames(15)
shot("inv-3-dorsos")
-- (0040) sin categoría de estilos de foil: cada copia foil tiene el suyo
check(not click("inv_cat_foil_style"), "no hay categoría Foil")
-- efectos: se ven en marcha
assert(click("inv_cat_entry_fx"), "categoría Entradas"); frames(20)
shot("inv-5-entrada")
-- títulos y placas
assert(click("inv_cat_nameplate"), "categoría Placas"); frames(15)
shot("inv-6-placas")
-- categoría vacía: lleva a la Tienda
assert(click("inv_cat_win_fx"), "categoría Victorias"); frames(5)
assert(click("inv_cat_emblem"), "categoría Emblemas"); frames(10)
-- mazos de duelo: se elige el de Vesperal Online (logic/mazo.lua)
assert(click("inv_cat_deck"), "categoría Mazos"); frames(10)
assert(click("inv_item_deck:ember"), "elegir el mazo Ember"); frames(5)
shot("inv-7-mazos")
assert(click("inv_act"), "usar el mazo"); frames(5)
local Mz = require("logic.mazo")
check(Mz.online(app.data).deck == "ember", "el mazo de Vesperal Online pasa a ser ember (" .. tostring(Mz.online(app.data).deck) .. ")")
assert(click("inv_cat_poker_deck"), "categoría Barajas"); frames(5)
assert(click("inv_item_poker_deck:dorada"), "elegir la baraja dorada"); frames(3)
assert(click("inv_act"), "usar la baraja"); frames(3)
check(Mz.online(app.data).poker == "dorada", "la baraja de póker online pasa a ser la dorada")
-- teclado: categorías arriba/abajo, objetos izquierda/derecha
INV.keypressed(app, "down"); frames(3)
check(INV._cats[INV.cat or 0] ~= nil, "las flechas cambian de categoría")
INV.keypressed(app, "escape")
check(app.went and app.went[1] == "menu", "Esc vuelve al menú")

-- 3. Ficha de otro jugador desde la clasificación
enter("online.scenes.leaderboard", {back = "menu"})
frames(20)
local row
for _, h in ipairs(app.hits) do if h.y > 150 and h.w > 600 and h.h > 40 and not row then row = h end end
check(row ~= nil, "fila de la clasificación pulsable")
if row then row.fn() end
frames(20)
check(app.modal ~= nil and PV.current and PV.uidOf(PV.current.who) == "u-b", "pulsar a Selene en la clasificación abre su ficha")
check(PV.current and PV.current.data and PV.current.data.cosmetics.background == "background:torre_luna", "la ficha trae sus cosméticos (get_public_profile)")
check(hasHit("pv_close") and hasHit("pv_full"), "la ficha tiene Cerrar y Ver perfil completo")
shot("inv-8-perfil-otro")
assert(click("pv_full"), "Ver perfil completo")
check(app.went and app.went[1] == "profile" and app.went[2].user_id == "u-b", "Ver perfil completo abre la escena profile de Selene")
check(app.modal == nil, "la ficha se cierra al ir al perfil completo")

-- 4. Perfil completo de otro jugador y Mi cuenta
enter("online.scenes.profile", {user_id = "u-b", back = "leaderboard"})
frames(30)
shot("inv-9-perfil-completo")
enter("online.scenes.profile", {back = "menu"})
frames(30)
check(hasHit("pf_inv"), "Mi cuenta lleva al Inventario")
shot("inv-10-mi-cuenta")

-- 5. Sala: pulsar a un miembro abre su ficha
FS.room = {room = {id = "room-1", code = "QWERTY", mode = "duel", host = ME, rules = {best_of = 3}, bet = 0, status = "lobby", max_players = 2},
    members = {FS.member(ME, 1), FS.member("u-b", 2)}, escrow_total = 0}
FS.room.members[2].cosmetics = SELENE.cosmetics
enter("online.scenes.lobby", {state = FS.room, back = "menu"})
frames(30)
local pvb = hasHit("pv_u-b")
check(pvb ~= nil, "en la sala, Selene es pulsable")
if pvb then pvb.fn() end
frames(15)
check(app.modal ~= nil and PV.current and PV.uidOf(PV.current.who) == "u-b", "la sala abre la ficha de Selene")
check(not hasHit("pv_full"), "en la sala no hay «Ver perfil completo» (no se sale de la sala)")
shot("inv-11-sala-ficha")
if app.modal then app.modal.outside(app) end
check(app.modal == nil, "pulsar fuera / Esc cierra la ficha")

-- 6. Resultado de una partida: la ficha del rival
local mD = FS.newMatch("m-inv", "duel", {ME, "u-b"}, {best_of = 1})
enter("online.scenes.match_result", {match_id = "m-inv", mode = "duel", back = "menu",
    result = {winners = {ME}, losers = {"u-b"}, reason = "surrender", mode = "duel"}, context = FS.context(mD)})
frames(200)   -- antes, el gran título de final (ui/endtitle.lua)
local rv = hasHit("pv_u-b")
check(rv ~= nil, "en el resultado, la ficha del rival es pulsable")

-- 7. Panel de amigos (encima de cualquier pantalla): Perfil abre la ficha sin salir de la pantalla
enter("online.scenes.ranked_queue", {mode = "ranked", back = "menu"})
frames(5)
local FP = require("online.friendspanel")
FP.openProfile(FP, app, "u-c", {})
frames(10)
check(app.modal ~= nil and app.went == nil, "el panel de amigos abre la ficha encima de la cola, sin cambiar de pantalla")
app.modal = nil

-- 8. Servidor sin 0035: get_profile + get_cosmetics
PUBLIC = false
PV.forget()
PV.open(app, {user_id = "u-d", username = "corvo"})
frames(5)
check(legacyCalls > 0 and PV.current.data and PV.current.data.cosmetics.frame == "frame:umbral", "sin get_public_profile se usa get_profile + get_cosmetics")
app.modal = nil
PUBLIC = true

-- 9. Inglés: nada sin traducir en el inventario ni en la ficha
pcall(Lang.set, "en"); app.data.options.language = "en"
local untranslated, outputs = {}, {}
local origTr = Lang.tr
Lang.tr = function(s)
    local r = origTr(s)
    -- (UI.userText / UI.userWidth miden y escriben con el idioma en "es" a propósito: textos de usuario o ya traducidos)
    if type(s) == "string" and Lang.lang ~= "es" then
        if r ~= s then outputs[r] = true
        elseif s:find("%a%a") and not s:find("^[%d%s%p]+$") then
            untranslated[s] = true
            if os.getenv("TRAZA") and s:find(os.getenv("TRAZA"), 1, true) then print(debug.traceback(s, 2)) end
        end
    end
    return r
end
local CATALOG = {}
for _, it in ipairs(DATA.items) do if it.data then CATALOG[it.data.name or ""] = true; CATALOG[it.data.text or ""] = true end end
enter("online.scenes.inventory", {back = "menu"}, "online_inventory")
frames(10)
for _, c in ipairs(INV._cats) do click("inv_cat_" .. c.kind); frames(4) end
click("inv_cat_win_fx"); frames(3)
for _, k in ipairs({"title", "phrase"}) do click("inv_cat_" .. k); frames(3) end
PV.open(app, {user_id = "u-b"}); frames(6); app.modal = nil
enter("online.scenes.profile", {back = "menu"}); frames(6)
enter("online.scenes.profile", {user_id = "u-b", back = "menu"}); frames(6)
enter("scenes.menu", {}, "menu"); frames(6)
Lang.tr = origTr
pcall(Lang.set, "es"); app.data.options.language = "es"
-- plantillas con números ya traducidas (I.f): «You have 2 of 7», «3 more in the Shop»...
local EN = dofile("../../game/lang_en_inventario.lua")
local pats = {}
for _, v in pairs(EN) do if v:find("%%d") then pats[#pats + 1] = "^" .. v:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%d", "%%d+") .. "$" end end
local function fromTemplate(s) for _, p in ipairs(pats) do if s:find(p) then return true end end end
local list = {}
for s in pairs(untranslated) do
    -- nombres y correos de usuario, frases (ya traducidas) y datos de prueba que no son del catálogo
    local skip = fromTemplate(s) or s:find("^@") or s:find("@") or s:find("^«") or s == "vigia" or s == "Flying · Lifesteal" or s == "Combo"   -- «Combo» es igual en inglés (la negrita lo pinta suelto)
    if not outputs[s] and not CATALOG[s] and not skip and s ~= "aria" and s ~= "Aria" and s ~= "Selene" then list[#list + 1] = s end
end
table.sort(list)
for _, s in ipairs(list) do print("SIN TRADUCIR: " .. s) end
check(#list == 0, #list .. " textos sin traducir al inglés")

print(string.format("inventario: errores=%d llamadas=%d", #errors, #calls))
for _, c in ipairs(calls) do if c:find("^equip") then print("  " .. c) end end
local seen = {}
for _, e in ipairs(errors) do if not seen[e] then seen[e] = true; print("  " .. e) end end
assert(#errors == 0, "hay errores en el inventario o en los perfiles")
print("INVENTARIO OK")
