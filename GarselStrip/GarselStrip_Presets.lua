-- @description GarselStrip - Preset manager (guarda y lee presets en carpetas)
-- @author Garsel Audio
-- @version 1.8
-- @changelog Aviso en el plugin cuando hay una version nueva en ReaPack (boton ACTUALIZAR); botones VIEW 100/125/150 %; presets de NEVAPI
-- @about Arranca solo con REAPER. El plugin Garsel Strip le pide guardar/leer presets.
--   Presets del usuario en: <REAPER>/Effects/GarselStrip/presets/<MODULO>/<carpetas...>/<nombre>.gsp
--   Ediciones de Garsel Audio (llegan con ReaPack > Synchronize): <REAPER>/Effects/GarselStrip/editions/<MODULO>/<edicion>/<nombre>.gsp
--   Las ediciones son de solo lectura: Save siempre guarda en presets/, nunca en editions/.

local PB, MNU = 70000, 80000
local NAMES = {[0]="RACK",[1]="SMACK",[2]="GATE",[3]="PREAMP",[4]="SERIE E",[5]="7611 NEW",[6]="7611 OLD",[7]="7611 BLACK",[8]="VCA ONE",[9]="EL8",[10]="L2A",[11]="RUPERT",[12]="DRIVE",[13]="DE-ESSER",[14]="JIMMY BASS",[15]="BASS GLUE",[16]="DRUMS GLUE",[17]="GANG GLUE",[18]="TRIMMER",[19]="NEVAPI"}
local ROOT = reaper.GetResourcePath() .. "/Effects/GarselStrip/presets"
local EDROOT = reaper.GetResourcePath() .. "/Effects/GarselStrip/editions"   -- solo lectura (lo gestiona ReaPack)
local EDLABEL = "SIGNATURE"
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

-- piel comun de las ventanas Garsel Audio (Scripts/Garsel Strip/Garsel Tools/Garsel_UI.lua); si no esta, ventana de REAPER
local UI
do
  local here = (me or ""):match("^(.*[/\\])") or ""
  for _, p in ipairs({ here .. "../Garsel Tools/Garsel_UI.lua", reaper.GetResourcePath() .. "/Scripts/Garsel Strip/Garsel Tools/Garsel_UI.lua" }) do
    if reaper.file_exists(p) then local ok, m = pcall(dofile, p); if ok and type(m) == "table" then UI = m; break end end
  end
end

local function write_preset(key, folder, name)
  local n = math.floor(reaper.gmem_read(PB + 99))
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

