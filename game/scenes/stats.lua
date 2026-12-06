-- Estadísticas del perfil: expediciones, duelos, álbum, sobres y tiempo jugado.
local T = require("ui.theme")
local B = require("ui.backdrop")
local U = require("ui.common")
local C = require("data.cards")
local R = require("logic.run")
local Sv = require("save")
local S = {}

function S.enter(app) S.t0 = app.t end

local function count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

local function clock(sec)
    local m = math.floor((sec or 0) / 60)
    if m < 60 then return m .. " min" end
    return math.floor(m / 60) .. " h " .. (m % 60) .. " min"
end

function S.draw(app)
    B.draw(app, "options", .3)
    U.header(app, "Estadísticas", "Tu historial en Vesperal.")
    local d = app.data
    local st = Sv.stats(d)
    -- álbum
    local owned, total = 0, #C.list
    for _, c in ipairs(C.list) do if R.owned(d, c.id) then owned = owned + 1 end end
    local pct = total > 0 and math.floor(owned * 100 / total + .5) or 0
    local foils, fulls = 0, 0
    for id, n in pairs(d.foils or {}) do if (n or 0) > 0 then foils = foils + 1 end end
    for id, n in pairs(d.fullarts or {}) do if (n or 0) > 0 then fulls = fulls + 1 end end
    -- carta más jugada
    local topId, topN = nil, 0
    for id, n in pairs(st.cardPlays) do
        if C.byId[id] and (n > topN or (n == topN and topId and id < topId)) then topId, topN = id, n end
    end
    local tiles = {
        {"Expediciones jugadas", tostring(d.runs or 0)},
        {"Victorias", tostring(d.wins or 0), nil, T.green},
        {"Derrotas", tostring(st.losses)},
        {"Mejor racha de victorias", tostring(st.bestStreak)},
        {"Duelos ganados", tostring(st.duels)},
        {"Élites derrotadas", tostring(st.elites)},
        {"Jefes derrotados", tostring(st.bosses)},
        {"Mejor ciclo en infinito", tostring(d.bestEndless or 0)},
        {"Oro ganado en total", tostring(st.goldTotal), nil, T.gold},
        {"Cartas en el álbum", owned .. " / " .. total, pct .. "%", nil, owned / math.max(1, total)},
        {"Cartas foil conseguidas", tostring(foils)},
        {"Cartas full art conseguidas", tostring(fulls)},
        {"Sobres abiertos", tostring(st.packs)},
        {"Carta más jugada", topId and C.byId[topId].name or "Ninguna aún", topId and ("× " .. topN) or nil, nil, nil, true},
        {"Tiempo jugado", clock(st.time)},
    }
    local cols, tw, th, gx, gy = 3, 366, 96, 20, 14
    local x0, y0 = 56, 128
    for i, t in ipairs(tiles) do
        local x = x0 + ((i - 1) % cols) * (tw + gx)
        local y = y0 + math.floor((i - 1) / cols) * (th + gy)
        T.panel(x, y, tw, th, {r=10, fill={.07,.05,.10}})
        T.text(t[1], x + 18, y + 12, "ui", 15, T.muted, tw - 36)
        local size = 34
        if t[6] then size = 26 end
        T.text(t[2], x + 18, y + 38, "display", size, t[4] or T.paper, tw - 36 - (t[3] and 90 or 0))
        if t[3] then T.text(t[3], x + tw - 108, y + 44, "bold", 20, T.gold, 90, "right") end
        if t[5] then T.bar(x + 18, y + th - 16, tw - 36, 7, t[5] * 100, 100, T.gold) end
    end
end

return S
