-- 0047: la colección del ordenador (y de las copias del perfil) sube a la cuenta una vez; Sync.collectionExtras.
dofile("./lovestub.lua")
local fails = 0
local function ok(name, cond) if cond then print("ok: " .. name) else fails = fails + 1; print("FALLO: " .. name) end end
local Sync = require("online.sync")
local app = {data = {collection = {s2_7 = 2, s1_1 = 1, s1_2 = 150}, foils = {s2_7 = 1}, fullarts = {}}}
Sync.init(app)
local ex, merged = Sync.collectionExtras({{card_id = "s1_1", count = 3, foils = 0, fullarts = 0}, {card_id = "s1_2", count = 99}})
local by = {}
for _, r in ipairs(ex) do by[r.card_id] = r end
ok("sube la legendaria que falta", by.s2_7 and by.s2_7.count == 2 and by.s2_7.foils == 1)
ok("no sube lo que la cuenta ya tiene de más", by.s1_1 == nil)
ok("tope 99: no se sube otra vez", by.s1_2 == nil)
ok("suma: se queda el máximo", merged.s1_1.count == 3 and merged.s2_7.count == 2)
print(fails == 0 and "PUSH COLECCION OK" or ("FALLOS: " .. fails))
