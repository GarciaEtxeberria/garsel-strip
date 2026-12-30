-- @description Garsel Freezer: congelar pistas (selección compartida con REAPER: clic, Shift+clic, Ctrl+clic)
-- @version 2.6
-- @author Garsel Audio
-- @changelog Avisa en una franja naranja cuando hay una versión nueva de Garsel Tools. Al seleccionar una pista en REAPER la lista va hasta ella. Asa en la esquina inferior derecha para estirar la ventana hacia abajo y ver más pistas. Al descongelar borra el wav de freeze si ya no lo usa nada del proyecto. Barra de desplazamiento grande y arrastrable. Tamaño 100 / 125 / 150 %.
-- @about
--   # Congelar
--   Botón de barra que abre una ventana con las pistas del proyecto.
--   Clic en una pista la selecciona (Shift+clic = rango, Ctrl+clic = añadir/quitar), igual que en REAPER
--   y a la vez en REAPER. CONGELAR / DESCONGELAR actúan sobre las seleccionadas; clic en el recuadro
--   de estado congela o descongela esa pista (o todas las seleccionadas) al momento.
--   Usa el Freeze de REAPER (pre-fader): los plugins quedan congelados y dejan de gastar CPU,
--   y el fader, el paneo y los envíos a efectos o buses siguen funcionando en el mezclador.

do local d = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""; local ok, ins = pcall(dofile, d .. "Garsel_Iconos.lua"); if ok and type(ins) == "function" then pcall(ins, d) end end -- iconos de barra
local NOMBRE = "Garsel · Freezer"
local EXT = "GarselCongelar"

-- acción de un clic en la barra: se ilumina y se cierra al volver a pulsar
if reaper.set_action_options then reaper.set_action_options(1) end
local _, _, SEC, CMD = reaper.get_action_context()
reaper.SetToggleCommandState(SEC, CMD, 1)
reaper.RefreshToolbar2(SEC, CMD)

---------------------------------------------------------------------------
-- Acciones de Freeze de REAPER: se buscan por nombre (no se fían de un número)
---------------------------------------------------------------------------
local function texto_accion(id)
  local ok, t = pcall(reaper.kbd_getTextFromCmd, id, reaper.SectionFromUniqueID(0))
  return ok and (t or ""):lower() or ""
end

-- busca la acción cuyo nombre contiene "texto" (y "texto2" si se da)
local function buscar_accion(clave, texto, candidato, texto2)
  local function vale(id)
    local t = texto_accion(id)
    return t:find(texto, 1, true) and (not texto2 or t:find(texto2, 1, true))
  end
  local guardado = tonumber(reaper.GetExtState(EXT, clave))
  for _, id in ipairs({ guardado or 0, candidato }) do
    if id > 0 and vale(id) then return id end
  end
  for id = 40000, 43000 do
    local t = texto_accion(id)
    if t:find("track:", 1, true) and vale(id) then
      reaper.SetExtState(EXT, clave, tostring(id), true)
      return id
    end
  end
end

local ACC = {
  -- "pre-fader": se congela solo el audio y los plugins; fader, paneo y envíos siguen vivos
  estereo = buscar_accion("estereo_pre", "freeze to stereo", 41223, "pre-fader"),
  descong = buscar_accion("descong", "unfreeze tracks", 40901),
}

---------------------------------------------------------------------------
-- Estado
---------------------------------------------------------------------------
local congeladas = {}    -- guid -> true
local scroll = 0
local estado = ""
local ultimo_refresco, ultimo_n = 0, -1

local function guid(tr) return reaper.GetTrackGUID(tr) end

local function refrescar_congeladas()
  congeladas = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local _, ch = reaper.GetTrackStateChunk(tr, "", false)
    if ch:find("<FREEZE", 1, true) then congeladas[guid(tr)] = true end
  end
  ultimo_refresco = reaper.time_precise()
  ultimo_n = reaper.CountTracks(0)
end

