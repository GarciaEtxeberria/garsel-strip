-- @description Auto gain staging (borra silencios y ajusta ganancia)
-- @version 1.1
-- @changelog Icono propio en la barra de herramientas (se copia solo a Data/toolbar_icons al ejecutar).
-- @author Garsel Audio
-- @about
--   # Auto gain staging
--   Un clic, sin ventana:
--   1. Borra las partes sin señal de los items (con márgenes y fades cortos).
--   2. Ajusta la ganancia de item para que lo que suena quede a un nivel de
--      trabajo (por defecto -18 dBFS RMS, sin pasar de -6 dBFS de pico).
--
--   Actúa sobre los items seleccionados; si no hay, sobre todos los items de
--   las pistas seleccionadas. La ganancia se calcula por pista, así que se
--   respeta la dinámica entre frases. Ctrl+Z lo deshace todo.
--   Los ajustes están al principio del script (AJUSTES).
--
--   ## Límites
--   - La ganancia se pone en el volumen de item (el de la propia pista y los
--     faders no se tocan). Se sustituye el volumen de item que hubiera.
--   - Items MIDI se ignoran.

-- AJUSTES ------------------------------------------------------------------
do local d = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""; local ok, ins = pcall(dofile, d .. "Garsel_Iconos.lua"); if ok and type(ins) == "function" then pcall(ins, d) end end -- iconos de barra
local AJUSTES = {
  borrar_silencios = true,
  umbral_db        = -50,  -- por debajo de este pico (dBFS) se considera silencio
  silencio_min_ms  = 400,  -- huecos más cortos no se cortan
  sonido_min_ms    = 60,   -- ruiditos más cortos se tratan como silencio
  antes_ms         = 80,   -- margen antes de cada parte con señal
  despues_ms       = 200,  -- margen después (colas, reverb de sala)
  fade_ms          = 10,
  objetivo_rms_db  = -18,  -- nivel medio de trabajo
  techo_pico_db    = -6,   -- el pico nunca pasa de aquí
  por_pista        = true, -- false = cada item por separado
}
-----------------------------------------------------------------------------

local NOMBRE = "Garsel · Auto gain staging"

---------------------------------------------------------------------------
-- NÚCLEO (sin API de REAPER)
---------------------------------------------------------------------------
local Core = {}
Core.FR = 0.01 -- 10 ms por frame

local function db(x) return 20 * math.log(math.max(x, 1e-12), 10) end

