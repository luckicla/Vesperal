-- Sincronización del juego normal con el servidor (ONLINE.md, sección 7).
--
--   * Con sesión, al abrir el juego: get_my_state() sustituye oro, colección, inventario,
--     ajustes y foto del perfil local. Las estadísticas offline NO se tocan.
--   * Al terminar una expedición del normal: submit_offline_run (el servidor decide cuánto
--     se acepta) y después se vuelve a leer el estado.
--   * Bazar con sesión: buy_pack / buy_item en el servidor.
--   * Estilos de foil (data/foilstyles.lua): con sesión los sortea SIEMPRE el servidor (0040). Tras leer el estado se piden
--     con get_foil_styles() y sustituyen a los locales (d.foilStyles); al abrir un sobre llegan con cada carta (foil_style).
--   * Sin conexión todo lo pendiente va a una cola guardada en disco (online_queue.dat) y se
--     envía cuando vuelve la red. Mientras haya pendientes no se sustituye el perfil local.
--   * Sin sesión, este módulo no hace nada.
--   * Los mazos de Vesperal Online (mazo de 17 cartas y baraja elegida, d.online, ver logic/mazo.lua) son propios y NO se
--     mezclan con los del juego normal: viajan aparte (inventory.online / save_online_decks); el mazo del juego normal sigue
--     yendo en inventory.decks.mazo / save_inventory. Colección, oro, ajustes, foto y barajas compradas son compartidos.
local Auth = require("online.auth")
local Api = require("online.api")
-- (los textos de online se cargan solo al usarlos: el juego normal no debe cargar sus diccionarios)
local I = setmetatable({}, {__index = function(_, k) return require("online.i18n")[k] end})

local Sync = {}
local Json_array = require("online.json").array
local needsImport, importCollection

Sync.state = "idle"        -- idle | loading | ok | pending | error
Sync.synced = false        -- ¿se leyó el estado del servidor en esta sesión?
Sync.cosmetics = nil       -- inventory.cosmetics del servidor (solo en memoria)
Sync.lastError = nil

local app
local queue = {}
local QFILE = "online_queue.dat"
local sigSettings, sigInventory, sigOnline
local dirtyAt = nil
local pulling, flushing = false, false
local pullWaiters = {}
local retryIn = 0
local pullSoonIn = nil
-- Contador de cambios hechos en local que el servidor ya tiene (compra de sobres, regalos...): una lectura que se pidió antes
-- de uno de ellos trae la colección vieja y NO se aplica (si no, las cartas recién obtenidas desaparecían hasta otra lectura).
local localGen = 0
local flushTimer = 0
local busyBuy = false

-- Opciones propias de cada dispositivo: nunca se sustituyen ni se suben.
local LOCAL_OPTIONS = {display = true, window = true, fullscreen = true, vsync = true, fps = true}

local function num(v) v = tonumber(v); if v and v == v then return v end end
local function truthy(v) return v == true or v == 1 or v == "true" end

-- Primer elemento si el servidor devolvió una lista de una fila.
local function unwrap(v)
    if type(v) == "table" and v[1] ~= nil and type(v[1]) == "table" and next(v, 1) == nil then return v[1] end
    return v
end

-- Cola de pendientes ----------------------------------------------------------
local function saveQueue()
    local Sv = require("save")
    pcall(function() love.filesystem.write(QFILE, Sv.encode({v = 1, items = queue})) end)
end

