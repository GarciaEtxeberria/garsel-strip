-- @description Garsel Autogain: iguala el nivel como un técnico moviendo el fader (automatización de volumen)
-- @version 3.1
-- @changelog Nuevo nombre Autogain (antes Rider) y piel nueva: metal cepillado, placa amarilla, pantalla verde y un solo botón START. Escribe una curva en la envolvente de volumen del take (sin cortes, editable a mano) para dejar la pista al nivel objetivo antes del compresor.
-- @author Garsel Audio
-- @about
--   # Garsel Autogain
--   Hace el trabajo de un técnico subiendo y bajando el fader, pero escrito como
--   automatización: así el compresor recibe la señal ya nivelada y trabaja más suave.
--   - OBJETIVO: nivel al que quieres la pista (dB RMS).
--   - SUBIR MÁX. / BAJAR MÁX.: cuánto puede subir o bajar como mucho.
--   - SENSIBILIDAD: por debajo de este nivel no reacciona (ruido, respiraciones, silencios).
--   - VELOCIDAD: de FRASES (suave) a PALABRAS (fino).
--   START escribe los puntos en la envolvente de volumen de cada item de las pistas marcadas
--   (solo dentro de la selección de tiempo si la hay). No corta nada y los puntos se pueden
--   retocar a mano. Ctrl+Z deshace cada pasada entera.
--   Fader, plugins y envíos de la pista no se tocan.

do local d = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""; local ok, ins = pcall(dofile, d .. "Garsel_Iconos.lua"); if ok and type(ins) == "function" then pcall(ins, d) end end -- iconos de barra

local NOMBRE = "Garsel · Autogain"
local EXT = "GarselRider"
local TECHO_PICO = -1 -- dBFS

---------------------------------------------------------------------------
-- NÚCLEO (sin API de REAPER; se puede probar fuera)
---------------------------------------------------------------------------
local Core = {}
Core.FR = 0.01 -- 10 ms por frame

local function db20(x) return 20 * math.log(math.max(x, 1e-12), 10) end
local function db10(x) return 10 * math.log(math.max(x, 1e-24), 10) end

