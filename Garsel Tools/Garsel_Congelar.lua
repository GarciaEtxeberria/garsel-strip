-- @description Congelar pistas (panel rápido con faders y envíos)
-- @version 1.1
-- @author Garsel Audio
-- @changelog Misma piel que Alinear voces (colores Garsel y sello GARSEL AUDIO); se ve igual en cualquier PC sin instalar fuentes.
-- @about
--   # Congelar
--   Panel para congelar y descongelar pistas de un vistazo, pensado para
--   ponerlo como botón en la barra de herramientas (el botón se ilumina con
--   el panel abierto; pulsarlo otra vez lo cierra).
--
--   - Marca las pistas y pulsa Congelar / Descongelar. Usa las acciones de
--     Freeze propias de REAPER (estéreo o mono, pre-fader).
--   - Cada pista tiene su fader y, desplegando la flecha, sus envíos.
--     Fader y envíos siguen funcionando con la pista congelada.
--   - Arrastra para mover; Ctrl + arrastrar = ajuste fino;
--     clic derecho en un fader = 0 dB. Rueda del ratón = desplazar la lista.

local NOMBRE = "Garsel · Congelar"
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

local function buscar_accion(clave, texto, candidato)
  local guardado = tonumber(reaper.GetExtState(EXT, clave))
  for _, id in ipairs({ guardado or 0, candidato }) do
    if id > 0 and texto_accion(id):find(texto, 1, true) then return id end
  end
  for id = 40000, 43000 do
    local t = texto_accion(id)
    if t:find("track:", 1, true) and t:find(texto, 1, true) then
      reaper.SetExtState(EXT, clave, tostring(id), true)
      return id
    end
  end
end

local ACC = {
  estereo = buscar_accion("estereo", "freeze to stereo", 41223),
  mono    = buscar_accion("mono", "freeze to mono", 0),
  descong = buscar_accion("descong", "unfreeze tracks", 40901),
}

---------------------------------------------------------------------------
-- Estado
---------------------------------------------------------------------------
local marcadas = {}      -- guid -> true
local abiertas = {}      -- guid -> true (envíos desplegados)
local congeladas = {}    -- guid -> true
local mono = reaper.GetExtState(EXT, "mono") == "1"
local scroll = 0
local estado = ""
local ultimo_refresco, ultimo_n = 0, -1
local arrastre = nil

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