-- pico[i] (lineal) por frame -> lista de tramos {a, b} en segundos con señal
function Core.tramos(pico, nf, len, o)
  local FR = Core.FR
  local umbral = 10 ^ (o.umbral_db / 20)
  local t, i = {}, 1
  while i <= nf do
    if pico[i] >= umbral then
      local j = i
      while j + 1 <= nf and pico[j + 1] >= umbral do j = j + 1 end
      t[#t + 1] = { a = (i - 1) * FR, b = j * FR }
      i = j + 1
    else i = i + 1 end
  end
  -- unir huecos cortos
  local u = {}
  for _, r in ipairs(t) do
    local last = u[#u]
    if last and r.a - last.b < o.silencio_min_ms / 1000 then last.b = r.b else u[#u + 1] = { a = r.a, b = r.b } end
  end
  -- quitar ruiditos y poner márgenes
  local f = {}
  for _, r in ipairs(u) do
    if r.b - r.a >= o.sonido_min_ms / 1000 then
      local a = math.max(0, r.a - o.antes_ms / 1000)
      local b = math.min(len, r.b + o.despues_ms / 1000)
      local last = f[#f]
      if last and a <= last.b then last.b = b else f[#f + 1] = { a = a, b = b } end
    end
  end
  return f
end

-- acumula energía y pico de los frames dentro de los tramos
function Core.medir(pico, ms, nf, tramos, acc)
  acc = acc or { sum = 0, n = 0, pk = 0 }
  local FR = Core.FR
  for _, r in ipairs(tramos) do
    local i0 = math.max(1, math.floor(r.a / FR) + 1)
    local i1 = math.min(nf, math.ceil(r.b / FR))
    for i = i0, i1 do
      acc.sum = acc.sum + ms[i]; acc.n = acc.n + 1
      if pico[i] > acc.pk then acc.pk = pico[i] end
    end
  end
  return acc
end

function Core.ganancia_db(acc, o)
  if acc.n == 0 or acc.sum <= 0 then return nil end
  local rms_db = 10 * math.log(acc.sum / acc.n, 10)
  local g = o.objetivo_rms_db - rms_db
  local pk_db = db(acc.pk)
  if pk_db + g > o.techo_pico_db then g = o.techo_pico_db - pk_db end
  return g, rms_db, pk_db
end

if not reaper then return Core end

---------------------------------------------------------------------------
-- REAPER
---------------------------------------------------------------------------
local SR = 44100

-- envolvente por frames (pico y media cuadrática, máx. de canales)
local function envolvente(take, len)
  local acc = reaper.CreateTakeAudioAccessor(take)
  local nch = 2
  local hop = math.floor(SR * Core.FR)
  local nf = math.floor(len / Core.FR)
  local pico, ms = {}, {}
  local por_bloque = 100 -- frames por lectura (1 s)
  local arr = reaper.new_array(hop * por_bloque * nch)
  local f = 0
  while f < nf do
    local nb = math.min(por_bloque, nf - f)
    local ns = nb * hop
    arr.clear()
    reaper.GetAudioAccessorSamples(acc, SR, nch, f * Core.FR, ns, arr)
    local t = arr.table(1, ns * nch)
    for k = 0, nb - 1 do
      local p, s = 0, 0
      local base = k * hop * nch
      for m = 1, hop * nch do
        local v = t[base + m]
        if v < 0 then v = -v end
        if v > p then p = v end
        s = s + v * v
      end
      pico[f + k + 1] = p
      ms[f + k + 1] = s / (hop * nch)
    end
    f = f + nb
  end
  reaper.DestroyAudioAccessor(acc)
  return pico, ms, nf
end

-- corta el item y deja solo los tramos; devuelve los items que quedan
local function recortar(item, tramos, len, o)
  local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
  local tr = reaper.GetMediaItem_Track(item)
  if #tramos == 0 then reaper.DeleteTrackMediaItem(tr, item); return {} end
  local cortes = {}
  for _, r in ipairs(tramos) do
    if r.a > 0.001 then cortes[#cortes + 1] = { t = r.a, entra = true } end
    if r.b < len - 0.001 then cortes[#cortes + 1] = { t = r.b, entra = false } end
  end
  local piezas, actual = {}, item
  local suena = tramos[1].a <= 0.001
  for _, c in ipairs(cortes) do
    local der = reaper.SplitMediaItem(actual, pos + c.t)
    if not der then break end
    piezas[#piezas + 1] = { it = actual, suena = suena }
    actual, suena = der, c.entra
  end
  piezas[#piezas + 1] = { it = actual, suena = suena }
  local quedan = {}
  local fade = o.fade_ms / 1000
  for _, p in ipairs(piezas) do
    if p.suena then
      reaper.SetMediaItemInfo_Value(p.it, "D_FADEINLEN", fade)
      reaper.SetMediaItemInfo_Value(p.it, "D_FADEOUTLEN", fade)
      quedan[#quedan + 1] = p.it
    else
      reaper.DeleteTrackMediaItem(tr, p.it)
    end
  end
  return quedan
end

local function main()
  local items = {}
  for i = 0, reaper.CountSelectedMediaItems(0) - 1 do items[#items + 1] = reaper.GetSelectedMediaItem(0, i) end
  if #items == 0 then
    for i = 0, reaper.CountSelectedTracks(0) - 1 do
      local tr = reaper.GetSelectedTrack(0, i)
      for k = 0, reaper.CountTrackMediaItems(tr) - 1 do items[#items + 1] = reaper.GetTrackMediaItem(tr, k) end
    end
  end
  if #items == 0 then reaper.MB("Selecciona items o pistas.", NOMBRE, 0); return end

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  local grupos, orden = {}, {} -- clave -> {items = {}, acc = {}}
  local quitados = 0
  for _, item in ipairs(items) do
    local take = reaper.GetActiveTake(item)
    if take and not reaper.TakeIsMIDI(take) then
      reaper.SetMediaItemInfo_Value(item, "D_VOL", 1) -- medir sin el volumen de item anterior
      local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
      local pico, ms, nf = envolvente(take, len)
      local tramos = Core.tramos(pico, nf, len, AJUSTES)
      local tr = reaper.GetMediaItem_Track(item)
      local clave = AJUSTES.por_pista and tostring(tr) or tostring(item)
      if not grupos[clave] then
        local _, nm = reaper.GetTrackName(tr)
        grupos[clave] = { items = {}, acc = { sum = 0, n = 0, pk = 0 }, nombre = nm }
        orden[#orden + 1] = clave
      end
      local gr = grupos[clave]
      Core.medir(pico, ms, nf, tramos, gr.acc)
      local quedan
      if AJUSTES.borrar_silencios then
        local antes = #tramos
        quedan = recortar(item, tramos, len, AJUSTES)
        quitados = quitados + ((antes == 0) and 1 or 0)
      else
        quedan = { item }
      end
      for _, it in ipairs(quedan) do gr.items[#gr.items + 1] = it end
    end
  end

  local informe = {}
  for _, clave in ipairs(orden) do
    local gr = grupos[clave]
    local g, rms, pk = Core.ganancia_db(gr.acc, AJUSTES)
    if g then
      local v = 10 ^ (g / 20)
      for _, it in ipairs(gr.items) do
        if reaper.ValidatePtr(it, "MediaItem*") then reaper.SetMediaItemInfo_Value(it, "D_VOL", v) end
      end
      informe[#informe + 1] = string.format("%s: %+.1f dB (RMS %.1f → %.1f, pico %.1f → %.1f)",
        gr.nombre, g, rms, rms + g, pk, pk + g)
    else
      informe[#informe + 1] = gr.nombre .. ": sin señal"
    end
  end

  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Garsel: auto gain staging", -1)

  local txt = table.concat(informe, "\n")
  if quitados > 0 then txt = txt .. string.format("\n\n%d item(s) sin señal borrados.", quitados) end
  reaper.ClearConsole()
  reaper.ShowConsoleMsg(NOMBRE .. "\n" .. txt .. "\n")
end

main()
