-- Torneos: colocación de las partidas del cuadro en un lienzo grande (coordenadas de mundo, sin LÖVE).
-- La cámara de tourney_draw.lua mueve y amplía ese lienzo. Esta parte solo calcula posiciones y líneas:
--   L.bracket(bracket, {"main"})            eliminación directa
--   L.bracket(bracket, {"w", "l", "f"})     doble eliminación (ganadores arriba, perdedores abajo, gran final a la derecha)
--   L.bracket(bracket, {"ko"})              eliminatoria tras los grupos
-- Devuelve {nodes = {[id] = {x, y, w, h, col, section, stage, round, num}}, order = {ids...}, edges = {...},
--           heads = {{x, y, w, round}}, sections = {{key, label, x, y, w}}, w, h}.
local L = {}

L.NW, L.NH = 196, 64           -- tamaño de cada partida
L.GX, L.GY = 68, 18            -- hueco entre columnas / entre partidas de una misma columna
L.HEAD = 30                    -- altura del rótulo de cada columna
L.SECGAP = 56                  -- hueco entre el cuadro de ganadores y el de perdedores
L.PAD = 40                     -- margen del lienzo

local function max(a, b) return a > b and a or b end

-- Pestañas de cuadro de cada formato (las tablas y jornadas las dibuja la escena).
function L.views(format)
    if format == "single_elim" then return {{key = "bracket", stages = {"main"}, label = "Cuadro"}} end
    if format == "double_elim" then return {{key = "bracket", stages = {"w", "l", "f"}, label = "Cuadro"}} end
    if format == "groups_then_elim" then return {{key = "ko", stages = {"ko"}, label = "Eliminatoria"}} end
    return {}
end

