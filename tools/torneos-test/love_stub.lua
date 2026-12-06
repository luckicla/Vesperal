-- Réplica mínima de LÖVE 11 que dibuja en SVG (para ver las pantallas de torneos sin tener LÖVE instalado).
-- No es LÖVE: aproxima rectángulos, líneas, círculos, texto (con las fuentes reales y sus anchos reales), imágenes y mezcla
-- aditiva. NO reproduce el shader del fondo animado (se sustituye por un degradado) ni los dibujos con rotación.
-- Uso:  local S = dofile("tools/torneos-test/love_stub.lua"); ...dibujar...; S.save("/tmp/x.html")  y  render.py → PNG.
local S = {}
local ROOT = (os.getenv("GAME_DIR") or "game") .. "/"
local ABS = (function()
    local p = io.popen("cd " .. ROOT .. " && pwd"); local d = p:read("*l"); p:close(); return d .. "/"
end)()
local metrics = dofile((os.getenv("TEST_DIR") or "tools/torneos-test") .. "/fontmetrics.lua")

local out, defs, clips, nclip = {}, {}, {}, 0
local M = {a = 1, d = 1, e = 0, f = 0}
local stack = {}
local color = {1, 1, 1, 1}
local blend = "alpha"
local scissor = nil
local lineWidth = 1
local curFont
local fontFaces, nfaces = {}, 0
S.time = 0
S.mouseDown = false
S.mx, S.my = 0, 0

local function esc(s)
    return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
local function num(x) return string.format("%.2f", x) end

