-- Presentaciones de la expedición (juego normal / offline):
--   * antes de cada combate (duelo, élite, guardián): la misma pantalla «VS» y cuenta atrás 3-2-1 del online
--     (online/versus.lua, reutilizado tal cual): tu retrato de cuenta contra el del rival, que viaja a la mesa;
--   * al entrar en el mapa (desde la pantalla de nueva expedición, la recompensa, un evento, la tienda o el descanso): la niebla
--     se abre desde el lugar donde estás y los lugares y los caminos se dibujan poco a poco (~1 s; ver scenes/map.lua).
-- La escena que empieza la expedición (scenes/runstart.lua) tiene su propia animación.
-- Ganchos en main.lua: RF.onSwitch (al cambiar de escena), RF.update, RF.draw (sobre todo), RF.mousepressed / RF.keypressed
-- (consumen la entrada mientras dura) y RF.blocksScene (el combate espera a que acabe la presentación).
-- Sin movimiento (Opciones): el VS usa sus fundidos cortos y el mapa solo se aclara en 0,3 s. Un clic o una tecla lo saltan.
-- Pruebas (lovestub: VESPERAL_SYNC_LOAD): todo desactivado salvo que se ponga _G.VESPERAL_FX = true.
local RF = {}

local function clamp(x) return math.max(0, math.min(1, x)) end

function RF.disabled()
    return _G.VESPERAL_SYNC_LOAD == true and not _G.VESPERAL_FX
end

-- ---------------------------------------------------------------------------------------------
-- Antes del combate
-- ---------------------------------------------------------------------------------------------
local function enemyPortrait(foe)
    local path = foe.portrait
    if not path and not foe.mod then path = "art/retratos/" .. (foe.face or foe.id) .. ".png" end
    return path
end

local function startFight(app)
    local run = app.data and app.data.run
    local f = run and run.fight
    if not f or f.outcome or f.vsShown or ((f.p and f.p.turns) or 0) > 0 then return end
    local K = require("data.content")
    local foe = K.enemyById[f.enemyId]
    if not foe then return end
    local okV, VS = pcall(require, "online.versus")
    local okC, Combat = pcall(require, "scenes.combat")
    if not (okV and okC) then return end
    f.vsShown = true
    local H = Combat.HERO or {e = {x = 582, y = 58, r = 30}, p = {x = 66, y = 556, r = 40}}
    local kind = run.fightKind
    local label = kind == "boss" and "Guardián" or kind == "elite" and "Élite" or "Duelo"
    local started = pcall(VS.begin, app, {label = require("idioma").tr(label), cx = 577, cy = 300,
        entries = {
            {who = {}, me = true, side = 1, target = function() return H.p.x - H.p.r, H.p.y - H.p.r, H.p.r * 2 end},
            {boss = {name = foe.name, title = foe.title or (kind == "boss" and "Guardián" or kind == "elite" and "Élite" or "Duelo"),
                portrait = enemyPortrait(foe), art = foe.art, kind = (kind == "boss" or kind == "elite") and kind or nil,
                border = kind == "boss" and {.80, .62, .20} or {.72, .26, .26}},
             side = 2, target = function() return H.e.x - H.e.r, H.e.y - H.e.r, H.e.r * 2 end},
        }})
    return started
end

-- ---------------------------------------------------------------------------------------------
-- Gancho de cambio de escena
-- ---------------------------------------------------------------------------------------------
RF.map = nil   -- {t0, dur, motion}

function RF.onSwitch(app, prev, name, args)
    RF.map = nil
    if RF.disabled() then return end
    if name == "combat" and prev ~= "combat" and not (type(args) == "table" and args.practice) and app.mode ~= "online" then
        pcall(startFight, app)
    elseif name == "map" and prev ~= "map" and not (type(args) == "table" and args.peek) and app.mode ~= "online" then
        local motion = app.data.options.motion ~= false
        RF.map = {t0 = app.t, dur = motion and 1.05 or .3, motion = motion}
        if motion then app:play("whoosh") end
    end
end

-- Estado del mapa que se abre: p (0-1), movimiento. nil si no hay animación.
function RF.mapState(app)
    local m = RF.map
    if not m then return nil end
    local p = (app.t - m.t0) / m.dur
    if p >= 1 then RF.map = nil; return nil end
    return {p = p, motion = m.motion}
end

function RF.blocksScene()
    local VS = package.loaded["online.versus"]
    return VS and VS.active() or false
end

function RF.update(app, dt)
    local VS = package.loaded["online.versus"]
    if VS and VS.active() then VS.update(dt) end
end

function RF.draw(app)
    local VS = package.loaded["online.versus"]
    if VS and VS.active() then VS.draw() end
end

function RF.mousepressed(app, x, y, b)
    local VS = package.loaded["online.versus"]
    if VS and VS.active() then return VS.mousepressed(x, y, b) end
    if RF.map then
        if app.t - RF.map.t0 > .12 and b == 1 then RF.map = nil end
        return true
    end
    return false
end

function RF.keypressed(app, key)
    local VS = package.loaded["online.versus"]
    if VS and VS.active() then return VS.keypressed(key) end
    if RF.map then
        if app.t - RF.map.t0 > .12 then RF.map = nil end
        return true
    end
    return false
end

-- ---------------------------------------------------------------------------------------------
-- Niebla del mapa: velo oscuro con un claro que se abre desde (ox, oy) y borde suave (malla con colores por vértice).
-- ---------------------------------------------------------------------------------------------
function RF.mapFog(app, st, ox, oy)
    if not st then return end
    local g = love.graphics
    local T = require("ui.theme")
    local p = st.p
    local col = {.03, .02, .06}
    if not st.motion then
        T.color(col, .9 * (1 - p))
        g.rectangle("fill", T.X0, T.Y0, T.X1 - T.X0, T.Y1 - T.Y0)
        return
    end
    local e = 1 - (1 - clamp(p / .92)) ^ 2
    local r0 = e * 1500
    local soft = 120 + 260 * e
    local A = .93 * (1 - clamp((p - .8) / .2))
    local R2 = 3200
    local N = 48
    local ga = T.gAlpha or 1
    local verts = {}
    local function pt(i, r, a)
        local an = (i % N) / N * math.pi * 2
        return {ox + math.cos(an) * r, oy + math.sin(an) * r, 0, 0, col[1], col[2], col[3], a * ga}
    end
    local function quad(i, ra, aa, rb, ab)
        local a1, a2, b1, b2 = pt(i, ra, aa), pt(i + 1, ra, aa), pt(i, rb, ab), pt(i + 1, rb, ab)
        verts[#verts + 1] = a1; verts[#verts + 1] = a2; verts[#verts + 1] = b1
        verts[#verts + 1] = a2; verts[#verts + 1] = b2; verts[#verts + 1] = b1
    end
    for i = 0, N - 1 do
        quad(i, r0, 0, r0 + soft, A)
        quad(i, r0 + soft, A, R2, A)
    end
    local ok, mesh = pcall(g.newMesh, verts, "triangles", "stream")
    if ok and mesh then
        g.setColor(1, 1, 1, 1)
        g.draw(mesh)
    end
    -- anillo de luz en el borde de la niebla que se abre
    local ra = clamp(1 - clamp((p - .55) / .45))
    if ra > 0 then
        T.glow(ox, oy, math.min(900, r0 + soft * .5) + 60, {1, .82, .38}, .12 * ra)
        local lw = g.getLineWidth()
        g.setLineWidth(2)
        T.color({1, .82, .38}, .35 * ra)
        g.circle("line", ox, oy, r0 + soft * .35)
        g.setLineWidth(lw)
    end
end

return RF
