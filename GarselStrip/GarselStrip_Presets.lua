-- @description GarselStrip - Preset manager (guarda y lee presets en carpetas)
-- @author Garsel Audio
-- @version 2.6
-- @changelog La ventana de presets se ajusta justo a su contenido con cualquier VIEW (100 / 125 / 150 %) y al estirarla. Nuevo boton OK (o Intro) para cerrarla.
-- @about Arranca solo con REAPER. El plugin Garsel Strip le pide guardar/leer presets.
--   Presets del usuario en: <REAPER>/Data/GarselStrip/presets/<MODULO>/<carpetas...>/<nombre>.gsp
--   Familia GARSEL, presets de Garsel Audio (llegan con ReaPack > Synchronize): <REAPER>/Data/GarselStrip/garsel/<MODULO>/<carpetas...>/<nombre>.gsp
--   GARSEL es de solo lectura: Save siempre guarda en presets/. Favoritos: <REAPER>/Data/GarselStrip/favorites.txt

local PB, MNU, BR = 70000, 80000, 220000
local NAMES = {[0]="RACK",[1]="SMACK",[2]="GATE",[3]="PREAMP",[4]="SERIE E",[5]="7611 NEW",[6]="7611 OLD",[7]="7611 BLACK",[8]="VCA ONE",[9]="EL8",[10]="L2A",[11]="RUPERT",[12]="DRIVE",[13]="DE-ESSER",[14]="JIMMY BASS",[15]="BASS GLUE",[16]="DRUMS GLUE",[17]="GANG GLUE",[18]="TRIMMER",[19]="NEVAPI",[20]="IMAGER",[21]="EQ MATCH"}
local DATA = reaper.GetResourcePath() .. "/Data/GarselStrip"
local ROOT = DATA .. "/presets"
local OLDROOT = reaper.GetResourcePath() .. "/Effects/GarselStrip/presets"   -- hasta la 1.8: REAPER los ensenaba como efectos JS
local EDROOT = DATA .. "/garsel"   -- solo lectura (lo gestiona ReaPack)
local EDLABEL = "GARSEL"
local SEP = package.config:sub(1,1)
reaper.gmem_attach("GarselStrip")

-- una sola copia funcionando
local now = reaper.time_precise()
local last = tonumber(reaper.GetExtState("GarselStrip", "pm_alive") or "") or 0
if math.abs(now - last) < 3 then return end

-- arrancar solo con REAPER (se apunta una vez en Scripts/__startup.lua)
local me = (debug.getinfo(1, "S").source or ""):match("^@(.*)$") or ""
if not me:find("GarselStrip_Presets.lua", 1, true) then me = ({reaper.get_action_context()})[2] or "" end

local function readall(p) local f = io.open(p, "rb"); if not f then return nil end local t = f:read("*a"); f:close(); return t end
-- 2.3: escribe en un archivo aparte, lo comprueba y solo entonces sustituye al bueno
local function write_safe(p, txt)
  local tmp = p .. ".tmp"
  local f = io.open(tmp, "wb"); if not f then return false end
  f:write(txt); f:close()
  if readall(tmp) ~= txt then os.remove(tmp); return false end
  local old = readall(p)
  if old then os.remove(p) end
  if os.rename(tmp, p) and readall(p) == txt then return true end
  if old then f = io.open(p, "wb"); if f then f:write(old); f:close() end end
  os.remove(tmp); return false
end

