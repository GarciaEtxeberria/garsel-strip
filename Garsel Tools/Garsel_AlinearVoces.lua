-- @description Alinear voces (coros a una pista guía, estilo VocAlign)
-- @version 1.3
-- @author Garsel Audio
-- @changelog Ventana con la piel Garsel (sello GARSEL AUDIO); se ve igual en cualquier PC sin instalar fuentes.
-- @about
--   # Alinear voces
--   Ajusta el timing interno de coros y dobles a una pista guía poniendo
--   stretch markers dentro de cada item, al estilo VocAlign.
--   Funciona con coros a otra altura: compara envolventes por bandas y
--   consonantes, no el tono.
--
--   ## Uso
--   1. Pulsa el botón: se abre una ventana con las pistas del proyecto.
--   2. Marca la guía (G) y las pistas a alinear (A) y pulsa Alinear.
--      Se alinean todos sus items; si hay selección de tiempo, solo los que la tocan.
--      La ventana recuerda la elección en cada proyecto.
--   3. Si algo no ha quedado bien, arrastra los stretch markers a mano.
--      Ctrl+Z deshace la alineación entera.
--
--   Los ajustes están al principio del script (AJUSTES).
--
--   ## Límites
--   - Items con playrate distinto de 1 se saltan.
--   - Al alinear se borran los stretch markers que ya tuviera el item.
--   - Solo audio; los items MIDI se ignoran.

-- AJUSTES ------------------------------------------------------------------
local AJUSTES = {
  fuerza  = 100,  -- % de corrección (100 = clavado a la guía)
  tol_ms  = 120,  -- desplazamiento máximo que busca
  sep_ms  = 80,   -- separación mínima entre marcadores en la rejilla
  rigidez = 30,   -- % (más alto = menos estirones bruscos)
  ppitch  = true, -- preservar tono al estirar
}
-----------------------------------------------------------------------------

local NOMBRE = "Garsel · Alinear voces"
local EXT = "GarselAlinearVoces"

---------------------------------------------------------------------------
-- NÚCLEO (no toca la API de REAPER; se puede probar fuera)
---------------------------------------------------------------------------
local Core = {}

Core.FS = 16000          -- frecuencia de análisis
Core.HOP = 160           -- 10 ms por frame

local function biquad(tipo, f0, q, fs)
  local w0 = 2 * math.pi * f0 / fs
  local cw, sw = math.cos(w0), math.sin(w0)
  local alpha = sw / (2 * q)
  local b0, b1, b2
  if tipo == "bp" then
    b0, b1, b2 = alpha, 0, -alpha
  else -- hp
    b0, b1, b2 = (1 + cw) / 2, -(1 + cw), (1 + cw) / 2
  end
  local a0 = 1 + alpha
  return { b0 / a0, b1 / a0, b2 / a0, (-2 * cw) / a0, (1 - alpha) / a0 }
end

-- Energía por bandas (dB) cada HOP muestras.
-- Bandas: grave (~250 Hz), medio (~1.2 kHz, formantes), agudo (>3 kHz, consonantes)
function Core.bandas(buf, n, fs, hop)
  local fl = { biquad("bp", 250, 0.7, fs), biquad("bp", 1200, 0.7, fs), biquad("hp", 3000, 0.707, fs) }
  local nf = math.floor(n / hop)
  local E = { {}, {}, {} }
  for k = 1, 3 do
    local c = fl[k]
    local b0, b1, b2, a1, a2 = c[1], c[2], c[3], c[4], c[5]
    local x1, x2, y1, y2 = 0, 0, 0, 0
    local e = E[k]
    local idx = 1
    for f = 1, nf do
      local acc = 0
      for _ = 1, hop do
        local x = buf[idx] or 0
        local y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, x, y1, y
        acc = acc + y * y
        idx = idx + 1
      end
      e[f] = acc / hop
    end
  end
  return E, nf
end

local function db(x) return 10 * math.log(x + 1e-12, 10) end

