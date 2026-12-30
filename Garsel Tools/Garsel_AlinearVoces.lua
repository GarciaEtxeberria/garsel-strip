-- @description Garsel Autoalign: alinear voces, guitarras y bajos (a una referencia y a tempo)
-- @version 3.2
-- @author Garsel Audio
-- @changelog Avisa en una franja naranja cuando hay una versión nueva de Garsel Tools. Perillas FUERZA, RANGO y SUAVIDAD más grandes. Tamaño de ventana 100 / 125 / 150 % (abajo).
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
    sep_ms  = 160,  -- separación mínima entre marcadores en la rejilla (menos marcas = menos saltos)
    rigidez = 50,   -- % (más alto = menos estirones bruscos)
    ppitch  = true, -- preservar tono al estirar
    vocales = false, -- no poner marcas de rejilla dentro de una vocal sostenida (solo en ataques y bordes)
    modo_estirado = 2, -- REAPER: 2 = tonal (mejor para notas largas); 0 = el del proyecto
    fundido = 0.020, -- fundido de cada marca en segundos (REAPER trae 0,0025: con vocales largas se oye clic)
    pesos   = { 0.4, 1.0, 1.3 }, -- graves / medios / agudos (el grave pesa poco: depende de la nota)
    umbral_ms = 20, -- DETECTAR marca a partir de este descuadre
    min_ms    = 100, -- y que dure al menos esto
  },
  guitarra = {
    fuerza  = 100,
    tol_ms  = 80,
    sep_ms  = 90,
    rigidez = 50,
    ppitch  = true,
    vocales = true,
    modo_estirado = 0,
    fundido = 0.0025,
    pesos   = { 1.0, 1.0, 1.2 }, -- en dobles de guitarra la nota es la misma: el grave también cuenta
    umbral_ms = 15, -- DETECTAR marca a partir de este descuadre
    min_ms    = 80, -- y que dure al menos esto
  },
}
-----------------------------------------------------------------------------