-- carpetas que ya existen para ese modulo (para el desplegable)
local function folders(key)
  local out = {}
  local function walk(p, rel)
    local dirs = listdir(p)
    for _, d in ipairs(dirs) do local r = rel == "" and d or (rel .. "/" .. d); out[#out+1] = r; walk(p .. "/" .. d, r) end
  end
  walk(ROOT .. "/" .. NAMES[key], ""); return out
end

-- ventana de guardar (no bloquea: se dibuja en el bucle; al terminar responde al plugin)
local DLG
local W, H = 460, 270
local function dlg_open(key)
  if not UI then   -- sin la piel: ventana de REAPER de siempre
    local lastf = reaper.GetExtState("GarselStrip", "lastfolder_" .. key)
    local ok, ans = reaper.GetUserInputs("Garsel Strip - Save " .. (key == 0 and "rack" or NAMES[key]) .. " preset", 2,
      "Folder (e.g. DRUMS/Kick),Preset name,extrawidth=180", lastf .. ",")
    if not ok then return false end
    local folder, name = ans:match("^(.-),(.*)$")
    return write_preset(key, folder, name)
  end
  local mx, my = reaper.GetMousePosition()
  local x, y = mx - W / 2, my - 40
  UI.tema("oscuro")
  UI.abrir("Garsel Strip - Save preset", W, H, math.max(0, x), math.max(0, y))
  DLG = { key = key, name = "", folder = reaper.GetExtState("GarselStrip", "lastfolder_" .. key), focus = 1, blink = 0 }
  return nil   -- sigue abierta
end

local function field(x, y, w, h, txt, active)
  UI.rect(x, y, w, h, { 10, 10, 10 })
  UI.rect(x, y, w, h, active and { 200, 150, 60 } or { 70, 68, 64 }, 1, false)
  local tw = UI.texto(x + 10, y + (h - 45 / 2) / 2, txt, 14, { maxw = w - 20 })
  if active and (math.floor(reaper.time_precise() * 2) % 2 == 0) then UI.rect(x + 11 + tw, y + 7, 1.5, h - 14, { 235, 225, 205 }) end
end

-- devuelve true/false al terminar, nil mientras sigue abierta
local function dlg_step()
  local d = DLG
  UI.empezar()
  UI.sello(W / 2, 22)
  local title = "SAVE " .. (d.key == 0 and "RACK" or NAMES[d.key]) .. " PRESET"
  UI.texto(W / 2, 74, title, 12, { alinear = "centro", color = UI.T.suave, track = 2 })
  UI.texto(26, 100, "PRESET NAME", 12, { color = UI.T.suave, track = 1 })
  field(24, 120, W - 48, 34, d.name, d.focus == 1)
  UI.texto(26, 164, "FOLDER", 12, { color = UI.T.suave, track = 1 })
  field(24, 184, 230, 34, d.folder == "" and "(no folder)" or d.folder, d.focus == 2)
  -- flecha del desplegable de carpetas
  local ax = 24 + 230 - 26
  UI.rect(ax, 184 + 1, 25, 32, { 30, 29, 27 })
  UI.texto(ax + 12, 184 + 7, "v", 14, { alinear = "centro" })
  local clicked
  if UI.clic and UI.dentro(24, 120, W - 48, 34) then d.focus = 1 end
  if UI.clic and UI.dentro(24, 184, 230 - 26, 34) then d.focus = 2 end
  if UI.clic and UI.dentro(ax, 184, 26, 34) then
    local fl = folders(d.key)
    local items = { "(no folder)" }; for _, f in ipairs(fl) do items[#items+1] = f:gsub("|", "/") end
    gfx.x, gfx.y = ax * UI.S, (184 + 34) * UI.S
    local sel = gfx.showmenu(table.concat(items, "|"))
    if sel == 1 then d.folder = "" elseif sel > 1 then d.folder = fl[sel - 1] end
  end
  local cancel = UI.boton(W - 24 - 170 - 10, 184, 85, 34, "CANCEL", false)
  local save = UI.boton(W - 24 - 85, 184, 85, 34, "SAVE", true)
  UI.texto(W / 2, 236, "Enter = Save    Esc = Cancel    Tab = next field", 12, { alinear = "centro", color = UI.T.suave })
  local ch = UI.terminar()
  if ch == -1 or ch == 27 or cancel then gfx.quit(); DLG = nil; return false end
  if ch == 13 or save then
    if clean(d.name) == "" then d.focus = 1; return nil end
    gfx.quit(); DLG = nil; return write_preset(d.key, d.folder, d.name)
  end
  if ch == 9 then d.focus = d.focus == 1 and 2 or 1
  elseif ch == 8 then
    if d.focus == 1 then d.name = d.name:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") else d.folder = d.folder:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
  elseif ch >= 32 and ch ~= 127 and ch < 0x110000 and ch ~= 0x6E6F7275 then
    local ok, c = pcall(utf8.char, ch)
    if ok and #c > 0 and ch < 0x10000 then
      if d.focus == 1 then if #d.name < 60 then d.name = d.name .. c end else if #d.folder < 80 then d.folder = d.folder .. c end end
    end
  end
  return nil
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
local function inst_ver(rel, pat)
  local f = io.open(reaper.GetResourcePath() .. "/" .. rel, "r"); if not f then return nil end
  local t = f:read("*a"); f:close()
  return t:match(pat)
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
  for _, p in ipairs({ { "GarselStrip.jsfx", "Effects/GarselStrip/GarselStrip.jsfx", 'gfx_drawstr%("V([%d%.]+)"%)', true },
                       { "GarselStrip_Presets.lua", "Scripts/Garsel Strip/GarselStrip/GarselStrip_Presets.lua", "@version%s+([%d%.]+)" } }) do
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
reaper.gmem_write(PB + 10, 0)   -- al arrancar, ninguna peticion pendiente (si quedo una respuesta vieja, bloqueaba los Save)
local beat, tscan, tdone = 0, 0, nil
local function loop()
  beat = beat + 1; reaper.gmem_write(PB + 1, beat)
  local t = reaper.time_precise()
  reaper.SetExtState("GarselStrip", "pm_alive", tostring(t), false)
  pcall(upd_tick, reaper.time_precise())
  if reaper.gmem_read(PB + 20) == 1 then local okv, rv = pcall(view_resize); reaper.gmem_write(PB + 20, okv and rv or -3) end
  local cmd = reaper.gmem_read(PB + 10)
  if cmd > 0 then
    local key = math.floor(reaper.gmem_read(PB + 12)); local item = math.floor(reaper.gmem_read(PB + 13))
    if cmd == 1 then
      if not DLG then
        local r = dlg_open(key)
        if r ~= nil then reaper.gmem_write(PB + 10, r and -3 or -4) end
      else
        local r = dlg_step()
        if r ~= nil then reaper.gmem_write(PB + 10, r and -3 or -4) end
      end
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
-- Required Notice: Copyright (c) 2026 Garsel Audio (https://github.com/GarciaEtxeberria/garsel-strip)
-- Licencia: PolyForm Noncommercial 1.0.0 (prohibido venderlo). Ver LICENSE en el repositorio.
