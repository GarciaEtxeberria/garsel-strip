-- @description GarselStrip - Preset manager (guarda y lee presets en carpetas)
-- @author Garsel Audio
-- @version 1.3
-- @about Arranca solo con REAPER. El plugin Garsel Strip le pide guardar/leer presets.
--   Presets del usuario en: <REAPER>/Effects/GarselStrip/presets/<MODULO>/<carpetas...>/<nombre>.gsp
--   Ediciones de Garsel Audio (llegan con ReaPack > Synchronize): <REAPER>/Effects/GarselStrip/editions/<MODULO>/<edicion>/<nombre>.gsp
--   Las ediciones son de solo lectura: Save siempre guarda en presets/, nunca en editions/.

local PB, MNU = 70000, 80000
local NAMES = {[0]="RACK",[1]="SMACK",[2]="GATE",[3]="PREAMP",[4]="SERIE E",[5]="7611 NEW",[6]="7611 OLD",[7]="7611 BLACK",[8]="VCA ONE",[9]="EL8",[10]="L2A",[11]="RUPERT",[12]="DRIVE",[13]="DE-ESSER",[14]="JIMMY BASS",[15]="BASS GLUE",[16]="DRUMS GLUE",[17]="GANG GLUE",[18]="TRIMMER"}
local ROOT = reaper.GetResourcePath() .. "/Effects/GarselStrip/presets"
local EDROOT = reaper.GetResourcePath() .. "/Effects/GarselStrip/editions"   -- solo lectura (lo gestiona ReaPack)
local EDLABEL = "GARSEL EDICIONES"
local SEP = package.config:sub(1,1)
reaper.gmem_attach("GarselStrip")

-- una sola copia funcionando
local now = reaper.time_precise()
local last = tonumber(reaper.GetExtState("GarselStrip", "pm_alive") or "") or 0
if math.abs(now - last) < 3 then return end

-- arrancar solo con REAPER (se apunta una vez en Scripts/__startup.lua)
local me = ({reaper.get_action_context()})[2]
do
  local su = reaper.GetResourcePath() .. "/Scripts/__startup.lua"
  local f = io.open(su, "r"); local txt = f and f:read("*a") or ""; if f then f:close() end
  local line = "dofile([[" .. me .. "]])"
  if not txt:find(line, 1, true) then
    if txt:find("GarselStrip_Presets.lua", 1, true) then
      -- ya apuntaba a otra copia (p. ej. la instalada a mano): se cambia por esta
      txt = txt:gsub("dofile%(%[%[[^%]]-GarselStrip_Presets%.lua%]%]%)", (line:gsub("%%", "%%%%")))
      f = io.open(su, "w"); if f then f:write(txt); f:close() end
    else
      f = io.open(su, "a")
      if f then f:write("\n-- Garsel Strip: gestor de presets\n" .. line .. "\n"); f:close() end
    end
  end
end

local function clean(s) s = (s or ""):gsub('[\\/:*?"<>|]', ""):gsub("^[%s#!<>]+", ""):gsub("%s+$", ""); return s end
local function mkdirs(p) reaper.RecursiveCreateDirectory(p, 0) end

