-- @description Garsel Align: alinear voces, guitarras y bajos (a una referencia y a tempo)
-- @version 1.6
-- @author Garsel Audio
-- @changelog Icono propio en la barra de herramientas (se copia solo a Data/toolbar_icons al ejecutar).
-- @about
--   # Alinear voces
--   Ajusta el timing interno de coros y dobles a una pista guía poniendo
--   stretch markers dentro de cada item, al estilo VocAlign.
--   Funciona con coros a otra altura: compara envolventes por bandas y
--   consonantes, no el tono.
--
--   ## Uso
--   1. Pulsa el botón: se abre una ventana.
--   2. Arriba, en "Pista de referencia", elige en el desplegable la pista guía.
--      Debajo marca las pistas a cuadrar con ella y pulsa Alinear.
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
do local d = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""; local ok, ins = pcall(dofile, d .. "Garsel_Iconos.lua"); if ok and type(ins) == "function" then pcall(ins, d) end end -- iconos de barra
local AJUSTES = {
  voz = {
    fuerza  = 100,  -- % de corrección (100 = clavado a la referencia)
    tol_ms  = 120,  -- desplazamiento máximo que busca
    sep_ms  = 80,   -- separación mínima entre marcadores en la rejilla
    rigidez = 30,   -- % (más alto = menos estirones bruscos)
    ppitch  = true, -- preservar tono al estirar
    pesos   = { 0.4, 1.0, 1.3 }, -- graves / medios / agudos (el grave pesa poco: depende de la nota)
  },
  guitarra = {
    fuerza  = 100,
    tol_ms  = 80,
    sep_ms  = 60,
    rigidez = 40,
    ppitch  = true,
    pesos   = { 1.0, 1.0, 1.2 }, -- en dobles de guitarra la nota es la misma: el grave también cuenta
    umbral_ms = 15, -- DETECTAR marca a partir de este descuadre
    min_ms    = 80, -- y que dure al menos esto
  },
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
function Core.features(E, nf, W)
  local F = {}
  W = W or { 0.4, 1.0, 1.3 }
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
-- límites de velocidad entre marcadores (0.5x .. 2x) y orden estricto; M[1] y M[#M] fijos
function Core.limitar(M)
  local RMIN, RMAX = 0.5, 2.0
  for _ = 1, 3 do
    for k = 2, #M - 1 do
      local ds = M[k].s - M[k - 1].s
      local lo, hi = M[k - 1].g + ds * RMIN, M[k - 1].g + ds * RMAX
      if M[k].g < lo then M[k].g = lo elseif M[k].g > hi then M[k].g = hi end
    end
    for k = #M - 1, 2, -1 do
      local ds = M[k + 1].s - M[k].s
      local lo, hi = M[k + 1].g - ds * RMAX, M[k + 1].g - ds * RMIN
      if M[k].g < lo then M[k].g = lo elseif M[k].g > hi then M[k].g = hi end
    end
  end
  return M
end

-- ataques (púa, nota) en señal limpia de guitarra o bajo (DI). Devuelve tiempos en segundos.
-- o.subida_db: subida mínima en 10 ms; o.gate_db: por debajo del pico - gate se ignora; o.sep_ms: separación mínima
function Core.ataques(buf, n, fs, o)
  local hop = math.floor(fs * 0.0025)       -- 2,5 ms
  local c = biquad("hp", 70, 0.707, fs)
  local b0, b1, b2, a1, a2 = c[1], c[2], c[3], c[4], c[5]
  local x1, x2, y1, y2 = 0, 0, 0, 0
  local E, nf, idx = {}, math.floor(n / hop), 1
  for f = 1, nf do
    local acc = 0
    for _ = 1, hop do
      local x = buf[idx] or 0
      local y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
      x2, x1, y2, y1 = x1, x, y1, y
      acc = acc + y * y
      idx = idx + 1
    end
    E[f] = acc / hop
  end
  -- nivel con ventana de 30 ms (para que los graves no hagan "ondas" en la envolvente)
  local L, suma, mx = {}, 0, -1e9
  local VW = 12
  for f = 1, nf do
    suma = suma + E[f]
    if f > VW then suma = suma - E[f - VW] end
    L[f] = db(math.max(suma, 0) / math.min(f, VW))
    if L[f] > mx then mx = L[f] end
  end
  -- subida en los últimos 20 ms
  local d = {}
  for f = 1, nf do
    local mn = L[f]
    for k = math.max(1, f - 8), f - 1 do if L[k] < mn then mn = L[k] end end
    d[f] = L[f] - mn
  end
  local sep = math.floor((o.sep_ms or 70) / 2.5)
  local t, ultimo = {}, -1e9
  for f = 2, nf - 1 do
    if d[f] >= (o.subida_db or 9) and L[f] > mx - (o.gate_db or 45) then
      local pico = true
      for k = math.max(1, f - 6), math.min(nf, f + 6) do
        if d[k] > d[f] or (d[k] == d[f] and k < f) then pico = false; break end
      end
      if pico and f - ultimo >= sep then
        -- momento exacto: primer frame corto (2,5 ms) que ya está cerca del nivel nuevo
        local umbral = L[f] - 6
        local k0 = f
        for k = math.max(1, f - VW - 4), f do
          if db(E[k]) >= umbral then k0 = k; break end
        end
        t[#t + 1] = (k0 - 1) * hop / fs
        ultimo = f
      end
    end
  end
  return t
end

-- análisis común: desplazamiento por frame (en frames) respecto a la referencia
function Core.analizar(bt, bg, n, opt)
  local fs, hop = Core.FS, Core.HOP
  local Et, nf = Core.bandas(bt, n, fs, hop)
  local Eg = Core.bandas(bg, n, fs, hop)
  if nf < 10 then return nil, "item demasiado corto" end
  local Ft, Fg = Core.features(Et, nf, opt.pesos), Core.features(Eg, nf, opt.pesos)
  local voz, ons = Core.voz_y_ataques(Et, nf, opt.gate_db or 40)
  local B = math.max(1, math.floor(opt.tol_ms / (1000 * hop / fs) + 0.5))
  local pen = 0.1 + 2.0 * opt.rigidez
  local off = suavizar(Core.dtw(Ft, Fg, nf, B, pen), nf)
  return { off = off, voz = voz, ons = ons, nf = nf, fsec = hop / fs }
end

-- tramos con señal donde el descuadre pasa de umbral_ms durante al menos min_ms
-- devuelve { {a = s, b = s, ms = descuadre medio (+ = va tarde)} }
function Core.descuadres(A, umbral_ms, min_ms)
  local t, i = {}, 1
  local nf, fsec = A.nf, A.fsec
  while i <= nf do
    local ms = -A.off[i] * fsec * 1000
    if A.voz[i] and math.abs(ms) >= umbral_ms then
      local j, suma, signo = i, 0, ms > 0
      while j <= nf and A.voz[j] do
        local m = -A.off[j] * fsec * 1000
        if math.abs(m) < umbral_ms * 0.6 or (m > 0) ~= signo then break end
        suma = suma + m; j = j + 1
      end
      if (j - i) * fsec * 1000 >= min_ms then
        local prev = t[#t]
        local tramo = { a = (i - 1) * fsec, b = (j - 1) * fsec, ms = suma / (j - i) }
        if prev and tramo.a - prev.b < 0.25 and (prev.ms > 0) == (tramo.ms > 0) then
          prev.b = tramo.b; prev.ms = (prev.ms + tramo.ms) / 2
        else t[#t + 1] = tramo end
      end
      i = math.max(j, i + 1)
    else i = i + 1 end
  end
  return t
end

function Core.alinear(bt, bg, n, opt)
  local A, err = Core.analizar(bt, bg, n, opt)
  if not A then return nil, err end
  local off, voz, ons, nf = A.off, A.voz, A.ons, A.nf
  local fs, hop = Core.FS, Core.HOP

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

  Core.limitar(M)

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

-- lee el audio del item y el de la referencia debajo (mismo tramo de tiempo)
local function leer_par(item, guia, limpiar)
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

  if limpiar then
    borrar_marcadores(take)
    reaper.UpdateItemInProject(item)
  end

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
  if not hay then return "no hay referencia debajo" end
  return nil, take, bt, bg, n
end

-- coloca stretch markers: primero en su sitio (REAPER calcula la posición en la fuente),
-- luego se borran y se ponen en el sitio nuevo con esa misma posición en la fuente
local function poner_marcadores(item, take, M, ppitch)
  if ppitch then reaper.SetMediaItemTakeInfo_Value(take, "B_PPITCH", 1) end
  for _, m in ipairs(M) do reaper.SetTakeStretchMarker(take, -1, m.s) end
  local src = {}
  for k = 0, reaper.GetTakeNumStretchMarkers(take) - 1 do
    local _, p, sp = reaper.GetTakeStretchMarker(take, k)
    src[#src + 1] = { p = p, sp = sp }
  end
  borrar_marcadores(take)
  for k, m in ipairs(M) do
    local sm = src[k]
    if sm then reaper.SetTakeStretchMarker(take, -1, m.g, sm.sp) end
  end
  reaper.UpdateItemInProject(item)
end

local function alinear_item(item, guia, opt)
  local err, take, bt, bg, n = leer_par(item, guia, true)
  if err then return err end
  local M, err2, maxd = Core.alinear(bt, bg, n, opt)
  if not M then return err2 end

  poner_marcadores(item, take, M, opt.ppitch)
  return nil, #M - 2, maxd
end

-- CUANTIZAR: lleva cada ataque de la referencia a la rejilla del proyecto (sigue los cambios de tempo)
local function ataques_item(item, take, len)
  local bt = {}
  leer_take(take, 0, len, bt, 0)
  return Core.ataques(bt, math.floor(len * Core.FS), Core.FS, { subida_db = 6, gate_db = 45, sep_ms = 70 })
end

local function a_rejilla(t, div)
  local qn = reaper.TimeMap2_timeToQN(0, t)
  return reaper.TimeMap2_QNToTime(0, math.floor(qn / div + 0.5) * div)
end

local function cuantizar_item(item, opt)
  local take = reaper.GetActiveTake(item)
  if not take or reaper.TakeIsMIDI(take) then return "sin audio" end
  if math.abs(reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE") - 1) > 1e-6 then return "playrate distinto de 1" end
  local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
  borrar_marcadores(take)
  reaper.UpdateItemInProject(item)
  local at = ataques_item(item, take, len)
  local div = 4 / opt.rejilla -- en negras: 1/8 = 0.5, 1/16 = 0.25, 1/32 = 0.125
  local M = { { s = 0, g = 0 } }
  for _, s in ipairs(at) do
    if s > 0.01 and s < len - 0.01 then
      local t = pos + s
      M[#M + 1] = { s = s, g = s + (a_rejilla(t, div) - t) * opt.fuerza_q }
    end
  end
  M[#M + 1] = { s = len, g = len }
  Core.limitar(M)
  poner_marcadores(item, take, M, opt.ppitch)
  return nil, #M - 2
end

-- DETECTAR (tempo): marca en ámbar los ataques que se van de la rejilla
local function detectar_tempo_item(item, opt)
  local take = reaper.GetActiveTake(item)
  if not take or reaper.TakeIsMIDI(take) then return "sin audio" end
  local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
  local at = ataques_item(item, take, len)
  local div = 4 / opt.rejilla
  local offs = reaper.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
  local ambar = reaper.ColorToNative(239, 159, 39) | 0x1000000
  local n = 0
  for _, s in ipairs(at) do
    local t = pos + s
    local ms = (t - a_rejilla(t, div)) * 1000
    if math.abs(ms) >= opt.umbral_ms then
      reaper.SetTakeMarker(take, -1, string.format("Garsel tempo %+d ms", math.floor(ms + (ms > 0 and 0.5 or -0.5))), offs + s, ambar)
      n = n + 1
    end
  end
  reaper.UpdateItemInProject(item)
  return nil, n
end

-- DETECTAR: marca con take markers rojos dónde se descuadra (no toca el audio)
local PREFIJO = "Garsel "
local function detectar_item(item, guia, opt)
  local err, take, bt, bg, n = leer_par(item, guia, false)
  if err then return err end
  local A, err2 = Core.analizar(bt, bg, n, opt)
  if not A then return err2 end
  for k = reaper.GetNumTakeMarkers(take) - 1, 0, -1 do
    local _, nm = reaper.GetTakeMarker(take, k)
    if nm:sub(1, #PREFIJO) == PREFIJO then reaper.DeleteTakeMarker(take, k) end
  end
  local offs = reaper.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
  local rojo = reaper.ColorToNative(216, 90, 48) | 0x1000000
  local tramos = Core.descuadres(A, opt.umbral_ms, opt.min_ms)
  for _, t in ipairs(tramos) do
    local nombre = string.format("%s%+d ms", PREFIJO, math.floor(t.ms + (t.ms > 0 and 0.5 or -0.5)))
    reaper.SetTakeMarker(take, -1, nombre, offs + t.a, rojo)
  end
  reaper.UpdateItemInProject(item)
  return nil, #tramos
end

---------------------------------------------------------------------------
-- VENTANA (piel Garsel: modo VOZ amarillo crema, modo GUITARRA verde crema)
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
local modo = select(2, reaper.GetProjExtState(0, EXT, "modo"))
if modo ~= "guitarra" then modo = "voz" end
UI.tema(modo)
local scroll, aviso, info = 0, nil, nil
-- cuantizar a tempo (solo modo guitarra)
local cuantizar = select(2, reaper.GetProjExtState(0, EXT, "cuantizar")) == "1"
local rejilla = tonumber((select(2, reaper.GetProjExtState(0, EXT, "rejilla")))) or 16
local fuerza_q = tonumber((select(2, reaper.GetProjExtState(0, EXT, "fuerza_q")))) or 100
local function guardar_cuant()
  reaper.SetProjExtState(0, EXT, "cuantizar", cuantizar and "1" or "0")
  reaper.SetProjExtState(0, EXT, "rejilla", tostring(rejilla))
  reaper.SetProjExtState(0, EXT, "fuerza_q", tostring(fuerza_q))
end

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

local function opciones()
  local A = AJUSTES[modo]
  local o = {}
  for k, v in pairs(A) do o[k] = v end
  o.fuerza, o.rigidez, o.gate_db = A.fuerza / 100, A.rigidez / 100, 40
  o.rejilla, o.fuerza_q = rejilla, fuerza_q / 100
  return o
end

-- recorre los items de las pistas marcadas con la función dada
local function ejecutar(fn, titulo)
  local guia
  local pistas = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    if g == guia_g then guia = tr elseif marcadas[g] then pistas[#pistas + 1] = tr end
  end
  if not guia then aviso = "ELIGE LA PISTA DE REFERENCIA"; return nil end
  if #pistas == 0 then aviso = "MARCA ALGUNA PISTA A CUADRAR"; return nil end
  local lista = {}
  for g in pairs(marcadas) do lista[#lista + 1] = g end
  reaper.SetProjExtState(0, EXT, "guia", guia_g)
  reaper.SetProjExtState(0, EXT, "pistas", table.concat(lista, ","))
  local opt = opciones()
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local ok, total, saltados = 0, 0, {}
  for _, tr in ipairs(pistas) do
    for _, it in ipairs(items_de(tr)) do
      local err, nm = fn(it, guia, opt)
      if err then saltados[err] = (saltados[err] or 0) + 1
      else ok = ok + 1; total = total + nm end
    end
  end
  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock(titulo, -1)
  local txt = ""
  for e, c in pairs(saltados) do txt = txt .. string.format("\n%d item(s) saltados: %s", c, e) end
  return ok, total, txt
end

-- items de la referencia (en la selección de tiempo si la hay)
local function items_guia()
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    if reaper.GetTrackGUID(tr) == guia_g then return items_de(tr) end
  end
  return {}
end

local function alinear()
  local cuant = modo == "guitarra" and cuantizar
  if cuant and guia_g ~= "" then
    -- 1) la referencia a la rejilla; 2) las demás se pegan a ella (dentro de ejecutar)
    local opt = opciones()
    reaper.Undo_BeginBlock() -- un solo Ctrl+Z para cuantizar + alinear
    reaper.PreventUIRefresh(1)
    for _, it in ipairs(items_guia()) do cuantizar_item(it, opt) end
    reaper.PreventUIRefresh(-1)
  end
  local ok, marcas, txt = ejecutar(alinear_item, "Garsel: alinear " .. (modo == "voz" and "voces" or "guitarra y bajo"))
  if cuant and guia_g ~= "" then
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Garsel: cuantizar y alinear guitarra/bajo", -1)
  end
  if not ok then return false end
  if txt ~= "" or ok == 0 then
    reaper.MB(string.format("Alineados %d items (%d marcadores).%s", ok, marcas, txt), NOMBRE, 0)
  end
  return true
end

local function borrar_marcas_garsel(item)
  local take = reaper.GetActiveTake(item)
  if not take then return end
  for k = reaper.GetNumTakeMarkers(take) - 1, 0, -1 do
    local _, nm = reaper.GetTakeMarker(take, k)
    if nm:sub(1, 7) == "Garsel " then reaper.DeleteTakeMarker(take, k) end
  end
end

local function detectar()
  local ok, n, txt = ejecutar(detectar_item, "Garsel: detectar descuadres")
  if not ok then return end
  local nt_ = 0
  local cuant = modo == "guitarra" and cuantizar
  if cuant then
    -- fuera de tempo: referencia y pistas marcadas (en ámbar)
    local opt = opciones()
    reaper.Undo_BeginBlock()
    for _, it in ipairs(items_guia()) do
      borrar_marcas_garsel(it)
      local e, k = detectar_tempo_item(it, opt); if not e then nt_ = nt_ + k end
    end
    for i = 0, reaper.CountTracks(0) - 1 do
      local tr = reaper.GetTrack(0, i)
      if marcadas[reaper.GetTrackGUID(tr)] and reaper.GetTrackGUID(tr) ~= guia_g then
        for _, it in ipairs(items_de(tr)) do
          local e, k = detectar_tempo_item(it, opt); if not e then nt_ = nt_ + k end
        end
      end
    end
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Garsel: detectar fuera de tempo", -1)
  end
  if txt ~= "" then reaper.MB(string.format("Revisados %d items.%s", ok, txt), NOMBRE, 0) end
  if n == 0 and nt_ == 0 then info = "TODO CUADRADO"
  elseif cuant then info = n .. " DESCUADRES (ROJO) · " .. nt_ .. " FUERA DE TEMPO (ÁMBAR)"
  else info = n .. (n == 1 and " DESCUADRE MARCADO EN ROJO" or " DESCUADRES MARCADOS EN ROJO") end
end

local FILA = 24
local nt0 = reaper.CountTracks(0)
local W0 = 340
local H0 = 352 + math.max(3, math.min(nt0 - 1, 12)) * FILA
local mx, my = reaper.GetMousePosition()
UI.abrir(NOMBRE, W0, H0, mx - 40, my + 10)

local cerrar = false
local desplegado = false
local scroll_d = 0

local function muestra_color(tr, x, y)
  local c = reaper.GetTrackColor(tr)
  if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); UI.rect(x, y, 4, 16, { r, gg, b }) end
end

local function triangulo(cx, cy, abajo)
  local S = UI.S
  UI.col(UI.C.borde)
  if abajo then gfx.triangle((cx - 5) * S, (cy - 3) * S, (cx + 5) * S, (cy - 3) * S, cx * S, (cy + 3) * S)
  else gfx.triangle((cx - 5) * S, (cy + 3) * S, (cx + 5) * S, (cy + 3) * S, cx * S, (cy - 3) * S) end
end

-- selector VOZ / GUITARRA
local function selector(x, y, w, h, clic)
  local mitad = w / 2
  for k, m in ipairs({ "voz", "guitarra" }) do
    local bx = x + (k - 1) * mitad
    local activo = modo == m
    local sobre = UI.dentro(bx, y, mitad, h)
    if activo then UI.rect(bx, y, mitad, h, UI.C.primario)
    else UI.rect(bx, y, mitad, h, sobre and UI.C.boton_sobre or UI.C.boton) end
    UI.rect(bx, y, mitad, h, UI.C.borde, 1, false)
    local icono = (m == "voz" and "micro" or "pala") .. (activo and "_crema" or "_tinta")
    local txt = m == "voz" and "VOZ" or "GUITARRA · BAJO"
    local tw = UI.ancho(txt, 14, 1)
    local x0 = bx + (mitad - tw - 26) / 2
    UI.imagen(icono, x0, y + (h - 22) / 2, 22, 22)
    UI.texto(x0 + 26, y + (h - 19) / 2, txt, 14, { track = 1, color = activo and UI.T.texto_primario or UI.T.texto })
    if clic and sobre and not activo then
      modo = m; UI.tema(modo); info = nil; aviso = nil
      reaper.SetProjExtState(0, EXT, "modo", modo)
    end
  end
end

local function bucle()
  UI.empezar()
  local W, H = UI.W, UI.H
  local clic = UI.clic
  local nt = reaper.CountTracks(0)
  local T = UI.T

  -- título con su icono
  local titulo = "GARSEL ALIGN"
  local tw = UI.ancho(titulo, 18, 2)
  local x0 = (W - tw - 30) / 2
  UI.imagen((modo == "voz" and "micro" or "pala") .. "_tinta", x0, 10, 26, 26)
  UI.texto(x0 + 30, 12, titulo, 18, { color = T.titulo, track = 2 })

  selector(14, 46, W - 28, 30, clic and not desplegado)

  -- estado
  local guia, n_a = nil, 0
  for i = 0, nt - 1 do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    if g == guia_g then guia = tr elseif marcadas[g] then n_a = n_a + 1 end
  end
  local sub
  if aviso then sub = aviso
  elseif info then sub = info
  elseif not guia then sub = "ELIGE LA PISTA DE REFERENCIA"
  elseif n_a == 0 then sub = "MARCA LAS PISTAS A CUADRAR"
  else sub = n_a .. (n_a > 1 and " PISTAS A CUADRAR" or " PISTA A CUADRAR") end
  local t0, t1 = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
  if t1 > t0 and not aviso and not info then sub = sub .. " · SOLO SELECCIÓN" end
  UI.texto(W / 2, 84, sub, 12, { color = (aviso or info) and T.titulo or T.suave, track = 1, alinear = "centro", maxw = W - 40 })

  -- recuadro: pista de referencia (desplegable)
  UI.texto(16, 106, "PISTA DE REFERENCIA", 12, { color = T.suave, track = 1 })
  local bx, by, bw, bh = 14, 124, W - 28, 30
  local sobre_caja = UI.dentro(bx, by, bw, bh)
  UI.rect(bx, by, bw, bh, sobre_caja and UI.C.boton_sobre or UI.C.boton)
  UI.rect(bx, by, bw, bh, UI.C.borde, 1, false)
  if guia then
    muestra_color(guia, bx + 8, by + 7)
    UI.texto(bx + 18, by + 4, select(2, reaper.GetTrackName(guia)), 14, { maxw = bw - 50 })
  else
    UI.texto(bx + 12, by + 4, "Elige una pista…", 14, { color = T.suave })
  end
  triangulo(bx + bw - 16, by + bh / 2, not desplegado)

  -- cuantizar a tempo (solo guitarra)
  local yl = 168
  if modo == "guitarra" then
    local yq = 166
    if UI.interruptor(14, yq, cuantizar) and not desplegado then cuantizar = not cuantizar; guardar_cuant(); info = nil end
    UI.texto(58, yq, "CUANTIZAR A TEMPO", 14, { track = 1 })
    local a = cuantizar and 1 or 0.35
    local gx, gy, gw, gh = 14, 196, 150, 26
    for k, r in ipairs({ 8, 16, 32 }) do
      local bx2 = gx + (k - 1) * gw / 3
      local act = rejilla == r
      if act then UI.rect(bx2, gy, gw / 3, gh, UI.C.primario, a)
      else UI.rect(bx2, gy, gw / 3, gh, UI.C.boton, a) end
      UI.rect(bx2, gy, gw / 3, gh, UI.C.borde, a, false)
      UI.texto(bx2 + gw / 6, gy + 4, "1/" .. r, 14, { alinear = "centro", color = act and T.texto_primario or T.texto, alpha = a })
      if cuantizar and UI.clic and not desplegado and UI.dentro(bx2, gy, gw / 3, gh) then rejilla = r; guardar_cuant() end
    end
    UI.texto(180, gy + 6, "FUERZA", 12, { color = T.suave, track = 1, alpha = a })
    local sx, sw2 = 226, W - 226 - 58
    local v = fuerza_q / 100
    if cuantizar and not desplegado then
      local nv = UI.deslizador("fq", sx, gy + 4, sw2, v, a)
      if math.floor(nv * 100 + 0.5) ~= fuerza_q then fuerza_q = math.floor(nv * 100 + 0.5); guardar_cuant() end
    else UI.deslizador("fq_off", sx, gy + 4, sw2, v, a) end
    UI.texto(W - 16, gy + 4, fuerza_q .. "%", 14, { alinear = "der", alpha = a })
    yl = 236
  end

  -- pistas a cuadrar (todas menos la referencia)
  UI.texto(16, yl, "PISTAS A CUADRAR", 12, { color = T.suave, track = 1 })
  local top, bottom = yl + 20, H - 92
  local lista = {}
  for i = 0, nt - 1 do
    local tr = reaper.GetTrack(0, i)
    if reaper.GetTrackGUID(tr) ~= guia_g then lista[#lista + 1] = tr end
  end
  local vis = math.floor((bottom - top) / FILA)
  if not desplegado and UI.rueda ~= 0 then scroll = math.max(0, scroll - UI.rueda / 120) end
  scroll = math.min(scroll, math.max(0, #lista - vis))
  local y = top
  for k = math.floor(scroll) + 1, math.min(#lista, math.floor(scroll) + vis) do
    local tr = lista[k]
    local g = reaper.GetTrackGUID(tr)
    if marcadas[g] then UI.rect(12, y, W - 24, FILA - 2, UI.C.fila_marca) end
    UI.casilla(20, y + 5, marcadas[g])
    muestra_color(tr, 42, y + 3)
    local _, nm = reaper.GetTrackName(tr)
    local x_nom = 52 + reaper.GetTrackDepth(tr) * 10
    UI.texto(x_nom, y + 1, nm, 14, { maxw = W - x_nom - 62 })
    UI.texto(W - 20, y + 4, #items_de(tr) .. " it.", 12, { color = T.suave, alinear = "der" })
    if clic and not desplegado and UI.dentro(12, y, W - 24, FILA) then
      marcadas[g] = (not marcadas[g]) or nil; aviso = nil; info = nil
    end
    y = y + FILA
  end
  if #lista > vis then
    local h = (bottom - top) * vis / #lista
    local yb = top + (bottom - top - h) * scroll / math.max(1, #lista - vis)
    UI.rect(W - 8, yb, 3, h, UI.C.barra, 0.6)
  end

  -- botones y sello
  local activo = not desplegado
  if modo == "voz" then
    local b1 = (W - 36) * 2 / 3
    if UI.boton(14, H - 80, b1, 32, "ALINEAR", true) and activo and clic then
      if alinear() then cerrar = true end
    end
    if UI.boton(22 + b1, H - 80, W - 36 - b1, 32, "CERRAR", false) and activo and clic then cerrar = true end
  else
    local b = (W - 44) / 3
    if UI.boton(14, H - 80, b, 32, "DETECTAR", false) and activo and clic then aviso = nil; detectar() end
    if UI.boton(22 + b, H - 80, b, 32, "ALINEAR", true) and activo and clic then
      if alinear() then cerrar = true end
    end
    if UI.boton(30 + 2 * b, H - 80, b, 32, "CERRAR", false) and activo and clic then cerrar = true end
  end
  UI.sello(W / 2, H - 36)

  -- lista desplegable de la referencia (encima de todo)
  if desplegado then
    local dy = by + bh
    local max_f = math.max(3, math.floor((H - dy - 20) / FILA))
    local nf = math.min(nt, max_f)
    if UI.rueda ~= 0 then scroll_d = math.max(0, math.min(nt - nf, scroll_d - UI.rueda / 120)) end
    UI.rect(bx, dy, bw, nf * FILA + 4, UI.C.lista)
    UI.rect(bx, dy, bw, nf * FILA + 4, UI.C.borde, 1, false)
    local yy = dy + 2
    for i = math.floor(scroll_d), math.floor(scroll_d) + nf - 1 do
      local tr = reaper.GetTrack(0, i)
      if not tr then break end
      local g = reaper.GetTrackGUID(tr)
      local sobre = UI.dentro(bx, yy, bw, FILA)
      if g == guia_g then UI.rect(bx + 1, yy, bw - 2, FILA, UI.C.fila_guia)
      elseif sobre then UI.rect(bx + 1, yy, bw - 2, FILA, UI.C.boton_sobre) end
      muestra_color(tr, bx + 8, yy + 4)
      UI.texto(bx + 18 + reaper.GetTrackDepth(tr) * 10, yy + 2, select(2, reaper.GetTrackName(tr)), 14, { maxw = bw - 40 })
      if clic and sobre then
        guia_g = g; marcadas[g] = nil; aviso = nil; info = nil; desplegado = false; clic = false
      end
      yy = yy + FILA
    end
    if clic and not sobre_caja then desplegado = false; clic = false end
  end
  if clic and sobre_caja then desplegado = not desplegado end

  local ch = UI.terminar()
  if ch == 13 and not desplegado and alinear() then cerrar = true end
  if ch == 27 and desplegado then desplegado = false; ch = 0 end
  if not cerrar and ch >= 0 and ch ~= 27 then reaper.defer(bucle) end
end

reaper.atexit(function()
  reaper.SetToggleCommandState(SEC, CMD, 0)
  reaper.RefreshToolbar2(SEC, CMD)
  gfx.quit()
end)

bucle()
