-- @description Garsel Autogain: iguala el nivel como un técnico moviendo el fader (automatización de volumen)
-- @version 4.6
-- @changelog Avisa en una franja naranja cuando hay una versión nueva de Garsel Tools. 10 presets (6 de voz y 4 de guitarra o bajo) en un cajetín debajo del título. Desplegable de pistas con OK y CANCELAR. Ctrl+Z deshace en REAPER con la ventana delante. Perillas más grandes, tamaño 100 / 125 / 150 % y curva en directo antes de START.
-- @author Garsel Audio
-- @about
--   # Garsel Autogain
--   Hace el trabajo de un técnico subiendo y bajando el fader, pero escrito como
--   automatización: así el compresor recibe la señal ya nivelada y trabaja más suave.
--   - OBJETIVO: nivel al que quieres la pista (dB RMS).
--   - SUBIR MÁX. / BAJAR MÁX.: cuánto puede subir o bajar como mucho.
--   - SENSIBILIDAD: por debajo de este nivel no reacciona (ruido, respiraciones, silencios).
--   - VELOCIDAD: de FRASES (suave) a PALABRAS (fino).
--   Hasta 4 pistas a la vez. START escribe los puntos en la envolvente de volumen de cada item de las pistas marcadas
--   (solo dentro de la selección de tiempo si la hay). No corta nada y los puntos se pueden
--   retocar a mano. QUITAR la borra. Ctrl+Z deshace cada pasada entera.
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
      -- nivel de la ventana: la media (RMS), pero si los picos se disparan por encima de
      -- objetivo + cresta cuenta el pico (así las partes percusivas no se suben de más)
      local nivel = math.max(db10(s / n), db20(pk) - (o.cresta or 10))
      local g = o.objetivo - nivel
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

local function quitar_item(item)
  local take = reaper.GetActiveTake(item)
  if not take then return end
  local env = reaper.GetTakeEnvelopeByName(take, "Volume")
  if env then
    local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
    reaper.DeleteEnvelopePointRange(env, -1, len + 1)
    reaper.InsertEnvelopePoint(env, 0, reaper.ScaleToEnvelopeMode(reaper.GetEnvelopeScalingMode(env), 1), 0, 0, false, false)
  end
  marcar(take, false)
end

---------------------------------------------------------------------------
-- VENTANA (piel Garsel 29-12: aluminio, pintura negra, perillas plateadas)
---------------------------------------------------------------------------
local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local UI = dofile(DIR .. "Garsel_UI.lua")
local P = dofile(DIR .. "Garsel_Autogain_piel.lua")
local MAX_PISTAS = 4

if reaper.set_action_options then reaper.set_action_options(1) end
local _, _, SEC, CMD = reaper.get_action_context()
reaper.SetToggleCommandState(SEC, CMD, 1)
reaper.RefreshToolbar2(SEC, CMD)

local function num(k, def) return tonumber(reaper.GetExtState(EXT, k)) or def end
local objetivo, subir, bajar = num("objetivo", -18), num("subir", 12), num("bajar", 12)
local sens, velocidad = num("sens", -45), num("velocidad", 0.4)
local cresta = num("cresta", 10)   -- cuánto pueden pasar los picos del objetivo (lo fija cada preset)
local orden = {}        -- guids marcados, en el orden en que se eligieron (máx. 4)
for g in (select(2, reaper.GetProjExtState(0, EXT, "pistas"))):gmatch("[^,]+") do if #orden < MAX_PISTAS then orden[#orden + 1] = g end end
local estado = nil
local vista, vista_clave = nil, nil
local desplegado, scroll_d = false, 0
local orden_antes = nil   -- pistas elegidas al abrir el desplegable (CANCELAR vuelve a ellas)

local function marcada(g) for i, x in ipairs(orden) do if x == g then return i end end end
local function guardar()
  for k, v in pairs({ objetivo = objetivo, subir = subir, bajar = bajar, sens = sens, velocidad = velocidad, cresta = cresta }) do
    reaper.SetExtState(EXT, k, tostring(v), true)
  end
end
local function guardar_pistas() reaper.SetProjExtState(0, EXT, "pistas", table.concat(orden, ",")) end