local function attrs(fill, stroke)
    local t = {}
    local r, g, b, a = math.floor(color[1] * 255 + .5), math.floor(color[2] * 255 + .5), math.floor(color[3] * 255 + .5), color[4]
    if fill then t[#t + 1] = string.format('fill="rgb(%d,%d,%d)" fill-opacity="%.3f"', r, g, b, a)
    else t[#t + 1] = 'fill="none"' end
    if stroke then
        t[#t + 1] = string.format('stroke="rgb(%d,%d,%d)" stroke-opacity="%.3f" stroke-width="%.2f"', r, g, b, a, math.max(.5, lineWidth * M.a))
        t[#t + 1] = 'stroke-linejoin="round"'
    end
    if blend == "add" then t[#t + 1] = 'style="mix-blend-mode:plus-lighter"' end
    if scissor then
        local key = scissor.x .. "," .. scissor.y .. "," .. scissor.w .. "," .. scissor.h
        if not clips[key] then
            nclip = nclip + 1
            clips[key] = "c" .. nclip
            defs[#defs + 1] = string.format('<clipPath id="c%d"><rect x="%s" y="%s" width="%s" height="%s"/></clipPath>', nclip,
                num(scissor.x), num(scissor.y), num(scissor.w), num(scissor.h))
        end
        t[#t + 1] = 'clip-path="url(#' .. clips[key] .. ')"'
    end
    return table.concat(t, " ")
end

local function X(x) return M.a * x + M.e end
local function Y(y) return M.d * y + M.f end
local function emit(s) out[#out + 1] = s end

-- Fuentes ----------------------------------------------------------------------------------------------------------------
local Font = {}
Font.__index = Font
local function utf8chars(s)
    local t = {}
    for _, cp in utf8.codes(tostring(s), true) do t[#t + 1] = cp end
    return t
end
function Font:getWidth(s)
    local w = 0
    local m = self.m
    for _, cp in ipairs(utf8chars(s)) do w = w + (m.adv[cp] or m.adv[63] or .55) end
    return w * self.size
end
function Font:getHeight() return math.floor((self.m.asc + self.m.desc) * self.size + .5) end
function Font:getAscent() return self.m.asc * self.size end
function Font:getLineHeight() return self.lh or 1 end
function Font:setLineHeight(h) self.lh = h end
function Font:setFilter() end
function Font:getWrap(text, w)
    local lines = {}
    local maxw = 0
    for para in (tostring(text) .. "\n"):gmatch("(.-)\n") do
        local cur = ""
        for word in para:gmatch("%S+") do
            local try = cur == "" and word or (cur .. " " .. word)
            if w and self:getWidth(try) > w and cur ~= "" then
                lines[#lines + 1] = cur; maxw = math.max(maxw, self:getWidth(cur)); cur = word
            else cur = try end
        end
        lines[#lines + 1] = cur; maxw = math.max(maxw, self:getWidth(cur))
    end
    return maxw, lines
end

local function face(path)
    local file = path:match("([^/]+)$")
    if not fontFaces[file] then
        nfaces = nfaces + 1
        fontFaces[file] = {name = "F" .. nfaces, path = ABS .. "fonts/" .. file}
    end
    return fontFaces[file]
end

-- Imágenes ---------------------------------------------------------------------------------------------------------------
local function pngSize(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local d = f:read(32); f:close()
    if not d or #d < 24 or d:sub(2, 4) ~= "PNG" then return nil end
    local function u32(i) local a, b, c, e = d:byte(i, i + 3); return ((a * 256 + b) * 256 + c) * 256 + e end
    return u32(17), u32(21)
end
local Image = {}
Image.__index = Image
function Image:getDimensions() return self.w, self.h end
function Image:getWidth() return self.w end
function Image:getHeight() return self.h end
function Image:setFilter(min, mag) self.filter = mag end
local ImageData = {}
ImageData.__index = ImageData
function ImageData:getDimensions() return self.w, self.h end
function ImageData:getWidth() return self.w end
function ImageData:getHeight() return self.h end
function ImageData:mapPixel(fn) self.fn = fn end
function ImageData:setPixel() end
function ImageData:getPixel() return .5, .5, .5, 1 end

-- love --------------------------------------------------------------------------------------------------------------------
love = {}
local G = {}
love.graphics = G
function G.getDimensions() return 1280, 720 end
function G.getWidth() return 1280 end
function G.getHeight() return 720 end
function G.getDPIScale() return 1 end
function G.push() stack[#stack + 1] = {a = M.a, d = M.d, e = M.e, f = M.f} end
function G.pop() local s = table.remove(stack); if s then M = s end end
function G.origin() M = {a = 1, d = 1, e = 0, f = 0} end
function G.translate(x, y) M = {a = M.a, d = M.d, e = M.e + M.a * x, f = M.f + M.d * (y or 0)} end
function G.scale(sx, sy) M = {a = M.a * sx, d = M.d * (sy or sx), e = M.e, f = M.f} end
function G.setColor(r, g, b, a)
    if type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
    color = {r, g, b, a or 1}
end
function G.getColor() return color[1], color[2], color[3], color[4] end
function G.setBlendMode(m) blend = m end
function G.getBlendMode() return blend, "alphamultiply" end
function G.setLineWidth(w) lineWidth = w end
function G.getLineWidth() return lineWidth end
function G.setLineStyle() end
function G.setLineJoin() end
function G.setScissor(x, y, w, h)
    if x then scissor = {x = x, y = y, w = w, h = h} else scissor = nil end
end
function G.getScissor() if scissor then return scissor.x, scissor.y, scissor.w, scissor.h end end
function G.intersectScissor() end
function G.setShader() end
function G.getShader() return nil end
function G.newShader() return {send = function() end, hasUniform = function() return false end} end
function G.newCanvas(w, h) return {getDimensions = function() return w or 1280, h or 720 end, setFilter = function() end} end
function G.setCanvas() end
function G.getCanvas() return nil end
function G.setDefaultFilter() end
function G.setFont(f) curFont = f end
function G.getFont() return curFont end
function G.newFont(path, size)
    if type(path) == "number" then size, path = path, "fonts/FiraSans-Bold.ttf" end
    local file = path:match("([^/]+)$")
    local m = metrics[file] or metrics["FiraSans-Bold.ttf"]
    local f = setmetatable({path = path, size = size or 12, m = m, lh = 1}, Font)
    face(path)
    return f
end
function G.clear(r, g, b, a)
    if type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
    local c = color
    color = {r or 0, g or 0, b or 0, a or 1}
    local old = scissor; scissor = nil
    emit(string.format('<rect x="0" y="0" width="1280" height="720" %s/>', attrs(true)))
    scissor = old; color = c
end

function G.rectangle(mode, x, y, w, h, rx)
    local fill = mode == "fill"
    local r = rx and rx > 0 and string.format(' rx="%s"', num(rx * M.a)) or ""
    emit(string.format('<rect x="%s" y="%s" width="%s" height="%s"%s %s/>', num(X(x)), num(Y(y)), num(w * M.a), num(h * M.d), r, attrs(fill, not fill)))
end
local function flatten(...)
    local a = {...}
    if type(a[1]) == "table" then return a[1] end
    return a
end
function G.polygon(mode, ...)
    local p = flatten(...)
    local pts = {}
    for i = 1, #p - 1, 2 do pts[#pts + 1] = num(X(p[i])) .. "," .. num(Y(p[i + 1])) end
    emit(string.format('<polygon points="%s" %s/>', table.concat(pts, " "), attrs(mode == "fill", mode ~= "fill")))
end
function G.line(...)
    local p = flatten(...)
    local pts = {}
    for i = 1, #p - 1, 2 do pts[#pts + 1] = num(X(p[i])) .. "," .. num(Y(p[i + 1])) end
    emit(string.format('<polyline points="%s" %s/>', table.concat(pts, " "), attrs(false, true)))
end
function G.circle(mode, x, y, r)
    emit(string.format('<circle cx="%s" cy="%s" r="%s" %s/>', num(X(x)), num(Y(y)), num(r * M.a), attrs(mode == "fill", mode ~= "fill")))
end
function G.ellipse(mode, x, y, rx, ry)
    emit(string.format('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" %s/>', num(X(x)), num(Y(y)), num(rx * M.a), num(ry * M.d), attrs(mode == "fill", mode ~= "fill")))
end
function G.arc() end

function G.print(s, x, y)
    local f = curFont or G.newFont(12)
    local fc = face(f.path)
    local size = f.size * M.a
    emit(string.format('<text x="%s" y="%s" font-family="%s" font-size="%s" xml:space="preserve" %s>%s</text>',
        num(X(x or 0)), num(Y(y or 0) + f.m.asc * size), fc.name, num(size), attrs(true), esc(s)))
end
G.printf = function(s, x, y, w, align)
    local f = curFont
    local tw = f:getWidth(s)
    if align == "center" then x = x + (w - tw) / 2 elseif align == "right" then x = x + w - tw end
    G.print(s, x, y)
end

function G.newImage(src)
    if type(src) == "table" and src.fn then
        return setmetatable({data = src, w = src.w, h = src.h}, Image)
    end
    if type(src) == "table" and src.path then return setmetatable({path = src.path, w = src.w, h = src.h}, Image) end
    if type(src) == "table" then return setmetatable({data = src, w = src.w or 1, h = src.h or 1}, Image) end
    local w, h = pngSize(ROOT .. src)
    if not w then error("no se puede abrir la imagen " .. tostring(src)) end
    return setmetatable({path = ABS .. src, w = w, h = h}, Image)
end
function G.newQuad(x, y, w, h, sw, sh) return {x = x, y = y, w = w, h = h} end

local function drawGeneric(img, quad, x, y, r, sx, sy, ox, oy)
    sx = sx or 1; sy = sy or sx; ox = ox or 0; oy = oy or 0
    local iw, ih = img.w, img.h
    local qw, qh = quad and quad.w or iw, quad and quad.h or ih
    local dx, dy = x - ox * sx, y - oy * sy
    local W, H = qw * sx * M.a, qh * sy * M.d
    local px, py = X(dx), Y(dy)
    local extra = ""
    if blend == "add" then extra = "mix-blend-mode:plus-lighter;" end
    local clip = ""
    if scissor then
        local key = scissor.x .. "," .. scissor.y .. "," .. scissor.w .. "," .. scissor.h
        if not clips[key] then
            nclip = nclip + 1; clips[key] = "c" .. nclip
            defs[#defs + 1] = string.format('<clipPath id="c%d"><rect x="%s" y="%s" width="%s" height="%s"/></clipPath>', nclip,
                num(scissor.x), num(scissor.y), num(scissor.w), num(scissor.h))
        end
        clip = ' clip-path="url(#' .. clips[key] .. ')"'
    end
    local op = color[4]
    if img.data and img.data.fn then
        -- imágenes de apoyo de theme.lua (brillo radial 64x64, degradado 1x64, punto 16x16)
        local r8, g8, b8 = math.floor(color[1] * 255 + .5), math.floor(color[2] * 255 + .5), math.floor(color[3] * 255 + .5)
        nclip = nclip + 1
        local id = "g" .. nclip
        if img.w == 1 then
            defs[#defs + 1] = string.format('<linearGradient id="%s" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="rgb(%d,%d,%d)" stop-opacity="%.3f"/><stop offset="1" stop-color="rgb(%d,%d,%d)" stop-opacity="0"/></linearGradient>', id, r8, g8, b8, op, r8, g8, b8)
            emit(string.format('<rect x="%s" y="%s" width="%s" height="%s" fill="url(#%s)" style="%s"%s/>', num(px), num(py), num(W), num(H), id, extra, clip))
        else
            local stops = {}
            for i = 0, 8 do
                local d = i / 8
                local v = math.max(0, 1 - d) ^ (img.w == 64 and 2 or 1.5)
                stops[#stops + 1] = string.format('<stop offset="%.3f" stop-color="rgb(%d,%d,%d)" stop-opacity="%.3f"/>', d, r8, g8, b8, v * op)
            end
            defs[#defs + 1] = string.format('<radialGradient id="%s">%s</radialGradient>', id, table.concat(stops))
            emit(string.format('<rect x="%s" y="%s" width="%s" height="%s" fill="url(#%s)" style="%s"%s/>', num(px), num(py), num(W), num(H), id, extra, clip))
        end
        return
    end
    if not img.path then return end
    local rend = img.filter == "nearest" and "image-rendering:pixelated;" or ""
    if quad then
        emit(string.format('<svg x="%s" y="%s" width="%s" height="%s" viewBox="%s %s %s %s" preserveAspectRatio="none" overflow="hidden" style="%s%s" opacity="%.3f"%s><image href="file://%s" width="%d" height="%d" preserveAspectRatio="none"/></svg>',
            num(px), num(py), num(W), num(H), quad.x, quad.y, quad.w, quad.h, rend, extra, op, clip, img.path, iw, ih))
    else
        emit(string.format('<image href="file://%s" x="%s" y="%s" width="%s" height="%s" preserveAspectRatio="none" style="%s%s" opacity="%.3f"%s/>',
            img.path, num(px), num(py), num(W), num(H), rend, extra, op, clip))
    end
end
function G.draw(img, a, b, c, d, e, f, g2, h)
    if type(a) == "table" then return drawGeneric(img, a, b, c, d, e, f, g2, h) end
    return drawGeneric(img, nil, a, b, c, d, e, f, g2)
end

love.image = {
    newImageData = function(a, b)
        if type(a) == "number" then return setmetatable({w = a, h = b}, ImageData) end
        local w, h = pngSize(ROOT .. tostring(a))
        if not w then error("no se puede abrir " .. tostring(a)) end
        return setmetatable({w = w, h = h, path = ABS .. tostring(a)}, ImageData)
    end,
}
love.filesystem = {
    getInfo = function(p)
        local f = io.open(ROOT .. p, "rb")
        if f then f:close(); return {type = "file"} end
        return nil
    end,
    read = function(p) local f = io.open(ROOT .. p, "rb"); if not f then return nil end local d = f:read("*a"); f:close(); return d end,
    newFileData = function(d) return d end,
    getSaveDirectory = function() return "/tmp" end,
    createDirectory = function() end, write = function() return true end, remove = function() end,
}
love.timer = {getTime = function() return S.time end, getFPS = function() return 60 end, getDelta = function() return 1 / 60 end}
love.mouse = {isDown = function() return S.mouseDown end, getPosition = function() return S.mx, S.my end,
    setVisible = function() end, setCursor = function() end, getSystemCursor = function() return {} end}
love.keyboard = {setKeyRepeat = function() end, setTextInput = function() end, isDown = function() return false end}
love.system = {getOS = function() return "Linux" end, setClipboardText = function() end, getClipboardText = function() return "" end,
    openURL = function() end, vibrate = function() end}
love.math = {random = function(a, b)
    if not a then return math.random() end
    if not b then return math.random(a) end
    return math.random(a, b)
end, newRandomGenerator = function() return {random = math.random} end, setRandomSeed = function() end}
love.window = {setTitle = function() end, getMode = function() return 1280, 720, {} end, setMode = function() end}
love.event = {quit = function() end, push = function() end}
love.audio = {newSource = function() return {play = function() end, stop = function() end, setVolume = function() end, setPitch = function() end, clone = function() return {play = function() end, setVolume = function() end, setPitch = function() end} end} end}
love.sound = {newSoundData = function() return {} end}
love.thread = {}
love.data = {}

-- Salida ---------------------------------------------------------------------------------------------------------------------
function S.reset()
    out, defs, clips, nclip = {}, {}, {}, 0
    M = {a = 1, d = 1, e = 0, f = 0}
    stack = {}
    color = {1, 1, 1, 1}
    blend = "alpha"
    scissor = nil
end

function S.save(path)
    local faces = {}
    for file, f in pairs(fontFaces) do
        faces[#faces + 1] = string.format('@font-face{font-family:%s;src:url("file://%s")}', f.name, f.path)
    end
    local f = assert(io.open(path, "w"))
    f:write('<!DOCTYPE html><html><head><meta charset="utf-8"><style>', table.concat(faces, "\n"),
        'html,body{margin:0;background:#000;overflow:hidden}svg{display:block}text{white-space:pre}</style></head><body>',
        '<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="720" viewBox="0 0 1280 720"><defs>', table.concat(defs), '</defs>',
        table.concat(out, "\n"), '</svg></body></html>')
    f:close()
end

return S
