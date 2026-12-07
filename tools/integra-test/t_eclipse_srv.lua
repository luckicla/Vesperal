-- Las cartas nuevas de Eclipse en el motor REAL del servidor (headless.lua, estado en JSON entre cada acción, ventana de
-- instantáneos, modelo del cliente con los eventos): reutiliza scripts/test-headless.lua de luckicla/vesperal-online
-- metiendo en cada baraja de la mesa un buen puñado de cartas sombrías.
-- Uso (desde tools/integra-test): SRV=<checkout de vesperal-online> texlua t_eclipse_srv.lua [partidas=30]
local SRV = assert(os.getenv("SRV"), "falta SRV=<checkout de vesperal-online>")
local GAME = (os.getenv("GAME") or "../../game"):gsub("/*$", "")
package.path = GAME .. "/?.lua;" .. package.path
local C = require("data.cards")
local K = require("data.content")
local NEW = {}
for _, c in ipairs(C.list) do if c.suit == 4 and c.index >= 51 and not c.mod then NEW[#NEW + 1] = c.id end end
-- cada baraja: sus 6 primeras cartas + 12 cartas sombrías distintas (rotando para que salgan todas)
for i, d in ipairs(K.decks) do
    local m = {}
    for j = 1, math.min(6, #d.cards) do m[#m + 1] = d.cards[j] end
    for j = 1, 12 do m[#m + 1] = NEW[((i - 1) * 12 + j - 1) % #NEW + 1] end
    d.cards = m
end
arg = {[0] = SRV .. "/scripts/test-headless.lua", GAME, arg and arg[1] or "30", "5"}
dofile(SRV .. "/scripts/test-headless.lua")