local function ventana() return 2.0 * (0.125 ^ velocidad) end
local function txt_vel()
  if velocidad < 0.34 then return "LENTA" elseif velocidad < 0.67 then return "MEDIA" end
  return "RÁPIDA"
end

-- PRESETS (objetivo dB · subir dB · bajar dB · sensibilidad dB · velocidad 0 lenta..1 rápida)
local PRESETS = {
  { grupo = "VOX" },
  { n = "Aggressive Screams", obj = -14, sub = 9,  baj = 15, sen = -40, vel = 0.85, cre = 8 }, -- gritos y voces muy punchy
  { n = "Percussive Shouts",   obj = -15, sub = 6,  baj = 15, sen = -38, vel = 1.00, cre = 7 }, -- voz percusiva, palabra a palabra
  { n = "Gang Vocals",  obj = -16, sub = 8,  baj = 12, sen = -42, vel = 0.70, cre = 9 }, -- coros de grupo
  { n = "Powerful Chorus",      obj = -16, sub = 6,  baj = 12, sen = -45, vel = 0.55, cre = 8 }, -- estribillo potente
  { n = "Emotional Verse",   obj = -18, sub = 12, baj = 8,  sen = -48, vel = 0.40, cre = 10 }, -- estrofa emotiva, natural
  { n = "Soft Pop Vocal",     obj = -20, sub = 12, baj = 6,  sen = -52, vel = 0.20, cre = 11 }, -- voz pop muy suave
  { grupo = "GTR · BASS" },
  { n = "Distorted Rhythm Guitar",     obj = -16, sub = 4,  baj = 6,  sen = -40, vel = 0.30, cre = 6 }, -- guitarras rítmicas distorsionadas
  { n = "Clean Guitar · Arpeggios",    obj = -20, sub = 8,  baj = 6,  sen = -50, vel = 0.35, cre = 9 }, -- guitarras limpias y arpegios
  { n = "Lead Guitar Solo",        obj = -17, sub = 9,  baj = 6,  sen = -45, vel = 0.50, cre = 9 }, -- solos y melodías
  { n = "Bass Guitar",     obj = -16, sub = 6,  baj = 6,  sen = -45, vel = 0.60, cre = 7 }, -- bajo
}
local function preset_actual()
  for _, p in ipairs(PRESETS) do
    if p.n and p.obj == objetivo and p.sub == subir and p.baj == bajar and p.sen == sens and math.abs(p.vel - velocidad) < 0.001 and p.cre == cresta then return p.n end
  end
end
local desp_pre = false
local function opciones() return { objetivo = objetivo, subir = subir, bajar = bajar, sens = sens, ventana = ventana(), cresta = cresta } end

local function pista_de(g)
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    if reaper.GetTrackGUID(tr) == g then return tr end
  end