-- wavs de freeze: al descongelar se borran si ya no los usa nada del proyecto
local function wavs_freeze(lista)
  local t = {}
  for _, tr in ipairs(lista) do
    for i = 0, reaper.CountTrackMediaItems(tr) - 1 do
      local it = reaper.GetTrackMediaItem(tr, i)
      for k = 0, reaper.CountTakes(it) - 1 do
        local tk = reaper.GetTake(it, k)
        if tk and not reaper.TakeIsMIDI(tk) then
          local src = reaper.GetMediaItemTake_Source(tk)
          local ruta = src and reaper.GetMediaSourceFileName(src, "") or ""
          -- solo archivos de freeze (por seguridad nunca se toca otra cosa)
          if ruta ~= "" and ruta:lower():match("_freeze_[^/\\]*%.wav$") then t[ruta] = true end
        end
      end
    end
  end
  return t
end
local pendientes = {}   -- wavs que Windows aún tenía abiertos: se reintenta unos segundos
local function borrar_sin_uso(cands)
  if not next(cands) then return end
  -- ¿lo usa algún item o lo guarda alguna pista congelada (también los congelados dobles)?
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local ok, chunk = reaper.GetTrackStateChunk(tr, "", false)
    if ok then
      for ruta in pairs(cands) do
        local nombre = ruta:match("([^/\\]+)$")
        if chunk:find(nombre, 1, true) then cands[ruta] = nil end
      end
    end
  end
  for ruta in pairs(cands) do pendientes[ruta] = 0 end
end
local function reintentar_borrado()
  for ruta, n in pairs(pendientes) do
    local ok = os.remove(ruta)
    if ok or not reaper.file_exists(ruta) then
      os.remove(ruta .. ".reapeaks")
      pendientes[ruta] = nil
    elseif n >= 20 then pendientes[ruta] = nil   -- no se ha podido: se deja
    else pendientes[ruta] = n + 1 end
  end
end