-- Convierte energías en vectores de características normalizados
function Core.features(E, nf)
  local F = {}
  local W = { 0.4, 1.0, 1.3 } -- el grave pesa poco: depende de la nota
  for k = 1, 3 do
    local e = E[k]
    local L, mx = {}, -1e9
    for i = 1, nf do L[i] = db(e[i]); if L[i] > mx then mx = L[i] end end
    local suelo = mx - 50
    local s, s2 = 0, 0
    for i = 1, nf do
      if L[i] < suelo then L[i] = suelo end
      s = s + L[i]; s2 = s2 + L[i] * L[i]
    end
    local m = s / math.max(nf, 1)
    local sd = math.sqrt(math.max(s2 / math.max(nf, 1) - m * m, 1e-6))
    local z, d = {}, {}
    for i = 1, nf do z[i] = (L[i] - m) / sd * W[k] end
    for i = 1, nf do
      local a = z[i - 1] or z[i]
      local b = z[i + 1] or z[i]
      d[i] = (b - a) * 0.8
    end
    F[#F + 1] = z
    F[#F + 1] = d
  end
  return F
end

-- Frames con voz y fuerza de ataque (para colocar marcadores)
function Core.voz_y_ataques(E, nf, gate_db)
  local tot, mx = {}, -1e9
  for i = 1, nf do
    tot[i] = db(E[1][i] + E[2][i] + E[3][i])
    if tot[i] > mx then mx = tot[i] end
  end
  local voz, ons = {}, {}
  for i = 1, nf do voz[i] = tot[i] > mx - gate_db end
  for i = 1, nf do
    local o = 0
    if i > 1 then
      for k = 1, 3 do
        local w = (k == 3) and 1.5 or 1
        local dd = db(E[k][i]) - db(E[k][i - 1])
        if dd > 0 then o = o + w * dd end
      end
    end
    ons[i] = o
  end
  return voz, ons
end

-- DTW con banda (Sakoe-Chiba). Devuelve desplazamiento por frame de objetivo
-- (en frames): cuánto hay que mover cada frame del coro para caer con la guía.
function Core.dtw(Ft, Fg, n, B, pen)
  local nfeat = #Ft
  local W = 2 * B + 1
  local INF = 1e30
  local D, P = {}, {}
  local function coste(i, j)
    local c = 0
    for k = 1, nfeat do
      local v = Ft[k][i] - Fg[k][j]
      c = c + (v < 0 and -v or v)
    end
    return c
  end
  for i = 1, n do
    local base = (i - 1) * W
    local prev = (i - 2) * W
    for d = -B, B do
      local j = i + d
      local cell = base + d + B + 1
      if j < 1 or j > n then
        D[cell] = INF; P[cell] = 0
      else
        local c = coste(i, j)
        if i == 1 then
          if d == 0 then D[cell] = c; P[cell] = 0
          elseif d > 0 then D[cell] = D[cell - 1] + c + pen; P[cell] = 3
          else D[cell] = INF; P[cell] = 0 end
        else
          local best, dir = D[prev + d + B + 1], 1           -- diagonal (i-1, j-1)
          if d + 1 <= B then                                  -- (i-1, j)
            local v = D[prev + d + 1 + B + 1] + pen
            if v < best then best, dir = v, 2 end
          end
          if d - 1 >= -B then                                 -- (i, j-1)
            local v = D[cell - 1] + pen
            if v < best then best, dir = v, 3 end
          end
          D[cell] = best + c; P[cell] = dir
        end
      end
    end
  end
  -- retroceso desde (n, n)
  local suma, cnt = {}, {}
  for i = 1, n do suma[i] = 0; cnt[i] = 0 end
  local i, d = n, 0
  while i >= 1 do
    suma[i] = suma[i] + d; cnt[i] = cnt[i] + 1
    local dir = P[(i - 1) * W + d + B + 1]
    if dir == 1 then i = i - 1
    elseif dir == 2 then i = i - 1; d = d + 1
    elseif dir == 3 then d = d - 1
    else break end
  end
  local off = {}
  for k = 1, n do off[k] = (cnt[k] > 0) and (suma[k] / cnt[k]) or 0 end
  return off
end

local function suavizar(off, n)
  local m = {}
  for i = 1, n do
    local w = {}
    for k = i - 2, i + 2 do w[#w + 1] = off[math.max(1, math.min(n, k))] end
    table.sort(w)
    m[i] = w[3]
  end
  local r = {}
  for i = 1, n do
    r[i] = (m[math.max(1, i - 1)] + m[i] + m[math.min(n, i + 1)]) / 3
  end
  return r
end

-- Calcula los marcadores {s = tiempo original, g = tiempo nuevo} en segundos
-- relativos al inicio del item.
-- opt: fuerza (0..1), tol_ms, sep_ms, rigidez (0..1), gate_db
function Core.alinear(bt, bg, n, opt)
  local fs, hop = Core.FS, Core.HOP
  local Et, nf = Core.bandas(bt, n, fs, hop)
  local Eg = Core.bandas(bg, n, fs, hop)
  if nf < 10 then return nil, "item demasiado corto" end
  local Ft, Fg = Core.features(Et, nf), Core.features(Eg, nf)
  local voz, ons = Core.voz_y_ataques(Et, nf, opt.gate_db or 40)
  local B = math.max(1, math.floor(opt.tol_ms / (1000 * hop / fs) + 0.5))
  local pen = 0.1 + 2.0 * opt.rigidez
  local off = suavizar(Core.dtw(Ft, Fg, nf, B, pen), nf)

  local fsec = hop / fs
  local sep = math.max(2, math.floor(opt.sep_ms / (1000 * fsec) + 0.5))

  -- candidatos con prioridad: 1 bordes de frase, 2 ataques, 3 rejilla
  local cand = {}
  local function voz_cerca(i)
    -- desplazamiento del frame con voz más cercano (para bordes)
    for r = 0, 5 do
      if i - r >= 1 and voz[i - r] then return off[i - r] end
      if i + r <= nf and voz[i + r] then return off[i + r] end
    end
    return off[i]
  end
  for i = 2, nf do
    if voz[i] and not voz[i - 1] then
      local f = math.max(1, i - 2)               -- 20 ms antes del ataque
      cand[#cand + 1] = { f = f, p = 1, o = voz_cerca(i) }
    elseif voz[i - 1] and not voz[i] then
      local f = math.min(nf, i + 2)
      cand[#cand + 1] = { f = f, p = 1, o = voz_cerca(i - 1) }
    end
  end
  for i = 2, nf - 1 do
    if voz[i] and ons[i] > 6 and ons[i] >= ons[i - 1] and ons[i] >= ons[i + 1] then
      cand[#cand + 1] = { f = i, p = 2, o = off[i] }
    end
  end
  for i = 1, nf, sep do
    if voz[i] then cand[#cand + 1] = { f = i, p = 3, o = off[i] } end
  end
  table.sort(cand, function(a, b) if a.p ~= b.p then return a.p < b.p end return a.f < b.f end)

  local elegidos = {}
  local margen = math.max(2, math.floor(sep / 2))
  for _, c in ipairs(cand) do
    local ok = c.f > 2 and c.f < nf - 2
    if ok then
      for _, e in ipairs(elegidos) do
        local lim = (c.p == 3) and sep or margen
        if math.abs(e.f - c.f) < lim then ok = false; break end
      end
    end
    if ok then elegidos[#elegidos + 1] = c end
  end
  table.sort(elegidos, function(a, b) return a.f < b.f end)

  local len = n / fs
  local M = { { s = 0, g = 0 } }
  for _, e in ipairs(elegidos) do
    local s = (e.f - 1) * fsec
    M[#M + 1] = { s = s, g = s + opt.fuerza * e.o * fsec }
  end
  M[#M + 1] = { s = len, g = len }

  -- límites de velocidad entre marcadores (0.5x .. 2x) y orden estricto
  local RMIN, RMAX = 0.5, 2.0
  for _ = 1, 3 do
    for k = 2, #M do
      local ds = M[k].s - M[k - 1].s
      local lo, hi = M[k - 1].g + ds * RMIN, M[k - 1].g + ds * RMAX
      if k == #M then break end
      if M[k].g < lo then M[k].g = lo elseif M[k].g > hi then M[k].g = hi end
    end
    for k = #M - 1, 1, -1 do
      local ds = M[k + 1].s - M[k].s
      local lo, hi = M[k + 1].g - ds * RMAX, M[k + 1].g - ds * RMIN
      if k == 1 then break end
      if M[k].g < lo then M[k].g = lo elseif M[k].g > hi then M[k].g = hi end
    end
  end

  local maxdesp = 0
  for _, m in ipairs(M) do maxdesp = math.max(maxdesp, math.abs(m.g - m.s)) end
  return M, nil, maxdesp
end

if not reaper then return Core end -- modo prueba fuera de REAPER

---------------------------------------------------------------------------
-- REAPER
---------------------------------------------------------------------------
local function leer_take(take, t0, dur, destino, offset_muestras)
  -- Suma el audio de la take (tiempo relativo al item) en destino[]
  local fs = Core.FS
  local acc = reaper.CreateTakeAudioAccessor(take)
  local total = math.floor(dur * fs)
  local bloque = 8192
  local arr = reaper.new_array(bloque)
  local hecho = 0
  while hecho < total do
    local nb = math.min(bloque, total - hecho)
    arr.clear()
    local ok = reaper.GetAudioAccessorSamples(acc, fs, 1, t0 + hecho / fs, nb, arr)
    if ok > 0 then
      local t = arr.table(1, nb)
      for i = 1, nb do
        local p = offset_muestras + hecho + i
        destino[p] = (destino[p] or 0) + t[i]
      end
    end
    hecho = hecho + nb
  end
  reaper.DestroyAudioAccessor(acc)
end

local function borrar_marcadores(take)
  local n = reaper.GetTakeNumStretchMarkers(take)
  if n > 0 then reaper.DeleteTakeStretchMarkers(take, 0, n) end
end

local function alinear_item(item, guia, opt)
  local take = reaper.GetActiveTake(item)
  if not take or reaper.TakeIsMIDI(take) then return "sin audio" end
  if reaper.GetMediaItem_Track(item) == guia then return "es la guía" end
  if math.abs(reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE") - 1) > 1e-6 then
    return "playrate distinto de 1"
  end
  local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
  local fs = Core.FS
  local n = math.floor(len * fs)

  borrar_marcadores(take)
  reaper.UpdateItemInProject(item)

  local bt = {}
  leer_take(take, 0, len, bt, 0)

  local bg, hay = {}, false
  for i = 0, reaper.CountTrackMediaItems(guia) - 1 do
    local gi = reaper.GetTrackMediaItem(guia, i)
    local gp = reaper.GetMediaItemInfo_Value(gi, "D_POSITION")
    local gl = reaper.GetMediaItemInfo_Value(gi, "D_LENGTH")
    local a, b = math.max(pos, gp), math.min(pos + len, gp + gl)
    local gt = reaper.GetActiveTake(gi)
    if b > a and gt and not reaper.TakeIsMIDI(gt) and reaper.GetMediaItemInfo_Value(gi, "B_MUTE") == 0 then
      leer_take(gt, a - gp, b - a, bg, math.floor((a - pos) * fs))
      hay = true
    end
  end
  if not hay then return "no hay guía debajo" end

  local M, err, maxd = Core.alinear(bt, bg, n, opt)
  if not M then return err end

  if opt.ppitch then reaper.SetMediaItemTakeInfo_Value(take, "B_PPITCH", 1) end

  -- 1) marcadores en su sitio original: REAPER calcula la posición en la fuente
  for _, m in ipairs(M) do reaper.SetTakeStretchMarker(take, -1, m.s) end
  local src = {}
  for k = 0, reaper.GetTakeNumStretchMarkers(take) - 1 do
    local _, p, sp = reaper.GetTakeStretchMarker(take, k)
    src[#src + 1] = { p = p, sp = sp }
  end
  -- 2) se borran y se ponen en su sitio nuevo con la misma posición en la fuente
  borrar_marcadores(take)
  for k, m in ipairs(M) do
    local s = src[k]
    if s then reaper.SetTakeStretchMarker(take, -1, m.g, s.sp) end
  end
  reaper.UpdateItemInProject(item)
  return nil, #M - 2, maxd
end

---------------------------------------------------------------------------
-- VENTANA: elegir guía y pistas (piel Garsel)
---------------------------------------------------------------------------
local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local UI = dofile(DIR .. "Garsel_UI.lua")

if reaper.set_action_options then reaper.set_action_options(1) end
local _, _, SEC, CMD = reaper.get_action_context()
reaper.SetToggleCommandState(SEC, CMD, 1)
reaper.RefreshToolbar2(SEC, CMD)

local guia_g = select(2, reaper.GetProjExtState(0, EXT, "guia"))
local marcadas = {}
for g in (select(2, reaper.GetProjExtState(0, EXT, "pistas"))):gmatch("[^,]+") do marcadas[g] = true end
local scroll, aviso = 0, nil

local function items_de(tr)
  local t0, t1 = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
  local hay_sel = t1 > t0
  local t = {}
  for i = 0, reaper.CountTrackMediaItems(tr) - 1 do
    local it = reaper.GetTrackMediaItem(tr, i)
    local p = reaper.GetMediaItemInfo_Value(it, "D_POSITION")
    local l = reaper.GetMediaItemInfo_Value(it, "D_LENGTH")
    if not hay_sel or (p < t1 and p + l > t0) then t[#t + 1] = it end
  end
  return t
end

local function alinear()
  local guia
  local pistas = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    if g == guia_g then guia = tr elseif marcadas[g] then pistas[#pistas + 1] = tr end
  end
  if not guia then aviso = "MARCA LA PISTA GUÍA (G)"; return false end
  if #pistas == 0 then aviso = "MARCA ALGUNA PISTA (A)"; return false end
  local lista = {}
  for g in pairs(marcadas) do lista[#lista + 1] = g end
  reaper.SetProjExtState(0, EXT, "guia", guia_g)
  reaper.SetProjExtState(0, EXT, "pistas", table.concat(lista, ","))

  local opt = {
    fuerza = AJUSTES.fuerza / 100, tol_ms = AJUSTES.tol_ms, sep_ms = AJUSTES.sep_ms,
    rigidez = AJUSTES.rigidez / 100, gate_db = 40, ppitch = AJUSTES.ppitch,
  }
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local ok, marcas, saltados = 0, 0, {}
  for _, tr in ipairs(pistas) do
    for _, it in ipairs(items_de(tr)) do
      local err, nm = alinear_item(it, guia, opt)
      if err then saltados[err] = (saltados[err] or 0) + 1
      else ok = ok + 1; marcas = marcas + nm end
    end
  end
  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Garsel: alinear voces", -1)
  local txt = ""
  for e, c in pairs(saltados) do txt = txt .. string.format("\n%d item(s) saltados: %s", c, e) end
  if txt ~= "" or ok == 0 then
    reaper.MB(string.format("Alineados %d items (%d marcadores).%s", ok, marcas, txt), NOMBRE, 0)
  end
  return true
end

local FILA = 24
local nt0 = reaper.CountTracks(0)
local W0 = 340
local H0 = 196 + math.max(3, math.min(nt0, 12)) * FILA
local mx, my = reaper.GetMousePosition()
UI.abrir(NOMBRE, W0, H0, mx - 40, my + 10)

local cerrar = false
local function bucle()
  UI.empezar()
  local W, H = UI.W, UI.H
  if UI.rueda ~= 0 then scroll = math.max(0, scroll - UI.rueda / 120) end

  UI.texto(W / 2, 14, "ALINEAR VOCES", 18, { color = "ambar", track = 2, alinear = "centro" })

  -- estado
  local nombre_guia
  local nt = reaper.CountTracks(0)
  local n_a = 0
  for i = 0, nt - 1 do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    if g == guia_g then nombre_guia = select(2, reaper.GetTrackName(tr)) elseif marcadas[g] then n_a = n_a + 1 end
  end
  local sub
  if aviso then sub = aviso
  elseif not nombre_guia then sub = "ELIGE GUÍA Y PISTAS"
  elseif n_a == 0 then sub = "MARCA ALGUNA PISTA"
  else sub = "GUÍA: " .. UI.mayus(nombre_guia) .. " · " .. n_a .. (n_a > 1 and " PISTAS" or " PISTA") end
  local t0, t1 = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
  if t1 > t0 and not aviso then sub = sub .. " · SOLO SELECCIÓN" end
  UI.texto(W / 2, 42, sub, 12, { color = aviso and "ambar" or "gris", track = 1, alinear = "centro", maxw = W - 40 })

  UI.texto(18, 64, "G", 12, { color = "gris", track = 1 })
  UI.texto(38, 64, "A", 12, { color = "gris", track = 1 })
  UI.texto(66, 64, "PISTA", 12, { color = "gris", track = 1 })

  -- lista
  local top, bottom = 84, H - 92
  local vis = math.floor((bottom - top) / FILA)
  scroll = math.min(scroll, math.max(0, nt - vis))
  local y = top
  for i = math.floor(scroll), math.min(nt - 1, math.floor(scroll) + vis - 1) do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    local es_guia = g == guia_g
    if es_guia then UI.rect(12, y, W - 24, FILA - 2, UI.C.fila_guia)
    elseif marcadas[g] then UI.rect(12, y, W - 24, FILA - 2, UI.C.fila_marca) end
    UI.radio(25, y + 11, es_guia)
    UI.casilla(38, y + 5, marcadas[g], es_guia)
    local c = reaper.GetTrackColor(tr)
    if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); UI.rect(58, y + 3, 4, 16, { r, gg, b }) end
    local _, nm = reaper.GetTrackName(tr)
    local x_nom = 68 + reaper.GetTrackDepth(tr) * 10
    UI.texto(x_nom, y + 1, nm, 14, { maxw = W - x_nom - 62 })
    UI.texto(W - 20, y + 4, #items_de(tr) .. " it.", 12, { color = "gris", alinear = "der" })
    if UI.clic and UI.dentro(12, y, 22, FILA) then
      guia_g = g; marcadas[g] = nil; aviso = nil
    elseif UI.clic and UI.dentro(34, y, W - 46, FILA) and not es_guia then
      marcadas[g] = (not marcadas[g]) or nil; aviso = nil
    end
    y = y + FILA
  end
  if nt > vis then
    local h = (bottom - top) * vis / nt
    local yb = top + (bottom - top - h) * scroll / math.max(1, nt - vis)
    UI.rect(W - 8, yb, 3, h, UI.C.gris, 0.6)
  end

  -- botones y sello
  local bw = (W - 32) * 2 / 3
  if UI.boton(14, H - 80, bw, 32, "ALINEAR", true) then
    if alinear() then cerrar = true end
  end
  if UI.boton(22 + bw, H - 80, W - 36 - bw, 32, "CERRAR", false) then cerrar = true end
  UI.sello(W / 2, H - 36)

  local ch = UI.terminar()
  if ch == 13 and alinear() then cerrar = true end
  if not cerrar and ch >= 0 and ch ~= 27 then reaper.defer(bucle) end
end

reaper.atexit(function()
  reaper.SetToggleCommandState(SEC, CMD, 0)
  reaper.RefreshToolbar2(SEC, CMD)
  gfx.quit()
end)

bucle()