end
local function pistas_marcadas()
  local t = {}
  for _, g in ipairs(orden) do local tr = pista_de(g); if tr then t[#t + 1] = tr end end
  return t
end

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

local function preparar_vista(curva)
  local tr = pistas_marcadas()[1]
  if not tr then vista = nil; return end
  local tt = tramos_de(tr)[1]
  if not tt then vista = nil; return end
  local take = reaper.GetActiveTake(tt.it)
  if not take or reaper.TakeIsMIDI(take) then vista = nil; return end
  local len = reaper.GetMediaItemInfo_Value(tt.it, "D_LENGTH")
  local a, b = math.max(0, tt.a or 0), math.min(len, tt.b or len)
  local pico, ms, nf = envolvente(take, a, b - a, 8000)
  vista = { pico = pico, ms = ms, nf = nf, curva = curva, dur = b - a }
end

-- ¿alguna toma de las pistas marcadas lleva ya la curva del Autogain?
local function tiene_curva()
  for _, tr in ipairs(pistas_marcadas()) do
    for i = 0, reaper.CountTrackMediaItems(tr) - 1 do
      local tk = reaper.GetActiveTake(reaper.GetTrackMediaItem(tr, i))
      if tk then
        local ok, v = reaper.GetSetMediaItemTakeInfo_String(tk, "P_EXT:garsel_rider", "", false)
        if ok and v == "1" then return true end
      end
    end
  end
  return false
end
local con_curva, ultima_comprob = false, -1

local function ride()
  local pistas = pistas_marcadas()
  if #pistas == 0 then estado = "ELIGE ALGUNA PISTA"; return end
  guardar_pistas()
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
  reaper.Undo_EndBlock("Garsel Autogain: start", -1)
  if not vista then preparar_vista(nil) end
  ultima_comprob = -1
  estado = n == 0 and "NO HAY AUDIO QUE REGULAR" or ("CURVA ESCRITA EN " .. n .. (n == 1 and " ITEM" or " ITEMS"))
end

local function quitar()
  local pistas = pistas_marcadas()
  if #pistas == 0 then estado = "ELIGE ALGUNA PISTA"; return end
  reaper.Undo_BeginBlock()
  for _, tr in ipairs(pistas) do
    for _, tt in ipairs(tramos_de(tr)) do quitar_item(tt.it) end
  end
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Garsel Autogain: quitar", -1)
  ultima_comprob = -1
  estado = "CURVA QUITADA"
end

---------------------------------------------------------------------------
-- dibujo con la piel
---------------------------------------------------------------------------
local IMG_FONDO, IMG_PG, IMG_PP, IMG_PIEZAS = 901, 902, 903, 904
local S = 1
local function blit_pieza(nombre, x, y, alpha)
  local r = P[nombre]
  gfx.a = alpha or 1
  gfx.blit(IMG_PIEZAS, 1, 0, r.x, r.y, r.w, r.h, (x - r.m) * S, (y - r.m) * S, r.w / P.K * S, r.h / P.K * S)
end

-- texto con las letras de la piel (no hace falta tener la fuente instalada)
local MAPA = {}
for i, cp in ipairs(P.chars) do MAPA[cp] = i end
local function ancho(s, estilo)
  local m, w = P["m_" .. estilo], 0
  for _, cp in utf8.codes(s) do local i = MAPA[cp]; w = w + (i and m.ws[i] or m.ws[MAPA[63]]) / P.K end
  return w
end
local function texto(x, yc, s, estilo, alinear, maxw, alpha)
  local m, r = P["m_" .. estilo], P["txt_" .. estilo]
  local cps = {}
  local ok = pcall(function() for _, cp in utf8.codes(s) do cps[#cps + 1] = cp end end)
  if not ok then cps = {}; for i = 1, #s do cps[#cps + 1] = s:byte(i) end end
  local function w_de(lista) local w = 0; for _, cp in ipairs(lista) do local i = MAPA[cp] or MAPA[63]; w = w + m.ws[i] / P.K end; return w end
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
  if not a or UI.pulsado or desplegado or desp_pre then ayuda_id = nil; return end
  if a.id ~= ayuda_id or math.abs(UI.mx - ayuda_mx) > 3 or math.abs(UI.my - ayuda_my) > 3 then
    ayuda_id, ayuda_t0, ayuda_mx, ayuda_my = a.id, reaper.time_precise(), UI.mx, UI.my; return
  end
  if reaper.time_precise() - ayuda_t0 < 0.6 then return end
  local lineas = partir(a.txt, 210)
  local w = 0
  for _, l in ipairs(lineas) do w = math.max(w, ancho(l, "nota12")) end
  w = w + 20; local h = #lineas * 16 + 12
  local x = math.min(UI.mx + 14, P.W - w - 8); local y = UI.my + 18
  if y + h > P.H - 8 then y = UI.my - h - 10 end
  rect(x + 3, y + 4, w, h, { 0, 0, 0 }, 0.35)
  rect(x, y, w, h, { 255, 226, 120 })
  rect(x, y, w, h, { 170, 128, 40 }, 1, false)
  for i, l in ipairs(lineas) do texto(x + 10, y + 6 + (i - 0.5) * 16, l, "nota12") end
end

local function perilla(img, tira, cx, cy, v)
  local w, n = tira[1], tira[2]
  local f = math.floor(math.max(0, math.min(1, v)) * (n - 1) + 0.5)
  gfx.a = 1
  gfx.blit(img, 1, 0, 0, f * w, w, w, (cx - w / P.K / 2) * S, (cy - w / P.K / 2) * S, w / P.K * S, w / P.K * S)
end

-- arrastre de perillas: arriba/abajo (Ctrl = fino); rueda del ratón
local arrastre, arr_y0, arr_v0 = nil, 0, 0
local function control_perilla(id, cx, cy, r, v, paso_rueda)
  local dentro = UI.dentro(cx - r - 6, cy - r - 6, 2 * r + 12, 2 * r + 12)
  if UI.clic and dentro and not desplegado then arrastre, arr_y0, arr_v0 = id, UI.my, v end
  if not UI.pulsado and arrastre == id then arrastre = nil end
  if arrastre == id then v = arr_v0 + (arr_y0 - UI.my) / (UI.ctrl and 600 or 160) end
  if dentro and UI.rueda ~= 0 and not desplegado then v = v + (UI.rueda > 0 and 1 or -1) * paso_rueda end
  return math.max(0, math.min(1, v))
end

local function dibujar_vista()
  local px, py, pw, ph = P.pantalla[1], P.pantalla[2], P.pantalla[3], P.pantalla[4]
  local cy = py + ph / 2
  local alto = ph / 2 - 12
  local yo = alto * 0.62
  if not vista then
    texto(px + pw / 2, cy, "ELIGE UNA PISTA PARA VER SU ONDA", "gris12", "centro")
  else
    local cols = math.floor((pw - 12) / 3)
    local fpc = math.max(1, vista.nf / cols)
    local curva = vista.curva
    local objetivo_amp = 10 ^ ((objetivo + 3) / 20)
    for c = 0, cols - 1 do
      local pk = 0
      for i = math.floor(c * fpc) + 1, math.min(vista.nf, math.floor((c + 1) * fpc)) do if vista.pico[i] > pk then pk = vista.pico[i] end end
      if curva then pk = pk * 10 ^ (Core.en(curva, (c + 0.5) * fpc * Core.FR) / 20) end
      local h = math.min(alto + 6, pk / math.max(objetivo_amp, 1e-6) * yo)
      if h > 0.5 then rect(px + 6 + c * 3, cy - h, 1.6, h * 2, { 150, 152, 150 }, 0.75) end
    end
    if curva and #curva > 0 then
      local m = math.max(subir, bajar, 1)
      local prev
      col({ 110, 180, 255 })
      for k, p in ipairs(curva) do
        local x = px + 6 + p.t / vista.dur * (pw - 12)
        local y = cy - p.g / m * (alto - 4)
        if prev then gfx.line(prev[1] * S, prev[2] * S, x * S, y * S, 1) end
        if #curva < 40 or k % math.ceil(#curva / 30) == 1 then gfx.circle(x * S, y * S, 3 * S, 1, 1) end
        prev = { x, y }
      end
    end
  end
  for x = px + 6, px + pw - 10, 8 do rect(x, cy - yo, 4, 1, { 255, 168, 40 }); rect(x, cy + yo, 4, 1, { 255, 168, 40 }) end
  local sub = estado
  if not sub then
    local n = #pistas_marcadas()
    sub = n == 0 and "SIN PISTAS" or (n .. (n == 1 and " PISTA" or " PISTAS") .. " · OBJETIVO " .. string.format("%.1f", objetivo) .. " dB")
    local s0, s1 = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
    if s1 > s0 then sub = sub .. " · SOLO SELECCIÓN" end
  end
  texto(px + pw - 8, py + 11, sub, estado and "ambar12" or "gris12", "der", pw - 16)
end

-- selección de REAPER -> pistas a regular (las primeras 4)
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
  orden = {}
  for i = 1, math.min(MAX_PISTAS, #sel) do orden[i] = sel[i] end
  estado = #sel > MAX_PISTAS and "MÁXIMO 4 PISTAS: SE QUEDAN LAS 4 PRIMERAS" or nil
  guardar_pistas()
end

local mx, my = reaper.GetMousePosition()
UI.abrir(NOMBRE, P.W, P.H, mx - 60, my + 10)
S = UI.S
local function cargar_imagenes() return gfx.loadimg(IMG_FONDO, DIR .. "autogain_fondo.jpg") >= 0 and gfx.loadimg(IMG_PG, DIR .. "autogain_perilla_g.png") >= 0
  and gfx.loadimg(IMG_PP, DIR .. "autogain_perilla_p.png") >= 0 and gfx.loadimg(IMG_PIEZAS, DIR .. "autogain_piezas.png") >= 0 end
UI.recargar = cargar_imagenes
local ok = cargar_imagenes()
if not ok then reaper.MB("Faltan las imágenes de Garsel Autogain. Reinstala Garsel Tools con ReaPack.", NOMBRE, 0) end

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
  gfx.a = 1
  gfx.blit(IMG_FONDO, 1, 0, 0, 0, P.W * P.K, P.H * P.K, 0, 0, P.W * S, P.H * S)
  seguir_seleccion()
  -- cajetín de presets (debajo del título)
  local PB = { P.W / 2 - 90, 121, 180, 18 }
  local PFILA = 20
  local lista_pre = { PB[1] - 30, PB[2] + PB[4] + 2, PB[3] + 60, #PRESETS * PFILA + 8 }
  if UI.clic and UI.dentro(PB[1], PB[2], PB[3], PB[4]) and not desplegado then desp_pre = not desp_pre; UI.clic = false
  elseif desp_pre and UI.clic then
    if UI.dentro(lista_pre[1], lista_pre[2], lista_pre[3], lista_pre[4]) then
      local k = math.floor((UI.my - lista_pre[2] - 4) / PFILA) + 1
      local p = PRESETS[k]
      if p and p.n then
        objetivo, subir, bajar, sens, velocidad, cresta = p.obj, p.sub, p.baj, p.sen, p.vel, p.cre
        guardar(); estado = nil; desp_pre = false
      end
    else desp_pre = false end
    UI.clic = false
  end
  local clic = UI.clic
  ayuda_actual = nil

  local primera = pistas_marcadas()[1]
  local clave = primera and reaper.GetTrackGUID(primera) or ""
  if clave ~= vista_clave then vista_clave = clave; preparar_vista(nil); ultima_comprob = -1 end
  if UI.proyecto_cambiado() or reaper.time_precise() - ultima_comprob > 1 then con_curva = tiene_curva(); ultima_comprob = reaper.time_precise() end

  -- ayudas
  local g0 = P.perilla_g
  zona("sig", P.led_sig[1] - 14, P.led_sig[2] - 12, 28, 32, "SIG: se enciende cuando hay pistas elegidas.")
  zona("on", P.led_on[1] - 14, P.led_on[2] - 12, 28, 32, "ON: las pistas elegidas ya tienen la curva del Autogain puesta.")
  zona("obj", g0[1] - g0[3] - 10, g0[2] - g0[3] - 10, 2 * g0[3] + 20, 2 * g0[3] + 20, "OBJETIVO: nivel medio (dB RMS) al que quedará la pista. Arrastra arriba o abajo (Ctrl = fino) o usa la rueda.")
  zona("lect", P.lectura[1], P.lectura[2], P.lectura[3], P.lectura[4], "Pincha aquí para escribir los dB del objetivo (de -30 a -6).")
  zona("pant", P.pantalla[1], P.pantalla[2], P.pantalla[3], P.pantalla[4], "Vista previa de la primera pista: la onda ya regulada, las líneas ámbar del objetivo y la curva azul que escribirá START. Cambia en directo al mover las perillas.")
  local tx = { "SUBIR: lo máximo que puede subir el volumen en las partes flojas.", "BAJAR: lo máximo que puede bajar el volumen en las partes fuertes.",
    "SENSIBILIDAD: por debajo de este nivel no toca nada (silencios, respiraciones, ruido).", "VELOCIDAD: LENTA sigue frases enteras; RÁPIDA corrige casi palabra a palabra." }
  for i, k in ipairs(P.perillas_p) do zona("p" .. i, k[1] - 30, k[2] - 52, 60, 100, tx[i]) end
  zona("filas", P.filas[1], P.filas[2], 26, P.filas[4] * P.filas[5], "Pincha la luz de una pista para quitarla.")
  zona("campo", P.campo[1], P.campo[2], P.campo[3], P.campo[4], "Elige hasta 4 pistas. También puedes seleccionarlas en REAPER (Ctrl+clic para varias).")
  zona("start", P.start[1], P.start[2] - 14, P.start[3], P.start[4] + 14, "START: escribe la curva de volumen en las pistas elegidas (solo en la selección de tiempo si la hay). Ctrl+Z la deshace.")
  zona("quitar", P.quitar[1], P.quitar[2] - 14, P.quitar[3], P.quitar[4] + 14, "QUITAR: borra la curva del Autogain de las pistas elegidas.")

  -- pilotos
  blit_pieza(#pistas_marcadas() > 0 and "sig_on" or "sig_off", P.led_sig[1] - 6, P.led_sig[2] - 6)
  blit_pieza(con_curva and "on_on" or "on_off", P.led_on[1] - 6, P.led_on[2] - 6)

  -- OBJETIVO: perilla grande (-30..-6) y lectura (clic = escribir los dB)
  local g = P.perilla_g
  local v = control_perilla("obj", g[1], g[2], g[3], (objetivo + 30) / 24, 0.5 / 24)
  local nuevo = math.floor((-30 + v * 24) * 2 + 0.5) / 2
  if nuevo ~= objetivo then objetivo = nuevo; guardar(); estado = nil end
  perilla(IMG_PG, P.tira_g, g[1], g[2], (objetivo + 30) / 24)
  local lc = P.lectura
  texto(lc[5], lc[6], string.format("%.1f", objetivo), "ambar20", "der")
  if clic and not desplegado and UI.dentro(lc[1], lc[2], lc[3], lc[4]) then
    local okk, s = reaper.GetUserInputs("Garsel Autogain", 1, "Objetivo en dB (-30 a -6):", string.format("%.1f", objetivo))
    local n = okk and tonumber((s:gsub(",", ".")))
    if n then objetivo = math.max(-30, math.min(-6, math.floor(n * 2 + 0.5) / 2)); guardar(); estado = nil end
  end

  -- vista previa en directo: la curva se recalcula al mover cualquier perilla (sin escribir nada)
  if vista then
    local clave_o = cresta .. "|" .. objetivo .. "|" .. subir .. "|" .. bajar .. "|" .. sens .. "|" .. velocidad
    local ahora = reaper.time_precise()
    if clave_o ~= vista.clave_o and (not arrastre or ahora - (vista.t_calc or 0) > 0.12) then
      vista.curva = Core.curva(vista.pico, vista.ms, vista.nf, opciones())
      vista.clave_o, vista.t_calc = clave_o, ahora
    end
  end
  dibujar_vista()

  -- perillas pequeñas
  local pp = P.perillas_p
  local function peq(i, id, val01, paso)
    local k = pp[i]
    local nv = control_perilla(id, k[1], k[2], k[3], val01, paso)
    return nv, k
  end
  local nv, k
  nv, k = peq(1, "sub", subir / 18, 1 / 18); nv = math.floor(nv * 18 + 0.5); if nv ~= subir then subir = nv; guardar(); estado = nil end
  perilla(IMG_PP, P.tira_p, k[1], k[2], subir / 18); texto(k[1], P.valores_y, "+" .. subir, "gris12", "centro")
  nv, k = peq(2, "baj", bajar / 18, 1 / 18); nv = math.floor(nv * 18 + 0.5); if nv ~= bajar then bajar = nv; guardar(); estado = nil end
  perilla(IMG_PP, P.tira_p, k[1], k[2], bajar / 18); texto(k[1], P.valores_y, "-" .. bajar, "gris12", "centro")
  nv, k = peq(3, "sen", (sens + 60) / 40, 1 / 40); nv = math.floor(-60 + nv * 40 + 0.5); if nv ~= sens then sens = nv; guardar(); estado = nil end
  perilla(IMG_PP, P.tira_p, k[1], k[2], (sens + 60) / 40); texto(k[1], P.valores_y, tostring(sens), "gris12", "centro")
  nv, k = peq(4, "vel", velocidad, 0.05); if math.abs(nv - velocidad) > 0.001 then velocidad = nv; guardar(); estado = nil end
  perilla(IMG_PP, P.tira_p, k[1], k[2], velocidad); texto(k[1], P.valores_y, txt_vel(), "gris12", "centro")

  -- las 4 filas de pistas
  local fx, fy, fw, fh, nf = P.filas[1], P.filas[2], P.filas[3], P.filas[4], P.filas[5]
  local marc = pistas_marcadas()
  for i = 1, nf do
    local y = fy + (i - 1) * fh
    local tr = marc[i]
    blit_pieza(tr and "fila_on" or "fila_off", fx, y)
    if tr then
      local c = reaper.GetTrackColor(tr)
      if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); rect(fx + 32, y + 3, 3, 14, { r, gg, b }) end
      texto(fx + 44, y + 10, select(2, reaper.GetTrackName(tr)), "blanco15", nil, fw - 100)
      texto(fx + fw, y + 10, reaper.CountTrackMediaItems(tr) .. " it.", "gris12", "der")
      if clic and not desplegado and UI.dentro(fx, y, 26, 22) then
        table.remove(orden, marcada(reaper.GetTrackGUID(tr))); guardar_pistas(); estado = nil
      end
    else
      texto(fx + 44, y + 10, "—", "gris15")
    end
  end

  -- desplegable (máx. 4)
  local cpx, cpy, cpw, cph = P.campo[1], P.campo[2], P.campo[3], P.campo[4]
  local sobre_campo = UI.dentro(cpx, cpy, cpw, cph)
  texto(cpx + 12, cpy + cph / 2, desplegado and "Marca o desmarca (máx. 4)…" or (#orden >= MAX_PISTAS and "4 pistas elegidas" or "Elige hasta 4 pistas…"), "gris12", nil, cpw - 40)

  -- botones con luz
  local bs, bq = P.start, P.quitar
  local sobre_s = not desplegado and UI.dentro(bs[1], bs[2], bs[3], bs[4])
  local sobre_q = not desplegado and UI.dentro(bq[1], bq[2], bq[3], bq[4])
  blit_pieza((sobre_s and UI.pulsado) and "start_off" or "start_on", bs[1], bs[2])
  blit_pieza(sobre_q and "quitar_on" or "quitar_off", bq[1], bq[2])
  if clic and sobre_s then ride() end
  if clic and sobre_q then quitar() end

  -- lista desplegada (se abre hacia arriba, encima de todo)
  if desplegado then
    local nt = reaper.CountTracks(0)
    local FILA = 22
    local PIE = 42   -- barra de CANCELAR / OK
    local maxf = math.max(4, math.floor((cpy - 120 - PIE) / FILA))
    local nfl = math.min(nt, maxf)
    if UI.rueda ~= 0 then scroll_d = math.max(0, math.min(nt - nfl, scroll_d - UI.rueda / 120)) end
    local dy = cpy - nfl * FILA - 6 - PIE
    rect(cpx + 4, dy + 6, cpw, nfl * FILA + 6 + PIE, { 0, 0, 0 }, 0.45)
    rect(cpx, dy, cpw, nfl * FILA + 6 + PIE, { 14, 14, 15 }, 1)
    rect(cpx, dy, cpw, nfl * FILA + 6 + PIE, { 90, 90, 94 }, 1, false)
    local dentro_lista = UI.dentro(cpx, dy, cpw, nfl * FILA + 6 + PIE)
    -- CANCELAR / OK
    local py0 = dy + nfl * FILA + 6
    rect(cpx + 1, py0, cpw - 2, 1, { 90, 90, 94 })
    local bw, bh = 110, 28
    for k, b in ipairs({ { "CANCELAR", cpx + cpw / 2 - bw - 8 }, { "OK", cpx + cpw / 2 + 8 } }) do
      local bx, by = b[2], py0 + 7
      local sobre = UI.dentro(bx, by, bw, bh)
      rect(bx, by, bw, bh, k == 2 and { 255, 168, 40 } or { 40, 40, 44 }, k == 2 and (sobre and 0.35 or 0.22) or (sobre and 1 or 0.8))
      rect(bx, by, bw, bh, k == 2 and { 255, 168, 40 } or { 110, 110, 116 }, 1, false)
      texto(bx + bw / 2, by + bh / 2 + 1, b[1], k == 2 and "blanco15" or "gris15", "centro")
      if clic and sobre then
        if k == 1 then orden = orden_antes or orden; guardar_pistas(); estado = nil end
        desplegado = false; clic = false
      end
    end
    local yy = dy + 3
    for i = math.floor(scroll_d), math.floor(scroll_d) + nfl - 1 do
      local tr = reaper.GetTrack(0, i)
      if not tr then break end
      local gid = reaper.GetTrackGUID(tr)
      local on = marcada(gid)
      local sobre = UI.dentro(cpx, yy, cpw, FILA)
      if sobre then rect(cpx + 1, yy, cpw - 2, FILA, { 255, 255, 255 }, 0.06) end
      blit_pieza(on and "fila_on" or "fila_off", cpx + 6, yy + 1)
      local c = reaper.GetTrackColor(tr)
      if c ~= 0 then local r, gg, b = reaper.ColorFromNative(c); rect(cpx + 36, yy + 4, 3, 14, { r, gg, b }) end
      texto(cpx + 46 + reaper.GetTrackDepth(tr) * 10, yy + FILA / 2 + 1, select(2, reaper.GetTrackName(tr)), on and "blanco15" or "gris15", nil, cpw - 100)
      texto(cpx + cpw - 8, yy + FILA / 2 + 1, reaper.CountTrackMediaItems(tr) .. " it.", "gris12", "der")
      if clic and sobre then
        if on then table.remove(orden, on); estado = nil
        elseif #orden < MAX_PISTAS then orden[#orden + 1] = gid; estado = nil
        else estado = "MÁXIMO 4 PISTAS" end
        guardar_pistas(); clic = false
      end
      yy = yy + FILA
    end
    if clic and not dentro_lista and not sobre_campo then desplegado = false; clic = false end
  end
  if clic and sobre_campo then
    desplegado = not desplegado; scroll_d = 0
    if desplegado then orden_antes = {}; for i, g in ipairs(orden) do orden_antes[i] = g end end
  end
  -- cajetín de presets (amarillo claro) y su lista
  local AM, BORDE_AM = { 255, 178, 70 }, { 150, 90, 20 }   -- naranja del piloto
  local sobre_pb = UI.dentro(PB[1], PB[2], PB[3], PB[4])
  rect(PB[1], PB[2], PB[3], PB[4], AM, (sobre_pb or desp_pre) and 0.45 or 0.28)   -- cajetín sutil
  rect(PB[1], PB[2], PB[3], PB[4], AM, 0.55, false)
  local actual = preset_actual()
  texto(PB[1] + PB[3] / 2 - 6, PB[2] + PB[4] / 2 + 1, actual or "PRESETS", "ambar12", "centro", PB[3] - 30)
  col({ 255, 178, 70 })
  local tx, ty = PB[1] + PB[3] - 14, PB[2] + PB[4] / 2
  gfx.triangle((tx - 4) * S, (ty - 2) * S, (tx + 4) * S, (ty - 2) * S, tx * S, (ty + 3) * S)
  zona("presets", PB[1], PB[2], PB[3], PB[4], "PRESETS: ajustes ya hechos para cada tipo de voz, guitarra o bajo. Elige uno y luego retoca las perillas si quieres.")
  if desp_pre then
    local lx, ly, lw, lh = lista_pre[1], lista_pre[2], lista_pre[3], lista_pre[4]
    rect(lx + 3, ly + 4, lw, lh, { 0, 0, 0 }, 0.35)
    rect(lx, ly, lw, lh, AM, 0.88)   -- un poco transparente
    rect(lx, ly, lw, lh, BORDE_AM, 1, false)
    for k, p in ipairs(PRESETS) do
      local yy = ly + 4 + (k - 1) * PFILA
      if p.grupo then
        texto(lx + 10, yy + PFILA / 2, p.grupo, "nota12")
        rect(lx + 10, yy + PFILA - 3, lw - 20, 1, BORDE_AM, 0.6)
      else
        local on = p.n == actual
        if on or UI.dentro(lx, yy, lw, PFILA) then rect(lx + 2, yy, lw - 4, PFILA, { 255, 255, 255 }, on and 0.35 or 0.2) end
        texto(lx + 22, yy + PFILA / 2 + 1, p.n, "nota12")
      end
    end
  end
  selector_zoom(UI.clic)
  UI.aviso(texto)
  dibujar_ayuda()

  local ch = UI.terminar()
  if ch == 13 and desplegado then desplegado = false; ch = 0
  elseif ch == 13 then ride() end
  if ch == 27 and desp_pre then desp_pre = false; ch = 0 end
  if ch == 27 and desplegado then orden = orden_antes or orden; guardar_pistas(); desplegado = false; ch = 0 end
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
