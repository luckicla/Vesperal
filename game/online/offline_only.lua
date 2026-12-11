-- Cartas «solo offline» (card.offlineOnly = true en data/cards.lua: las de fichas y Bote). Existen en la colección (se ganan y
-- se ven igual en los dos juegos), pero en Vesperal Online no se pueden usar: ni en los mazos online, ni en los trueques, ni salen
-- en los sobres online (el servidor las filtra por su cuenta: supabase 0052, card_catalog.offline_only).
-- Aquí vive lo que comparten las pantallas: ¿es de esas?, el aviso al tocarlas y el ajuste de logic/mazo.lua para el mazo online
-- (sin tocar logic/): Mz.available da 0 a esas cartas en el juego de datos online (así Automático no las elige, Mz.add las rechaza
-- y Mz.ensure las quita de un mazo viejo, igual que hace el servidor al guardar) y Mz.pool las sigue enseñando (en gris).
--
--   local OO = require("online.offline_only")
--   OO.is(id)                     -- ¿la carta es solo offline?
--   OO.gray(app, id)              -- ¿hay que pintarla en gris? (solo en Vesperal Online)
--   OO.touch(app, id)             -- si es de esas y estás en Vesperal Online: aviso + sonido; devuelve true si lo era
--   OO.install(app)               -- engancha Mz.available / Mz.pool y app.offlineGray/offlineTouch para scenes/album.lua
--                                    (online/init.lua, solo en Vesperal Online; idempotente)
require("online.i18n")
local C = require("data.cards")
local T = require("ui.theme")
local Mz = require("logic.mazo")

local OO = {}

OO.MSG = "Esta carta solo se puede usar en Vesperial (offline)"

function OO.is(id)
    local c = C.byId[id]
    return c ~= nil and c.offlineOnly == true
end

local function onlineMode(app) return app ~= nil and app.mode == "online" end

function OO.gray(app, id) return onlineMode(app) and OO.is(id) or false end

-- Aviso de que la carta no vale online. Devuelve true si lo era (y se ha avisado).
function OO.touch(app, id)
    if not OO.gray(app, id) then return false end
    app:notify(OO.MSG, T.gold)
    pcall(function() app:play("error") end)
    return true
end

local installed = false
function OO.install(app)
    -- ganchos para scenes/album.lua (que no puede requerir online.*): solo existen en Vesperal Online
    if app then
        app.offlineGray = function(id) return OO.gray(app, id) end
        app.offlineTouch = function(id) return OO.touch(app, id) end
    end
    if installed then return end
    installed = true
    local available, pool = Mz.available, Mz.pool
    function Mz.available(profile, id)
        if OO.is(id) and Mz.isOnline(profile) then return 0 end
        return available(profile, id)
    end
    function Mz.pool(profile)
        local out = pool(profile)
        if Mz.isOnline(profile) then
            -- las solo-offline que tienes salen en la lista (en gris), aunque no valgan
            for _, c in ipairs(C.list) do
                if c.offlineOnly and ((c.rarity == 1 and not c.set) or ((profile.collection or {})[c.id] or 0) > 0) then
                    out[#out + 1] = c
                end
            end
        end
        return out
    end
end

return OO
