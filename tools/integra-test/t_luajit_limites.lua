-- LÖVE usa LuaJIT, que no admite más de 60 variables de fuera (upvalues) en una función ni más de 200 locales.
-- texlua (Lua 5.3) sí lo permite, así que el resto de pruebas no lo ven: el juego compila aquí y en LÖVE no arranca.
local root = "../../game"
local bad = {}
local p = io.popen('find "' .. root .. '" -name "*.lua"')
for file in p:lines() do
    local h = io.popen('texluac -l -l -p "' .. file .. '" 2>/dev/null')
    local fn, inLocals, nloc = "?", false, 0
    for line in h:lines() do
        local head = line:match("^(main <.->)") or line:match("^(function <.->)")
        if head then fn = head end
        local nu = line:match("^upvalues %((%d+)%)")
        if nu and tonumber(nu) > 60 then bad[#bad + 1] = file .. ": " .. nu .. " upvalues en " .. fn end
        local nl = line:match("^locals %((%d+)%)")
        if nl and tonumber(nl) > 200 then bad[#bad + 1] = file .. ": " .. nl .. " locales en " .. fn end
    end
    h:close()
end
p:close()
if #bad > 0 then
    for _, b in ipairs(bad) do print("FALLO", b) end
    os.exit(1)
end
print("LUAJIT OK")