local function aplicar(cmd, lista, nombre)
  if not cmd then estado = "NO ENCUENTRO LA ACCIÓN DE REAPER"; return end
  if #lista == 0 then estado = "MARCA ALGUNA PISTA PRIMERO"; return end
  local antes = {}
  for i = 0, reaper.CountSelectedTracks(0) - 1 do antes[#antes + 1] = reaper.GetSelectedTrack(0, i) end
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  for i = 0, reaper.CountTracks(0) - 1 do reaper.SetTrackSelected(reaper.GetTrack(0, i), false) end
  for _, tr in ipairs(lista) do reaper.SetTrackSelected(tr, true) end
  reaper.Main_OnCommand(cmd, 0)
  for i = 0, reaper.CountTracks(0) - 1 do reaper.SetTrackSelected(reaper.GetTrack(0, i), false) end
  for _, tr in ipairs(antes) do if reaper.ValidatePtr(tr, "MediaTrack*") then reaper.SetTrackSelected(tr, true) end end
  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Garsel: " .. nombre, -1)
  reaper.UpdateArrange()
  refrescar_congeladas()
  estado = nombre:upper() .. ": " .. #lista .. (#lista > 1 and " PISTAS" or " PISTA")
end

local function pistas_marcadas()
  local t = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    if marcadas[guid(tr)] then t[#t + 1] = tr end
  end
  return t
end

---------------------------------------------------------------------------
-- Ventana (piel Garsel, igual que Alinear voces)
---------------------------------------------------------------------------
local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local UI = dofile(DIR .. "Garsel_UI.lua")
local C = UI.C
local AZUL = { 140, 190, 230 }
local FILA_CONG = { 34, 52, 66 }

local function db_txt(v)
  if v < 1e-6 then return "-INF" end
  return string.format("%+.1f", 20 * math.log(v, 10))
end

-- copo de nieve pequeño (pistas congeladas)
local function copo(cx, cy)
  local S = UI.S
  UI.col(AZUL)
  for k = 0, 2 do
    local a = k * math.pi / 3
    local dx, dy = math.cos(a) * 5, math.sin(a) * 5
    gfx.line((cx - dx) * S, (cy - dy) * S, (cx + dx) * S, (cy + dy) * S, 1)
  end
end

-- fader horizontal con la curva de fader de REAPER
local cambio_pendiente = false
local function fader(id, x, y, w, vol)
  local pos = reaper.DB2SLIDER(vol > 1e-9 and 20 * math.log(vol, 10) or -150) / 1000
  UI.rect(x, y + 6, w, 4, { 60, 57, 52 })
  UI.rect(x, y + 6, w * pos, 4, C.ambar)
  local p0 = reaper.DB2SLIDER(0) / 1000
  UI.rect(x + w * p0, y + 2, 1, 12, C.gris)
  UI.rect(x + w * pos - 3, y + 1, 6, 14, C.crema)
  if UI.dentro(x - 4, y - 3, w + 8, 22) then
    if UI.clic_der then return 1, true end
    if UI.clic then arrastre = { id = id, x = UI.mx, pos = pos, w = w } end
  end
  if arrastre and arrastre.id == id then
    local fino = UI.ctrl and 0.15 or 1
    local np = math.max(0, math.min(1, arrastre.pos + (UI.mx - arrastre.x) / arrastre.w * fino))
    if fino < 1 then arrastre.pos, arrastre.x = np, UI.mx end
    return 10 ^ (reaper.SLIDER2DB(np * 1000) / 20), true
  end
  return vol, false
end

local FILA, FILA_ENV = 26, 22
local nt0 = reaper.CountTracks(0)
local W0 = 460
local H0 = 270 + math.max(4, math.min(nt0, 12)) * FILA
local W_ext, H_ext = tonumber(reaper.GetExtState(EXT, "w")), tonumber(reaper.GetExtState(EXT, "h"))
local mx, my = reaper.GetMousePosition()
UI.abrir(NOMBRE, W_ext or W0, H_ext or H0, mx - 60, my + 10)
refrescar_congeladas()

local function bucle()
  UI.empezar()
  local W, H = UI.W, UI.H
  if not UI.pulsado and arrastre then
    arrastre = nil
    if cambio_pendiente then reaper.Undo_OnStateChangeEx2(0, "Garsel: volumen", 1, -1); cambio_pendiente = false end
  end
  if UI.rueda ~= 0 then scroll = math.max(0, scroll - UI.rueda / 120) end
  local nt = reaper.CountTracks(0)
  if nt ~= ultimo_n or reaper.time_precise() - ultimo_refresco > 3 then refrescar_congeladas() end

  -- cabecera
  UI.texto(W / 2, 14, "CONGELAR", 18, { color = "ambar", track = 2, alinear = "centro" })
  local n_m, n_c = 0, 0
  for i = 0, nt - 1 do
    local g = guid(reaper.GetTrack(0, i))
    if marcadas[g] then n_m = n_m + 1 end
    if congeladas[g] then n_c = n_c + 1 end
  end
  local sub = estado ~= "" and estado or string.format("%d MARCADA%s · %d CONGELADA%s",
    n_m, n_m == 1 and "" or "S", n_c, n_c == 1 and "" or "S")
  UI.texto(W / 2, 42, sub, 12, { color = estado ~= "" and "ambar" or "gris", track = 1, alinear = "centro", maxw = W - 40 })

  local bw = (W - 44) / 3
  if UI.boton(14, 66, bw, 30, "CONGELAR", true) then aplicar(mono and ACC.mono or ACC.estereo, pistas_marcadas(), "congelar") end
  if UI.boton(22 + bw, 66, bw, 30, "DESCONGELAR", false) then aplicar(ACC.descong, pistas_marcadas(), "descongelar") end
  if UI.boton(30 + 2 * bw, 66, bw, 30, mono and "MODO: MONO" or "MODO: ESTÉREO", false) then
    mono = not mono; reaper.SetExtState(EXT, "mono", mono and "1" or "0", true)
  end
  local sw = (W - 44) / 3
  if UI.boton(14, 104, sw, 24, "TODAS", false) then
    for i = 0, nt - 1 do marcadas[guid(reaper.GetTrack(0, i))] = true end; estado = ""
  end
  if UI.boton(22 + sw, 104, sw, 24, "NINGUNA", false) then marcadas = {}; estado = "" end
  if UI.boton(30 + 2 * sw, 104, sw, 24, "SELECCIONADAS", false) then
    marcadas = {}; estado = ""
    for i = 0, reaper.CountSelectedTracks(0) - 1 do marcadas[guid(reaper.GetSelectedTrack(0, i))] = true end
  end

  local xf = math.floor(W * 0.50)
  local wf = math.floor(W - xf - 74)
  UI.texto(42, 140, "PISTA", 12, { color = "gris", track = 1 })
  UI.texto(xf, 140, "VOLUMEN / ENVÍOS", 12, { color = "gris", track = 1 })

  -- lista (filas de pista y de envío)
  local filas = {}
  for i = 0, nt - 1 do
    local tr = reaper.GetTrack(0, i)
    filas[#filas + 1] = { tr = tr }
    if abiertas[guid(tr)] then
      for s = 0, reaper.GetTrackNumSends(tr, 0) - 1 do filas[#filas + 1] = { tr = tr, envio = s } end
    end
  end
  local top, bottom = 160, H - 60
    scroll = math.min(scroll, math.max(0, #filas - 1))
  local y = top
  local k = math.floor(scroll) + 1
  while k <= #filas do
    local f = filas[k]
    local alto = f.envio and FILA_ENV or FILA
    if y + alto > bottom then break end
    local tr = f.tr
    local g = guid(tr)
    local prof = reaper.GetTrackDepth(tr)
    if not f.envio then
      if congeladas[g] then UI.rect(12, y, W - 24, FILA - 2, FILA_CONG)
      elseif marcadas[g] then UI.rect(12, y, W - 24, FILA - 2, C.fila_marca) end
      UI.casilla(20, y + 6, marcadas[g])
      local c = reaper.GetTrackColor(tr)
      if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); UI.rect(40, y + 4, 4, 16, { r, gg, b }) end
      local xn = 50 + prof * 10
      if congeladas[g] then copo(xn + 5, y + 12); xn = xn + 14 end
      local _, nm = reaper.GetTrackName(tr)
      UI.texto(xn, y + 2, nm ~= "" and nm or ("Pista " .. (k)), 14, { maxw = xf - xn - 30 })
      if reaper.GetTrackNumSends(tr, 0) > 0 then
        UI.col(C.ambar)
        local S, ax, ay = UI.S, xf - 14, y + 12
        if abiertas[g] then gfx.triangle((ax - 5) * S, (ay - 3) * S, (ax + 5) * S, (ay - 3) * S, ax * S, (ay + 4) * S)
        else gfx.triangle((ax - 3) * S, (ay - 5) * S, (ax - 3) * S, (ay + 5) * S, (ax + 4) * S, ay * S) end
        if UI.clic and UI.dentro(xf - 24, y, 20, FILA) then abiertas[g] = not abiertas[g] or nil
        elseif UI.clic and UI.dentro(12, y, xf - 40, FILA) then marcadas[g] = not marcadas[g] or nil; estado = "" end
      elseif UI.clic and UI.dentro(12, y, xf - 20, FILA) then marcadas[g] = not marcadas[g] or nil; estado = "" end
      local vol = reaper.GetMediaTrackInfo_Value(tr, "D_VOL")
      local nv, cambia = fader("t" .. g, xf, y + 4, wf, vol)
      if cambia and nv ~= vol then reaper.SetMediaTrackInfo_Value(tr, "D_VOL", nv); cambio_pendiente = true end
      if cambia and not arrastre then reaper.Undo_OnStateChangeEx2(0, "Garsel: volumen", 1, -1) end
      UI.texto(W - 20, y + 4, db_txt(nv), 12, { color = "crema", alinear = "der" })
    else
      local s = f.envio
      local _, sn = reaper.GetTrackSendName(tr, s)
      UI.rect(52 + prof * 10, y + 4, 1, 9, C.gris); UI.rect(52 + prof * 10, y + 12, 6, 1, C.gris)
      UI.texto(62 + prof * 10, y + 2, sn, 12, { color = "gris", maxw = xf - 80 - prof * 10 })
      local sv = reaper.GetTrackSendInfo_Value(tr, 0, s, "D_VOL")
      local nv, cambia = fader("s" .. g .. s, xf, y + 2, wf, sv)
      if cambia and nv ~= sv then reaper.SetTrackSendInfo_Value(tr, 0, s, "D_VOL", nv); cambio_pendiente = true end
      if cambia and not arrastre then reaper.Undo_OnStateChangeEx2(0, "Garsel: envío", 1, -1) end
      UI.texto(W - 20, y + 2, db_txt(nv), 12, { color = "gris", alinear = "der" })
    end
    y = y + alto
    k = k + 1
  end
  local total_h = 0
  for _, f in ipairs(filas) do total_h = total_h + (f.envio and FILA_ENV or FILA) end
  if total_h > bottom - top then
    local h = (bottom - top) * (bottom - top) / total_h
    local yb = top + (bottom - top - h) * scroll / math.max(1, #filas - 1)
    UI.rect(W - 8, yb, 3, h, C.gris, 0.6)
  end

  UI.sello(W / 2, H - 40)

  local ch = UI.terminar()
  if ch >= 0 and ch ~= 27 then reaper.defer(bucle) end
end

reaper.atexit(function()
  local _, x, y, w, h = gfx.dock(-1, 0, 0, 0, 0)
  local S = UI.S or 1
  reaper.SetExtState(EXT, "w", tostring(math.floor(w / S)), true)
  reaper.SetExtState(EXT, "h", tostring(math.floor(h / S)), true)
  reaper.SetToggleCommandState(SEC, CMD, 0)
  reaper.RefreshToolbar2(SEC, CMD)
  gfx.quit()
end)

bucle()
