-- Las 78 cartas nuevas (refuerzos que actúan, parejas, equipos...) en los motores REALES del servidor: reutiliza
-- scripts/test-headless.lua (duelo), scripts/test-coop.lua (cooperativo) o scripts/test-ffa.lua (todos contra todos) de
-- luckicla/vesperal-online, metiendo en cada baraja inicial cartas nuevas de su Casa (las parejas, juntas).
-- Uso (desde tools/integra-test): SRV=<checkout de vesperal-online> texlua t_refuerzos_srv.lua [duelo|coop|ffa] [partidas]
local SRV = assert(os.getenv("SRV"), "falta SRV=<checkout de vesperal-online>")
local GAME = (os.getenv("GAME") or "../../game"):gsub("/*$", "")
package.path = GAME .. "/?.lua;" .. package.path
local C = require("data.cards")
local K = require("data.content")
local mode = arg and arg[1] or "duelo"
local NEW = {{}, {}, {}, {}}
for _, c in ipairs(C.list) do
    if not c.mod and ((c.suit <= 3 and c.index >= 44) or (c.suit == 4 and c.index >= 102)) then
        local l = NEW[c.suit]
        l[#l + 1] = c.id
        if c.pair then l[#l + 1] = c.pair end           -- el principal, junto a su pareja
    end
end
-- cada baraja: sus 6 primeras cartas + 14 nuevas de su Casa (la inicial mezcla las cuatro), rotando para que salgan todas
for i, d in ipairs(K.decks) do
    local m = {}
    for j = 1, math.min(6, #d.cards) do m[#m + 1] = d.cards[j] end
    for j = 1, 14 do
        local s = d.suit or ((j - 1) % 4 + 1)
        local l = NEW[s]
        m[#m + 1] = l[((i - 1) * 14 + j - 1) % #l + 1]
    end
    d.cards = m
end
local script = mode == "coop" and "test-coop.lua" or mode == "ffa" and "test-ffa.lua" or "test-headless.lua"
arg = {[0] = SRV .. "/scripts/" .. script, GAME, arg and arg[2] or (mode == "duelo" and "30" or "3"), "5"}
dofile(SRV .. "/scripts/" .. script)