function L.bracket(bracket, stages)
    local set = {}
    for _, s in ipairs(stages) do set[s] = true end
    local rounds = {}
    for _, r in ipairs(bracket.rounds or {}) do if set[r.stage] then rounds[#rounds + 1] = r end end
    local out = {nodes = {}, order = {}, edges = {}, heads = {}, sections = {}, w = 0, h = 0}
    if #rounds == 0 then return out end
    local NW, NH, GX, GY = L.NW, L.NH, L.GX, L.GY
    local pitch = NH + GY
    local step = NW + GX

    -- columnas
    local col, maxMain = {}, 0
    for _, r in ipairs(rounds) do
        if r.stage ~= "f" then col[r.id] = r.round; maxMain = max(maxMain, r.round) end
    end
    for _, r in ipairs(rounds) do if r.stage == "f" then col[r.id] = maxMain + r.round end end

    -- Sección de arriba (main, ko, w) y de abajo (l).
    local function sectionOf(stage) return stage == "l" and "low" or (stage == "f" and "final" or "top") end
    local nodes = out.nodes
    local function place(r, sec, y0)
        for _, m in ipairs(r.matches) do
            local ys = {}
            for _, side in ipairs({"a", "b"}) do
                local s = m[side .. "_src"]
                if s and s.k == "w" then
                    local f = nodes[s.m]
                    if f and f.section == sec then ys[#ys + 1] = f.y end
                end
            end
            local y
            if #ys > 0 then
                local sum = 0
                for _, v in ipairs(ys) do sum = sum + v end
                y = sum / #ys
            else
                y = y0 + m.slot * pitch
            end
            nodes[m.id] = {id = m.id, x = (col[r.id] - 1) * step + L.PAD, y = y, w = NW, h = NH, col = col[r.id],
                section = sec, stage = r.stage, round = r.round, rid = r.id, slot = m.slot}
            out.order[#out.order + 1] = m.id
        end
    end

    local top0 = L.PAD + L.HEAD
    -- cuántas partidas tiene la primera columna de arriba (define el alto del cuadro de ganadores)
    local topN = 0
    for _, r in ipairs(rounds) do
        if sectionOf(r.stage) == "top" then topN = max(topN, #r.matches) end
    end
    local topH = topN * pitch - GY
    local hasLow = false
    for _, r in ipairs(rounds) do if r.stage == "l" then hasLow = true end end
    local low0 = top0 + topH + L.SECGAP + L.HEAD

    for _, r in ipairs(rounds) do
        local sec = sectionOf(r.stage)
        if sec == "top" then place(r, sec, top0) elseif sec == "low" then place(r, sec, low0) end
    end
    -- gran final: a la altura media entre la final de ganadores y la de perdedores
    for _, r in ipairs(rounds) do
        if r.stage == "f" then
            for _, m in ipairs(r.matches) do
                local ys = {}
                for _, side in ipairs({"a", "b"}) do
                    local s = m[side .. "_src"]
                    if s and s.k == "w" and nodes[s.m] then ys[#ys + 1] = nodes[s.m].y end
                end
                local y
                if #ys == 2 then y = (ys[1] + ys[2]) / 2
                elseif #ys == 1 then y = ys[1]
                elseif r.round > 1 and nodes.F1 then y = nodes.F1.y
                else y = top0 + (topH - NH) / 2 end
                nodes[m.id] = {id = m.id, x = (col[r.id] - 1) * step + L.PAD, y = y, w = NW, h = NH, col = col[r.id],
                    section = "final", stage = "f", round = r.round, rid = r.id, slot = m.slot}
                out.order[#out.order + 1] = m.id
            end
        end
    end

    -- numeración de partidas (sin descansos ni huecos vacíos)
    local n = 0
    for _, r in ipairs(rounds) do
        for _, m in ipairs(r.matches) do
            if m.status ~= "bye" and m.status ~= "void" and not (m.a_src and m.a_src.k == "void" and m.b_src and m.b_src.k == "void") then
                n = n + 1
                nodes[m.id].num = n
            end
        end
    end

    -- líneas: el ganador de una partida avanza a la siguiente (los que caen al cuadro de perdedores no llevan línea)
    for _, r in ipairs(rounds) do
        for _, m in ipairs(r.matches) do
            local to = nodes[m.id]
            for _, side in ipairs({"a", "b"}) do
                local s = m[side .. "_src"]
                local from = s and s.k == "w" and nodes[s.m] or nil
                if from then
                    local x1, y1 = from.x + NW, from.y + NH / 2
                    local x2 = to.x
                    local y2 = to.y + (side == "a" and NH * .30 or NH * .70)
                    local xm = x2 - GX / 2
                    local pts = {{x1, y1}}
                    if math.abs(y2 - y1) > .5 then
                        pts[#pts + 1] = {xm, y1}
                        pts[#pts + 1] = {xm, y2}
                    end
                    pts[#pts + 1] = {x2, y2}
                    out.edges[#out.edges + 1] = {from = s.m, to = m.id, side = side, kind = "w", pts = pts, key = s.m .. ">" .. m.id .. ":" .. side}
                end
            end
            if m.reset and nodes.F1 and nodes[m.id] ~= nodes.F1 then
                local from = nodes.F1
                out.edges[#out.edges + 1] = {from = "F1", to = m.id, side = "a", kind = "reset", key = "F1>" .. m.id .. ":a",
                    pts = {{from.x + NW, from.y + NH / 2}, {to.x, to.y + NH / 2}}}
            end
        end
    end

    -- rótulos de columna y de sección, y tamaño total
    local W, H = 0, 0
    for _, r in ipairs(rounds) do
        local first = nodes[r.matches[1].id]
        local sec = first.section
        local hy = (sec == "low" and low0 or top0) - L.HEAD
        if sec == "final" then hy = top0 - L.HEAD end
        out.heads[#out.heads + 1] = {x = first.x, y = hy, w = NW, round = r, stage = r.stage}
    end
    for _, nd in pairs(nodes) do
        W = max(W, nd.x + nd.w)
        H = max(H, nd.y + nd.h)
    end
    out.w, out.h = W + L.PAD, H + L.PAD
    if set.w then
        out.sections[#out.sections + 1] = {key = "w", label = "Cuadro de ganadores", x = L.PAD, y = top0 - L.HEAD - 22, w = W - L.PAD}
    end
    if hasLow then
        out.sections[#out.sections + 1] = {key = "l", label = "Cuadro de perdedores", x = L.PAD, y = low0 - L.HEAD - 22, w = W - L.PAD}
    end
    return out
end

-- Estructura del cuadro (para saber cuándo hay que recalcular): ids de rondas y partidas.
function L.signature(bracket)
    local t = {}
    for _, r in ipairs(bracket.rounds or {}) do t[#t + 1] = r.id .. ":" .. #(r.matches or {}) end
    return table.concat(t, ",")
end

-- Rectángulo que contiene todo el lienzo y zoom que lo encaja en una vista de vw x vh.
function L.fit(layout, vw, vh, minZ, maxZ)
    local zx, zy = vw / math.max(1, layout.w), vh / math.max(1, layout.h)
    local z = math.min(zx, zy)
    z = math.max(minZ or .2, math.min(maxZ or 1.2, z))
    return z
end

-- ¿Se solapan dos nodos? (solo para las pruebas)
function L.overlap(a, b)
    return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

return L