local NOMBRE = "Garsel · Autoalign"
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
  local RMIN, RMAX = 0.8, 1.25 -- estirado suave: como mucho ±20-25 % (los saltos grandes se oyen como cortes)
  -- un tramo largo (nota sostenida o silencio, >= 0,25 s) se estira de forma uniforme: ahí se permite 0,5x-2x
  local function lim(a, b) if b.s - a.s >= 0.25 then return 0.5, 2.0 end return RMIN, RMAX end
  for _ = 1, 3 do
    for k = 2, #M - 1 do
      local ds = M[k].s - M[k - 1].s
      local rmin, rmax = lim(M[k - 1], M[k])
      local lo, hi = M[k - 1].g + ds * rmin, M[k - 1].g + ds * rmax
      if M[k].g < lo then M[k].g = lo elseif M[k].g > hi then M[k].g = hi end
    end
    for k = #M - 1, 2, -1 do
      local ds = M[k + 1].s - M[k].s
      local rmin, rmax = lim(M[k], M[k + 1])
      local lo, hi = M[k + 1].g - ds * rmax, M[k + 1].g - ds * rmin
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
  local voz_g = Core.voz_y_ataques(Eg, nf, opt.gate_db or 40)
  return { off = off, voz = voz, voz_g = voz_g, ons = ons, nf = nf, fsec = hop / fs }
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
  -- final de cada frase de la referencia (para que las notas largas acaben a la vez)
  local fines_g, ini = {}, nil
  local vg = A.voz_g
  for i = 1, nf do
    if vg[i] and not ini then ini = i end
    if ini and (not vg[i] or i == nf) then fines_g[#fines_g + 1] = { a = ini, b = vg[i] and i or i - 1 }; ini = nil end
  end
  -- e = último frame con voz de una frase del item; devuelve cuánto hay que moverlo (frames) para acabar con la referencia
  local function fin_ref(e)
    local a = e
    while a > 1 and voz[a - 1] do a = a - 1 end
    if (e - a) * fsec < 0.25 then return nil end  -- solo notas/frases de más de 0,25 s
    local mejor, solape = nil, 0
    for _, fr in ipairs(fines_g) do
      local sl = math.min(e, fr.b) - math.max(a, fr.a)
      if sl > solape then mejor, solape = fr, sl end
    end
    if not mejor then return nil end
    local d = mejor.b - e
    if math.abs(d) * fsec > 0.6 then return nil end  -- más de 0,6 s: no es la misma nota
    return d
  end
  for i = 2, nf do
    if voz[i] and not voz[i - 1] then
      local f = math.max(1, i - 2)               -- 20 ms antes del ataque
      cand[#cand + 1] = { f = f, p = 1, o = voz_cerca(i) }
    elseif voz[i - 1] and not voz[i] then
      local f = math.min(nf, i + 2)
      cand[#cand + 1] = { f = f, p = 1, o = (opt.finales ~= false and fin_ref(i - 1)) or voz_cerca(i - 1) }
    end
  end
  for i = 2, nf - 1 do
    if voz[i] and ons[i] > 6 and ons[i] >= ons[i - 1] and ons[i] >= ons[i + 1] then
      cand[#cand + 1] = { f = i, p = 2, o = off[i] }
    end
  end
  for i = 1, nf, sep do
    -- en una vocal sostenida (sin cambios de timbre) no se pone marca: ahí el estirado se oye como clic
    if voz[i] and (opt.vocales ~= false or (ons[i] or 0) > 3) then cand[#cand + 1] = { f = i, p = 3, o = off[i] } end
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
local function poner_marcadores(item, take, M, ppitch, opt)
  if ppitch then reaper.SetMediaItemTakeInfo_Value(take, "B_PPITCH", 1) end
  if opt and opt.modo_estirado and opt.modo_estirado > 0 then
    local f = reaper.GetMediaItemTakeInfo_Value(take, "I_STRETCHFLAGS")
    reaper.SetMediaItemTakeInfo_Value(take, "I_STRETCHFLAGS", (math.floor(f) & ~7) | opt.modo_estirado)
  end
  if opt and opt.fundido then reaper.SetMediaItemTakeInfo_Value(take, "F_STRETCHFADESIZE", opt.fundido) end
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

  poner_marcadores(item, take, M, opt.ppitch, opt)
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
  poner_marcadores(item, take, M, opt.ppitch, opt)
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
  local tramos = Core.descuadres(A, opt.umbral_ms or 15, opt.min_ms or 80)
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

-- ajustes de la ventana (se guardan en el proyecto, uno por modo)
local AJ = {}
local function leer_aj(m)
  local function n(k, def) return tonumber((select(2, reaper.GetProjExtState(0, EXT, k .. "_" .. m)))) or def end
  AJ[m] = { fuerza = n("fuerza", AJUSTES[m].fuerza), rango = n("rango", AJUSTES[m].tol_ms), suav = n("suav", 0.5),
            finales = select(2, reaper.GetProjExtState(0, EXT, "finales_" .. m)) ~= "0" }
end
leer_aj("voz"); leer_aj("guitarra")
local function guardar_aj()
  local a = AJ[modo]
  reaper.SetProjExtState(0, EXT, "fuerza_" .. modo, tostring(a.fuerza))
  reaper.SetProjExtState(0, EXT, "rango_" .. modo, tostring(a.rango))
  reaper.SetProjExtState(0, EXT, "suav_" .. modo, tostring(a.suav))
  reaper.SetProjExtState(0, EXT, "finales_" .. modo, a.finales and "1" or "0")
end

local function opciones()
  local A, a = AJUSTES[modo], AJ[modo]
  local o = {}
  for k, v in pairs(A) do o[k] = v end
  local d = a.suav - 0.5                                   -- MEDIA (0,5) = lo de siempre
  o.fuerza = a.fuerza / 100
  o.tol_ms = a.rango
  o.sep_ms = A.sep_ms * 2 ^ (d * 2)                         -- CLAVADO: el doble de marcas · NATURAL: la mitad
  o.rigidez = math.max(0.1, math.min(0.9, A.rigidez / 100 + d * 0.8))
  o.finales = a.finales
  o.gate_db = 40
  o.rejilla, o.fuerza_q = rejilla, a.fuerza / 100           -- en guitarra la FUERZA vale también para cuantizar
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
  if #pistas == 0 then aviso = "MARCA ALGUNA PISTA A ALINEAR"; return nil end
  local lista = {}
  for g in pairs(marcadas) do lista[#lista + 1] = g end
  reaper.SetProjExtState(0, EXT, "guia", guia_g)
  reaper.SetProjExtState(0, EXT, "pistas", table.concat(lista, ","))
  local opt = opciones()
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local ok, total, saltados = 0, 0, {}
  local SIN_REF = "no hay referencia debajo"
  local huecos, sin_ref_pistas, n_sin_ref = {}, {}, 0
  for _, tr in ipairs(pistas) do
    for _, it in ipairs(items_de(tr)) do
      local err, nm = fn(it, guia, opt)
      if err == SIN_REF then
        local p = reaper.GetMediaItemInfo_Value(it, "D_POSITION")
        huecos[#huecos + 1] = { a = p, b = p + reaper.GetMediaItemInfo_Value(it, "D_LENGTH") }
        sin_ref_pistas[select(2, reaper.GetTrackName(tr))] = true
        n_sin_ref = n_sin_ref + 1
      elseif err then saltados[err] = (saltados[err] or 0) + 1
      else ok = ok + 1; total = total + nm end
    end
  end
  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock(titulo, -1)
  local txt = ""
  if n_sin_ref > 0 then
    -- tramos sin referencia, juntando los que se tocan (o casi)
    table.sort(huecos, function(x, y) return x.a < y.a end)
    local tramos = {}
    for _, h in ipairs(huecos) do
      local u = tramos[#tramos]
      if u and h.a <= u.b + 1 then u.b = math.max(u.b, h.b) else tramos[#tramos + 1] = { a = h.a, b = h.b } end
    end
    local function mmss(t) t = math.floor(t + 0.5); return string.format("%d:%02d", t // 60, t % 60) end
    local partes = {}
    for _, t in ipairs(tramos) do partes[#partes + 1] = mmss(t.a) .. " y " .. mmss(t.b) end
    local nombres = {}
    for nm in pairs(sin_ref_pistas) do nombres[#nombres + 1] = nm end
    table.sort(nombres)
    local _, ng = reaper.GetTrackName(guia)
    local quien = #nombres > 1 and (table.concat(nombres, ", ", 1, #nombres - 1) .. " y " .. nombres[#nombres]) or nombres[1]
    txt = txt .. string.format("\n\nLa pista de referencia %s no tiene audio entre %s.\nPor eso no se han tocado %d %s de %s.\nElige como referencia la pista que suena en esa parte y vuelve a pulsar.",
      ng, table.concat(partes, ", entre "), n_sin_ref, n_sin_ref == 1 and "item" or "items", quien)
  end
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

-- QUITAR: deja las pistas marcadas como estaban (borra marcadores de estirado y marcas Garsel)
local function quitar()
  local pistas = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    if marcadas[g] and g ~= guia_g then pistas[#pistas + 1] = tr end
    -- en guitarra con CUANTIZAR la referencia también se estiró
    if g == guia_g and modo == "guitarra" and cuantizar then pistas[#pistas + 1] = tr end
  end
  if #pistas == 0 then aviso = "MARCA ALGUNA PISTA A ALINEAR"; return end
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local n = 0
  for _, tr in ipairs(pistas) do
    for _, it in ipairs(items_de(tr)) do
      local take = reaper.GetActiveTake(it)
      if take then
        local k = reaper.GetTakeNumStretchMarkers(take)
        if k > 0 then reaper.DeleteTakeStretchMarkers(take, 0, k); n = n + 1 end
        borrar_marcas_garsel(it)
      end
    end
  end
  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Garsel: quitar alineado", -1)
  info = n > 0 and (n .. (n == 1 and " ITEM VUELVE A COMO ESTABA" or " ITEMS VUELVEN A COMO ESTABAN")) or "NO HABÍA NADA ALINEADO"
end

---------------------------------------------------------------------------
-- piel (aluminio, pintura negra, perillas plateadas y botones con luz)
---------------------------------------------------------------------------
local P = dofile(DIR .. "Garsel_Autoalign_piel.lua")
local IMG_VOZ, IMG_GUIT, IMG_PP, IMG_PIEZAS = 903, 904, 906, 905
local FILA = 26
local S = 1
local BLANCO, GRIS, FONDO_L, BORDE = { 240, 240, 238 }, { 130, 130, 132 }, { 18, 18, 20 }, { 90, 90, 96 }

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

local mx, my = reaper.GetMousePosition()
UI.abrir(NOMBRE, P.W, P.H, mx - 40, my + 10)
S = UI.S
local function cargar_imagenes() return gfx.loadimg(IMG_VOZ, DIR .. "autoalign_fondo_voz.jpg") >= 0 and gfx.loadimg(IMG_GUIT, DIR .. "autoalign_fondo_guitarra.jpg") >= 0
  and gfx.loadimg(IMG_PIEZAS, DIR .. "autoalign_piezas.png") >= 0 and gfx.loadimg(IMG_PP, DIR .. "autogain_perilla_p.png") >= 0 end
UI.recargar = cargar_imagenes
local ok_img = cargar_imagenes()
if not ok_img then reaper.MB("Faltan las imágenes de Garsel Autoalign. Reinstala Garsel Tools con ReaPack.", NOMBRE, 0) end

local cerrar = false
local desplegado = false -- desplegable de la referencia
local desp2 = false      -- desplegable de las pistas a alinear
local scroll_d, scroll_d2 = 0, 0
local marcadas_antes = nil   -- pistas marcadas al abrir el desplegable (CANCELAR vuelve a ellas)

local function muestra_color(tr, x, y, h)
  local c = reaper.GetTrackColor(tr)
  if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); rect(x, y, 4, h or 16, { r, gg, b }) end
end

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
  if not a or UI.pulsado or desplegado or desp2 then ayuda_id = nil; return end
  if a.id ~= ayuda_id or math.abs(UI.mx - ayuda_mx) > 3 or math.abs(UI.my - ayuda_my) > 3 then
    ayuda_id, ayuda_t0, ayuda_mx, ayuda_my = a.id, reaper.time_precise(), UI.mx, UI.my; return
  end
  if reaper.time_precise() - ayuda_t0 < 0.6 then return end
  local lineas = partir(a.txt, 210)
  local w = 0
  for _, l in ipairs(lineas) do w = math.max(w, ancho(l, "nota12")) end
  w = w + 20; local h = #lineas * 16 + 12
  local x = math.max(8, math.min(UI.mx + 14, P.W - w - 8)); local y = UI.my + 18
  if y + h > P.H - 8 then y = UI.my - h - 10 end
  rect(x + 3, y + 4, w, h, { 0, 0, 0 }, 0.35)
  rect(x, y, w, h, { 255, 226, 120 })
  rect(x, y, w, h, { 170, 128, 40 }, 1, false)
  for i, l in ipairs(lineas) do texto(x + 10, y + 6 + (i - 0.5) * 16, l, "nota12") end
end

-- perillas pequeñas (misma tira que el Autogain): arrastrar arriba/abajo (Ctrl = fino), rueda
local function perilla(cx, cy, v)
  local w, n = P.tira_p[1], P.tira_p[2]
  local f = math.floor(math.max(0, math.min(1, v)) * (n - 1) + 0.5)
  gfx.a = 1
  gfx.blit(IMG_PP, 1, 0, 0, f * w, w, w, (cx - w / P.K / 2) * S, (cy - w / P.K / 2) * S, w / P.K * S, w / P.K * S)
end
local arrastre, arr_y0, arr_v0 = nil, 0, 0
local function control_perilla(id, cx, cy, r, v, paso, activo)
  local dentro = UI.dentro(cx - r - 6, cy - r - 6, 2 * r + 12, 2 * r + 12)
  if UI.clic and dentro and activo then arrastre, arr_y0, arr_v0 = id, UI.my, v end
  if not UI.pulsado and arrastre == id then arrastre = nil end
  if arrastre == id then v = arr_v0 + (arr_y0 - UI.my) / (UI.ctrl and 600 or 160) end
  if dentro and UI.rueda ~= 0 and activo then v = v + (UI.rueda > 0 and 1 or -1) * paso end
  return math.max(0, math.min(1, v))
end
local function txt_suav(v)
  if v < 0.2 then return "CLAVADO" elseif v < 0.4 then return "FIRME" elseif v < 0.6 then return "MEDIA"
  elseif v < 0.8 then return "SUAVE" else return "NATURAL" end
end

-- selección de pistas de REAPER: si cambia mientras la ventana está abierta, se usa
-- (desplegable de la referencia abierto -> esa pista es la referencia; si no -> esas pistas son las de alinear)
local function seleccion()
  local t = {}
  for i = 0, reaper.CountSelectedTracks(0) - 1 do t[#t + 1] = reaper.GetTrackGUID(reaper.GetSelectedTrack(0, i)) end
  return table.concat(t, ","), t
end
local ultima_sel = seleccion()
local function seguir_seleccion()
  local firma, sel = seleccion()
  if firma == ultima_sel then return end
  ultima_sel = firma
  if #sel == 0 then return end
  if desplegado then
    guia_g = sel[1]; marcadas[guia_g] = nil; desplegado = false; aviso = nil; info = nil
  else
    local nuevas, n = {}, 0
    for _, g in ipairs(sel) do if g ~= guia_g then nuevas[g] = true; n = n + 1 end end
    if n > 0 then marcadas = nuevas; aviso = nil; info = nil end
  end
end

local function campo(c, txt, estilo, abierto)
  local x, y, w, h = c[1], c[2], c[3], c[4]
  if UI.dentro(x, y, w, h) or abierto then rect(x + 1, y + 1, w - 2, h - 2, { 255, 255, 255 }, 0.05) end
  texto(x + 12, y + h / 2, txt, estilo, nil, w - 50)
end

-- tamaño de la ventana: 100 / 125 / 150 % (abajo, a la derecha del tornillo)
local function selector_zoom(clic)
  local yz = P.H - 23
  for k, z in ipairs({ 1, 1.25, 1.5 }) do
    local cx = P.W / 2 + 4 + k * 40
    local lbl = math.floor(z * 100 + 0.5) .. "%"
    texto(cx, yz, lbl, UI.zoom == z and "z_on" or "z_off", "centro")
    if UI.zoom == z then rect(cx - 12, yz + 7, 24, 1, { 8, 8, 10 }, 0.8) end
    if clic and UI.dentro(cx - 18, yz - 9, 36, 18) then UI.poner_zoom(z) end
  end
  zona("zoom", P.W / 2 + 24, yz - 9, 124, 18, "Tamaño de la ventana: 100, 125 o 150 %. Se recuerda para la próxima vez.")
end

local function bucle()
  UI.empezar()
  S = UI.S
  local W, H = P.W, P.H
  local clic = UI.clic
  local nt = reaper.CountTracks(0)
  ayuda_actual = nil
  seguir_seleccion()
  gfx.a = 1
  gfx.blit(modo == "voz" and IMG_VOZ or IMG_GUIT, 1, 0, 0, 0, W * P.K, H * P.K, 0, 0, W * S, H * S)
  local abierto = desplegado or desp2
  local libre = not abierto

  -- VOZ / GUITARRA · BAJO
  for _, m in ipairs({ "voz", "guitarra" }) do
    local r = P["modo_" .. m]
    pieza(m .. (modo == m and "_on" or "_off"), r[1], r[2])
    if clic and libre and UI.dentro(r[1] - 30, r[2] - 22, r[3] + 60, r[4] + 22) and modo ~= m then
      modo = m; UI.tema(modo); info = nil; aviso = nil; scroll = 0
      reaper.SetProjExtState(0, EXT, "modo", modo)
    end
  end
  zona("voz", P.modo_voz[1] - 30, P.modo_voz[2] - 22, P.modo_voz[3] + 60, P.modo_voz[4] + 22, "VOZ: para dobles y coros. Busca las sílabas y estira con cuidado las vocales largas.")
  zona("guit", P.modo_guitarra[1] - 30, P.modo_guitarra[2] - 22, P.modo_guitarra[3] + 60, P.modo_guitarra[4] + 22, "GUITARRA · BAJO: para dobles de guitarra y bajo. Se fija en los golpes de púa y permite cuantizar a tempo.")
  local AJm = AJ[modo]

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
  elseif desplegado then sub = "ELÍGELA AQUÍ O PINCHA LA PISTA EN REAPER"
  elseif not guia then sub = "ELIGE LA PISTA DE REFERENCIA"
  elseif n_a == 0 then sub = "MÁRCALAS O SELECCIÓNALAS EN REAPER (CTRL+CLIC)"
  else sub = n_a .. (n_a > 1 and " PISTAS A ALINEAR" or " PISTA A ALINEAR") end
  local t0, t1 = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
  if t1 > t0 and not aviso and not info then sub = sub .. " · SOLO SELECCIÓN" end
  texto(W / 2, P.estado_y, sub, (aviso or info) and "ambar12" or "gris12", "centro", W - 60)

  -- pista de referencia
  local CR = P.campo_ref
  local sobre_ref = UI.dentro(CR[1], CR[2], CR[3], CR[4])
  if guia then
    muestra_color(guia, CR[1] + 8, CR[2] + 5)
    campo({ CR[1] + 8, CR[2], CR[3] - 8, CR[4] }, select(2, reaper.GetTrackName(guia)), "blanco15", desplegado)
  else campo(CR, "Elige una pista…", "gris15", desplegado) end
  zona("ref", CR[1], CR[2] - 18, CR[3], CR[4] + 18, "PISTA DE REFERENCIA: la que está bien. Las demás se pegan a ella. Ábrela y pincha la pista aquí o en REAPER.")

  -- pistas a alinear (solo las marcadas; todas se ven en su desplegable)
  local F = P["filas_" .. modo]
  local fx, fy, fw, fh, vis = F[1], F[2], F[3], F[4], F[5]
  local lista, todas = {}, {}
  for i = 0, nt - 1 do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    if g ~= guia_g then
      todas[#todas + 1] = tr
      if marcadas[g] then lista[#lista + 1] = tr end
    end
  end
  if libre and UI.rueda ~= 0 and UI.dentro(fx, fy, fw, fh * vis) then scroll = math.max(0, scroll - UI.rueda / 120) end
  scroll = math.min(scroll, math.max(0, #lista - vis))
  if #lista == 0 then
    texto(W / 2, fy + fh * vis / 2 - 9, "AÚN NO HAY PISTAS", "gris12", "centro")
    texto(W / 2, fy + fh * vis / 2 + 9, "ELÍGELAS EN EL DESPLEGABLE O EN REAPER", "gris12", "centro")
  end
  local y = fy
  for k = math.floor(scroll) + 1, math.min(#lista, math.floor(scroll) + vis) do
    local tr = lista[k]
    pieza("fila_on", fx + 2, y + 3)
    muestra_color(tr, fx + 32, y + 5)
    texto(fx + 42, y + fh / 2, select(2, reaper.GetTrackName(tr)), "blanco15", nil, fw - 100)
    texto(fx + fw - 6, y + fh / 2, #items_de(tr) .. " it.", "gris12", "der")
    if clic and libre and UI.dentro(fx, y, 28, fh) then marcadas[reaper.GetTrackGUID(tr)] = nil; aviso = nil; info = nil end
    y = y + fh
  end
  if #lista > vis then
    local h = fh * vis * vis / #lista
    rect(fx + fw - 2, fy + (fh * vis - h) * scroll / math.max(1, #lista - vis), 3, h, { 255, 168, 40 }, 0.6)
  end
  zona("filas", fx, fy, 30, fh * vis, "Pincha la luz de una pista para quitarla de la lista.")
  local C2 = P["campo_" .. modo]
  local sobre_c2 = UI.dentro(C2[1], C2[2], C2[3], C2[4])
  campo(C2, desp2 and "Marca o desmarca las pistas…" or (#lista > 0 and "Añadir o quitar pistas…" or "Elige las pistas a alinear…"), "gris15", desp2)
  zona("c2", C2[1], C2[2], C2[3], C2[4], "Elige las pistas a alinear. También puedes seleccionarlas en REAPER (Ctrl+clic para varias).")

  -- cuantizar a tempo (solo guitarra)
  if modo == "guitarra" then
    local q = P.cuantizar
    pieza(cuantizar and "cuant_on" or "cuant_off", q[1], q[2])
    if clic and libre and UI.dentro(q[1] - 4, q[2] - 4, q[3] + 8, q[4] + 8) then cuantizar = not cuantizar; guardar_cuant(); info = nil end
    zona("cuant", q[1] - 40, q[2] - 26, q[3] + 80, q[4] + 26, "CUANTIZAR A TEMPO: primero lleva la referencia a la rejilla del proyecto y después pega las demás a ella.")
    for k, r in ipairs({ 8, 16, 32 }) do
      local b = P.rejilla[k]
      pieza(rejilla == r and cuantizar and "rej_on" or "rej_off", b[1], b[2], cuantizar and 1 or 0.55)
      if cuantizar and clic and libre and UI.dentro(b[1] - 2, b[2] - 2, b[3] + 4, b[4] + 4) then rejilla = r; guardar_cuant() end
    end
    local r1, r3 = P.rejilla[1], P.rejilla[3]
    zona("rej", r1[1], r1[2] - 26, r3[1] + r3[3] - r1[1], r3[4] + 44, "REJILLA: a qué nota se lleva cada golpe (corcheas, semicorcheas o fusas). Solo con CUANTIZAR encendido.")
  end

  -- ajustes
  local K = P["perillas_" .. modo]
  local vy = P["valores_y_" .. modo]
  local k1, k2, k3 = K[1], K[2], K[3]
  local v = control_perilla("fuerza", k1[1], k1[2], k1[3], AJm.fuerza / 100, 0.05, libre)
  local nf = math.floor(v * 20 + 0.5) * 5
  if arrastre == "fuerza" and UI.ctrl then nf = math.floor(v * 100 + 0.5) end
  if nf ~= AJm.fuerza then AJm.fuerza = nf; guardar_aj() end
  perilla(k1[1], k1[2], AJm.fuerza / 100); texto(k1[1], vy, AJm.fuerza .. " %", "gris12", "centro")
  v = control_perilla("rango", k2[1], k2[2], k2[3], (AJm.rango - 20) / 280, 10 / 280, libre)
  local nr = 20 + math.floor(v * 56 + 0.5) * 5
  if nr ~= AJm.rango then AJm.rango = nr; guardar_aj() end
  perilla(k2[1], k2[2], (AJm.rango - 20) / 280); texto(k2[1], vy, AJm.rango .. " ms", "gris12", "centro")
  v = control_perilla("suav", k3[1], k3[2], k3[3], AJm.suav, 0.05, libre)
  local ns = math.floor(v * 20 + 0.5) / 20
  if ns ~= AJm.suav then AJm.suav = ns; guardar_aj() end
  perilla(k3[1], k3[2], AJm.suav); texto(k3[1], vy, txt_suav(AJm.suav), "gris12", "centro")
  local fz = P["finales_" .. modo]
  pieza(AJm.finales and "fin_on" or "fin_off", fz[1], fz[2])
  if clic and libre and UI.dentro(fz[1] - 4, fz[2] - 4, fz[3] + 8, fz[4] + 8) then AJm.finales = not AJm.finales; guardar_aj() end
  zona("fuerza", k1[1] - 30, k1[2] - 52, 60, 100, modo == "guitarra"
    and "FUERZA: cuánto se acerca a la referencia (100 % = clavado). Con CUANTIZAR también es cuánto se acerca a la rejilla."
    or "FUERZA: cuánto se acerca a la referencia. 100 % = clavado; 60-80 % deja algo de vida al doble.")
  zona("rango", k2[1] - 30, k2[2] - 52, 60, 100, "RANGO: el descuadre más grande que busca. Súbelo si la toma va muy desfasada; bájalo si confunde sílabas o golpes.")
  zona("suav", k3[1] - 30, k3[2] - 52, 60, 100, "SUAVIDAD: CLAVADO pone más marcas y sigue cada detalle; NATURAL pone menos y estira más suave (menos clics). MEDIA es lo normal.")
  zona("fin", fz[1] - 14, fz[2] - 26, fz[3] + 28, fz[4] + 52, "FINALES: las notas largas terminan a la vez que en la referencia.")

  -- DETECTAR · ALINEAR · QUITAR
  local botones = {
    { "detectar", "DETECTAR: marca en rojo (en el item) dónde hay descuadres, sin tocar nada." .. (modo == "guitarra" and " Con CUANTIZAR marca en ámbar lo que va fuera de tempo." or "") },
    { "alinear", "ALINEAR: pega las pistas marcadas a la referencia (solo en la selección de tiempo si la hay). Intro hace lo mismo; Ctrl+Z lo deshace." },
    { "quitar", "QUITAR: deja las pistas marcadas como estaban antes de alinear (borra los marcadores de estirado)." },
  }
  for _, b in ipairs(botones) do
    local r = P[b[1]]
    local sobre = libre and UI.dentro(r[1], r[2], r[3], r[4])
    local encendido = (b[1] == "alinear" and guia and n_a > 0) or (sobre and UI.pulsado)
    pieza(b[1] .. (encendido and "_on" or "_off"), r[1], r[2])
    if sobre and not UI.pulsado then rect(r[1] + 3, r[2] + 3, r[3] - 6, r[4] - 6, { 255, 255, 255 }, 0.06) end
    zona(b[1], r[1], r[2] - 16, r[3], r[4] + 16, b[2])
    if clic and sobre then
      aviso = nil; info = nil
      if b[1] == "detectar" then detectar()
      elseif b[1] == "alinear" then
        local ok_a, n_ok = alinear()
        if ok_a then info = "ALINEADO · CTRL+Z PARA DESHACER" end
      else quitar() end
    end
  end

  -- desplegable de las pistas a alinear (se abre hacia arriba; queda abierto mientras marcas)
  if desp2 then
    local PIE = 42   -- barra de CANCELAR / OK
    local max_f = math.max(3, math.floor((C2[2] - 60 - PIE) / FILA))
    local nfil = math.min(#todas, max_f)
    if UI.rueda ~= 0 then scroll_d2 = math.max(0, math.min(#todas - nfil, scroll_d2 - UI.rueda / 120)) end
    scroll_d2 = math.min(scroll_d2, math.max(0, #todas - nfil))
    local dy = C2[2] - nfil * FILA - 4 - PIE
    rect(C2[1] + 4, dy + 6, C2[3], nfil * FILA + 4 + PIE, { 0, 0, 0 }, 0.45)
    rect(C2[1], dy, C2[3], nfil * FILA + 4 + PIE, FONDO_L)
    rect(C2[1], dy, C2[3], nfil * FILA + 4 + PIE, BORDE, 1, false)
    local dentro_lista = UI.dentro(C2[1], dy, C2[3], nfil * FILA + 4 + PIE)
    local py0 = dy + nfil * FILA + 4
    rect(C2[1] + 1, py0, C2[3] - 2, 1, BORDE)
    local bw, bh = 110, 28
    for k, b in ipairs({ { "CANCELAR", C2[1] + C2[3] / 2 - bw - 8 }, { "OK", C2[1] + C2[3] / 2 + 8 } }) do
      local bx, by = b[2], py0 + 7
      local sobre = UI.dentro(bx, by, bw, bh)
      rect(bx, by, bw, bh, k == 2 and { 255, 168, 40 } or { 40, 40, 44 }, k == 2 and (sobre and 0.35 or 0.22) or (sobre and 1 or 0.8))
      rect(bx, by, bw, bh, k == 2 and { 255, 168, 40 } or { 110, 110, 116 }, 1, false)
      texto(bx + bw / 2, by + bh / 2 + 1, b[1], k == 2 and "blanco15" or "gris15", "centro")
      if clic and sobre then
        if k == 1 and marcadas_antes then marcadas = marcadas_antes; aviso = nil; info = nil end
        desp2 = false; clic = false
      end
    end
    local yy = dy + 2
    for k = math.floor(scroll_d2) + 1, math.min(#todas, math.floor(scroll_d2) + nfil) do
      local tr = todas[k]
      local g = reaper.GetTrackGUID(tr)
      local on = marcadas[g]
      local sobre = UI.dentro(C2[1], yy, C2[3], FILA)
      if sobre then rect(C2[1] + 1, yy, C2[3] - 2, FILA, { 255, 255, 255 }, 0.06) end
      pieza(on and "fila_on" or "fila_off", C2[1] + 4, yy + 3)
      muestra_color(tr, C2[1] + 34, yy + 5)
      texto(C2[1] + 44 + reaper.GetTrackDepth(tr) * 10, yy + FILA / 2, select(2, reaper.GetTrackName(tr)), on and "blanco15" or "gris15", nil, C2[3] - 100)
      texto(C2[1] + C2[3] - 8, yy + FILA / 2, #items_de(tr) .. " it.", "gris12", "der")
      if clic and sobre then marcadas[g] = (not on) or nil; aviso = nil; info = nil; clic = false end
      yy = yy + FILA
    end
    if #todas > nfil then
      local h = nfil * FILA * nfil / #todas
      rect(C2[1] + C2[3] - 4, dy + 2 + (nfil * FILA - h) * scroll_d2 / math.max(1, #todas - nfil), 3, h, { 255, 168, 40 }, 0.6)
    end
    if clic and not dentro_lista and not sobre_c2 then desp2 = false; clic = false end
  end

  -- desplegable de la referencia (hacia abajo, encima de todo)
  if desplegado then
    local dy = CR[2] + CR[4]
    local max_f = math.max(3, math.floor((H - dy - 40) / FILA))
    local nfil = math.min(nt, max_f)
    if UI.rueda ~= 0 then scroll_d = math.max(0, math.min(nt - nfil, scroll_d - UI.rueda / 120)) end
    rect(CR[1] + 4, dy + 6, CR[3], nfil * FILA + 4, { 0, 0, 0 }, 0.4)
    rect(CR[1], dy, CR[3], nfil * FILA + 4, FONDO_L)
    rect(CR[1], dy, CR[3], nfil * FILA + 4, BORDE, 1, false)
    local yy = dy + 2
    for i = math.floor(scroll_d), math.floor(scroll_d) + nfil - 1 do
      local tr = reaper.GetTrack(0, i)
      if not tr then break end
      local g = reaper.GetTrackGUID(tr)
      local sobre = UI.dentro(CR[1], yy, CR[3], FILA)
      if g == guia_g then rect(CR[1] + 1, yy, CR[3] - 2, FILA, { 255, 168, 40 }, 0.18)
      elseif sobre then rect(CR[1] + 1, yy, CR[3] - 2, FILA, { 255, 255, 255 }, 0.06) end
      muestra_color(tr, CR[1] + 8, yy + 5)
      texto(CR[1] + 18 + reaper.GetTrackDepth(tr) * 10, yy + FILA / 2, select(2, reaper.GetTrackName(tr)), g == guia_g and "blanco15" or "gris15", nil, CR[3] - 40)
      if clic and sobre then guia_g = g; marcadas[g] = nil; aviso = nil; info = nil; desplegado = false; clic = false end
      yy = yy + FILA
    end
    if clic and not sobre_ref then desplegado = false; clic = false end
  end
  if clic and sobre_ref then desplegado = not desplegado; desp2 = false; clic = false end
  if clic and sobre_c2 then
    desp2 = not desp2; desplegado = false; scroll_d2 = 0
    if desp2 then marcadas_antes = {}; for g in pairs(marcadas) do marcadas_antes[g] = true end end
  end

  selector_zoom(UI.clic)
  UI.aviso(texto)
  dibujar_ayuda()
  local ch = UI.terminar()
  if ch == 13 and desp2 then desp2 = false; ch = 0 end
  if ch == 27 and desp2 and marcadas_antes then marcadas = marcadas_antes end
  if ch == 13 and not desplegado and not desp2 then aviso = nil; info = nil; if alinear() then info = "ALINEADO · CTRL+Z PARA DESHACER" end end
  if ch == 27 and (desplegado or desp2) then desplegado = false; desp2 = false; ch = 0 end
  if not cerrar and ch >= 0 and ch ~= 27 then reaper.defer(bucle) end
end

reaper.atexit(function()
  reaper.SetToggleCommandState(SEC, CMD, 0)
  reaper.RefreshToolbar2(SEC, CMD)
  gfx.quit()
end)

bucle()
-- Required Notice: Copyright (c) 2026 Garsel Audio (https://github.com/GarciaEtxeberria/garsel-strip)
-- Licencia: PolyForm Noncommercial 1.0.0 (prohibido venderlo). Ver LICENSE en el repositorio.
