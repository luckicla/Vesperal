-- Comprueba sintaxis/APIs que LuaJIT (Lua 5.1) no admite, tokenizando sin comentarios ni cadenas.
local f = assert(io.open(arg[1])); local src = f:read("a"); f:close()
local i, n, line = 1, #src, 1
local out = {}
local function add(msg) out[#out+1] = arg[1] .. ":" .. line .. ": " .. msg end
local toks = {}
while i <= n do
  local c = src:sub(i,i)
  if c == "\n" then line = line + 1; i = i + 1
  elseif src:sub(i,i+1) == "--" then
    local lvl = src:match("^%-%-%[(=*)%[", i)
    if lvl then local e = src:find("]" .. lvl .. "]", i, true); local seg = src:sub(i, e); for _ in seg:gmatch("\n") do line = line + 1 end; i = e + #lvl + 2
    else local e = src:find("\n", i) or n + 1; i = e end
  elseif c == '"' or c == "'" then
    local j = i + 1
    while j <= n do local d = src:sub(j,j); if d == "\\" then if src:sub(j+1,j+1) == "u" and src:sub(j+2,j+2) == "{" then add("escape \\u{} (5.3)") end; j = j + 2 elseif d == c then break else if d == "\n" then line = line + 1 end; j = j + 1 end end
    i = j + 1
  elseif src:match("^%[=*%[", i) then
    local lvl = src:match("^%[(=*)%[", i); local e = src:find("]" .. lvl .. "]", i, true); local seg = src:sub(i, e); for _ in seg:gmatch("\n") do line = line + 1 end; i = e + #lvl + 2
  else
    local two = src:sub(i, i+1)
    if two == "//" then add("división entera // (5.3)"); i = i + 2
    elseif two == "<<" or two == ">>" then add("desplazamiento de bits (5.3)"); i = i + 2
    elseif two == "~=" or two == "==" or two == "<=" or two == ">=" or two == ".." or two == "::" then i = i + 2
    elseif c == "&" or c == "|" then add("operador de bits " .. c .. " (5.3)"); i = i + 1
    elseif c == "~" then add("operador de bits ~ (5.3)"); i = i + 1
    else
      local w = src:match("^[%a_][%w_]*", i)
      if w then
        local prev = src:sub(math.max(1, i - 8), i - 1):match("([%.:]?)%s*$")
        local full = src:match("^[%a_][%w_%.]*", i)
        if prev == "" then
          if full:match("^utf8%.") then toks.utf8 = toks.utf8 or line end
          if full == "table.unpack" or full == "table.move" or full == "table.pack" or full:match("^string%.pack") or full:match("^string%.unpack") or full == "math.tointeger" or full == "math.type" or full == "math.ult" or full == "coroutine.isyieldable" then add(full .. " (5.3)") end
        end
        i = i + #w
      else i = i + 1 end
    end
  end
end
if toks.utf8 and not src:find('require%s*%(?%s*["\']utf8["\']') then line = toks.utf8; add("usa utf8 sin require(\"utf8\") (en LÖVE no es global)") end
for _, m in ipairs(out) do print(m) end
