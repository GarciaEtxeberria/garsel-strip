-- @description Garsel Freezer: congelar pistas (clic en una pista = congelar / descongelar)
-- @version 1.5
-- @author Garsel Audio
-- @changelog Nuevo nombre: Freezer (antes Congelar).
-- @about
--   # Congelar
--   Botón de barra que abre una ventana con las pistas del proyecto.
--   Clic en una pista: si está sin congelar, la congela; si está congelada, la descongela.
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

---------------------------------------------------------------------------
-- Ventana (piel Garsel, igual que Alinear voces)
---------------------------------------------------------------------------
local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local UI = dofile(DIR .. "Garsel_UI.lua")
local C = UI.C
local AZUL = { 133, 183, 235 }
local FILA_CONG = { 34, 52, 66 }

local function copo(cx, cy, r, color)
  local S = UI.S
  UI.col(color)
  for k = 0, 2 do
    local a = k * math.pi / 3
    local dx, dy = math.cos(a) * r, math.sin(a) * r
    gfx.line((cx - dx) * S, (cy - dy) * S, (cx + dx) * S, (cy + dy) * S, 1)
  end
end

-- interruptor de la derecha: encendido = congelada
local function interruptor(x, y, on)
  if on then
    UI.rect(x, y, 104, 18, AZUL)
    local tw = UI.ancho("CONGELADA", 12, 1)
    local x0 = x + (104 - (tw + 16)) / 2   -- copo + hueco + texto, centrado como un bloque
    copo(x0 + 5, y + 9, 5, C.oscuro)
    UI.texto(x0 + 16, y + 1, "CONGELADA", 12, { color = "oscuro", track = 1 })
  else
    UI.rect(x, y, 104, 18, C.gris, 0.7, false)
    UI.texto(x + 52, y + 1, "ACTIVA", 12, { color = "gris", track = 1, alinear = "centro" })
  end
end

local FILA = 26
local nt0 = reaper.CountTracks(0)
local W0 = 380
local H0 = 168 + math.max(4, math.min(nt0, 14)) * FILA
local mx, my = reaper.GetMousePosition()
UI.abrir(NOMBRE, W0, H0, mx - 60, my + 10)
refrescar_congeladas()

local function bucle()
  UI.empezar()
  local W, H = UI.W, UI.H
  if UI.rueda ~= 0 then scroll = math.max(0, scroll - UI.rueda / 120) end
  local nt = reaper.CountTracks(0)
  if nt ~= ultimo_n or reaper.time_precise() - ultimo_refresco > 3 then refrescar_congeladas() end

  UI.texto(W / 2, 14, "FREEZER", 18, { color = "ambar", track = 2, alinear = "centro" })
  local n_c = 0
  for i = 0, nt - 1 do if congeladas[guid(reaper.GetTrack(0, i))] then n_c = n_c + 1 end end
  local sub = estado ~= "" and estado or (n_c .. (n_c == 1 and " CONGELADA" or " CONGELADAS") .. " · CLIC PARA CAMBIAR")
  UI.texto(W / 2, 42, sub, 12, { color = estado ~= "" and "ambar" or "gris", track = 1, alinear = "centro", maxw = W - 40 })
  UI.texto(30, 66, "PISTA", 12, { color = "gris", track = 1 })
  UI.texto(W - 72, 66, "ESTADO", 12, { color = "gris", track = 1, alinear = "centro" })

  local top, bottom = 86, H - 64
  local vis = math.floor((bottom - top) / FILA)
  scroll = math.min(scroll, math.max(0, nt - vis))
  local y = top
  for i = math.floor(scroll), math.min(nt - 1, math.floor(scroll) + vis - 1) do
    local tr = reaper.GetTrack(0, i)
    local g = guid(tr)
    local cong = congeladas[g]
    local sobre = UI.dentro(12, y, W - 24, FILA - 2)
    if cong then UI.rect(12, y, W - 24, FILA - 2, FILA_CONG)
    elseif sobre then UI.rect(12, y, W - 24, FILA - 2, C.boton) end
    local c = reaper.GetTrackColor(tr)
    if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); UI.rect(20, y + 4, 4, 16, { r, gg, b }) end
    local _, nm = reaper.GetTrackName(tr)
    local xn = 30 + reaper.GetTrackDepth(tr) * 10
    UI.texto(xn, y + 2, nm ~= "" and nm or ("Pista " .. (i + 1)), 14, { maxw = W - xn - 140 })
    interruptor(W - 124, y + 3, cong)
    if UI.clic and sobre then
      if cong then aplicar(ACC.descong, { tr }, "descongelar") else aplicar(ACC.estereo, { tr }, "congelar") end
    end
    y = y + FILA
  end
  if nt > vis then
    local h = (bottom - top) * vis / nt
    local yb = top + (bottom - top - h) * scroll / math.max(1, nt - vis)
    UI.rect(W - 8, yb, 3, h, C.gris, 0.6)
  end

  UI.sello(W / 2, H - 40)
  local ch = UI.terminar()
  if ch >= 0 and ch ~= 27 then reaper.defer(bucle) end
end

reaper.atexit(function()
  reaper.SetToggleCommandState(SEC, CMD, 0)
  reaper.RefreshToolbar2(SEC, CMD)
  gfx.quit()
end)

bucle()
-- Required Notice: Copyright (c) 2026 Garsel Audio (https://github.com/GarciaEtxeberria/garsel-strip)
-- Licencia: PolyForm Noncommercial 1.0.0 (prohibido venderlo). Ver LICENSE en el repositorio.