-- 2.3: la linea comprueba que el archivo existe: si se desinstala, REAPER abre sin error
if me:find("GarselStrip_Presets.lua", 1, true) then
  local su = reaper.GetResourcePath() .. "/Scripts/__startup.lua"
  local txt = readall(su) or ""
  local line = "do local p = [[" .. me .. "]]; local f = io.open(p); if f then f:close(); dofile(p) end end"
  if not txt:find(line, 1, true) then
    local out = {}
    for l in (txt:gsub("\r\n", "\n") .. "\n"):gmatch("(.-)\n") do
      -- se quitan solo las lineas que puso este script (la de antes y la de otra copia)
      local own = l:match("^%s*dofile%(%[%[[^%]]-GarselStrip_Presets%.lua%]%]%)%s*$") or l:match("^do local p = %[%[[^%]]-GarselStrip_Presets%.lua%]%]; local f = io%.open%(p%)")
        or l == "-- Garsel Strip: gestor de presets"
      if not own then out[#out+1] = l end
    end
    while out[#out] == "" do out[#out] = nil end
    local new = table.concat(out, "\n") .. (#out > 0 and "\n\n" or "") .. "-- Garsel Strip: gestor de presets\n" .. line .. "\n"
    if txt ~= "" and not reaper.file_exists(su .. ".garsel_bak") then local f = io.open(su .. ".garsel_bak", "wb"); if f then f:write(txt); f:close() end end
    write_safe(su, new)
  end
end

local function clean(s) s = (s or ""):gsub('[\\/:*?"<>|%c]', ""):gsub("^[%s#!<>]+", ""):gsub("[%s%.]+$", ""); return s end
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

-- 1.9: pasa los presets de Effects/ a Data/. Copia, comprueba la copia y solo entonces borra el original
local function migrate(rel)
  local src, dst = OLDROOT .. rel, ROOT .. rel
  local dirs, files = listdir(src)
  for _, f in ipairs(files) do
    local txt = readall(src .. "/" .. f)
    if txt then
      mkdirs(dst)
      local base, to, k = f:gsub("%.[gG][sS][pP]$", ""), nil, 1
      while true do   -- si ya hay otro distinto con ese nombre, se guarda como "nombre (2)"
        to = dst .. "/" .. base .. (k > 1 and " (" .. k .. ")" or "") .. ".gsp"
        local ex = readall(to)
        if ex == nil or ex == txt then break end
        k = k + 1
      end
      if readall(to) == nil then local o = io.open(to, "wb"); if o then o:write(txt); o:close() end end
      if readall(to) == txt then os.remove(src .. "/" .. f) end
    end
  end
  for _, d in ipairs(dirs) do migrate(rel .. "/" .. d) end
end
pcall(migrate, "")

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
    local m = build(p, 0, items)
    if not m then mkdirs(p) end
    if e then m = ">" .. EDLABEL .. "|" .. e .. (m and ("|" .. m) or "") end
    ITEMS[k] = items; put_str(MNU + k * 6000, m or "")
  end
end

local function name_of(path) return (path:match("([^/\\]+)%.gsp$") or "") end

-- piel comun de las ventanas Garsel Audio (Scripts/Garsel Strip/Garsel Tools/Garsel_UI.lua); si no esta, ventana de REAPER
local UI
do
  local here = (me or ""):match("^(.*[/\\])") or ""
  for _, p in ipairs({ here .. "ui/Garsel_UI.lua", here .. "../Garsel Tools/Garsel_UI.lua", reaper.GetResourcePath() .. "/Scripts/Garsel Strip/Garsel Tools/Garsel_UI.lua" }) do
    if reaper.file_exists(p) then local ok, m = pcall(dofile, p); if ok and type(m) == "table" then UI = m; break end end
  end
end

-- guarda los n valores que hay en vb; devuelve si se pudo y la ruta dentro de presets/<MODULO>/
local function write_preset(key, folder, name, vb, n, root)
  local segs = {}; for s0 in (folder or ""):gmatch("[^/\\]+") do local s = clean(s0); if s ~= "" then segs[#segs+1] = s end end
  name = clean(name); if name == "" then return false end
  local dir = (root or ROOT) .. "/" .. NAMES[key] .. (#segs > 0 and "/" .. table.concat(segs, "/") or "")
  mkdirs(dir)
  local path = dir .. "/" .. name .. ".gsp"
  if reaper.file_exists(path) and reaper.ShowMessageBox('"' .. name .. '" already exists. Replace it?', "Garsel Strip", 4) ~= 6 then return false end
  local v = {}; for i = 0, n - 1 do v[#v+1] = string.format("%.6f", reaper.gmem_read(vb + i)) end
  if not write_safe(path, "GarselStrip preset 1\nkey=" .. key .. "\nv=" .. table.concat(v, ",") .. "\n") then
    reaper.ShowMessageBox("Could not write:\n" .. path, "Garsel Strip", 0); return false end
  if not root then reaper.SetExtState("GarselStrip", "lastfolder_" .. key, table.concat(segs, "/"), true) end
  put_str(PB + 600, name); refresh(); return true, (#segs > 0 and table.concat(segs, "/") .. "/" or "") .. name .. ".gsp"
end

-- 2.3: solo se carga si estan todos los valores (26 de un modulo, 8 x 31 de la caja) y son numeros; fuera de rango se ajustan
local function read_preset(path, key, vb, nb)
  local txt = readall(path); if not txt then return false end
  if tonumber(txt:match("key=(%d+)")) ~= key then return false end
  local v = {}
  for x in (txt:match("v=([^\r\n]*)") or ""):gmatch("[^,]+") do
    local n = tonumber(x); if not n or n ~= n or math.abs(n) > 1e6 then return false end
    v[#v+1] = n
  end
  if #v ~= (key == 0 and 248 or 26) then return false end
  for i = 1, #v do
    local k = key == 0 and (i - 1) % 31 or 5
    local hi = k == 0 and 21 or k == 4 and 200 or 1
    reaper.gmem_write(vb + i - 1, math.max(0, math.min(hi, v[i])))
  end
  put_str(nb, name_of(path)); return true
end
local function load(key, item) local p = ITEMS[key] and ITEMS[key][item]; return p and read_preset(p, key, PB + 100, PB + 600) or false end

local function open_folder(key)
  local p = ROOT .. (key and NAMES[key] and ("/" .. NAMES[key]) or ""); mkdirs(p)
  if reaper.CF_ShellExecute then reaper.CF_ShellExecute(p)
  elseif SEP == "\\" then os.execute('explorer "' .. p:gsub("/", "\\") .. '"') else os.execute('open "' .. p .. '"') end
end

-- ===== NAVEGADOR DE PRESETS (2.0): una sola ventana para elegir y guardar =====
-- Izquierda: familias de fabrica (DRUMS, BASS, GUITARS, VOCALS...), GARSEL (presets de Garsel Audio, solo lectura) y USER
-- (favoritos y carpetas del usuario). Derecha: los presets; al pinchar uno se carga y la ventana sigue abierta.
-- Buzon con el plugin (gmem, desde BR): 0 version viva; 1 peticion de abrir; 2 id de la instancia; 3 modulo; 4 ranura;
-- 5 preset puesto; 6 abrir guardando; 8 tamano del plugin (1 = VIEW 100 %); 10 orden (1 fabrica, 2 usuario, 3 pedir valores, 4 poner nombre; responde -1 bien, -2 no);
-- 11 indice; 12 modulo; 13 ranura; 100 menu de fabrica; 9000 nombre; 9999 numero de valores; 10000 valores; 10600 nombre
local BW
local W, H = 820, 662
local LX, LW, RX, RW, TY, RH, NR = 24, 236, 272, 524, 122, 34, 13
local FAV = DATA .. "/favorites.txt"
local FAMS = { KICK = "DRUMS", SNARE = "DRUMS", TOMS = "DRUMS", OH = "DRUMS", ROOM = "DRUMS", ["DRUM BUS"] = "DRUMS", DRUMS = "DRUMS",
  BASS = "BASS", GTR = "GUITARS", LEAD = "GUITARS", VOX = "VOCALS", SCREAM = "VOCALS", BGV = "VOCALS", GANG = "VOCALS", ["MIX BUS"] = "MIX" }
local GRPS = { OH = "OVERHEADS", BGV = "BACKING VOCALS", VOX = "LEAD VOCALS", GTR = "GUITARS", LEAD = "LEAD GUITARS", SCREAM = "SCREAMS" }
local ORDER = { "DRUMS", "BASS", "GUITARS", "VOCALS", "MIX" }

local function get_str(base)
  local t = {}; for i = 1, math.min(8000, math.floor(reaper.gmem_read(base))) do t[i] = string.char(math.floor(reaper.gmem_read(base + i)) & 255) end
  return table.concat(t)
end
local function segments(folder)
  local t = {}; for s0 in (folder or ""):gmatch("[^/\\]+") do local s = clean(s0); if s ~= "" then t[#t+1] = s end end
  return t
end

-- presets de fabrica: salen del mismo menu que usa el plugin; idx = numero de orden, que es lo que entiende el plugin
local function factory(menu)
  local out, grp, idx = {}, nil, 0
  for e in (menu .. "|"):gmatch("([^|]*)|") do
    local folder = e:match("^>(.*)$")
    if folder then grp = folder
    elseif e ~= "" then
      idx = idx + 1
      local last, raw = e:match("^(<?)(.*)$")
      local g = grp or ""
      local nm = raw; if g ~= "" and raw:sub(1, #g + 3) == g .. " - " then nm = raw:sub(#g + 4) end
      out[#out+1] = { id = "F:" .. raw, kind = "F", idx = idx, name = nm, grp = GRPS[g] or g, fam = FAMS[g] or g }
      if last == "<" then grp = nil end
    end
  end
  return out
end

-- presets en disco bajo una carpeta, y la lista de sus carpetas
local function scan(kind, root)
  local items, dirs = {}, {}
  local function walk(rel)
    local ds, fs = listdir(root .. (rel ~= "" and "/" .. rel or ""))
    for _, f in ipairs(fs) do
      local r = (rel ~= "" and rel .. "/" or "") .. f
      items[#items+1] = { id = kind .. ":" .. r, kind = kind, path = root .. "/" .. r, name = name_of("/" .. f), grp = rel }
    end
    for _, d in ipairs(ds) do local r = (rel ~= "" and rel .. "/" or "") .. d; dirs[#dirs+1] = r; walk(r) end
  end
  walk(""); return items, dirs
end

local FAVS = {}
local function favs_load()
  FAVS = {}; local f = io.open(FAV, "r"); if not f then return end
  for l in f:lines() do l = l:gsub("\r$", ""); if l ~= "" then FAVS[l] = true end end
  f:close()
end
local function fav_key(it) return NAMES[BW.key] .. "\t" .. it.id end
local function fav_toggle(it)
  local k = fav_key(it); if FAVS[k] then FAVS[k] = nil else FAVS[k] = true end
  mkdirs(DATA); local t = {}; for x in pairs(FAVS) do t[#t+1] = x end; table.sort(t)
  local f = io.open(FAV, "w")
  if f then f:write(table.concat(t, "\n"), "\n"); f:close() else BW.msg = "Could not save favorites" end
end

local function nav_scan()
  local b = BW; local nm = NAMES[b.key]
  b.user, b.udirs = scan("U", ROOT .. "/" .. nm)
  b.gars = scan("G", EDROOT .. "/" .. nm)   -- GARSEL: todos juntos en una lista por nombre, sin carpetas
  for _, it in ipairs(b.gars) do it.grp = "" end
  table.sort(b.gars, function(x, y) return x.name:lower() < y.name:lower() end)
  b.byid = {}
  for _, l in ipairs({ b.fact, b.gars, b.user }) do for _, it in ipairs(l) do b.byid[it.id] = it end end
end

local function under(rel, folder) return folder == "" or rel == folder or rel:sub(1, #folder + 1) == folder .. "/" end
local function pretty(s) return (s:gsub("/", " / ")) end

-- filas de la izquierda
local function nav_left()
  local b, rows = BW, {}
  local has, extra = {}, {}
  for _, it in ipairs(b.fact) do if it.fam ~= "" and not has[it.fam] then has[it.fam] = true; extra[#extra+1] = it.fam end end
  for _, f in ipairs(ORDER) do if has[f] then rows[#rows+1] = { id = "F:" .. f, name = f, dep = 0 }; has[f] = nil end end
  for _, f in ipairs(extra) do if has[f] then rows[#rows+1] = { id = "F:" .. f, name = f, dep = 0 } end end
  local function tree(dirs)   -- carpetas del usuario
    for _, r in ipairs(dirs) do
      local _, n = r:gsub("/", "")
      rows[#rows+1] = { id = "U:" .. r, name = r:match("([^/]+)$"), dep = 1 + n, dir = true }
      if b.new and b.new.parent == r then rows[#rows+1] = { new = true, dep = n + 2 } end
    end
  end
  rows[#rows+1] = { id = "G:", name = "GARSEL", dep = 0, line = true };
  rows[#rows+1] = { id = "U:", name = "USER", dep = 0, line = true }
  rows[#rows+1] = { id = "*", name = "Favorites", dep = 1, star = true }
  if b.new and b.new.parent == "" then rows[#rows+1] = { new = true, dep = 1 } end
  tree(b.udirs)
  return rows
end

-- filas de la derecha: titulos de grupo y presets
local function nav_right()
  local b, rows = BW, {}
  local function add(list, test, head, hint)
    local last
    for _, it in ipairs(list) do if test(it) then
      local h = head and head(it) or ""
      if h ~= "" and h ~= last then rows[#rows+1] = { head = h } end
      last = h; rows[#rows+1] = { it = it, hint = hint and hint(it) }
    end end
  end
  local function where(it) return it.kind == "F" and (it.grp ~= it.fam and it.fam .. " / " .. it.grp or it.fam) or ((it.kind == "G" and "GARSEL" or "USER") .. (it.grp ~= "" and " / " .. pretty(it.grp) or "")) end
  if b.find ~= "" then
    local q = UI.mayus(b.find)
    local t = function(it) return UI.mayus(it.name .. " " .. where(it)):find(q, 1, true) ~= nil and it.idx ~= 1 end
    add(b.fact, t, nil, where); add(b.gars, t, nil, where); add(b.user, t, nil, where)
  elseif b.sel == "*" then
    local t = function(it) return FAVS[fav_key(it)] end
    add(b.fact, t, nil, where); add(b.gars, t, nil, where); add(b.user, t, nil, where)
  else
    local kind, rel = b.sel:match("^(%a):(.*)$")
    if kind == "F" then
      local n, last = 0, nil; for _, it in ipairs(b.fact) do if it.fam == rel and it.grp ~= last then n = n + 1; last = it.grp end end
      add(b.fact, function(it) return it.fam == rel end, n > 1 and function(it) return it.grp end)
    else
      add(kind == "G" and b.gars or b.user, function(it) return under(it.grp, rel) end,
        function(it) return it.grp == rel and "" or pretty(rel == "" and it.grp or it.grp:sub(#rel + 2)) end)
    end
  end
  return rows
end

local function nav_show(id)   -- deja a la vista esa fila de la izquierda
  for i, r in ipairs(nav_left()) do if (id == "new" and r.new) or r.id == id then
    if i - 1 < BW.ls then BW.ls = i - 1 elseif i > BW.ls + NR then BW.ls = i - NR end end end
end
local function nav_select(id) if BW.sel ~= id then BW.rs = 0 end; BW.sel = id; BW.find = "" end

-- preset que tiene puesto el plugin ahora
local function nav_current()
  local c = math.floor(reaper.gmem_read(BR + 5))
  if c == 199 then return BW.uid end
  if c > 100 then return nil end
  local it = BW.fact[BW.key == 0 and c or c + 1]; return it and it.id
end

-- modo dueno: si existe Data/GarselStrip/owner.txt (solo en el PC de Garsel Audio) tambien se puede guardar en GARSEL
local function nav_owner() return reaper.file_exists(DATA .. "/owner.txt") end
local function nav_garsel() return BW.owner and BW.sel == "G:" end

local function nav_save_mode()
  -- sale escrito el nombre del preset puesto; al escribir se sustituye entero
  local it = BW.byid[nav_current() or ""]
  local nm = it and not (it.kind == "F" and it.idx == 1) and it.name or ""
  BW.save = { name = nm, fresh = nm ~= "" }; BW.new = nil; BW.owner = nav_owner()
  if not BW.sel:match("^U:") and not nav_garsel() then
    local last = reaper.GetExtState("GarselStrip", "lastfolder_" .. BW.key); local id = "U:"
    for _, d in ipairs(BW.udirs) do if d == last then id = "U:" .. d end end
    nav_select(id); nav_show(id)
  end
end
local function nav_folder() return BW.sel:match("^U:(.*)$") or "" end

local function nav_close()
  gfx.quit(); BW = nil; reaper.gmem_write(BR + 2, 0)
end

-- tamano de la ventana: el mismo que el plugin (VIEW 100 / 125 / 150 % o estirado a mano), sin salirse de la pantalla
local function nav_zoom(px, py)
  local z = reaper.gmem_read(BR + 8); if not (z > 0) then z = 1 end
  local l, t, r, b = reaper.my_getViewport(0, 0, 0, 0, px, py, px + 1, py + 1, true)
  local vt, vb = math.min(t, b), math.max(t, b)
  if r - l > 200 and vb - vt > 200 then z = math.min(z, (r - l - 40) / W, (vb - vt - 90) / H) else l = nil end
  return math.max(0.7, math.min(2.5, z)), l, vt, r, vb
end
-- si el plugin cambia de tamano con la ventana abierta, cambia tambien (cuando deja de moverse)
local function nav_follow(now)
  local b, v = BW, reaper.gmem_read(BR + 8)
  if not (v > 0) or math.abs(v - b.view) < 0.01 then b.vt = nil; return end
  if b.vlast ~= v then b.vlast = v; b.vt = now; return end
  if not b.vt or now - b.vt < 0.15 then return end
  b.view = v; b.vt = nil
  local _, x, y = gfx.dock(-1, 0, 0, 0, 0)
  local z, l, vt, r, vb = nav_zoom(math.floor(x + 20), math.floor(y + 20))
  local w, h = math.floor(W * z), math.floor(H * z)
  if l and (x + w > r or y + h > vb - 30) then
    gfx.init("", w, h, 0, math.floor(math.max(l + 10, math.min(r - w - 20, x))), math.floor(math.max(vt + 35, math.min(vb - h - 50, y))))
  else gfx.init("", w, h) end
end

-- 2.6: la ventana siempre justa a lo que se ve. Si sobra hueco (estirada a mano o recortada por Windows), se corrige sola
local function nav_fit(now)
  local b, w, h = BW, gfx.w, gfx.h
  if w < 50 or h < 50 then return end
  if not b.k then   -- pixeles reales por cada pixel pedido (pantallas HiDPI)
    local kw, kh = w / b.w0, h / b.h0
    b.k = math.abs(kw - kh) < 0.02 and kw or UI.ret or 1
  end
  if w ~= b.fw or h ~= b.fh then b.fw = w; b.fh = h; b.ft = now; return end
  if math.abs(w / W - h / H) * W <= 3 then b.ow = w; b.oh = h; b.tries = 0; return end
  if now - b.ft < 0.25 or gfx.mouse_cap & 1 == 1 or (b.tries or 0) >= 2 then return end
  local dock, x, y = gfx.dock(-1, 0, 0, 0, 0)
  if dock & 1 == 1 then return end
  local s = math.min(w / W, h / H)
  if b.ow and (b.tries or 0) == 0 then   -- estirada por un lado: manda el lado que se ha movido
    s = math.abs(w / b.ow - 1) > math.abs(h / b.oh - 1) and w / W or h / H
    local l, t, r2, b2 = reaper.my_getViewport(0, 0, 0, 0, x + 20, y + 20, x + 21, y + 21, true)
    if r2 - l > 200 and math.abs(b2 - t) > 200 then s = math.min(s, (r2 - l - 40) * b.k / W, (math.abs(b2 - t) - 90) * b.k / H) end
  end
  s = math.max(0.5, s)
  b.tries = (b.tries or 0) + 1; b.ft = now
  local nw, nh = math.floor(W * s / b.k + 0.5), math.floor(H * s / b.k + 0.5)
  if b.tries == 1 or not UI.reabrir then gfx.init("", nw, nh) else UI.reabrir(nw, nh) end   -- hay equipos donde init no cambia el tamano: se reabre
end

local function nav_open()
  local key, slot = math.floor(reaper.gmem_read(BR + 3)), math.floor(reaper.gmem_read(BR + 4))
  local id, save = reaper.gmem_read(BR + 2), reaper.gmem_read(BR + 6) == 1
  if not NAMES[key] then return end
  if BW then
    local same = BW.key == key and BW.slot == slot and BW.id == id
    if same and save then nav_save_mode(); return end
    nav_close(); if same then return end   -- pinchar otra vez en el nombre: se cierra
    reaper.gmem_write(BR + 2, id)
  end
  favs_load()
  BW = { key = key, slot = slot, id = id, ls = 0, rs = 0, find = "", sel = "", fact = factory(get_str(BR + 100)) }
  nav_scan()
  local cur, code = nil, math.floor(reaper.gmem_read(BR + 5))
  if code == 199 then
    local nm = get_str(BR + 9000)
    for _, l in ipairs({ BW.gars, BW.user }) do for _, it in ipairs(l) do if it.name == nm then BW.uid = it.id; cur = it end end end
  else cur = BW.byid[nav_current() or ""] end
  local rows = nav_left()
  nav_select(cur and (cur.kind == "F" and cur.fam ~= "" and "F:" .. cur.fam or cur.kind ~= "F" and cur.kind .. ":" .. cur.grp) or rows[1].id)
  local mx, my = reaper.GetMousePosition()
  local z, l, vt, r, vb = nav_zoom(mx, my)
  local w, h = math.floor(W * z), math.floor(H * z)
  local x, y = mx + 30, my + 40
  if l then x = math.max(l + 10, math.min(r - w - 20, x)); y = math.max(vt + 35, math.min(vb - h - 50, y)) end
  BW.view = reaper.gmem_read(BR + 8)
  UI.tema("oscuro"); UI.abrir("Garsel Strip - Presets", w, h, math.floor(x), math.floor(y))
  UI.base_w, UI.base_h = nil, nil   -- la escala la pone este script (nav_step); si no, la piel dibuja siempre al 100 %
  BW.w0, BW.h0 = w, h
  if save then nav_save_mode() end
  nav_show(BW.sel); BW.center = true
end

-- manda una orden al plugin (si aun no ha recogido la anterior, espera; de varias cargas seguidas solo vale la ultima)
local function nav_send(cmd, it, name) BW.q = { cmd = cmd, it = it, name = name } end
local function nav_pump(now)
  local b = BW; local r = reaper.gmem_read(BR + 10)
  if r < 0 then
    reaper.gmem_write(BR + 10, 0); b.sent = nil
    if r == -2 then b.msg = "That module is no longer there"; b.q = nil
    elseif b.sv then
      local s = b.sv; b.sv = nil
      local ok, rel = write_preset(b.key, s.folder, s.name, BR + 10000, math.floor(reaper.gmem_read(BR + 9999)), s.garsel and EDROOT)
      if ok then
        b.save = nil; nav_scan(); b.uid = (s.garsel and "G:" or "U:") .. rel; b.msg = "Saved"
        nav_select(s.garsel and "G:" or "U:" .. (rel:match("^(.*)/[^/]+$") or "")); nav_show(b.sel); b.center = true
        nav_send(4, nil, clean(s.name))
      end
    end
    return
  end
  if r > 0 then
    if b.sent and now - b.sent > 1.5 then
      reaper.gmem_write(BR + 10, 0); b.sent = nil; b.sv = nil; b.msg = "Garsel Strip is not answering: open its window and try again"
    end
    return
  end
  local q = b.q; if not q then return end
  b.q = nil
  if q.cmd == 1 then reaper.gmem_write(BR + 11, q.it.idx)
  elseif q.cmd == 2 then
    if not read_preset(q.it.path, b.key, BR + 10000, BR + 10600) then b.msg = "This preset cannot be read"; return end
    b.uid = q.it.id
  elseif q.cmd == 4 then put_str(BR + 10600, q.name) end
  reaper.gmem_write(BR + 12, b.key); reaper.gmem_write(BR + 13, b.slot)
  reaper.gmem_write(BR + 10, q.cmd); b.sent = now
end
local function nav_load(it) BW.msg = nil; nav_send(it.kind == "F" and 1 or 2, it) end

local function nav_create()   -- crea la carpeta escrita y la deja elegida
  local seg, parent = segments(BW.new.txt), BW.new.parent; BW.new = nil
  if #seg == 0 then return end
  local rel = (parent ~= "" and parent .. "/" or "") .. table.concat(seg, "/")
  mkdirs(ROOT .. "/" .. NAMES[BW.key] .. "/" .. rel); nav_scan()
  for _, r in ipairs(BW.udirs) do if r:lower() == rel:lower() then nav_select("U:" .. r); nav_show(BW.sel); return end end
  BW.msg = "Could not create the folder"
end

local function caret(x, y, h) if math.floor(reaper.time_precise() * 2) % 2 == 0 then UI.rect(x, y, 2, h, UI.C.crema) end end
-- texto que se esta escribiendo: si no cabe, se ve el final
local function typed(x, y, txt, maxw, active)
  local s = txt
  while UI.ancho(s, 18) > maxw and #s > 0 do s = s:gsub("^[%z\1-\127\194-\244][\128-\191]*", "", 1) end
  local tw = #s > 0 and UI.texto(x, y, s, 18) or 0
  if active then caret(x + tw + 2, y + 3, 22) end
end
local function del_last(s) return (s:gsub("[%z\1-\127\194-\244][\128-\191]*$", "")) end
local function star(cx, cy, r, full, c)
  local S, p = UI.S, {}
  for i = 0, 9 do local a = -math.pi / 2 + i * math.pi / 5; local q = i % 2 == 0 and r or r * 0.45; p[i] = { (cx + math.cos(a) * q) * S, (cy + math.sin(a) * q) * S } end
  UI.col(c)
  for i = 0, 9 do local a, b = p[i], p[(i + 1) % 10]
    if full then gfx.triangle(cx * S, cy * S, a[1], a[2], b[1], b[2]) else gfx.line(a[1], a[2], b[1], b[2], 1) end end
end
local function bar(x, n, sc)
  if n > NR then local th = RH * NR - 6; UI.rect(x, TY + 3 + th * sc / n, 5, th * NR / n, UI.C.barra) end
end

local function nav_step()
  local b = BW; local now = reaper.time_precise()
  nav_pump(now); nav_follow(now); nav_fit(now)
  UI.S = math.max(0.4, math.min(gfx.w / W, gfx.h / H)); UI.empezar()
  local dark, edge, gold = { 18, 17, 16 }, { 70, 68, 64 }, UI.C.primario
  UI.sello(W / 2, 14)
  UI.texto(W / 2, 36, (b.key == 0 and "RACK" or NAMES[b.key]) .. " PRESETS", 14, { alinear = "centro", color = UI.T.titulo, track = 2 })

  -- buscador
  local act = not b.new and not b.save
  UI.rect(LX, 66, W - 48, 42, { 10, 10, 10 }); UI.rect(LX, 66, W - 48, 42, act and UI.C.borde or edge, 1, false)
  if b.find == "" then UI.texto(LX + 18, 76, "Search all presets", 14, { color = UI.T.suave }) end
  typed(LX + 12, 73, b.find, W - 48 - 70, act)
  local clr = b.find ~= "" and UI.dentro(W - 24 - 44, 66, 44, 42)
  if b.find ~= "" then UI.texto(W - 24 - 22, 75, "X", 14, { alinear = "centro", color = clr and UI.T.texto or UI.T.suave }) end

  local left, right, cur = nav_left(), nav_right(), nav_current()
  local lm, rm = math.max(0, #left - NR), math.max(0, #right - NR)
  if b.center then b.center = nil; for i, r in ipairs(right) do if r.it and r.it.id == cur then b.rs = i - 6 end end end
  if UI.rueda ~= 0 then local d = UI.rueda < 0 and 2 or -2; if UI.mx < RX - 6 then b.ls = b.ls + d else b.rs = b.rs + d end end
  b.ls = math.max(0, math.min(lm, b.ls)); b.rs = math.max(0, math.min(rm, b.rs))

  -- izquierda
  UI.rect(LX, TY, LW, RH * NR, dark)
  local pick, onnew
  for k = 1, NR do
    local r = left[k + b.ls]; if not r then break end
    local y = TY + (k - 1) * RH; local x = LX + 14 + math.min(r.dep, 6) * 18
    local over = UI.dentro(LX, y, LW - 10, RH)
    if r.new then
      onnew = over
      UI.rect(x - 6, y + 1, LX + LW - 12 - x, RH - 2, { 10, 10, 10 }); UI.rect(x - 6, y + 1, LX + LW - 12 - x, RH - 2, UI.C.borde, 1, false)
      if b.new.txt == "" then UI.texto(x + 8, y + 6, "Folder name", 14, { color = UI.T.suave }) end
      typed(x + 2, y + 3, b.new.txt, LX + LW - 34 - x, true)
    else
      local sel = r.id == b.sel and b.find == ""
      if sel then UI.rect(LX + 1, y + 1, LW - 2, RH - 2, gold) elseif over then UI.rect(LX + 1, y + 1, LW - 2, RH - 2, UI.C.boton_sobre) end
      if r.line and k > 1 then UI.rect(LX + 10, y, LW - 20, 1, UI.C.borde, 0.6) end
      local ink = sel and UI.C.oscuro or gold
      if r.star then star(x + 9, y + 17, 9, true, ink); x = x + 26
      elseif r.dir then UI.rect(x, y + 10, 8, 3, ink); UI.rect(x, y + 12, 18, 12, ink); x = x + 26 end
      UI.texto(x, r.dep == 0 and y + 3 or y + 6, r.name, r.dep == 0 and 18 or 14, { color = sel and UI.T.texto_primario or UI.T.texto, maxw = LX + LW - 16 - x })
      if over and UI.clic then pick = r.id end
    end
  end
  UI.rect(LX, TY, LW, RH * NR, edge, 1, false); bar(LX + LW - 8, #left, b.ls)

  -- derecha
  UI.rect(RX, TY, RW, RH * NR, dark)
  local go
  for k = 1, NR do
    local r = right[k + b.rs]; if not r then break end
    local y = TY + (k - 1) * RH
    if r.head then
      UI.texto(RX + 14, y + 11, r.head, 12, { color = UI.T.titulo, track = 1.5, maxw = RW - 40 }); UI.rect(RX + 12, y + RH - 2, RW - 32, 1, edge)
    else
      local it, over, on = r.it, UI.dentro(RX, y, RW - 10, RH), r.it.id == cur
      if on then UI.rect(RX + 1, y + 1, RW - 2, RH - 2, gold) elseif over then UI.rect(RX + 1, y + 1, RW - 2, RH - 2, UI.C.boton_sobre) end
      local hw = 0
      if r.hint and r.hint ~= "" then hw = math.min(190, UI.ancho(r.hint, 12)) + 14
        UI.texto(RX + RW - 56 - hw + 14, y + 9, r.hint, 12, { color = on and UI.T.texto_primario or UI.T.suave, maxw = 190 }) end
      UI.texto(RX + 16, y + 3, it.name, 18, { color = on and UI.T.texto_primario or UI.T.texto, maxw = RW - 76 - hw })
      local os, fv = UI.dentro(RX + RW - 52, y, 40, RH), FAVS[fav_key(it)]
      star(RX + RW - 30, y + 17, os and 11 or 10, fv, on and UI.C.oscuro or (fv or os) and gold or UI.C.barra)
      if over and UI.clic then if os then fav_toggle(it) else go = it end end
    end
  end
  if #right == 0 then
    local m = b.find ~= "" and "Nothing found" or b.sel == "*" and "Click the star of any preset to keep it here"
      or b.sel:match("^G:") and "Garsel Audio presets will appear here" or "Empty folder"
    UI.texto(RX + RW / 2, TY + 90, m, 14, { alinear = "centro", color = UI.T.suave })
  end
  UI.rect(RX, TY, RW, RH * NR, edge, 1, false); bar(RX + RW - 8, #right, b.rs)

  -- pie
  local fy = 596; local mk, cancel, save, enter, def, dir, okb
  mk = UI.boton(LX, fy, LW, 44, (nav_folder() ~= "" and b.find == "") and "+ SUBFOLDER" or "+ NEW FOLDER", false)
  if b.save then
    UI.rect(RX, fy, RW - 220, 44, { 10, 10, 10 }); UI.rect(RX, fy, RW - 220, 44, not b.new and UI.C.borde or edge, 1, false)
    if b.save.name == "" then UI.texto(RX + 18, fy + 11, "Preset name", 14, { color = UI.T.suave }) end
    if b.save.fresh then UI.rect(RX + 9, fy + 7, math.min(RW - 244, UI.ancho(b.save.name, 18) + 8), 30, UI.C.borde, 0.35) end
    typed(RX + 12, fy + 8, b.save.name, RW - 250, not b.new)
    cancel = UI.boton(RX + RW - 212, fy, 100, 44, "CANCEL", false); save = UI.boton(RX + RW - 104, fy, 104, 44, "SAVE", true)
  else
    def = UI.boton(RX, fy, 116, 44, "DEFAULT", false); dir = UI.boton(RX + 124, fy, 140, 44, "SHOW FILES", false)
    enter = UI.boton(RX + RW - 248, fy, 156, 44, "SAVE PRESET", true)
    okb = UI.boton(RX + RW - 84, fy, 84, 44, "OK", true)
  end
  local foot = b.msg or (b.save and (nav_garsel() and "Saves in:  GARSEL" or "Saves in:  USER") .. (nav_folder() ~= "" and " / " .. pretty(nav_folder()) or ""))
  if foot then UI.texto(RX + 2, fy - 26, foot, 12, { color = UI.T.titulo, maxw = RW }) end
  local ch = UI.terminar()

  if b.new and UI.clic and not onnew and not cancel then nav_create(); if mk then mk = nil end end   -- pinchar fuera confirma la carpeta
  if clr and UI.clic then b.find = "" end
  if pick then b.msg = nil; nav_select(pick) end
  if go then
    if b.save and (go.kind == "U" or go.kind == "G" and nav_garsel()) then b.save.name = go.name; b.save.fresh = true   -- guardando: pinchar uno tuyo coge su nombre (para sustituirlo)
      if go.kind == "U" then nav_select("U:" .. go.grp); nav_show(b.sel) end
    else nav_load(go) end
  end
  if def and b.fact[1] then nav_load(b.fact[1]) end
  if dir then open_folder(b.key) end
  if enter then b.msg = nil; nav_save_mode() end
  if mk then local p = nav_folder(); if not b.sel:match("^U:") then nav_select("U:") end; b.new = { parent = p, txt = "" }; nav_show("new"); return end
  if cancel then b.save = nil; b.new = nil end

  if ch == -1 then nav_close(); return end
  if okb or (ch == 13 and act) then b.bye = now end   -- OK: se cierra y se queda el preset puesto (si queda uno por mandar, lo manda antes)
  if b.bye then if not b.q or now - b.bye > 1 then nav_close() end; return end
  if ch == 27 then
    if b.new then b.new = nil elseif b.save then b.save = nil elseif b.find ~= "" then b.find = "" else nav_close() end
    return
  end
  if ch == 13 and b.new then nav_create(); return end
  if (ch == 13 or save) and b.save then
    if clean(b.save.name) ~= "" and not b.sv then b.sv = { folder = nav_folder(), name = b.save.name, garsel = nav_garsel() }; b.msg = nil; nav_send(3) end
    return
  end
  if (ch == 30064 or ch == 1685026670) and act then   -- flechas arriba / abajo: carga el anterior o el siguiente de la lista
    local dn, at = ch ~= 30064, nil
    local want = b.q and b.q.it and b.q.it.id or cur
    for i, r in ipairs(right) do if r.it and r.it.id == want then at = i end end
    local i = at and at + (dn and 1 or -1) or (dn and 1 or #right)
    while right[i] and not right[i].it do i = i + (dn and 1 or -1) end
    if right[i] then nav_load(right[i].it); if i - 1 < b.rs then b.rs = math.max(0, i - 2) elseif i > b.rs + NR then b.rs = i - NR end end
    return
  end
  if ch >= 0x75000000 and ch < 0x76000000 then ch = ch - 0x75000000 end   -- letras Unicode ("u" + codigo)
  if ch ~= 0 then b.msg = nil end
  local box, fld = b.new or b.save or b, (b.new and "txt") or (b.save and "name") or "find"
  if box == b.save and box.fresh and (ch == 8 or ch >= 32 and ch < 0x10000 and ch ~= 30064 and not (ch >= 26161 and ch <= 26169)) then box.name = ""; box.fresh = nil end
  if ch == 8 then box[fld] = del_last(box[fld]); b.rs = 0
  elseif ch >= 32 and ch ~= 127 and ch < 0x10000 and ch ~= 30064 and not (ch >= 26161 and ch <= 26169) then   -- 26161-26169: F1-F9
    local ok, c = pcall(utf8.char, ch); if ok and #box[fld] < 60 then box[fld] = box[fld] .. c; if fld == "find" then b.rs = 0 end end
  end
end

-- ventana de REAPER de siempre, si falta la piel (Garsel_UI) o el plugin es anterior a la V3.19
local function dlg_open(key)
  local ok, ans = reaper.GetUserInputs("Garsel Strip - Save " .. (key == 0 and "rack" or NAMES[key]) .. " preset", 2,
    "Folder (e.g. DRUMS/Kick),Preset name,extrawidth=300", reaper.GetExtState("GarselStrip", "lastfolder_" .. key) .. ",")
  if not ok then return false end
  local folder, name = ans:match("^(.-),(.*)$")
  return (write_preset(key, folder, name, PB + 100, math.floor(reaper.gmem_read(PB + 99))))
end

-- V3.14: VIEW 100 / 125 / 150 % del plugin. El plugin pide cuanto debe crecer (o encoger) su zona de dibujo
-- (PB+21 ancho, PB+22 alto, en pixeles del plugin; PB+23 escala) y aqui se cambia el tamano de la ventana que lo
-- tiene delante (FX flotante o cadena de FX). Necesita SWS o js_ReaScriptAPI. Respuesta en PB+20:
-- -1 hecho, -2 falta la extension, -3 la ventana no se puede cambiar (acoplada o no es la del plugin)
-- 1.8: aviso de version nueva. Al arrancar y cada 6 horas baja el index.xml de GitHub (curl, sin esperar) y lo compara
-- con lo instalado por ReaPack. Si hay algo nuevo: PB+30 = 1 y PB+31 = version del plugin (3.15 -> 3015); el plugin
-- ensena un boton ACTUALIZAR. Al pulsarlo (PB+32 = 1) se lanza "ReaPack: Synchronize packages" y PB+30 = 2 (reiniciar).
local UPD_URL = "https://raw.githubusercontent.com/GarciaEtxeberria/garsel-strip/main/index.xml"
local UPD_FILE = reaper.GetResourcePath() .. "/Data/garsel_strip_index.xml"
local upd_next, upd_wait = 0, nil
local function vnum(v) local a, b, c = tostring(v or ""):match("^(%d+)%.?(%d*)%.?(%d*)") return (tonumber(a) or 0) * 1e6 + (tonumber(b) or 0) * 1e3 + (tonumber(c) or 0) end
-- version instalada: la que lleva escrita cada archivo (el plugin la dibuja como "V3.14"; el script en su @version)
local function inst_ver(rels, pat)
  for _, rel in ipairs(rels) do
    local t = readall(reaper.GetResourcePath() .. "/" .. rel)
    if t then return t:match(pat) end
  end
end
local function remote_ver(xml, pkg)
  local i = xml:find('<reapack name="' .. pkg .. '"', 1, true); if not i then return nil end
  return xml:match('<version name="([%d%.]+)"', i)
end
local function upd_start()
  os.remove(UPD_FILE)
  local win = reaper.GetOS():find("Win")
  local cmd = 'curl -s -L -m 25 -o "' .. UPD_FILE .. '" "' .. UPD_URL .. '"'
  if win then reaper.ExecProcess('cmd.exe /C ' .. cmd, -2) else reaper.ExecProcess('/bin/sh -c \'' .. cmd .. '\'', -1) end
  upd_wait = reaper.time_precise()
end
local function upd_check()
  local f = io.open(UPD_FILE, "r"); if not f then return false end
  local xml = f:read("*a"); f:close()
  if not xml:find("</index>", 1, true) then return false end
  local newer, pv = false, 0
  for _, p in ipairs({ { "GarselStrip.jsfx", { "Effects/Garsel Strip/GarselStrip/GarselStrip.jsfx", "Effects/GarselStrip/GarselStrip.jsfx" }, 'gfx_drawstr%("V([%d%.]+)"%)', true },
                       { "GarselStrip_Presets.lua", { "Scripts/Garsel Strip/GarselStrip/GarselStrip_Presets.lua" }, "@version%s+([%d%.]+)" } }) do
    local rv, iv = remote_ver(xml, p[1]), inst_ver(p[2], p[3])
    if rv and iv and vnum(rv) > vnum(iv) then
      newer = true
      if p[4] then local a, b = rv:match("^(%d+)%.?(%d*)"); pv = (tonumber(a) or 0) * 1000 + (tonumber(b) or 0) end
    end
  end
  if reaper.gmem_read(PB + 30) ~= 2 then reaper.gmem_write(PB + 30, newer and 1 or 0); reaper.gmem_write(PB + 31, pv) end
  return true
end
local function upd_tick(now)
  if reaper.gmem_read(PB + 32) == 1 then
    reaper.gmem_write(PB + 32, 0)
    local id = reaper.NamedCommandLookup("_REAPACK_SYNC")
    if id and id ~= 0 then reaper.Main_OnCommand(id, 0); reaper.gmem_write(PB + 30, 2)
    else reaper.MB("Para actualizar: Extensions > ReaPack > Synchronize packages, y luego reinicia REAPER.", "Garsel Strip", 0) end
  end
  if upd_wait then
    if upd_check() then upd_wait = nil; upd_next = now + 6 * 3600
    elseif now - upd_wait > 40 then upd_wait = nil; upd_next = now + 1800 end
  elseif now >= upd_next then upd_start() end
end

local function view_resize()
  local dw = math.floor(reaper.gmem_read(PB + 21) + 0.5); local dh = math.floor(reaper.gmem_read(PB + 22) + 0.5)
  local mac = reaper.GetOS():find("OSX") or reaper.GetOS():find("mac")
  if mac then local sc = math.max(1, reaper.gmem_read(PB + 23)); dw = math.floor(dw / sc + 0.5); dh = math.floor(dh / sc + 0.5) end
  local hwnd, title, ok, l, t, r, b
  if reaper.JS_Window_GetForeground then
    hwnd = reaper.JS_Window_GetForeground(); title = hwnd and reaper.JS_Window_GetTitle(hwnd) or ""
    if hwnd then ok, l, t, r, b = reaper.JS_Window_GetRect(hwnd) end
  elseif reaper.BR_Win32_GetForegroundWindow then
    hwnd = reaper.BR_Win32_GetForegroundWindow(); local _; _, title = reaper.BR_Win32_GetWindowText(hwnd); title = title or ""
    if hwnd then ok, l, t, r, b = reaper.BR_Win32_GetWindowRect(hwnd) end
  else return -2 end
  if not hwnd or not ok or not l then return -3 end
  if hwnd == reaper.GetMainHwnd() then return -3 end
  if not (title:match("^FX:") or title:match("^JS:") or title:find("Garsel", 1, true)) then return -3 end
  local top, bot = math.min(t, b), math.max(t, b)
  local w, h = (r - l) + dw, (bot - top) + dh
  local vl, vt, vr, vb = reaper.my_getViewport(0, 0, 0, 0, l, top, r, bot, 0, 0, 0, 0, true)
  local vw, vh = math.abs(vr - vl), math.abs(vb - vt)
  if vw > 200 and vh > 200 then
    w = math.min(w, vw); h = math.min(h, vh)
    if not mac then
      if l + w > vr then l = math.max(vl, vr - w) end
      if top + h > vb then top = math.max(vt, vb - h) end
    end
  end
  w = math.max(w, 300); h = math.max(h, 300)
  if reaper.JS_Window_SetPosition and not mac then reaper.JS_Window_SetPosition(hwnd, l, top, w, h)
  elseif reaper.JS_Window_Resize then reaper.JS_Window_Resize(hwnd, w, h)
  else reaper.BR_Win32_SetWindowPos(hwnd, "HWND_TOP", l, top, w, h, 0x14) end   -- SWP_NOZORDER | SWP_NOACTIVATE
  return -1
end

refresh()
reaper.gmem_write(BR + 1, 0); reaper.gmem_write(BR + 2, 0); reaper.gmem_write(BR + 10, 0)
reaper.gmem_write(PB + 10, 0)   -- al arrancar, ninguna peticion pendiente (si quedo una respuesta vieja, bloqueaba los Save)
local beat, tscan, tmenu, tdone = 0, 0, reaper.time_precise(), nil
local function loop()
  beat = beat + 1; reaper.gmem_write(PB + 1, beat)
  local t = reaper.time_precise()
  reaper.SetExtState("GarselStrip", "pm_alive", tostring(t), false)
  pcall(upd_tick, reaper.time_precise())
  if reaper.gmem_read(PB + 20) == 1 then local okv, rv = pcall(view_resize); reaper.gmem_write(PB + 20, okv and rv or -3) end
  if UI then   -- navegador de presets
    reaper.gmem_write(BR, 2)
    if reaper.gmem_read(BR + 1) == 1 then reaper.gmem_write(BR + 1, 0); nav_open() end
    if BW then nav_step() end
  end
  local cmd = reaper.gmem_read(PB + 10)
  if cmd > 0 then
    local key = math.floor(reaper.gmem_read(PB + 12)); local item = math.floor(reaper.gmem_read(PB + 13))
    if cmd == 1 then reaper.gmem_write(PB + 10, dlg_open(key) and -3 or -4)
    elseif cmd == 2 then reaper.gmem_write(PB + 10, load(key, item) and -2 or -4)
    elseif cmd == 3 then open_folder(key); reaper.gmem_write(PB + 10, -4)
    else reaper.gmem_write(PB + 10, 0) end
  elseif cmd < 0 and t - (tdone or t) > 2 then reaper.gmem_write(PB + 10, 0)   -- respuesta que nadie recogio (plugin cerrado o reiniciado)
  end
  if cmd < 0 then tdone = tdone or t else tdone = nil end
  if t - tscan > 3 then tscan = t
    if not UI or t - tmenu > 60 then tmenu = t; refresh() end   -- 2.3: menu antiguo, casi nunca hace falta
    if BW and not BW.new then nav_scan() end end   -- recoge presets copiados a mano o llegados por ReaPack
  reaper.defer(loop)
end
reaper.atexit(function() reaper.gmem_write(PB + 1, -1); reaper.gmem_write(BR, 0); reaper.SetExtState("GarselStrip", "pm_alive", "0", false) end)
loop()
-- Required Notice: Copyright (c) 2026 Garsel Audio (https://github.com/GarciaEtxeberria/garsel-strip)
-- Licencia: PolyForm Noncommercial 1.0.0 (prohibido venderlo). Ver LICENSE en el repositorio.