local function aplicar(cmd, lista, nombre)
  if not cmd then estado = "NO ENCUENTRO LA ACCIÓN DE REAPER"; return end
  if #lista == 0 then estado = "MARCA ALGUNA PISTA PRIMERO"; return end
  local antes = {}
  for i = 0, reaper.CountSelectedTracks(0) - 1 do antes[#antes + 1] = reaper.GetSelectedTrack(0, i) end
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local cands = (nombre == "descongelar") and wavs_freeze(lista) or {}
  for i = 0, reaper.CountTracks(0) - 1 do reaper.SetTrackSelected(reaper.GetTrack(0, i), false) end
  for _, tr in ipairs(lista) do reaper.SetTrackSelected(tr, true) end
  reaper.Main_OnCommand(cmd, 0)
  borrar_sin_uso(cands)
  for i = 0, reaper.CountTracks(0) - 1 do reaper.SetTrackSelected(reaper.GetTrack(0, i), false) end
  for _, tr in ipairs(antes) do if reaper.ValidatePtr(tr, "MediaTrack*") then reaper.SetTrackSelected(tr, true) end end
  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Garsel: " .. nombre, -1)
  reaper.UpdateArrange()
  refrescar_congeladas()
  estado = nombre:upper() .. ": " .. #lista .. (#lista > 1 and " PISTAS" or " PISTA")
end

---------------------------------------------------------------------------
-- Ventana (piel Garsel, igual que Alinear voces)
---------------------------------------------------------------------------
local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local UI = dofile(DIR .. "Garsel_UI.lua")
local P = dofile(DIR .. "Garsel_Freezer_piel.lua")
local IMG_FONDO, IMG_PIEZAS = 907, 908
local S = 1
local FILA = 26

local function pieza(nombre, x, y, alpha)
  local r = P[nombre]
  gfx.a = alpha or 1
  gfx.blit(IMG_PIEZAS, 1, 0, r.x, r.y, r.w, r.h, (x - r.m) * S, (y - r.m) * S, r.w / P.K * S, r.h / P.K * S)
end
-- texto con las letras de la piel (no hace falta tener la fuente instalada)
local MAPA = {}
for i, cp in ipairs(P.chars) do MAPA[cp] = i end
local function cps_de(s)
  local cps = {}
  local ok = pcall(function() for _, cp in utf8.codes(s) do cps[#cps + 1] = cp end end)
  if not ok then cps = {}; for i = 1, #s do cps[#cps + 1] = s:byte(i) end end
  return cps
end
local function ancho(s, estilo)
  local m, w = P["m_" .. estilo], 0
  for _, cp in ipairs(cps_de(s)) do w = w + m.ws[MAPA[cp] or MAPA[63]] / P.K end
  return w
end
local function texto(x, yc, s, estilo, alinear, maxw, alpha)
  local m, r = P["m_" .. estilo], P["txt_" .. estilo]
  local cps = cps_de(s)
  local function w_de(lista) local w = 0; for _, cp in ipairs(lista) do w = w + m.ws[MAPA[cp] or MAPA[63]] / P.K end; return w end
  local w = w_de(cps)
  if maxw and w > maxw then
    local punto = 8230
    while #cps > 0 and w_de(cps) + m.ws[MAPA[punto]] / P.K > maxw do table.remove(cps) end
    cps[#cps + 1] = punto; w = w_de(cps)
  end
  if alinear == "centro" then x = x - w / 2 elseif alinear == "der" then x = x - w end
  local y = yc - m.h / P.K / 2
  gfx.a = alpha or 1
  for _, cp in ipairs(cps) do
    local i = MAPA[cp] or MAPA[63]
    local gw = m.ws[i]
    if gw > 0 then gfx.blit(IMG_PIEZAS, 1, 0, r.x + m.xs[i], r.y, math.ceil(gw) + 1, m.h, x * S, y * S, (math.ceil(gw) + 1) / P.K * S, m.h / P.K * S) end
    x = x + gw / P.K
  end
end
local function col(c, a) gfx.set(c[1] / 255, c[2] / 255, c[3] / 255, a or 1) end
local function rect(x, y, w, h, c, a, lleno) col(c, a); gfx.rect(x * S, y * S, w * S, h * S, lleno == false and 0 or 1) end

-- paneles amarillos de ayuda: al dejar el ratón quieto medio segundo sobre un control
local ayuda_actual, ayuda_id, ayuda_t0, ayuda_mx, ayuda_my = nil, nil, 0, 0, 0
local function zona(id, x, y, w, h, txt) if UI.dentro(x, y, w, h) then ayuda_actual = { id = id, txt = txt } end end
local function partir(txt, maxw)
  local lineas, cur = {}, ""
  for pal in txt:gmatch("%S+") do
    local prueba = cur == "" and pal or (cur .. " " .. pal)
    if ancho(prueba, "nota12") > maxw and cur ~= "" then lineas[#lineas + 1] = cur; cur = pal else cur = prueba end
  end
  if cur ~= "" then lineas[#lineas + 1] = cur end
  return lineas
end
local function dibujar_ayuda()
  local a = ayuda_actual
  if not a or UI.pulsado then ayuda_id = nil; return end
  if a.id ~= ayuda_id or math.abs(UI.mx - ayuda_mx) > 3 or math.abs(UI.my - ayuda_my) > 3 then
    ayuda_id, ayuda_t0, ayuda_mx, ayuda_my = a.id, reaper.time_precise(), UI.mx, UI.my; return
  end
  if reaper.time_precise() - ayuda_t0 < 0.6 then return end
  local lineas = partir(a.txt, 210)
  local w = 0
  for _, l in ipairs(lineas) do w = math.max(w, ancho(l, "nota12")) end
  w = w + 20; local h = #lineas * 16 + 12
  local x = math.max(8, math.min(UI.mx + 14, P.W - w - 8)); local y = UI.my + 18
  if y + h > (UI.H or P.H) - 8 then y = UI.my - h - 10 end
  rect(x + 3, y + 4, w, h, { 0, 0, 0 }, 0.35)
  rect(x, y, w, h, { 255, 226, 120 })
  rect(x, y, w, h, { 170, 128, 40 }, 1, false)
  for i, l in ipairs(lineas) do texto(x + 10, y + 6 + (i - 0.5) * 16, l, "nota12") end
end

local mx, my = reaper.GetMousePosition()
UI.alto_libre = true   -- al estirar la ventana hacia abajo se ven más pistas
UI.abrir(NOMBRE, P.W, P.H, mx - 60, my + 10)
S = UI.S
local function cargar_imagenes() return gfx.loadimg(IMG_FONDO, DIR .. "freezer_fondo.jpg") >= 0 and gfx.loadimg(IMG_PIEZAS, DIR .. "freezer_piezas.png") >= 0 end
UI.recargar = cargar_imagenes
local ok_img = cargar_imagenes()
if not ok_img then reaper.MB("Faltan las imágenes de Garsel Freezer. Reinstala Garsel Tools con ReaPack.", NOMBRE, 0) end
refrescar_congeladas()

-- la selección es la de REAPER: lo que se selecciona aquí se selecciona allí y al revés
local ancla = nil   -- última pista pinchada (para Shift+clic)
local function pistas_sel()
  local t = {}
  for i = 0, reaper.CountSelectedTracks(0) - 1 do t[#t + 1] = reaper.GetSelectedTrack(0, i) end
  return t
end
local function seleccionar(i, ctrl, shift)
  local nt = reaper.CountTracks(0)
  reaper.PreventUIRefresh(1)
  if shift and ancla then
    local a, b = math.min(ancla, i), math.max(ancla, i)
    for k = 0, nt - 1 do
      local dentro = k >= a and k <= b
      if dentro or not ctrl then reaper.SetTrackSelected(reaper.GetTrack(0, k), dentro) end
    end
  elseif ctrl then
    local tr = reaper.GetTrack(0, i)
    reaper.SetTrackSelected(tr, not reaper.IsTrackSelected(tr)); ancla = i
  else
    for k = 0, nt - 1 do reaper.SetTrackSelected(reaper.GetTrack(0, k), k == i) end
    ancla = i
  end
  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
end

-- congela / descongela las seleccionadas que lo necesiten
local function a_seleccion(congelar)
  local lista = {}
  for _, tr in ipairs(pistas_sel()) do
    if (congeladas[guid(tr)] and true or false) ~= congelar then lista[#lista + 1] = tr end
  end
  if #lista == 0 then
    estado = #pistas_sel() == 0 and "SELECCIONA PISTAS (CLIC, SHIFT O CTRL)" or (congelar and "YA ESTÁN CONGELADAS" or "YA ESTÁN ACTIVAS")
    return
  end
  if congelar then aplicar(ACC.estereo, lista, "congelar") else aplicar(ACC.descong, lista, "descongelar") end
end

-- tamaño de la ventana: 100 / 125 / 150 % (abajo, a la derecha del tornillo)
local function selector_zoom(clic)
  local yz = (UI.H or P.H) - 23
  for k, z in ipairs({ 1, 1.25, 1.5 }) do
    local cx = P.W / 2 + 4 + k * 40
    local lbl = math.floor(z * 100 + 0.5) .. "%"
    texto(cx, yz, lbl, UI.zoom == z and "z_on" or "z_off", "centro")
    if UI.zoom == z then rect(cx - 12, yz + 7, 24, 1, { 8, 8, 10 }, 0.8) end
    if clic and UI.dentro(cx - 18, yz - 9, 36, 18) then UI.poner_zoom(z) end
  end
  zona("zoom", P.W / 2 + 24, yz - 9, 124, 18, "Tamaño de la ventana: 100, 125 o 150 %. Se recuerda para la próxima vez.")
end

local arr_barra = nil   -- arrastre de la barra de desplazamiento
local t_borrado = 0
local sel_antes, sel_firma = nil, nil   -- selección de REAPER al final del fotograma anterior
local function bucle()
  if next(pendientes) and reaper.time_precise() - t_borrado > 0.5 then t_borrado = reaper.time_precise(); reintentar_borrado() end
  UI.empezar()
  S = UI.S
  local W = P.W
  local clic = UI.clic
  ayuda_actual = nil
  local nt = reaper.CountTracks(0)
  if UI.proyecto_cambiado() or nt ~= ultimo_n or reaper.time_precise() - ultimo_refresco > 3 then refrescar_congeladas() end
  local shift = gfx.mouse_cap & 8 == 8
  gfx.a = 1
  -- alto libre: la parte de arriba y la de abajo de la piel se pintan tal cual y el centro de la lista se repite
  local F = P.filas
  local E = math.max(-10 * F[4], math.floor((UI.H - P.H) / F[4]) * F[4])   -- filas de más (o de menos)
  local K = P.K
  local y1, y2 = F[2] + 2 * F[4], F[2] + (F[5] - 2) * F[4]                  -- tramo que se repite (dentro de la lista)
  if E >= 0 then
    gfx.blit(IMG_FONDO, 1, 0, 0, 0, P.W * K, y2 * K, 0, 0, P.W * S, y2 * S)
    local yy, tramo = y2, y2 - y1
    while yy < y2 + E do
      local h = math.min(tramo, y2 + E - yy)
      gfx.blit(IMG_FONDO, 1, 0, 0, y1 * K, P.W * K, h * K, 0, yy * S, P.W * S, h * S)
      yy = yy + h
    end
  else
    gfx.blit(IMG_FONDO, 1, 0, 0, 0, P.W * K, (y2 + E) * K, 0, 0, P.W * S, (y2 + E) * S)
  end
  gfx.blit(IMG_FONDO, 1, 0, 0, y2 * K, P.W * K, (P.H - y2) * K, 0, (y2 + E) * S, P.W * S, (P.H - y2) * S)

  -- contadores
  local n_c, n_s = 0, reaper.CountSelectedTracks(0)
  for i = 0, nt - 1 do if congeladas[guid(reaper.GetTrack(0, i))] then n_c = n_c + 1 end end
  local ls, lc = P.lect_sel, P.lect_cong
  texto(ls[1] + ls[3] / 2, ls[2] + ls[4] / 2, tostring(n_s), "ambar20", "centro")
  texto(lc[1] + lc[3] / 2, lc[2] + lc[4] / 2, tostring(n_c), "hielo20", "centro")
  zona("lsel", ls[1], ls[2], ls[3], ls[4] + 22, "Pistas seleccionadas (las mismas que en REAPER).")
  zona("lcong", lc[1], lc[2], lc[3], lc[4] + 22, "Pistas congeladas en el proyecto.")
  if estado ~= "" then texto(W / 2, 206, estado, "ambar12", "centro", W - 60) end

  -- lista de pistas
  local fx, fy, fw, fh = F[1], F[2], F[3], F[4]
  local vis = F[5] + E / fh
  -- si se selecciona una pista en REAPER, la lista va hasta ella
  local firma, nuevas, primera = {}, nil, nil
  for i = 0, nt - 1 do
    local tr = reaper.GetTrack(0, i)
    if reaper.IsTrackSelected(tr) then
      local g = guid(tr)
      firma[#firma + 1] = g
      primera = primera or i
      if sel_antes and not sel_antes[g] and not nuevas then nuevas = i end
    end
  end
  local cad = table.concat(firma, ",")
  if sel_firma and cad ~= sel_firma then
    local i = nuevas or primera
    if i and (i < scroll or i > scroll + vis - 1) then scroll = math.max(0, math.min(nt - vis, i - math.floor(vis / 2))) end
  end
  if UI.rueda ~= 0 and UI.dentro(fx, fy, fw, fh * vis) then scroll = math.max(0, scroll - UI.rueda / 120) end
  scroll = math.min(scroll, math.max(0, nt - vis))
  local y = fy
  for i = math.floor(scroll), math.min(nt - 1, math.floor(scroll) + vis - 1) do
    local tr = reaper.GetTrack(0, i)
    local cong = congeladas[guid(tr)]
    local sel = reaper.IsTrackSelected(tr)
    local sobre = UI.dentro(fx, y, fw, fh)
    local ex = fx + fw - 24   -- luz de estado
    local sobre_estado = UI.dentro(ex - 4, y, 28, fh)
    if sel then rect(fx, y + 1, fw, fh - 2, { 255, 168, 40 }, 0.07)
    elseif sobre then rect(fx, y + 1, fw, fh - 2, { 255, 255, 255 }, 0.04) end
    pieza(sel and "fila_on" or "fila_off", fx + 2, y + 3)
    local c = reaper.GetTrackColor(tr)
    if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); rect(fx + 32, y + 5, 4, 16, { r, gg, b }) end
    local _, nm = reaper.GetTrackName(tr)
    local xn = fx + 42 + reaper.GetTrackDepth(tr) * 10
    texto(xn, y + fh / 2, nm ~= "" and nm or ("Pista " .. (i + 1)), sel and "blanco15" or "gris15", nil, ex - xn - 100)
    texto(ex - 8, y + fh / 2, cong and "CONGELADA" or "ACTIVA", cong and "hielo12" or "gris12", "der")
    pieza(cong and "hielo_on" or "hielo_off", ex, y + 3)
    if clic and sobre_estado then
      -- la luz de estado congela/descongela: si la pista está entre varias seleccionadas, a todas
      estado = ""
      if sel and n_s > 1 then a_seleccion(not cong)
      elseif cong then aplicar(ACC.descong, { tr }, "descongelar") else aplicar(ACC.estereo, { tr }, "congelar") end
    elseif clic and sobre then
      estado = ""
      seleccionar(i, UI.ctrl, shift)
    end
    y = y + fh
  end
  if nt > vis then
    local bx, bw2, th = fx + fw + 6, 10, fh * vis
    local h = math.max(30, th * vis / nt)
    local maxs = nt - vis
    local yb = fy + (th - h) * scroll / maxs
    rect(bx, fy, bw2, th, { 0, 0, 0 }, 0.5)
    rect(bx, fy, bw2, th, { 70, 70, 74 }, 1, false)
    local sobre_b = UI.dentro(bx - 3, fy, bw2 + 6, th)
    if clic and sobre_b then
      if UI.my >= yb and UI.my <= yb + h then arr_barra = UI.my - yb
      else scroll = math.max(0, math.min(maxs, scroll + (UI.my < yb and -vis or vis))) end
      clic = false
    end
    if not UI.pulsado then arr_barra = nil end
    if arr_barra then scroll = math.max(0, math.min(maxs, (UI.my - arr_barra - fy) / (th - h) * maxs)) end
    yb = fy + (th - h) * scroll / maxs
    rect(bx + 1, yb, bw2 - 2, h, { 255, 168, 40 }, (arr_barra or sobre_b) and 0.9 or 0.6)
  end
  zona("sel", fx, fy, 30, fh * vis, "Selecciona pistas: clic, Shift+clic para un rango y Ctrl+clic para añadir o quitar. Se seleccionan también en REAPER.")
  zona("est", fx + fw - 30, fy, 30, fh * vis, "Luz de estado: pincha para congelar o descongelar esa pista (o todas las seleccionadas). Azul = congelada.")

  -- CONGELAR · DESCONGELAR
  for _, b in ipairs({
    { "congelar", "CONGELAR: congela los plugins de las pistas seleccionadas. El fader, el paneo y los envíos a efectos siguen funcionando. Ctrl+Z lo deshace." },
    { "descongelar", "DESCONGELAR: devuelve los plugins a las pistas seleccionadas para poder tocarlos otra vez." } }) do
    local r0 = P[b[1]]
    local r = { r0[1], r0[2] + E, r0[3], r0[4] }
    local sobre = UI.dentro(r[1], r[2], r[3], r[4])
    pieza(b[1] .. ((sobre and UI.pulsado) and "_on" or "_off"), r[1], r[2])
    if sobre and not UI.pulsado then rect(r[1] + 3, r[2] + 3, r[3] - 6, r[4] - 6, { 255, 255, 255 }, 0.06) end
    zona(b[1], r[1], r[2] - 16, r[3], r[4] + 16, b[2])
    if clic and sobre then estado = ""; a_seleccion(b[1] == "congelar") end
  end

  if UI.asa_estirar() then zona("asa", P.W - 26, UI.H - 26, 22, 22, "Arrastra hacia abajo para ver más pistas.") end
  sel_antes, sel_firma = {}, {}
  for i = 0, reaper.CountSelectedTracks(0) - 1 do local g = guid(reaper.GetSelectedTrack(0, i)); sel_antes[g] = true; sel_firma[#sel_firma + 1] = g end
  sel_firma = table.concat(sel_firma, ",")
  selector_zoom(UI.clic)
  UI.aviso(texto)
  dibujar_ayuda()
  local ch = UI.terminar()
  if ch >= 0 and ch ~= 27 then reaper.defer(bucle) end
end

reaper.atexit(function()
  UI.guardar_alto()
  reaper.SetToggleCommandState(SEC, CMD, 0)
  reaper.RefreshToolbar2(SEC, CMD)
  gfx.quit()
end)

bucle()
-- Required Notice: Copyright (c) 2026 Garsel Audio (https://github.com/GarciaEtxeberria/garsel-strip)
-- Licencia: PolyForm Noncommercial 1.0.0 (prohibido venderlo). Ver LICENSE en el repositorio.