-- lista ordenada de carpetas y archivos
local function listdir(p)
  local dirs, files = {}, {}
  reaper.EnumerateSubdirectories(p, -1); reaper.EnumerateFiles(p, -1)   -- refresca la cache
  local i = 0; while true do local d = reaper.EnumerateSubdirectories(p, i); if not d then break end; dirs[#dirs+1] = d; i = i + 1 end
  i = 0; while true do local f = reaper.EnumerateFiles(p, i); if not f then break end
    if f:lower():match("%.gsp$") then files[#files+1] = f end; i = i + 1 end
  table.sort(dirs, function(a,b) return a:lower() < b:lower() end)
  table.sort(files, function(a,b) return a:lower() < b:lower() end)
  return dirs, files
end

-- menu para gfx_showmenu: carpetas como submenus (">" abre, "<" cierra); devuelve texto y lista de archivos
local function build(p, depth, items)
  local dirs, files = listdir(p)
  local parts = {}
  for _, f in ipairs(files) do items[#items+1] = p .. "/" .. f; parts[#parts+1] = (f:gsub("%.gsp$", ""):gsub("&", "&&")) end
  for _, d in ipairs(dirs) do
    local sub = build(p .. "/" .. d, depth + 1, items)
    if sub then parts[#parts+1] = ">" .. d:gsub("&", "&&") .. "|" .. sub end
  end
  if #parts == 0 then return nil end
  local out = table.concat(parts, "|")
  if depth > 0 then out = out:gsub("([^|]*)$", "<%1") end   -- cierra el submenu en su ultimo elemento
  return out
end

local ITEMS = {}
local function put_str(base, s)
  local n = math.min(#s, 5990); reaper.gmem_write(base, n)
  for i = 1, n do reaper.gmem_write(base + i, s:byte(i)) end
end
local function refresh()
  for k, nm in pairs(NAMES) do
    local p = ROOT .. "/" .. nm; local items = {}
    -- primero las ediciones (submenu aparte); luego los presets del usuario
    local ep = EDROOT .. "/" .. nm
    local e = build(ep, 1, items)   -- nil si no hay ediciones (o la carpeta no existe)
    local m = reaper.file_exists(p) and build(p, 0, items) or nil
    if not m then mkdirs(p) end
    if e then m = ">" .. EDLABEL .. "|" .. e .. (m and ("|" .. m) or "") end
    ITEMS[k] = items; put_str(MNU + k * 6000, m or "")
  end
end

local function name_of(path) return (path:match("([^/\\]+)%.gsp$") or "") end

local function save(key)
  local n = math.floor(reaper.gmem_read(PB + 99))
  local lastf = reaper.GetExtState("GarselStrip", "lastfolder_" .. key)
  local ok, ans = reaper.GetUserInputs("Garsel Strip - Save " .. (key == 0 and "rack" or NAMES[key]) .. " preset", 2,
    "Folder (e.g. DRUMS/Kick),Preset name,extrawidth=180", lastf .. ",")
  if not ok then return false end
  local folder, name = ans:match("^(.-),(.*)$")
  local segs = {}; for s0 in (folder or ""):gmatch("[^/\\]+") do local s = clean(s0); if s ~= "" then segs[#segs+1] = s end end
  name = clean(name); if name == "" then return false end
  local dir = ROOT .. "/" .. NAMES[key] .. (#segs > 0 and "/" .. table.concat(segs, "/") or "")
  mkdirs(dir)
  local path = dir .. "/" .. name .. ".gsp"
  if reaper.file_exists(path) and reaper.ShowMessageBox('"' .. name .. '" already exists. Replace it?', "Garsel Strip", 4) ~= 6 then return false end
  local f = io.open(path, "w"); if not f then reaper.ShowMessageBox("Could not write:\n" .. path, "Garsel Strip", 0); return false end
  f:write("GarselStrip preset 1\nkey=" .. key .. "\n")
  local v = {}; for i = 0, n - 1 do v[#v+1] = string.format("%.6f", reaper.gmem_read(PB + 100 + i)) end
  f:write("v=" .. table.concat(v, ",") .. "\n"); f:close()
  reaper.SetExtState("GarselStrip", "lastfolder_" .. key, table.concat(segs, "/"), true)
  put_str(PB + 600, name); refresh(); return true
end

local function load(key, item)
  local path = ITEMS[key] and ITEMS[key][item]; if not path then return false end
  local f = io.open(path, "r"); if not f then return false end
  local txt = f:read("*a"); f:close()
  local fk = tonumber(txt:match("key=(%d+)")); if fk ~= key then return false end
  local i = 0; for x in (txt:match("v=([^\n]*)") or ""):gmatch("[^,]+") do reaper.gmem_write(PB + 100 + i, tonumber(x) or 0); i = i + 1 end
  put_str(PB + 600, name_of(path)); return true
end

local function open_folder(key)
  local p = ROOT .. (key and NAMES[key] and ("/" .. NAMES[key]) or ""); mkdirs(p)
  if reaper.CF_ShellExecute then reaper.CF_ShellExecute(p)
  elseif SEP == "\\" then os.execute('explorer "' .. p:gsub("/", "\\") .. '"') else os.execute('open "' .. p .. '"') end
end

refresh()
reaper.gmem_write(PB + 10, 0)   -- al arrancar, ninguna peticion pendiente (si quedo una respuesta vieja, bloqueaba los Save)
local beat, tscan, tdone = 0, 0, nil
local function loop()
  beat = beat + 1; reaper.gmem_write(PB + 1, beat)
  local t = reaper.time_precise()
  reaper.SetExtState("GarselStrip", "pm_alive", tostring(t), false)
  local cmd = reaper.gmem_read(PB + 10)
  if cmd > 0 then
    local key = math.floor(reaper.gmem_read(PB + 12)); local item = math.floor(reaper.gmem_read(PB + 13))
    if cmd == 1 then reaper.gmem_write(PB + 10, save(key) and -3 or -4)
    elseif cmd == 2 then reaper.gmem_write(PB + 10, load(key, item) and -2 or -4)
    elseif cmd == 3 then open_folder(key); reaper.gmem_write(PB + 10, -4)
    else reaper.gmem_write(PB + 10, 0) end
  elseif cmd < 0 and t - (tdone or t) > 2 then reaper.gmem_write(PB + 10, 0)   -- respuesta que nadie recogio (plugin cerrado o reiniciado)
  end
  if cmd < 0 then tdone = tdone or t else tdone = nil end
  if t - tscan > 3 then tscan = t; refresh() end   -- recoge presets copiados a mano o llegados por ReaPack
  reaper.defer(loop)
end
reaper.atexit(function() reaper.gmem_write(PB + 1, -1); reaper.SetExtState("GarselStrip", "pm_alive", "0", false) end)
loop()