local function loadQueue()
    local Sv = require("save")
    local raw = love.filesystem.read(QFILE)
    if not raw then return end
    local ok, t = pcall(Sv.decode, raw)
    if not ok or type(t.items) ~= "table" then return end
    local n = 0
    for _ in pairs(t.items) do n = n + 1 end
    for i = 1, n do
        local it = t.items[i]
        if type(it) == "table" and type(it.kind) == "string" and type(it.uid) == "string" then queue[#queue + 1] = it end
    end
end

local function mine()
    local uid = Auth.userId()
    local out = {}
    for _, it in ipairs(queue) do if it.uid == uid then out[#out + 1] = it end end
    return out
end
function Sync.pending() return #mine() end

local function enqueue(kind, fields)
    local uid = Auth.userId()
    if not uid then return end
    -- ajustes, inventario y mazos online: solo importa lo último
    if kind == "settings" or kind == "inventory" or kind == "online_decks" then
        for i = #queue, 1, -1 do
            if queue[i].kind == kind and queue[i].uid == uid then table.remove(queue, i) end
        end
    end
    local it = {kind = kind, uid = uid}
    for k, v in pairs(fields) do it[k] = v end
    queue[#queue + 1] = it
    saveQueue()
end

-- Datos que se suben ---------------------------------------------------------
local function settingsPayload(data)
    local out = {}
    for k, v in pairs(data.options or {}) do
        local t = type(v)
        if not LOCAL_OPTIONS[k] and (t == "string" or t == "number" or t == "boolean") then out[k] = v end
    end
    return out
end

local function setOf(map)
    local out = {}
    for k, v in pairs(map or {}) do if v then out[k] = true end end
    return out
end

local function inventoryPayload(data)
    local mazo = {}
    for _, id in ipairs(data.mazo or {}) do mazo[#mazo + 1] = id end
    return {decks = setOf(data.decks), pokerDecks = setOf(data.pokerDecks), mazo = mazo}
end

-- Mazos de Vesperal Online (d.online): mazo (solo cartas del juego: el servidor no conoce las de los mods) y barajas elegidas.
-- nil si este perfil aún no tiene mazos online.
local function onlinePayload(data)
    local o = type(data) == "table" and rawget(data, "online") or nil
    if type(o) ~= "table" then return nil end
    local mazo = {}
    for _, id in ipairs(rawget(o, "mazo") or {}) do
        if type(id) == "string" and not id:find(":", 1, true) then mazo[#mazo + 1] = id end
    end
    return {mazo = Json_array(mazo), deck = rawget(o, "deck") or "starter", poker = rawget(o, "poker") or "clasica"}
end

local function sortedPairsString(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(t[k] == nil and t[tonumber(k)] or t[k]) end
    return table.concat(parts, ";")
end

local function signatures(data)
    local inv = inventoryPayload(data)
    local on = onlinePayload(data)
    return sortedPairsString(settingsPayload(data)),
        sortedPairsString(inv.decks) .. "|" .. sortedPairsString(inv.pokerDecks) .. "|" .. table.concat(inv.mazo, ","),
        on and (table.concat(on.mazo, ",") .. "|" .. on.deck .. "|" .. on.poker) or ""
end

-- Envío de la cola ----------------------------------------------------------------
-- Errores 4xx del servidor (salvo sesión, tiempo y límite de uso) no se arreglan reintentando.
local function definitive(err)
    local s = err and err.status or 0
    return s >= 400 and s < 500 and s ~= 401 and s ~= 408 and s ~= 429
end

local function sendNext(done)
    local list = mine()
    local it = list[1]
    if not it then return done(true) end
    local function remove()
        for i, q in ipairs(queue) do if q == it then table.remove(queue, i); break end end
        saveQueue()
    end
    local function handle(ok, data, err)
        if ok then
            remove()
            if it.kind == "run" then
                Sync.needPull = true
                -- el servidor tiene topes por expedición y por día: lo que no entra no se guarda en la cuenta (y la
                -- lectura que viene después lo quita también de aquí). Avisar en vez de que desaparezca sin más.
                local r = unwrap(data)
                if type(r) == "table" and truthy(r.clamped) and app and app.notify then
                    local T = require("ui.theme")
                    pcall(app.notify, app, I.tr("Tope de expediciones de hoy: parte del botín no se ha guardado en tu cuenta."), T.red)
                end
            end
            if it.kind == "online_decks" then Sync.onlineSaved(data) end
            return sendNext(done)
        end
        if definitive(err) then
            remove()
            -- el servidor no aceptó el mazo online: avisar (antes se perdía en silencio y al reiniciar volvía el viejo)
            if it.kind == "online_decks" and app and app.notify then
                local T = require("ui.theme")
                pcall(app.notify, app, I.tr("El servidor no ha aceptado tu mazo online."), T.red)
            end
            return sendNext(done)
        end
        done(false, err)
    end
    if it.kind == "run" then Api.submit_offline_run(it.run_id, it.rewards, handle)
    elseif it.kind == "settings" then Api.save_settings(it.data, handle)
    elseif it.kind == "inventory" then Api.save_inventory(it.decks, handle)
    elseif it.kind == "online_decks" then
        -- (al leer la cola de disco se pierde la marca de lista: una lista vacía iría como objeto)
        local mz = {}
        for _, id in ipairs(type(it.decks) == "table" and it.decks.mazo or {}) do mz[#mz + 1] = id end
        if type(it.decks) == "table" then it.decks.mazo = Json_array(mz) end
        Api.save_online_decks(it.decks, handle)
    else remove(); sendNext(done) end
end

local flushWaiters = {}
function Sync.flush(cb)
    -- ya enviando: se espera a que termine ese envío (y luego se manda lo que quede)
    if flushing then
        if cb then flushWaiters[#flushWaiters + 1] = function() Sync.flush(cb) end end
        return
    end
    if #mine() == 0 then if cb then cb(true) end; return end
    if not Api.available() then if cb then cb(false, {code = "unavailable"}) end; return end
    flushing = true
    sendNext(function(ok, err)
        flushing = false
        if cb then pcall(cb, ok, err) end
        local ws = flushWaiters
        flushWaiters = {}
        for _, f in ipairs(ws) do f() end
    end)
end

-- Aplicar el estado del servidor ----------------------------------------------------
local function backupOnce()
    local uid = Auth.userId()
    if not uid then return end
    local name = "online_backup_" .. uid:sub(1, 8) .. ".dat"
    if love.filesystem.getInfo(name) then return end
    local raw = love.filesystem.read("perfil.dat")
    if raw then pcall(love.filesystem.write, name, raw) end   -- copia del perfil local antes de la primera sustitución
end

local function replaceMap(dst, src)
    -- las entradas de mods (id con «:») no existen en el servidor: se conservan
    for k in pairs(dst) do if not tostring(k):find(":", 1, true) then dst[k] = nil end end
    for k, v in pairs(src) do dst[k] = v end
end

local function applyCollection(d, rows)
    local C = require("data.cards")
    local col, foils, fulls = {}, {}, {}
    local function put(id, count, f, fa)
        if type(id) ~= "string" or not C.byId[id] then return end
        count, f, fa = num(count) or 0, num(f) or 0, num(fa) or 0
        if count > 0 then col[id] = math.floor(count) end
        if f > 0 then foils[id] = math.floor(f) end
        if fa > 0 then fulls[id] = math.floor(fa) end
    end
    if rows[1] ~= nil then
        for _, r in ipairs(rows) do if type(r) == "table" then put(r.card_id or r.id, r.count, r.foils, r.fullarts) end end
    else
        for id, v in pairs(rows) do
            if type(v) == "table" then put(id, v.count, v.foils, v.fullarts) else put(id, v) end
        end
    end
    d.collection = d.collection or {}; d.foils = d.foils or {}; d.fullarts = d.fullarts or {}
    replaceMap(d.collection, col); replaceMap(d.foils, foils); replaceMap(d.fullarts, fulls)
end

-- Estilos de foil de la cuenta (get_foil_styles: {styles = {card_id = {estilo, ...}}}): sustituyen a los locales.
local function applyFoilStyles(d, data)
    data = unwrap(data)
    local map = type(data) == "table" and (data.styles or data) or nil
    if type(map) ~= "table" then return false end
    local FS = require("data.foilstyles")
    local C = require("data.cards")
    local out = {}
    for id, list in pairs(map) do
        if type(id) == "string" and C.byId[id] and type(list) == "table" then
            local l = {}
            for _, st in ipairs(list) do if FS.valid(st) then l[#l + 1] = st end end
            if #l > 0 then out[id] = l end
        end
    end
    d.foilStyles = type(d.foilStyles) == "table" and d.foilStyles or {}
    replaceMap(d.foilStyles, out)
    FS.reconcile(d)
    return true
end
Sync.applyFoilStyles = function(data) if app and app.data then return applyFoilStyles(app.data, data) end end

function Sync.fetchFoilStyles(cb)
    if not Api.get_foil_styles then if cb then cb(false) end; return end
    Api.get_foil_styles(function(ok, data)
        if ok and app and app.data then applyFoilStyles(app.data, data) end
        if cb then pcall(cb, ok) end
    end)
end

local function applyInventory(d, inv)
    local dk = inv.decks
    if type(dk) ~= "table" then return end
    d.decks = d.decks or {}; d.pokerDecks = d.pokerDecks or {}
    if type(dk.decks) == "table" then replaceMap(d.decks, setOf(dk.decks)) end
    if type(dk.pokerDecks) == "table" then replaceMap(d.pokerDecks, setOf(dk.pokerDecks)) end
    d.pokerDecks.clasica = true
    if type(dk.mazo) == "table" and #dk.mazo > 0 then
        local mz = {}
        for _, id in ipairs(dk.mazo) do if type(id) == "string" then mz[#mz + 1] = id end end
        d.mazo = mz
    end
end

-- Mazos de Vesperal Online del servidor (inventory.online): sustituyen a los locales. Devuelve true si el servidor los tenía.
local function applyOnline(d, inv)
    local on = inv.online
    if type(on) ~= "table" then return false end
    local o = rawget(d, "online")
    if type(o) ~= "table" then o = {mazo = {}, mazoOff = {}, mazoInit = true, deck = "starter", poker = "clasica"}; d.online = o end
    if type(on.mazo) == "table" then
        local mz = {}
        for _, id in ipairs(on.mazo) do if type(id) == "string" then mz[#mz + 1] = id end end
        o.mazo = mz
    end
    if type(on.deck) == "string" then o.deck = on.deck end
    if type(on.poker) == "string" then o.poker = on.poker end
    return true
end

local function applySettings(d, st)
    local s = type(st) == "table" and st or nil
    if not s then return end
    if type(s.data) == "table" then s = s.data end
    d.options = d.options or {}
    for k, v in pairs(s) do
        local old = d.options[k]
        local t = type(v)
        if not LOCAL_OPTIONS[k] and (t == "string" or t == "number" or t == "boolean") and (old == nil or type(old) == t) then
            d.options[k] = v
        end
    end
    pcall(function() require("idioma").set(d.options.language or "en") end)
end

-- (la foto: online/avatar_sync.lua decide si sube la del juego o baja la online)

function Sync.apply(st)
    st = unwrap(st)
    if type(st) ~= "table" or not app or not app.data then return false end
    local d = app.data
    backupOnce()
    local gold = num(st.gold) or (type(st.wallet) == "table" and num(st.wallet.gold))
    if gold then d.oro = math.max(0, math.floor(gold)) end
    if type(st.collection) == "table" then
        applyCollection(d, st.collection)
        -- los estilos de cada copia foil son del servidor (llegan aparte)
        pcall(Sync.fetchFoilStyles)
        -- regla del juego: todo jugador tiene al menos las 26 cartas del regalo inicial (así, una cuenta
        -- recién creada con la colección vacía no se queda sin mazo para jugar)
        pcall(function()
            local need = {}
            for _, id in ipairs(require("logic.mazo").GIFT) do need[id] = (need[id] or 0) + 1 end
            for id, n in pairs(need) do d.collection[id] = math.max(d.collection[id] or 0, n) end
        end)
    end
    local serverHasOnline = false
    if type(st.inventory) == "table" then
        applyInventory(d, st.inventory)
        serverHasOnline = applyOnline(d, st.inventory)
        if type(st.inventory.cosmetics) == "table" then Sync.cosmetics = st.inventory.cosmetics end
    end
    applySettings(d, st.settings)
    if type(st.profile) == "table" then Auth.setProfile(st.profile); pcall(require("online.avatar_sync").onProfile, st.profile)
    elseif type(st.username) == "string" then Auth.setUsername(st.username) end
    -- como al arrancar: mazos de fantasía abiertos y mazo limpio según la nueva colección
    local removedOnline = 0
    pcall(function()
        local Mz = require("logic.mazo")
        for _, dk in ipairs(require("data.content").decks) do d.decks[dk.id] = true end
        Mz.ensure(d)
        -- mazo online: en Vesperal Online se crea aquí (copia del normal) si aún no existe; y se limpia con la colección nueva
        if app.mode == "online" then Mz.online(d) end
        if rawget(d, "online") then removedOnline = Mz.ensureOnline(d) end
    end)
    if removedOnline > 0 and app.mode == "online" then
        pcall(function() app:notify("Tu mazo online tenía cartas que ya no tienes: se han quitado.", require("ui.theme").gold) end)
    end
    sigSettings, sigInventory, sigOnline = signatures(d)
    -- el servidor aún no tiene mis mazos online (cuenta nueva o copia recién hecha): se suben al guardar
    if not serverHasOnline and rawget(d, "online") then sigOnline = "(sin subir)" end
    -- el servidor aún tiene el mazo online con cartas que ya no tienes: se le manda el corregido
    if removedOnline > 0 then sigOnline = "(corregido)" end
    dirtyAt = nil
    pcall(function() app:save() end)
    return true
end

-- Importación del perfil local (la RPC import_local_profile solo funciona una vez por cuenta) ---
local function importMarker()
    return "online_import_" .. (Auth.userId() or "x"):sub(1, 8) .. ".dat"
end
local function markImported() pcall(love.filesystem.write, importMarker(), "1") end

-- ¿Cuenta nueva (colección vacía en el servidor) que aún no ha recibido nuestro perfil local?
function needsImport(st)
    st = unwrap(st)
    if type(st) ~= "table" or type(st.collection) ~= "table" or next(st.collection) ~= nil then return false end
    if love.filesystem.getInfo(importMarker()) then return false end
    return app and app.data and type(app.data.collection) == "table" and next(app.data.collection) ~= nil
end

-- Colección local como filas {card_id, count, foils, fullarts} (sin cartas de mods).
function importCollection()
    local C = require("data.cards")
    local d = app.data
    local ids = {}
    for id, n in pairs(d.collection or {}) do
        if C.byId[id] and (num(n) or 0) > 0 then ids[#ids + 1] = id end
    end
    table.sort(ids)
    local rows = {}
    for _, id in ipairs(ids) do
        rows[#rows + 1] = {card_id = id, count = math.floor(num(d.collection[id])),
            foils = math.floor(num((d.foils or {})[id]) or 0), fullarts = math.floor(num((d.fullarts or {})[id]) or 0)}
    end
    return Json_array(rows)
end

-- Cartas que este ordenador tiene de más respecto a la cuenta: la colección local y la de las copias de seguridad del
-- perfil (online_backup_*.dat, perfil.bak: de antes de que la cuenta sustituyera lo local). Devuelve las filas a subir y
-- la colección sumada (mapa card_id -> {count, foils, fullarts}) para aplicarla sin otra lectura.
function Sync.collectionExtras(serverRows)
    local C = require("data.cards")
    local best = {}
    local function add(id, n, f, fa)
        if type(id) ~= "string" or not C.byId[id] or C.byId[id].mod then return end
        n, f, fa = math.floor(num(n) or 0), math.floor(num(f) or 0), math.floor(num(fa) or 0)
        local b = best[id] or {0, 0, 0}
        best[id] = {math.max(b[1], n), math.max(b[2], f), math.max(b[3], fa)}
    end
    local function addProfile(d)
        if type(d) ~= "table" or type(d.collection) ~= "table" then return end
        for id, n in pairs(d.collection) do add(id, n, (d.foils or {})[id], (d.fullarts or {})[id]) end
    end
    if app and app.data then addProfile(app.data) end
    local okS, Save = pcall(require, "save")
    if okS and Save.decodeRaw and love and love.filesystem then
        local names = {"perfil.bak"}
        local okL, items = pcall(love.filesystem.getDirectoryItems, "")
        for _, n in ipairs(okL and items or {}) do if n:match("^online_backup_.*%.dat$") then names[#names + 1] = n end end
        for _, n in ipairs(names) do
            local okR, raw = pcall(love.filesystem.read, n)
            if okR and raw then addProfile(Save.decodeRaw(raw)) end
        end
    end
    local srv = {}
    if type(serverRows) == "table" then
        if serverRows[1] ~= nil then
            for _, r in ipairs(serverRows) do
                if type(r) == "table" then srv[r.card_id or r.id or ""] = {num(r.count) or 0, num(r.foils) or 0, num(r.fullarts) or 0} end
            end
        else
            for id, v in pairs(serverRows) do
                if type(v) == "table" then srv[id] = {num(v.count) or 0, num(v.foils) or 0, num(v.fullarts) or 0}
                else srv[id] = {num(v) or 0, 0, 0} end
            end
        end
    end
    local extras, merged = {}, {}
    for id, v in pairs(srv) do merged[id] = {count = v[1], foils = v[2], fullarts = v[3]} end
    local ids = {}
    for id in pairs(best) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local s = srv[id] or {0, 0, 0}
        local b = {math.min(99, best[id][1]), math.min(99, best[id][2]), math.min(99, best[id][3])}
        b[2], b[3] = math.min(b[2], math.max(b[1], s[1])), math.min(b[3], math.max(b[1], s[1]))
        if b[1] > s[1] or b[2] > s[2] or b[3] > s[3] then
            local n = math.min(99, math.max(b[1], s[1]))
            local row = {card_id = id, count = n, foils = math.min(n, math.max(b[2], s[2])), fullarts = math.min(n, math.max(b[3], s[3]))}
            extras[#extras + 1] = row
            merged[id] = {count = row.count, foils = row.foils, fullarts = row.fullarts}
        end
    end
    return extras, merged
end

-- Lectura del estado --------------------------------------------------------------------
function Sync.pull(cb)
    if cb then pullWaiters[#pullWaiters + 1] = cb end
    if pulling then return end
    local function finish(ok, err)
        pulling = false
        local ws = pullWaiters
        pullWaiters = {}
        for _, f in ipairs(ws) do pcall(f, ok, err) end
    end
    if not Auth.loggedIn() then return finish(false, {code = "no_session"}) end
    pulling = true
    Sync.state = "loading"
    -- primero lo pendiente: no se sustituye el perfil local mientras haya algo sin enviar
    Sync.flush(function(okFlush)
        if not okFlush or Sync.pending() > 0 then
            Sync.state = Api.available() and "pending" or "error"
            retryIn = 20
            return finish(false, {code = "pending"})
        end
        local function failed(err)
            Sync.state = "error"
            Sync.lastError = err or {code = "bad_state"}
            retryIn = 30
            finish(false, Sync.lastError)
        end
        local function finalize(data)
            if Sync.apply(data) then
                Sync.state, Sync.synced, Sync.lastError, Sync.needPull = "ok", true, nil, false
                return finish(true)
            end
            failed({code = "bad_state"})
        end
        local function applied(data)
            -- lo que tienes en este ordenador (y en las copias de antes de conectar la cuenta) y la cuenta no: se sube
            -- primero y luego se aplica la suma, así nunca se pierden cartas al sincronizar
            local st = unwrap(data)
            if type(st) ~= "table" then return finalize(data) end
            -- UNA sola vez por cuenta (recuperación): después la cuenta manda, como siempre; si no, una carta cambiada en
            -- un trueque volvería desde la copia local
            local uid = Auth.userId()
            local mark = uid and ("coleccion_subida_" .. uid:sub(1, 8)) or nil
            if Sync.pushOff or not mark or love.filesystem.getInfo(mark) then return finalize(data) end
            local extras, merged = Sync.collectionExtras(st.collection)
            if #extras == 0 then pcall(love.filesystem.write, mark, "1"); return finalize(data) end
            Api.push_collection(Json_array(extras), function(okP)
                if okP then
                    st.collection = merged
                    pcall(love.filesystem.write, mark, "1")
                else
                    Sync.pushOff = true   -- servidor sin push_collection o error: se reintenta en la próxima sesión
                end
                finalize(data)
            end)
        end
        local gen0 = localGen
        Api.get_my_state(function(ok, data, err)
            if not ok then return failed(err) end
            -- cambió algo mientras se leía (p. ej. se abrió un sobre): esta lectura es vieja, se pide otra
            if gen0 ~= localGen then pulling = false; return Sync.pull() end
            -- primera vez con la cuenta vacía en el servidor: el servidor toma lo local (una sola vez)
            -- ANTES de sustituir nada; si no, la sustitución borraría el perfil local
            if needsImport(data) then
                backupOnce()
                -- con el modo depuración activo el oro local es el falso (999999): se manda el de antes de activarlo
                local oroLocal = app.data.oro or 0
                if app.data.debug then oroLocal = tonumber(app.data.oroAntes) or 0 end
                return Api.import_local_profile(importCollection(), math.max(0, math.floor(oroLocal)),
                    inventoryPayload(app.data), function(okI, _, errI)
                    -- «ya importado» (4xx) también cuenta: la RPC solo funciona una vez por cuenta
                    if not (okI or definitive(errI)) then return failed(errI) end
                    markImported()
                    Api.get_my_state(function(ok2, data2, err2)
                        if ok2 then applied(data2) else failed(err2) end
                    end)
                end)
            end
            applied(data)
        end)
    end)
end

-- Pide una lectura dentro de un momento (varias peticiones seguidas se juntan en una).
function Sync.pullSoon(seconds) localGen = localGen + 1; pullSoonIn = math.min(pullSoonIn or 99, seconds or 1.5) end

-- Compras (Bazar) ---------------------------------------------------------------------------
local function buyError(a, err)
    -- el servidor responde con un código (insufficient_gold, item_not_found, not_available, price_changed...): se traduce
    local okS, Sh = pcall(require, "online.shop")
    local msg, key
    if okS and Sh.errorText then msg, key = Sh.errorText(err) end
    if key == "insufficient_gold" then msg = "No tienes oro suficiente."
    elseif err and err.status == 0 then msg = "Sin conexión con el servidor."
    elseif not key then
        -- sin traducción: el mensaje genérico, con lo que dijo el servidor para poder saber qué pasa
        local detail = err and (err.message or err.code)
        msg = "No se pudo comprar ahora. Inténtalo de nuevo."
        if detail and detail ~= "" then msg = msg .. " (" .. tostring(detail):sub(1, 60) .. ")" end
    end
    a:notify(msg, require("ui.theme").red)
    a:play("error")
    -- el precio o la oferta han cambiado, o el objeto ya no se vende: se vuelve a leer la tienda
    if okS and (key == "price_changed" or key == "not_available" or key == "not_in_offer" or key == "item_not_found") then
        pcall(Sh.load, true)
    end
    -- modo depuración (cuenta de desarrollo): sin oro en el servidor, se rellena para la siguiente
    if key == "insufficient_gold" then pcall(function() require("online.debug_gold").refill(a, "buy") end) end
end

-- Convierte las cartas del servidor al formato del sobre del Bazar y las aplica en local.
function Sync.cardsFromServer(pack, data)
    data = unwrap(data)
    local list = type(data) == "table" and (data.cards or (data[1] ~= nil and data)) or nil
    if type(list) ~= "table" then return nil end
    local C, K = require("data.cards"), require("data.content")
    local FStyles = require("data.foilstyles")
    local d = app.data
    localGen = localGen + 1
    d.foils, d.fullarts = d.foils or {}, d.fullarts or {}
    local goldAbs = type(data) == "table" and num(data.gold) or nil
    if not goldAbs then d.oro = d.oro - (pack.price or 0) end
    local cards = {}
    for _, c in ipairs(list) do
        local id = type(c) == "table" and (c.id or c.card_id) or nil
        local card = id and C.byId[id]
        if card then
            local foil, full = truthy(c.foil), truthy(c.full or c.fullart)
            local isNew = (d.collection[id] or 0) == 0
            local newVariant = (foil and not d.foils[id]) or (full and not d.fullarts[id])
            -- estilo de esta copia foil: lo sortea el servidor (si un servidor viejo no lo manda, se verá con el de siempre)
            local style = foil and FStyles.valid(c.foil_style) and c.foil_style or nil
            if foil then
                d.foils[id] = (d.foils[id] or 0) + 1
                if style then FStyles.add(d, id, style) end
            end
            if full then d.fullarts[id] = (d.fullarts[id] or 0) + 1 end
            d.collection[id] = (d.collection[id] or 0) + 1
            local gold = (isNew or newVariant) and 0 or (num(c.gold) or K.dupGold[card.rarity])
            if not goldAbs then d.oro = d.oro + gold end
            cards[#cards + 1] = {id = id, new = isNew or newVariant, gold = gold, flipped = false, foil = foil, full = full, foilStyle = style}
        end
    end
    if goldAbs then d.oro = math.max(0, math.floor(goldAbs)) end
    local function weight(c) return C.byId[c.id].rarity * 10 + (c.full and 2 or 0) + (c.foil and 1 + FStyles.rankOf(c.foilStyle) * .1 or 0) end
    table.sort(cards, function(a, b) return weight(a) < weight(b) end)
    return cards
end

-- Compra un sobre en el servidor. Devuelve true si la gestiona (hay sesión), false si el
-- Bazar debe comprar en local como siempre. onCards(cards) recibe las cartas ya aplicadas.
function Sync.buyPack(a, pack, onCards)
    if not Auth.loggedIn() then return false end
    if busyBuy then return true end
    if not Api.available() or Sync.state == "loading" then
        a:notify(Sync.state == "loading" and "Sincronizando tu cuenta... espera un momento." or "Sin conexión: con tu cuenta, el Bazar necesita internet.")
        a:play("error")
        return true
    end
    busyBuy = true
    a:notify("Abriendo el sobre...", require("ui.theme").gold)
    -- con el precio que enseña el Bazar (el de hoy, con ofertas): si el servidor tiene otro, responde price_changed y no cobra
    local okS, Sh = pcall(require, "online.shop")
    local expected = okS and Sh.hasPack and Sh.hasPack(pack) and Sh.packPrice(pack) or nil
    local function done(ok, data, err)
        busyBuy = false
        if not ok then return buyError(a, err) end
        local cards = Sync.cardsFromServer(pack, data)
        if not cards or #cards == 0 then
            a:notify("El servidor no devolvió cartas. Se vuelve a leer tu cuenta.", require("ui.theme").red)
            return Sync.pull()
        end
        a:save()
        onCards(cards)
        Sync.pullSoon(2)
        pcall(function() require("online.debug_gold").afterPurchase(a) end)
    end
    if expected then Api.open_pack_online("pack:" .. tostring(pack.id), expected, done) else Api.buy_pack(pack.id, done) end
    return true
end

-- Compra una baraja (kind "deck" o "poker_deck") en el servidor. fn() aplica el efecto local
-- (restar oro y marcarla como tuya) una vez confirmado. true si la gestiona.
function Sync.buyItem(a, kind, item, fn)
    if not Auth.loggedIn() then return false end
    if busyBuy then return true end
    if not Api.available() or Sync.state == "loading" then
        a:notify(Sync.state == "loading" and "Sincronizando tu cuenta... espera un momento." or "Sin conexión: con tu cuenta, el Bazar necesita internet.")
        a:play("error")
        return true
    end
    busyBuy = true
    Api.buy_item(Api.itemId(kind, item.id), function(ok, data, err)
        busyBuy = false
        if not ok then return buyError(a, err) end
        pcall(fn)
        -- el oro que queda es el del servidor (con la oferta de hoy, si la hay), no el precio de lista que resta fn()
        data = unwrap(data)
        local g = type(data) == "table" and num(data.gold) or nil
        if g and a.data then a.data.oro = math.max(0, math.floor(g)) end
        Sync.pullSoon(1.5)
        pcall(function() require("online.debug_gold").afterPurchase(a) end)
    end)
    return true
end

-- Fin de una expedición del normal -----------------------------------------------------------
local function newRunId()
    local r = (love and love.math and love.math.random) or math.random
    return string.format("%s-%08x%08x", (Auth.userId() or "x"):sub(1, 8), r(0, 0x7fffffff), r(0, 0x7fffffff))
end

function Sync.onRunPaid(a, run)
    if not Auth.loggedIn() or type(run) ~= "table" or run.onlineSent then return end
    run.onlineSent = true
    local s = run.stats or {}
    local cards = {}
    for i, id in ipairs(s.found or {}) do if type(id) == "string" and i <= 80 then cards[#cards + 1] = id end end
    local rewards = {
        gold = math.max(0, math.floor(run.gold or 0)),
        won = (run.result == "win" or run.won) and true or false,
        act = run.act, mode = run.mode, deck = run.deck, difficulty = run.difficulty,
        duels = s.duels, elites = s.elites, bosses = s.bosses, cards = cards,
        seed_fixed = run.seedFixed and true or false, game_version = a.version,
    }
    enqueue("run", {run_id = newRunId(), rewards = rewards, at = os.time()})
    Sync.flush(function(ok)
        if ok and Sync.needPull then Sync.pullSoon(1) end
    end)
end

-- Cambios locales (ajustes e inventario) → cola ---------------------------------------------------
-- La llama save.lua tras cada guardado correcto (solo si este módulo ya está cargado).
function Sync.onSave(data)
    if not Auth.loggedIn() or not data then return end
    if sigSettings == nil then sigSettings, sigInventory, sigOnline = signatures(data); return end
    local s1, s2, s3 = signatures(data)
    if s1 ~= sigSettings or s2 ~= sigInventory or s3 ~= sigOnline then dirtyAt = 0 end
end

local function pushLocalChanges(cb)
    local d = app and app.data
    if not d then return end
    local s1, s2, s3 = signatures(d)
    if s1 ~= sigSettings then
        sigSettings = s1
        enqueue("settings", {data = settingsPayload(d)})
    end
    if s2 ~= sigInventory then
        sigInventory = s2
        enqueue("inventory", {decks = inventoryPayload(d)})
    end
    if s3 ~= sigOnline then
        sigOnline = s3
        local on = onlinePayload(d)
        if on then enqueue("online_decks", {decks = on}) end
    end
    dirtyAt = nil
    Sync.flush(cb)
end

-- Ciclo ----------------------------------------------------------------------------------------
-- Respuesta de save_online_decks: el mazo que el servidor ha guardado de verdad. Si ha quitado cartas (las que no te
-- cuenta como tuyas), el mazo local pasa a ser el del servidor y se avisa de cuáles.
function Sync.onlineSaved(data)
    data = unwrap(data)
    if type(data) ~= "table" or not app or not app.data then return end
    local d = app.data
    applyOnline(d, {online = data})
    sigOnline = select(3, signatures(d))
    local dropped = type(data.dropped) == "table" and data.dropped or {}
    if #dropped > 0 and app.notify then
        local C = require("data.cards")
        local names = {}
        for i, id in ipairs(dropped) do
            if i > 4 then names[#names + 1] = "..."; break end
            names[#names + 1] = (C.byId[id] and I.tr(C.byId[id].name)) or tostring(id)
        end
        local T = require("ui.theme")
        pcall(app.notify, app, I.tr("Quitadas del mazo online (no las tienes):") .. " " .. table.concat(names, ", "), T.red)
    end
end

-- Sube ya lo que haya cambiado (sin esperar los 4 s) y llama a cb cuando la cola se haya enviado (o no se pueda).
function Sync.pushNow(cb)
    local function after() if cb then pcall(cb) end end
    if app and app.data and Auth.loggedIn() then
        local s1, s2, s3 = signatures(app.data)
        if s1 ~= sigSettings or s2 ~= sigInventory or s3 ~= sigOnline then return pushLocalChanges(after) end
    end
    if Sync.pending() == 0 then return after() end
    Sync.flush(after)
end

function Sync.init(appRef)
    app = appRef
    Api.beforePlay = function(go) Sync.pushNow(go) end
    loadQueue()
    sigSettings, sigInventory, sigOnline = signatures(app.data)
    Auth.on(function(ev)
        if ev == "login" then
            Sync.synced = false
            Sync.pull()
        elseif ev == "logout" or ev == "expired" then
            Sync.state, Sync.synced, Sync.cosmetics, Sync.lastError = "idle", false, nil, nil
            pulling, flushing, busyBuy = false, false, false
            -- en Vesperal (normal) la sesión caducada no se avisa: el juego sigue como sin sesión y no hay nada que hacer allí
            if ev == "expired" and app and app.mode == "online" then app:notify("Tu sesión ha caducado. Inicia sesión de nuevo.", require("ui.theme").red) end
        end
    end)
end

function Sync.update(dt)
    if not Auth.loggedIn() then return end
    if dirtyAt then
        dirtyAt = dirtyAt + dt
        if dirtyAt >= 4 then pushLocalChanges() end
    end
    -- pendientes sin enviar (se quedaron sin red): se reintenta cada 20 s
    flushTimer = flushTimer + dt
    if flushTimer >= 20 then
        flushTimer = 0
        if not flushing and not pulling and Sync.pending() > 0 then
            Sync.flush(function(ok) if ok and Sync.needPull then Sync.pullSoon(1) end end)
        end
    end
    if pullSoonIn then
        pullSoonIn = pullSoonIn - dt
        if pullSoonIn <= 0 then pullSoonIn = nil; Sync.pull() end
    end
    if retryIn > 0 then
        retryIn = retryIn - dt
        -- reintento automático (solo en el menú, para no sustituir el perfil en mitad de una expedición)
        if retryIn <= 0 then
            retryIn = 0
            if app and app.sceneName == "menu" and (Sync.state == "error" or Sync.state == "pending") then Sync.pull() end
        end
    end
end

function Sync.reset()
    queue = {}
    Sync.state, Sync.synced, Sync.cosmetics = "idle", false, nil
end

return Sync