-- curva de ganancia: lista de puntos {t = segundos desde el inicio, g = dB}
-- o: objetivo, subir, bajar (positivo), sens, ventana (s)
function Core.curva(pico, ms, nf, o)
  local FR = Core.FR
  local W = math.max(5, math.floor(o.ventana / FR + 0.5))
  local mitad = math.floor(W / 2)
  local paso = math.max(2, mitad)
  local pts = {}
  for c = 1, nf, paso do
    local i0, i1 = math.max(1, c - mitad), math.min(nf, c + mitad)
    local s, n, pk = 0, 0, 0
    for i = i0, i1 do
      if db10(ms[i]) > o.sens then s = s + ms[i]; n = n + 1 end
      if pico[i] > pk then pk = pico[i] end
    end
    if n >= 0.2 * (i1 - i0 + 1) then
      local g = o.objetivo - db10(s / n)
      g = math.max(-o.bajar, math.min(o.subir, g))
      if db20(pk) + g > TECHO_PICO then g = TECHO_PICO - db20(pk) end
      pts[#pts + 1] = { t = (c - 1) * FR, g = g }
    end
  end
  -- suavizado (media de 3) sin pasarse del techo calculado en cada punto
  local sm = {}
  for k, p in ipairs(pts) do
    local a, b = pts[k - 1] or p, pts[k + 1] or p
    sm[k] = { t = p.t, g = math.min(p.g, (a.g + p.g + b.g) / 3) }
  end
  return sm
end

-- ganancia (dB) de la curva en el instante t (lineal entre puntos, constante en los extremos)
function Core.en(pts, t)
  if #pts == 0 then return 0 end
  if t <= pts[1].t then return pts[1].g end
  for k = 2, #pts do
    if t <= pts[k].t then
      local a, b = pts[k - 1], pts[k]
      return a.g + (b.g - a.g) * (t - a.t) / (b.t - a.t)
    end
  end
  return pts[#pts].g
end

if not reaper then return Core end

---------------------------------------------------------------------------
-- REAPER
---------------------------------------------------------------------------
-- envolvente por frames de 10 ms (pico y media cuadrática, máx. de canales)
local function envolvente(take, t0, dur, sr)
  local acc = reaper.CreateTakeAudioAccessor(take)
  local nch = 2
  local hop = math.floor(sr * Core.FR)
  local nf = math.floor(dur / Core.FR)
  local pico, ms = {}, {}
  local por_bloque = 100
  local arr = reaper.new_array(hop * por_bloque * nch)
  local f = 0
  while f < nf do
    local nb = math.min(por_bloque, nf - f)
    local ns = nb * hop
    arr.clear()
    reaper.GetAudioAccessorSamples(acc, sr, nch, t0 + f * Core.FR, ns, arr)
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

-- envolvente de volumen del take (la activa si no existe)
local function env_volumen(item, take, crear)
  local env = reaper.GetTakeEnvelopeByName(take, "Volume")
  if env or not crear then return env end
  local sel = {}
  for i = 0, reaper.CountSelectedMediaItems(0) - 1 do sel[#sel + 1] = reaper.GetSelectedMediaItem(0, i) end
  reaper.SelectAllMediaItems(0, false)
  reaper.SetMediaItemSelected(item, true)
  reaper.Main_OnCommand(40693, 0) -- Take: Toggle take volume envelope
  reaper.SetMediaItemSelected(item, false)
  for _, it in ipairs(sel) do reaper.SetMediaItemSelected(it, true) end
  return reaper.GetTakeEnvelopeByName(take, "Volume")
end

local function marcar(take, si)
  reaper.GetSetMediaItemTakeInfo_String(take, "P_EXT:garsel_rider", si and "1" or "", true)
end

-- RIDE de un item; t0/t1 = tramo a tratar en segundos del item (nil = entero)
local function ride_item(item, o, t0, t1)
  local take = reaper.GetActiveTake(item)
  if not take or reaper.TakeIsMIDI(take) then return nil end
  if math.abs(reaper.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE") - 1) > 1e-6 then return nil end
  local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
  t0, t1 = math.max(0, t0 or 0), math.min(len, t1 or len)
  if t1 - t0 < 0.1 then return nil end
  local env = env_volumen(item, take, true)
  if not env then return nil end
  -- se mide sin la curva anterior del Autogain en ese tramo
  reaper.DeleteEnvelopePointRange(env, t0 - 0.001, t1 + 0.001)
  local pico, ms, nf = envolvente(take, t0, t1 - t0, 44100)
  local pts = Core.curva(pico, ms, nf, o)
  local modo = reaper.GetEnvelopeScalingMode(env)
  local function valor(g) return reaper.ScaleToEnvelopeMode(modo, 10 ^ (g / 20)) end
  local g_ini, g_fin = Core.en(pts, 0), Core.en(pts, t1 - t0)
  reaper.InsertEnvelopePoint(env, t0, valor(t0 > 0.001 and 0 or g_ini), 0, 0, false, true)
  for _, p in ipairs(pts) do
    reaper.InsertEnvelopePoint(env, t0 + p.t, valor(p.g), 0, 0, false, true)
  end
  reaper.InsertEnvelopePoint(env, t1, valor(t1 < len - 0.001 and 0 or g_fin), 0, 0, false, true)
  reaper.Envelope_SortPoints(env)
  marcar(take, true)
  return { pts = pts, pico = pico, nf = nf, t0 = t0 }
end

---------------------------------------------------------------------------
-- VENTANA (piel Garsel, tema oscuro como Freezer)
---------------------------------------------------------------------------
local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local UI = dofile(DIR .. "Garsel_UI.lua")
UI.tema("oscuro")

if reaper.set_action_options then reaper.set_action_options(1) end
local _, _, SEC, CMD = reaper.get_action_context()
reaper.SetToggleCommandState(SEC, CMD, 1)
reaper.RefreshToolbar2(SEC, CMD)

local function num(k, def) return tonumber(reaper.GetExtState(EXT, k)) or def end
local objetivo, subir, bajar = num("objetivo", -18), num("subir", 12), num("bajar", 12)
local sens, velocidad = num("sens", -45), num("velocidad", 0.4)
local marcadas = {}
for g in (select(2, reaper.GetProjExtState(0, EXT, "pistas"))):gmatch("[^,]+") do marcadas[g] = true end
local scroll, estado = 0, nil
local vista = nil      -- { onda = {...}, curva = {...}, dur = s } de la primera pista marcada
local vista_clave = nil

local function guardar()
  for k, v in pairs({ objetivo = objetivo, subir = subir, bajar = bajar, sens = sens, velocidad = velocidad }) do
    reaper.SetExtState(EXT, k, tostring(v), true)
  end
end

-- velocidad 0..1 -> ventana: frases 2 s .. palabras 0,25 s
local function ventana() return 2.0 * (0.125 ^ velocidad) end
local function txt_vel()
  if velocidad < 0.34 then return "LENTA" elseif velocidad < 0.67 then return "MEDIA" end
  return "RÁPIDA"
end

local function opciones()
  return { objetivo = objetivo, subir = subir, bajar = bajar, sens = sens, ventana = ventana() }
end

local function pistas_marcadas()
  local t = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    if marcadas[reaper.GetTrackGUID(tr)] then t[#t + 1] = tr end
  end
  return t
end

-- items de la pista con el tramo a tratar (selección de tiempo si la hay)
local function tramos_de(tr)
  local s0, s1 = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
  local hay = s1 > s0
  local t = {}
  for i = 0, reaper.CountTrackMediaItems(tr) - 1 do
    local it = reaper.GetTrackMediaItem(tr, i)
    local p = reaper.GetMediaItemInfo_Value(it, "D_POSITION")
    local l = reaper.GetMediaItemInfo_Value(it, "D_LENGTH")
    if not hay then t[#t + 1] = { it = it, p = p }
    elseif p < s1 and p + l > s0 then t[#t + 1] = { it = it, p = p, a = s0 - p, b = s1 - p } end
  end
  return t
end

-- vista previa: onda (pico por columna) del primer item de la primera pista marcada
local function preparar_vista(curva)
  local tr = pistas_marcadas()[1]
  if not tr then vista = nil; return end
  local tt = tramos_de(tr)[1]
  if not tt then vista = nil; return end
  local take = reaper.GetActiveTake(tt.it)
  if not take or reaper.TakeIsMIDI(take) then vista = nil; return end
  local len = reaper.GetMediaItemInfo_Value(tt.it, "D_LENGTH")
  local a, b = math.max(0, tt.a or 0), math.min(len, tt.b or len)
  local pico, _, nf = envolvente(take, a, b - a, 4000)
  vista = { pico = pico, nf = nf, curva = curva, dur = b - a, nombre = select(2, reaper.GetTrackName(tr)) }
end

local function ride()
  local pistas = pistas_marcadas()
  if #pistas == 0 then estado = "MARCA ALGUNA PISTA"; return end
  local lista = {}
  for g in pairs(marcadas) do lista[#lista + 1] = g end
  reaper.SetProjExtState(0, EXT, "pistas", table.concat(lista, ","))
  local o = opciones()
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  local primera, n = nil, 0
  for _, tr in ipairs(pistas) do
    for _, tt in ipairs(tramos_de(tr)) do
      local r = ride_item(tt.it, o, tt.a, tt.b)
      if r then n = n + 1; primera = primera or r end
    end
  end
  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Garsel Autogain: ride", -1)
  preparar_vista(primera and primera.pts or nil)
  estado = n == 0 and "NO HAY AUDIO QUE IGUALAR" or ("CURVA ESCRITA EN " .. n .. (n == 1 and " ITEM" or " ITEMS") .. " · RETOCA LOS PUNTOS A MANO")
end

-- piel propia del Autogain (metal cepillado, placa amarilla, pantalla verde)
local P = dofile(DIR .. "Garsel_Autogain_piel.lua")
local IMG_FONDO, IMG_PIEZAS = 901, 902

local function pieza(nombre, x, y, alpha)
  local r = P[nombre]
  local S = UI.S
  gfx.a = alpha or 1
  gfx.blit(IMG_PIEZAS, 1, 0, r.x, r.y, r.w, r.h, x * S, y * S, r.w / P.K * S, r.h / P.K * S)
end

-- valores en ámbar (letras de la piel); alineados a la derecha en x
local LET = {}
for i, cp in ipairs(P.letras_cp) do LET[cp] = i end
local function valor(xd, yc, s)
  local S, K, r = UI.S, P.K, P.letras
  local cps = {}
  for _, cp in utf8.codes(s) do cps[#cps + 1] = cp end
  local w = 0
  for _, cp in ipairs(cps) do local i = LET[cp]; if i then w = w + P.letras_w[i] / K end end
  local x = xd - w
  gfx.a = 1
  for _, cp in ipairs(cps) do
    local i = LET[cp]
    if i then
      local lw = P.letras_w[i]
      gfx.blit(IMG_PIEZAS, 1, 0, r.x + P.letras_x[i], r.y, math.ceil(lw) + 1, P.letras_h, x * S, (yc - P.letras_h / K / 2) * S, (math.ceil(lw) + 1) / K * S, P.letras_h / K * S)
      x = x + lw / K
    end
  end
end

local function dibujar_vista()
  local px, py, pw, ph = P.pantalla[1], P.pantalla[2], P.pantalla[3], P.pantalla[4]
  local cy = py + ph / 2
  local alto = ph / 2 - 14
  local yo = alto * 0.78
  if not vista then
    UI.texto(px + pw / 2, cy - 9, "MARCA UNA PISTA PARA VER SU ONDA", 12, { color = "crema", track = 1, alinear = "centro" })
  else
    local cols = math.floor((pw - 4) / 4)
    local fpc = math.max(1, vista.nf / cols)
    local curva = vista.curva
    local objetivo_amp = 10 ^ ((objetivo + 3) / 20) -- pico aproximado de una señal a ese RMS
    for c = 0, cols - 1 do
      local pk = 0
      for i = math.floor(c * fpc) + 1, math.min(vista.nf, math.floor((c + 1) * fpc)) do if vista.pico[i] > pk then pk = vista.pico[i] end end
      if curva then pk = pk * 10 ^ (Core.en(curva, (c + 0.5) * fpc * Core.FR) / 20) end
      local h = math.min(alto + 8, pk / math.max(objetivo_amp, 1e-6) * yo)
      if h > 0.5 then UI.rect(px + 2 + c * 4, cy - h, 1.6, h * 2, { 196, 186, 160 }, 0.6) end
    end
    if curva and #curva > 0 then
      local S, m = UI.S, math.max(subir, bajar, 1)
      local prev
      UI.col({ 140, 186, 236 })
      for k, p in ipairs(curva) do
        local x = px + 2 + p.t / vista.dur * (pw - 4)
        local y = cy - p.g / m * (alto - 6)
        if prev then gfx.line(prev[1] * S, prev[2] * S, x * S, y * S, 1) end
        if #curva < 40 or k % math.ceil(#curva / 30) == 1 then gfx.circle(x * S, y * S, 3.5 * S, 1, 1) end
        prev = { x, y }
      end
      UI.texto(px + 5, py + 2, "+" .. m .. " dB", 12, { color = "crema" })
      UI.texto(px + 5, py + ph - 20, "-" .. m .. " dB", 12, { color = "crema" })
    end
  end
  for x = px + 2, px + pw - 6, 8 do
    UI.rect(x, cy - yo, 4, 1, { 232, 160, 50 }); UI.rect(x, cy + yo, 4, 1, { 232, 160, 50 })
  end
  UI.texto(px + pw - 5, cy - yo - 19, objetivo .. " dB", 12, { color = "ambar", alinear = "der" })
  local n_m = #pistas_marcadas()
  local sub = estado or (n_m == 0 and "MARCA LAS PISTAS A IGUALAR" or (n_m .. (n_m == 1 and " PISTA" or " PISTAS") .. " · OBJETIVO " .. objetivo .. " dB"))
  local s0, s1 = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
  if s1 > s0 and not estado then sub = sub .. " · SOLO SELECCIÓN" end
  UI.texto(px + pw - 5, py + ph - 20, sub, 12, { color = estado and "ambar" or "crema", alinear = "der", maxw = pw - 70 })
  pieza("cristal", px, py)
end

-- fader metálico: devuelve el valor nuevo (0..1)
local function fader(id, y, v)
  local x0, x1 = P.sl[1], P.sl[2]
  local a, b = x0 + 10, x1 - 10
  if UI.clic and UI.dentro(x0 - 8, y - 16, x1 - x0 + 16, 32) then UI.arrastre = id end
  if not UI.pulsado and UI.arrastre == id then UI.arrastre = nil end
  if UI.arrastre == id then v = math.max(0, math.min(1, (UI.mx - a) / (b - a))) end
  pieza("mando", a + (b - a) * v - 15, y - 19)
  return v
end

local W0, H0 = P.W, P.H
local mx, my = reaper.GetMousePosition()
UI.abrir(NOMBRE, W0, H0, mx - 60, my + 10)
local ok_f = gfx.loadimg(IMG_FONDO, DIR .. "autogain_fondo.jpg") >= 0
local ok_p = gfx.loadimg(IMG_PIEZAS, DIR .. "autogain_piezas.png") >= 0
if not (ok_f and ok_p) then reaper.MB("Faltan las imágenes de Garsel Autogain. Reinstala Garsel Tools con ReaPack.", NOMBRE, 0) end

local function bucle()
  UI.empezar()
  local S = UI.S
  gfx.a = 1
  gfx.blit(IMG_FONDO, 1, 0, 0, 0, P.W * P.K, P.H * P.K, 0, 0, P.W * S, P.H * S)
  local nt = reaper.CountTracks(0)

  -- la vista previa sigue a la primera pista marcada
  local primera = pistas_marcadas()[1]
  local clave = primera and reaper.GetTrackGUID(primera) or ""
  if clave ~= vista_clave then vista_clave = clave; preparar_vista(nil) end
  dibujar_vista()

  local function cambia(a, b) if a ~= b then guardar(); estado = nil end return b end
  objetivo = cambia(objetivo, math.floor(-30 + fader("obj", 312, (objetivo + 30) / 24) * 24 + 0.5))
  subir = cambia(subir, math.floor(fader("sub", 352, subir / 18) * 18 + 0.5))
  bajar = cambia(bajar, math.floor(fader("baj", 392, bajar / 18) * 18 + 0.5))
  sens = cambia(sens, math.floor(-60 + fader("sen", 432, (sens + 60) / 40) * 40 + 0.5))
  local nv = fader("vel", 482, velocidad)
  if math.abs(nv - velocidad) > 0.001 then velocidad = nv; guardar(); estado = nil end
  local xv = P.W - 14
  valor(xv, 312, objetivo .. " dB"); valor(xv, 352, "+" .. subir .. " dB"); valor(xv, 392, "-" .. bajar .. " dB")
  valor(xv, 432, sens .. " dB"); valor(xv, 482, txt_vel())

  -- pistas del proyecto: clic en la fila = encender/apagar su piloto
  local lx, ly, lw, fila, vis = P.pistas[1], P.pistas[2], P.pistas[3], P.pistas[4], P.pistas[5]
  if UI.rueda ~= 0 and UI.dentro(lx, ly, lw, fila * vis) then scroll = math.max(0, scroll - UI.rueda / 120) end
  scroll = math.min(scroll, math.max(0, nt - vis))
  local y = ly
  for i = math.floor(scroll), math.min(nt - 1, math.floor(scroll) + vis - 1) do
    local tr = reaper.GetTrack(0, i)
    local g = reaper.GetTrackGUID(tr)
    local on = marcadas[g]
    if on then
      UI.rect(lx, y, lw, 22, { 22, 22, 21 })
      UI.rect(lx, y, lw, 22, { 110, 100, 70 }, 0.6, false)
    end
    pieza(on and "led_on" or "led_off", lx + 2, y - 1)
    local c = reaper.GetTrackColor(tr)
    if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); UI.rect(lx + 28, y + 4, 3, 14, { r, gg, b }) end
    local _, nm = reaper.GetTrackName(tr)
    local xn = lx + 40 + reaper.GetTrackDepth(tr) * 10
    UI.texto(xn, y + 1, nm ~= "" and nm or ("Pista " .. (i + 1)), 14, { color = on and "crema" or "gris", maxw = lx + lw - xn - 6 })
    if UI.clic and UI.dentro(lx, y, lw, fila) then marcadas[g] = (not on) or nil; estado = nil end
    y = y + fila
  end
  if nt > vis then
    local h = fila * vis * vis / nt
    local yb = ly + (fila * vis - h) * scroll / math.max(1, nt - vis)
    UI.rect(lx + lw + 6, yb, 3, h, { 143, 136, 123 }, 0.7)
  end

  -- START
  local bx, by, bw, bh = P.start[1], P.start[2], P.start[3], P.start[4]
  if UI.dentro(bx, by, bw, bh) then
    UI.rect(bx + 3, by + 3, bw - 6, bh - 6, { 255, 240, 200 }, UI.pulsado and 0.05 or 0.14)
    if UI.clic then ride() end
  end

  local ch = UI.terminar()
  if ch == 13 then ride() end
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
