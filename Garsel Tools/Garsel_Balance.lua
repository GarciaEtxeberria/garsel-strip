-- @description Garsel Balance + EQ Match: compara volumen y tono de cada instrumento con otra mezcla y manda la corrección a GarselStrip
-- @version 2.0
-- @changelog EQ Match: curva de cada instrumento, corrección con 5 puntos y envío al módulo EQ MATCH de GarselStrip.
-- @author Garsel Audio
-- @about
--   # Garsel Balance + EQ Match
--   Mide cuánto suena cada instrumento respecto a los demás y qué curva de tono tiene, y lo compara con un preset de estilo.
--   1. Asigna a cada elemento su bus o sus pistas (pincha en "Elegir pista…" o en la flecha).
--   2. Pon el cursor en el estribillo y pulsa MEDIR: suena hasta 1 minuto y se mide justo ese trozo. MEDIR otra vez = terminar antes.
--   3. Elige arriba el PRESET de tu estilo: es el promedio de varias canciones ya medidas.
--   4. El botón EQ de cada fila abre EQ Match con ese instrumento: ajusta CANTIDAD y pulsa LINK GARSEL STRIP. La luz se apaga si editas esa EQ en el strip.
--   Orden recomendado: primero EQ Match, después MEDIR otra vez y al final los volúmenes.
--   - Lo más fiable es asignar buses. Con varias pistas sueltas el volumen es aproximado (~).
--   - No se cuenta lo que haya en el máster ni los plugins de un bus superior al elegido.
--   - EQ Match necesita GarselStrip 3.28 o posterior.

do local d = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""; local ok, ins = pcall(dofile, d .. "Garsel_Iconos.lua"); if ok and type(ins) == "function" then pcall(ins, d) end end -- iconos de barra

local NOMBRE = "Garsel · Balance"
local EXT = "GarselBalance"

---------------------------------------------------------------------------
-- NÚCLEO (sin API de REAPER; se puede probar fuera)
---------------------------------------------------------------------------
local Core = {}
Core.MARGEN = 1.0      -- por debajo de esta diferencia (dB) está BIEN
Core.SILENCIO = -70    -- LUFS: por debajo no hay señal

local QUITA = { ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
  ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n" }
-- nombre sin tildes, mayúsculas ni signos: "Guitarras_L" -> "guitarras l"
function Core.clave(s)
  s = s:gsub("[\xC3][\x80-\xBF]", QUITA):lower():gsub("[^%w]+", " ")
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- suma de sonoridades (señales distintas entre sí): energía
function Core.sumar(t)
  local s = 0
  for _, l in ipairs(t) do if l > Core.SILENCIO then s = s + 10 ^ (l / 10) end end
  return s > 0 and 10 * math.log(s, 10) or nil
end

local function decima(x) return math.floor(x * 10 + 0.5) / 10 end
Core.decima = decima

-- mio / ref: { [clave] = LUFS }. Devuelve por elemento: yo, ref (relativos al ancla) y dif (+ = subir)
function Core.comparar(claves, ancla, mio, ref, zonas)
  local r, difs = {}, {}
  local a, b = mio[ancla], ref and ref[ancla]
  for _, c in ipairs(claves) do
    local e = {}
    if a and mio[c] then e.yo = decima(mio[c] - a) end
    if b and ref[c] then e.ref = decima(ref[c] - b) end
    if e.yo and e.ref and c ~= ancla then
      e.dif = decima(e.ref - e.yo)
      e.bien = math.abs(e.dif) < math.max(Core.MARGEN, zonas and zonas[c] or 0)
      difs[#difs + 1] = e.dif
    end
    r[c] = e
  end
  -- si casi todo pide lo mismo, lo que está descolocado es el ancla
  local aviso
  if #difs >= 3 then
    local mas, menos = 0, 0
    for _, d in ipairs(difs) do if d >= Core.MARGEN then mas = mas + 1 elseif d <= -Core.MARGEN then menos = menos + 1 end end
    table.sort(difs)
    local n = #difs
    local med = n % 2 == 1 and difs[(n + 1) / 2] or (difs[n / 2] + difs[n / 2 + 1]) / 2
    if mas >= n - 1 and menos == 0 then aviso = decima(med) elseif menos >= n - 1 and mas == 0 then aviso = decima(med) end
  end
  return r, aviso   -- aviso > 0: el ancla está alta; < 0: está baja
end

-- referencia <-> texto (v2: tambien la curva de cada elemento; las v1 se siguen leyendo)
function Core.a_texto(r)
  local t = { "GARSEL BALANCE 2", "nombre=" .. r.nombre, "fecha=" .. (r.fecha or ""), "tramo=" .. (r.tramo or "") }
  for _, e in ipairs(r.elementos) do
    t[#t + 1] = (string.format("e=%.2f", e.lufs):gsub(",", ".")) .. "=" .. e.nombre
    if e.zona then t[#t + 1] = (string.format("z=%.2f", e.zona):gsub(",", ".")) end   -- cuánto varía entre las canciones del preset (± dB)
    if e.curva then
      local c = {}
      for k, v in ipairs(e.curva) do c[k] = tostring(math.floor(v * 10 + 0.5)) end
      t[#t + 1] = "c=" .. table.concat(c, " ")
    end
  end
  return table.concat(t, "\n") .. "\n"
end
function Core.de_texto(s)
  if not s or not s:match("^GARSEL BALANCE [12]") then return nil end
  local r = { nombre = "?", elementos = {}, lufs = {}, curvas = {}, zonas = {} }
  local ult
  for l in s:gmatch("[^\r\n]+") do
    local k, v = l:match("^(%a+)=(.*)$")
    if k == "nombre" or k == "fecha" or k == "tramo" then r[k] = v
    elseif k == "e" then
      local n, nom = v:match("^(-?[%d%.]+)=(.+)$")
      n = tonumber(n)
      ult = nil
      if n then ult = Core.clave(nom); r.elementos[#r.elementos + 1] = { nombre = nom, lufs = n }; r.lufs[ult] = n end
    elseif k == "z" and ult then r.zonas[ult] = tonumber(v)
    elseif k == "c" and ult then
      local c = {}
      for x in v:gmatch("-?%d+") do c[#c + 1] = tonumber(x) / 10 end
      if #c == Core.NB then r.curvas[ult] = c end
    end
  end
  return #r.elementos > 0 and r or nil
end
function Core.archivo(nombre)
  local n = nombre:gsub('[%c\\/:%*%?"<>|]', " "):gsub("%s+", " "):gsub("^[%s%.]+", ""):gsub("[%s%.]+$", "")
  return n
end


---------------------------------------------------------------------------
-- NÚCLEO DE TONO: curvas, corrección y ajuste a los 5 puntos de EQ MATCH
---------------------------------------------------------------------------
Core.NB = 60                       -- bandas entre 25 Hz y 20 kHz (unas 6 por octava)
Core.F = {}
for i = 1, Core.NB do Core.F[i] = 25 * 800 ^ ((i - 1) / (Core.NB - 1)) end
Core.TOPE = 6                      -- corrección máxima (dB)

-- abre un WAV (16/24/32 bits, 32/64 flotante): { sr, ch, n, leer(desde, cuantas) -> L, R }
function Core.wav(ruta)
  local f = io.open(ruta, "rb"); if not f then return nil end
  local cab = f:read(12)
  if not cab or #cab < 12 or cab:sub(9, 12) ~= "WAVE" then f:close(); return nil end
  local w, ds64 = { f = f }, nil
  while true do
    local h = f:read(8); if not h or #h < 8 then break end
    local id, tam = string.unpack("<c4I4", h)
    if id == "ds64" then local d = f:read(tam); ds64 = select(2, string.unpack("<I8I8", d)); if tam % 2 == 1 then f:read(1) end
    elseif id == "fmt " then
      local d = f:read(tam); if tam % 2 == 1 then f:read(1) end
      w.fmt, w.ch, w.sr, _, w.bloque, w.bits = string.unpack("<I2I2I4I4I2I2", d)
      if w.fmt == 0xFFFE and #d >= 26 then w.fmt = string.unpack("<I2", d, 25) end
    elseif id == "data" then
      w.ini = f:seek()
      if tam == 0xFFFFFFFF then tam = ds64 or (f:seek("end") - w.ini) end
      w.n = w.bloque and math.floor(tam / w.bloque)
      break
    else f:seek("cur", tam + tam % 2) end
  end
  local cod = w.fmt == 3 and (w.bits == 64 and "d" or "f") or w.fmt == 1 and ({ [16] = "i2", [24] = "i3", [32] = "i4" })[w.bits]
  if not cod or not w.n or w.n < 1 then f:close(); return nil end
  local esc = w.fmt == 1 and 1 / 2 ^ (w.bits - 1) or 1
  function w.leer(desde, cuantas)
    f:seek("set", w.ini + desde * w.bloque)
    local s = f:read(cuantas * w.bloque) or ""
    local L, R, pos, un = {}, {}, 1, math.floor(#s / w.bloque)
    local formato = "<" .. cod:rep(w.ch)
    for i = 1, un do
      local a, b = string.unpack(formato, s, pos)
      L[i] = a * esc; R[i] = w.ch > 1 and b * esc or L[i]
      pos = pos + w.bloque
    end
    for i = un + 1, cuantas do L[i] = 0; R[i] = 0 end
    return L, R
  end
  function w.cerrar() f:close() end
  return w
end

-- energía por banda (dB). fft(t, N): transforma la tabla compleja t = {re, im, re, im...}
local VENT = 8192
function Core.espectro(w, fft)
  local N, ventana = VENT, {}
  for i = 1, N do ventana[i] = 0.5 - 0.5 * math.cos(2 * math.pi * (i - 0.5) / N) end
  local nv = math.max(1, math.min(120, math.floor(w.n / (N / 2))))
  local paso = nv > 1 and (w.n - N) / (nv - 1) or 0
  local vs, maxe = {}, 0
  for v = 0, nv - 1 do
    local L, R = w.leer(math.max(0, math.floor(v * paso)), N)
    local t, e = {}, 0
    for i = 1, N do
      local a, b = L[i] * ventana[i], R[i] * ventana[i]
      t[2 * i - 1] = a; t[2 * i] = b; e = e + a * a + b * b
    end
    if e > 1e-9 then
      t = fft(t, N)
      -- L va en la parte real y R en la imaginaria: |Z(k)|² + |Z(N-k)|² = 2(|L|² + |R|²)
      local p = {}
      for k = 1, N / 2 - 1 do
        local i, j = 2 * k + 1, 2 * (N - k) + 1
        p[k] = (t[i] * t[i] + t[i + 1] * t[i + 1] + t[j] * t[j] + t[j + 1] * t[j + 1]) * 0.5
      end
      vs[#vs + 1] = { e = e, p = p }
      if e > maxe then maxe = e end
    end
  end
  if maxe <= 0 then return nil end
  local suma, usadas = {}, 0
  for k = 1, N / 2 - 1 do suma[k] = 0 end
  for _, v in ipairs(vs) do if v.e > maxe * 0.001 then   -- los silencios (30 dB por debajo) no cuentan
    usadas = usadas + 1
    for k = 1, N / 2 - 1 do suma[k] = suma[k] + v.p[k] end
  end end
  local ac = { [0] = 0 }
  for k = 1, N / 2 - 1 do ac[k] = ac[k - 1] + suma[k] / usadas end
  local function hasta(x)   -- energía acumulada hasta el bin x (con decimales)
    x = math.max(0, math.min(N / 2 - 1, x)); local i = math.floor(x)
    return ac[i] + (i < N / 2 - 1 and (ac[i + 1] - ac[i]) * (x - i) or 0)
  end
  local c, r = {}, 800 ^ (0.5 / (Core.NB - 1))
  for i = 1, Core.NB do
    local bin = Core.F[i] * N / w.sr
    c[i] = 10 * math.log(math.max(1e-15, hasta(bin * r + 0.5) - hasta(bin / r + 0.5)), 10)
  end
  return c
end

function Core.suavizar(c, sigma)
  local r = {}
  for i = 1, #c do
    local s, p = 0, 0
    for j = math.max(1, i - 12), math.min(#c, i + 12) do
      local g = math.exp(-0.5 * ((j - i) / sigma) ^ 2); s = s + c[j] * g; p = p + g
    end
    r[i] = s / p
  end
  return r
end

-- respuesta (dB) en f de un filtro. tipo: 0 campana, 1 estante graves, 2 estante agudos (igual que en EQ MATCH)
function Core.filtro(tipo, f0, db, q, f)
  if db == 0 then return 0 end
  local A, r2 = 10 ^ (db / 40), (f / f0) ^ 2
  local n, d
  if tipo == 0 then n = (1 - r2) ^ 2 + r2 * A * A / (q * q); d = (1 - r2) ^ 2 + r2 / (A * A * q * q)
  elseif tipo == 1 then n = A * A * ((A - r2) ^ 2 + A * r2 / (q * q)); d = (1 - A * r2) ^ 2 + A * r2 / (q * q)
  else n = A * A * ((1 - A * r2) ^ 2 + A * r2 / (q * q)); d = (A - r2) ^ 2 + A * r2 / (q * q) end
  return 10 * math.log(n / d, 10)
end
function Core.respuesta(puntos, cant)
  local r = {}
  for i = 1, Core.NB do
    r[i] = 0
    for _, p in ipairs(puntos) do if p.on then r[i] = r[i] + Core.filtro(p.tipo, p.f, p.g * cant, p.tipo == 0 and p.q or 0.7071, Core.F[i]) end end
  end
  return r
end

-- corrección que lleva mi curva hacia la objetivo: solo la forma, sin el volumen.
-- Donde mi pista (o la referencia) casi no tiene señal, no se corrige.
function Core.correccion(mia, ref, ancha)
  local s = ancha and 3.5 or 1.8
  local a, b = Core.suavizar(mia, s), Core.suavizar(ref, s)
  local ma, mb = -999, -999
  for i = 1, #a do ma = math.max(ma, a[i]); mb = math.max(mb, b[i]) end
  local w, sd, sw = {}, 0, 0
  for i = 1, #a do
    local x = math.min(a[i] - ma, b[i] - mb)          -- 0 en lo mas fuerte
    w[i] = math.max(0, math.min(1, (x + 42) / 14))    -- 1 hasta -28 dB, 0 desde -42
    sd = sd + (b[i] - a[i]) * w[i]; sw = sw + w[i]
  end
  if sw < 3 then return nil end
  local des, c = sd / sw, {}
  for i = 1, #a do c[i] = math.max(-Core.TOPE, math.min(Core.TOPE, (b[i] - a[i] - des))) * w[i] end
  return c, w, a, b, des
end

-- ajusta 5 puntos a la corrección c (pesos w). Prueba con y sin estantes en los extremos.
function Core.ajustar(c, w)
  local NB, F = Core.NB, Core.F
  local mejor, mejor_e
  for combo = 0, 3 do
    local tipos = { combo % 2 == 1 and 1 or 0, 0, 0, 0, combo >= 2 and 2 or 0 }
    local P, resp, total = {}, {}, {}
    for i = 1, NB do total[i] = 0 end
    local function curva(p) local r = {}; for i = 1, NB do r[i] = Core.filtro(p.tipo, p.f, p.g, p.q, F[i]) end; return r end
    local function coste(t) local e = 0; for i = 1, NB do e = e + (0.15 + w[i]) * (t[i] - c[i]) ^ 2 end; return e end
    local function poner(k, p)
      local n, t = curva(p), {}
      for i = 1, NB do t[i] = total[i] - (resp[k] and resp[k][i] or 0) + n[i] end
      return n, t
    end
    -- arranque: estantes con el valor de su extremo; campanas donde mas falta queda
    local orden = { 1, 5, 2, 3, 4 }
    for _, k in ipairs(orden) do
      local p = { tipo = tipos[k], q = 0.7071 }
      if p.tipo == 1 then p.f = 120; p.g = c[6] * 0.8 elseif p.tipo == 2 then p.f = 7000; p.g = c[NB - 6] * 0.8
      else
        local bi, bv = 30, 0
        for i = 1, NB do local v = math.abs(c[i] - total[i]) * w[i]; if v > bv then bi, bv = i, v end end
        p.f = F[bi]; p.g = c[bi] - total[bi]; p.q = 1.2
      end
      P[k] = p; resp[k], total = poner(k, p)
    end
    local e = coste(total)
    local pg, pf, pq = 1.5, 0.35, 0.4
    for _ = 1, 45 do
      for k = 1, 5 do
        local function probar(campo, valor)
          local p = { tipo = P[k].tipo, f = P[k].f, g = P[k].g, q = P[k].q }
          p[campo] = valor
          local n, t = poner(k, p)
          local e2 = coste(t)
          if e2 < e then P[k], resp[k], total, e = p, n, t, e2; return true end
        end
        local p = P[k]
        local _ = probar("g", math.min(12, p.g + pg)) or probar("g", math.max(-12, p.g - pg)); p = P[k]
        local fa, fb = p.tipo == 2 and 2000 or 30, p.tipo == 1 and 500 or p.tipo == 2 and 12000 or 16000
        _ = probar("f", math.min(fb, p.f * 2 ^ pf)) or probar("f", math.max(fa, p.f / 2 ^ pf)); p = P[k]
        if p.tipo == 0 then _ = probar("q", math.min(5, p.q * 2 ^ pq)) or probar("q", math.max(0.4, p.q / 2 ^ pq)) end
      end
      pg, pf, pq = pg * 0.92, pf * 0.92, pq * 0.92
    end
    e = e + combo * 0.01
    -- de grave a agudo siempre: no vale un estante que quede en medio de las campanas (combo 0 no lleva estantes)
    for k = 2, 4 do if P[1].tipo == 1 and P[k].f < P[1].f or P[5].tipo == 2 and P[k].f > P[5].f then e = math.huge end end
    if not mejor_e or e < mejor_e then mejor, mejor_e = P, e end
  end
  -- ordena las campanas por frecuencia sin mover los estantes de su sitio
  local ini, fin, camp = {}, {}, {}
  for _, p in ipairs(mejor) do if p.tipo == 1 then ini[1] = p elseif p.tipo == 2 then fin[1] = p else camp[#camp + 1] = p end end
  table.sort(camp, function(x, y) return x.f < y.f end)
  local r = {}
  for _, t in ipairs({ ini, camp, fin }) do for _, p in ipairs(t) do p.on = math.abs(p.g) >= 0.4; r[#r + 1] = p end end
  local err, n = 0, Core.respuesta(r, 1)
  for i = 1, NB do if w[i] > 0.5 then err = math.max(err, math.abs(n[i] - c[i])) end end
  return r, err
end

-- valores de los 26 mandos (0..1) del módulo EQ MATCH y vuelta
local L1000, L40 = math.log(1000), math.log(40)
function Core.a_mandos(puntos, cant)
  local v = { [0] = cant, 0.5, 0, 1 }
  local sh = 0
  for k = 1, 5 do
    local p, b = puntos[k], 4 + (k - 1) * 4
    v[b] = p.on and 1 or 0
    v[b + 1] = math.max(0, math.min(1, math.log(p.f / 20) / L1000))
    v[b + 2] = math.max(0, math.min(1, (p.g + 15) / 30))
    v[b + 3] = math.max(0, math.min(1, math.log((p.tipo == 0 and p.q or 1) / 0.3) / L40))
    if p.tipo == 1 then sh = sh + 1 elseif p.tipo == 2 then sh = sh + 2 end
  end
  v[24] = sh / 3; v[25] = 1
  return v
end
function Core.de_mandos(v)
  local r, sh = {}, math.floor(v[24] * 3 + 0.5)
  for k = 1, 5 do
    local b = 4 + (k - 1) * 4
    r[k] = { on = v[b] > 0.5, f = 20 * 1000 ^ v[b + 1], g = v[b + 2] * 30 - 15, q = 0.3 * 40 ^ v[b + 3],
      tipo = (k == 1 and sh % 2 == 1) and 1 or (k == 5 and sh >= 2) and 2 or 0 }
  end
  return r
end

if not reaper then return Core end

---------------------------------------------------------------------------
-- DATOS DEL PROYECTO
---------------------------------------------------------------------------
local DIR = debug.getinfo(1, "S").source:sub(2):match("^(.*[/\\])") or ""
local UI = dofile(DIR .. "Garsel_UI.lua")
local P = dofile(DIR .. "Garsel_Autogain_piel.lua")      -- letras, botones y perilla de la familia
local DIR_REF = reaper.GetResourcePath() .. "/Data/GarselBalance/"
local DIR_TMP = DIR_REF .. "tmp"
local MAX_FILAS = 9
local MOD, VER_STRIP = 21, 328     -- módulo EQ MATCH y versión de GarselStrip que lo trae

if reaper.set_action_options then reaper.set_action_options(1) end
local _, _, SEC, CMD = reaper.get_action_context()
reaper.SetToggleCommandState(SEC, CMD, 1)
reaper.RefreshToolbar2(SEC, CMD)
reaper.gmem_attach("GarselStrip")

local filas = {}       -- { nombre, pistas = {guid...} }
local ancla = "voz"
local sel = nil        -- elemento elegido en EQ Match (clave)
local cant = {}        -- CANTIDAD de cada elemento antes de mandarlo (0..1)
local ref, refs = nil, {}
local medida = nil     -- { lufs, aprox, callados, suena = {clave=curva}, cruda = {clave=curva}, vieja = {clave=true}, tramo, hora }
local calculo = {}     -- corrección ya calculada: calculo[clave] = { ref, medida, ... }
local midiendo, estado, proyecto = nil, nil, nil
local escucha = nil                 -- { a, b }: trozo que va sonando mientras se escucha
local abierto = reaper.GetExtState(EXT, "eqmatch") == "1"

local function guardar()
  local t = {}
  for _, f in ipairs(filas) do t[#t + 1] = f.nombre .. "\t" .. table.concat(f.pistas, ",") end
  reaper.SetProjExtState(0, EXT, "filas", table.concat(t, "\n"))
  reaper.SetProjExtState(0, EXT, "ancla", ancla)
end

local function todas_las_pistas()
  local t, por = {}, {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local _, nombre = reaper.GetTrackName(tr)
    local p = { tr = tr, id = reaper.GetTrackGUID(tr), nombre = nombre, nivel = reaper.GetTrackDepth(tr),
      muda = reaper.GetMediaTrackInfo_Value(tr, "B_MUTE") ~= 0, num = i + 1 }
    t[#t + 1] = p; por[p.id] = p
  end
  return t, por
end

local function fila_de(clave)
  for i, f in ipairs(filas) do if Core.clave(f.nombre) == clave then return f, i end end
end

-- pistas de un elemento, sin contar dos veces las que ya van dentro de otra elegida
local function pistas_de(f, por)
  local dentro, r = {}, {}
  for _, g in ipairs(f.pistas) do dentro[g] = true end
  for _, g in ipairs(f.pistas) do
    local p = por[g]
    if p then
      local padre, repetida = reaper.GetParentTrack(p.tr), false
      while padre do
        if dentro[reaper.GetTrackGUID(padre)] then repetida = true; break end
        padre = reaper.GetParentTrack(padre)
      end
      if not repetida then r[#r + 1] = p end
    end
  end
  return r
end

local function olvidar_medida() medida = nil; calculo = {} end

local function cargar_proyecto()
  proyecto = reaper.EnumProjects(-1)
  filas, midiendo, estado, sel, cant = {}, nil, nil, nil, {}
  escucha = nil
  olvidar_medida()
  local _, s = reaper.GetProjExtState(0, EXT, "filas")
  for l in (s or ""):gmatch("[^\n]+") do
    local nombre, ids = l:match("^([^\t]+)\t?(.*)$")
    if nombre and #filas < MAX_FILAS then
      local f = { nombre = nombre, pistas = {} }
      for g in ids:gmatch("[^,]+") do f.pistas[#f.pistas + 1] = g end
      filas[#filas + 1] = f
    end
  end
  local _, a = reaper.GetProjExtState(0, EXT, "ancla")
  ancla = (a and a ~= "") and a or "voz"
  if #filas == 0 then
    for _, n in ipairs({ "Bombo", "Caja", "Timbales", "Aéreos", "Bajo", "Guitarras", "Voz", "Coros" }) do filas[#filas + 1] = { nombre = n, pistas = {} } end
  end
  if not fila_de(ancla) then ancla = Core.clave(filas[1].nombre) end
end

---------------------------------------------------------------------------
-- PRESETS: un archivo balance_preset_<estilo>.txt por estilo, junto a este script (llegan con ReaPack)
---------------------------------------------------------------------------
local function leer(ruta)
  local f = io.open(ruta, "rb"); if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

local function cargar_refs(elegido)
  refs = {}
  local dir = DIR:gsub("[/\\]$", "")
  reaper.EnumerateFiles(dir, -1)   -- olvida el listado anterior
  local i = 0
  while true do
    local n = reaper.EnumerateFiles(dir, i)
    if not n then break end
    i = i + 1
    if n:match("^balance_preset_.*%.txt$") then
      local r = Core.de_texto(leer(DIR .. n))
      if r then refs[#refs + 1] = r end
    end
  end
  table.sort(refs, function(a, b) return a.nombre:lower() < b.nombre:lower() end)
  ref = refs[1]; calculo = {}
  for _, r in ipairs(refs) do if r.nombre == elegido then ref = r end end
end
local function elegir_ref(r)
  ref = r; calculo = {}
  reaper.SetExtState(EXT, "preset", r.nombre, true)
end

---------------------------------------------------------------------------
-- GARSELSTRIP: buscar, crear y mover el módulo EQ MATCH
-- Mandos del plugin: cada ranura ocupa 31 (tipo, on, auto gain, delta, preset y 26 valores); el 248 es POWER
---------------------------------------------------------------------------
local function es_strip(tr, fx)
  local ok, id = reaper.TrackFX_GetNamedConfigParm(tr, fx, "fx_ident")
  if ok and id:lower():find("garselstrip.jsfx", 1, true) then return true end
  local _, n = reaper.TrackFX_GetFXName(tr, fx, "")
  return (n or ""):lower():find("garsel strip", 1, true) ~= nil
end
-- puede haber varias copias de GarselStrip instaladas: ¿la que usa este plugin trae el módulo EQ MATCH?
local con_modulo = {}
local function tiene_modulo(tr, fx)
  local ok, id = reaper.TrackFX_GetNamedConfigParm(tr, fx, "fx_ident")
  if not ok or id == "" then return true end
  if con_modulo[id] == nil then
    local f = io.open(reaper.GetResourcePath() .. "/Effects/" .. id, "rb")
    con_modulo[id] = not f or f:read("*a"):find("EQ MATCH", 1, true) ~= nil
    if f then f:close() end
  end
  return con_modulo[id]
end
local function par(tr, fx, i) return (reaper.TrackFX_GetParam(tr, fx, i)) end

-- módulos EQ MATCH creados por esta herramienta (marca MATCH encendida) y último strip con sitio
local function mirar_pista(tr)
  local mods, sitio = {}, nil
  for fx = 0, reaper.TrackFX_GetCount(tr) - 1 do
    if es_strip(tr, fx) and tiene_modulo(tr, fx) then
      local libre
      for r = 0, 7 do
        local t = math.floor(par(tr, fx, r * 31) + 0.5)
        if t == 0 then libre = r; break end
        if t == MOD and par(tr, fx, r * 31 + 30) > 0.5 then
          mods[#mods + 1] = { fx = fx, r = r,
            on = par(tr, fx, r * 31 + 1) > 0.5 and par(tr, fx, 248) > 0.5 and reaper.TrackFX_GetEnabled(tr, fx) }
        end
      end
      sitio = libre and { fx = fx, r = libre } or nil     -- solo cuenta el último strip de la pista
    end
  end
  return mods, sitio
end
local function leer_modulo(tr, m)
  local v = {}
  for k = 0, 25 do v[k] = par(tr, m.fx, m.r * 31 + 5 + k) end
  return v
end

-- estado de cada elemento (se mira 4 veces por segundo): cantidad del módulo ya mandado
-- y si sigue vinculado: los mandos están tal como los dejó esta herramienta (AMOUNT no cuenta, va a la par con CANTIDAD)
local mandado, mandado_t = {}, -1
local Vinculo = { ok = {}, hasta = 0 }
function Vinculo.leer(tr, m)
  local v, t = leer_modulo(tr, m), {}
  for k = 1, 25 do t[k] = string.format("%.4f", v[k]) end
  return table.concat(t, " ")
end
function Vinculo.guardar(tr, m) reaper.SetProjExtState(0, EXT, "vinculo" .. reaper.GetTrackGUID(tr), Vinculo.leer(tr, m)) end
function Vinculo.intacto(tr, m)
  if not m.on then return false end
  local _, g = reaper.GetProjExtState(0, EXT, "vinculo" .. reaper.GetTrackGUID(tr))
  if not g or g == "" then return false end
  local a = g:gmatch("%S+")
  for x in Vinculo.leer(tr, m):gmatch("%S+") do
    if math.abs((tonumber(a()) or 9) - tonumber(x)) > 0.0015 then return false end
  end
  return true
end
local function mirar_mandados(ya)
  local t = reaper.time_precise()
  if not ya and t - mandado_t < 0.25 then return end
  mandado_t = t; mandado = {}; Vinculo.ok = {}
  local _, por = todas_las_pistas()
  for _, f in ipairs(filas) do
    local c, ps, bien = Core.clave(f.nombre), pistas_de(f, por), true
    for _, p in ipairs(ps) do
      local m = mirar_pista(p.tr)[1]
      if m then
        mandado[c] = mandado[c] or par(p.tr, m.fx, m.r * 31 + 5)
        -- recién añadido: se apunta cómo lo ha dejado el plugin al redondear sus valores
        if Vinculo.c == c and t < Vinculo.hasta then Vinculo.guardar(p.tr, m) end
      end
      bien = bien and m ~= nil and Vinculo.intacto(p.tr, m)
    end
    Vinculo.ok[c] = #ps > 0 and bien
  end
end
local function cantidad(c) return mandado[c] or cant[c] or 0.5 end
local function poner_cantidad(c, v)
  if not mandado[c] then cant[c] = v; return end
  local _, por = todas_las_pistas()
  for _, p in ipairs(pistas_de(fila_de(c), por)) do
    for _, m in ipairs((mirar_pista(p.tr))) do reaper.TrackFX_SetParam(p.tr, m.fx, m.r * 31 + 5, v) end
  end
  mandado[c] = v
  if medida then medida.vieja[c] = true end
end

-- corrección del elemento c respecto a la referencia (se calcula una vez)
local function corregir(c)
  local k = calculo[c]
  if k and k.ref == ref and k.medida == medida then return k end
  k = { ref = ref, medida = medida }
  calculo[c] = k
  local mia, obj = medida and medida.cruda[c], ref and ref.curvas[c]
  if mia and obj then
    local corr, w, a, b, des = Core.correccion(mia, obj, c == "voz" or c == "coros")
    if corr then
      k.puntos, k.err = Core.ajustar(corr, w)
      k.mia, k.w = a, w
      k.obj = {}
      for i = 1, Core.NB do k.obj[i] = b[i] - des end
    end
  end
  return k
end

local revisar_version = nil
local NOMBRES_FX = { "JS: Garsel Strip", "JS: Garsel Strip/GarselStrip/GarselStrip.jsfx", "JS: GarselStrip/GarselStrip.jsfx", "Garsel Strip", "GarselStrip.jsfx" }
local antiguo = false
local function anadir_strip(tr)
  antiguo = false
  for _, n in ipairs(NOMBRES_FX) do
    local fx = reaper.TrackFX_AddByName(tr, n, false, -1)
    if fx >= 0 then
      if es_strip(tr, fx) then
        if tiene_modulo(tr, fx) then return fx end
        antiguo = true
      end
      reaper.TrackFX_Delete(tr, fx)
    end
  end
end

-- escribe la corrección en una pista. Si ya había un EQ MATCH de esta herramienta, lo actualiza (la curva se mide
-- siempre sin contar esa corrección, así que nunca se suman dos)
local function mandar_a_pista(tr, puntos, q)
  local mods, sitio = mirar_pista(tr)
  local m = mods[1]
  if not m then
    if not sitio then
      local fx = anadir_strip(tr)
      if not fx then return nil end
      sitio = { fx = fx, r = 0 }
    end
    m = sitio
    local b = m.r * 31
    for i, v in ipairs({ MOD, 1, 0, 0, 0 }) do reaper.TrackFX_SetParam(tr, m.fx, b + i - 1, v) end
    m.nuevo = true
  end
  local v = Core.a_mandos(puntos, q)
  for k = 0, 25 do
    -- al actualizar se respetan OUTPUT, LOW CUT y HIGH CUT que haya puesto el usuario
    if m.nuevo or k == 0 or k >= 4 then reaper.TrackFX_SetParam(tr, m.fx, m.r * 31 + 5 + k, v[k]) end
  end
  return m
end

-- manda la corrección del elemento c a su pista y abre la ventana de GarselStrip
local function mandar(c)
  local _, por = todas_las_pistas()
  local k, ps = corregir(c), pistas_de(fila_de(c), por)
  if not k.puntos or #ps == 0 then
    estado = not medida and "PRIMERO PULSA MEDIR" or not ref and "ELIGE UN PRESET" or "NO HAY CORRECCIÓN QUE AÑADIR"
    return
  end
  if #ps > 1 and reaper.MB(fila_de(c).nombre .. " tiene " .. #ps .. " pistas. Se pondrá la misma corrección en cada una.\n\nSi las tienes en un bus, es mejor asignar el bus.\n\n¿Sigo?", NOMBRE, 4) ~= 6 then return end
  reaper.Undo_BeginBlock()
  local q, primero = cantidad(c), nil
  for _, p in ipairs(ps) do
    local m = mandar_a_pista(p.tr, k.puntos, q)
    if m then primero = primero or { tr = p.tr, fx = m.fx } end
  end
  reaper.Undo_EndBlock("Garsel EQ Match: añadir a Garsel Strip", -1)
  Vinculo.c, Vinculo.hasta = c, reaper.time_precise() + 1
  mirar_mandados(true)
  if not primero then
    reaper.MB((antiguo and "Tu GarselStrip es anterior a la 3.28 y no tiene el módulo EQ MATCH." or "No encuentro GarselStrip en este REAPER.") .. "\n\nInstálalo o actualízalo con Extensions > ReaPack > Synchronize packages y vuelve a probar.", NOMBRE, 0)
    return
  end
  medida.vieja[c] = true
  revisar_version = reaper.time_precise() + 1.5
  -- si ya estaba abierta se cierra y se vuelve a abrir: así siempre sale delante de esta ventana
  reaper.TrackFX_Show(primero.tr, primero.fx, 2)
  reaper.TrackFX_Show(primero.tr, primero.fx, 3)
  estado = "VUELVE A MEDIR ANTES DE TOCAR VOLÚMENES"
end

---------------------------------------------------------------------------
-- MEDIR: REAPER saca cada pista a un WAV temporal (con plugins y fader) y aquí se leen volumen y curva
---------------------------------------------------------------------------
local ESCUCHA, MINIMO = 60, 8       -- segundos que se escuchan como mucho y como poco

-- faders de las carpetas por las que pasa la pista (dB), y si algo la silencia
local function camino(tr)
  local db, muda, corta = 0, reaper.GetMediaTrackInfo_Value(tr, "B_MUTE") ~= 0, false
  while true do
    local padre = reaper.GetParentTrack(tr)
    if not padre then break end
    if reaper.GetMediaTrackInfo_Value(tr, "B_MAINSEND") == 0 then corta = true; break end
    local v = reaper.GetMediaTrackInfo_Value(padre, "D_VOL")
    if v <= 0 or reaper.GetMediaTrackInfo_Value(padre, "B_MUTE") ~= 0 then muda = true; break end
    db = db + 20 * math.log(v, 10)
    tr = padre
  end
  return db, muda, corta
end

local function borrar_tmp()
  reaper.EnumerateFiles(DIR_TMP, -1)
  local t, i = {}, 0
  while true do local n = reaper.EnumerateFiles(DIR_TMP, i); if not n then break end; i = i + 1; if n:match("^gb_") then t[#t + 1] = n end end
  for _, n in ipairs(t) do os.remove(DIR_TMP .. "/" .. n) end
end

local NUMS = { RENDER_SETTINGS = 3, RENDER_BOUNDSFLAG = 0, RENDER_STARTPOS = 0, RENDER_ENDPOS = 0, RENDER_CHANNELS = 2, RENDER_SRATE = 0, RENDER_TAILFLAG = 0,
  RENDER_ADDTOPROJ = 0, RENDER_DITHER = 0, RENDER_NORMALIZE = 0 }
local TXTS = { RENDER_FILE = DIR_TMP, RENDER_PATTERN = "gb_$tracknumber", RENDER_FORMAT = "ZXZhdyAAAA==", RENDER_FORMAT2 = "" }   -- WAV 32 bits flotante
local function sacar_pistas(trs, desde, hasta)
  reaper.RecursiveCreateDirectory(DIR_TMP, 0)
  borrar_tmp()
  local selec, num, txt = {}, {}, {}
  for i = 0, reaper.CountSelectedTracks2(0, true) - 1 do selec[#selec + 1] = reaper.GetSelectedTrack2(0, i, true) end
  for k in pairs(NUMS) do num[k] = reaper.GetSetProjectInfo(0, k, 0, false) end
  for k in pairs(TXTS) do local _, s = reaper.GetSetProjectInfo_String(0, k, "", false); txt[k] = s or "" end
  reaper.PreventUIRefresh(1)
  local ok = pcall(function()
    NUMS.RENDER_STARTPOS, NUMS.RENDER_ENDPOS = desde, hasta
    for k, v in pairs(NUMS) do reaper.GetSetProjectInfo(0, k, v, true) end
    for k, v in pairs(TXTS) do reaper.GetSetProjectInfo_String(0, k, v, true) end
    for i, tr in ipairs(trs) do if i == 1 then reaper.SetOnlyTrackSelected(tr) else reaper.SetTrackSelected(tr, true) end end
    reaper.Main_OnCommand(42230, 0)   -- File: Render project, using the most recent render settings, auto-close render dialog
  end)
  -- pase lo que pase, los ajustes de render y la selección quedan como estaban
  for k, v in pairs(num) do reaper.GetSetProjectInfo(0, k, v, true) end
  for k, v in pairs(txt) do reaper.GetSetProjectInfo_String(0, k, v, true) end
  for _, tr in ipairs(trs) do reaper.SetTrackSelected(tr, false) end
  for _, tr in ipairs(selec) do reaper.SetTrackSelected(tr, true) end
  reaper.PreventUIRefresh(-1)
  if not ok then return {} end
  local r, i = {}, 0
  reaper.EnumerateFiles(DIR_TMP, -1)
  while true do
    local n = reaper.EnumerateFiles(DIR_TMP, i); if not n then break end
    i = i + 1
    local k = n:lower():match("^gb_0*(%d+).*%.wav$")
    if k then r[tonumber(k)] = DIR_TMP .. "/" .. n end
  end
  return r
end

-- LUFS integrado de un archivo. La función de REAPER da la ganancia para llegar a un nivel: con dos niveles
-- distintos se sabe si la da en veces o en dB
local function lufs_de(ruta)
  local src = reaper.PCM_Source_CreateFromFile(ruta)
  if not src then return nil end
  local a = reaper.CalculateNormalization(src, 0, 0, 0, 0)
  local b = reaper.CalculateNormalization(src, 0, -20, 0, 0)
  reaper.PCM_Source_Destroy(src)
  if not a or a ~= a or math.abs(a) == math.huge then return -150 end
  if a > 0 and b > 0 and math.abs(b / a - 0.1) < 0.01 then return -20 * math.log(a, 10) end
  if math.abs(a - b - 20) < 0.5 then return -a end
  return -150
end

local bufer
local function fft(t, N)
  if not bufer then bufer = reaper.new_array(2 * N) end
  bufer.copy(t, 1, 2 * N, 1)
  bufer.fft(N, true)
  return bufer.table(1, 2 * N)
end

-- MEDIR, paso 1: escuchar. Si no está sonando, le da al play desde el cursor
local function empezar_medida()
  if escucha then escucha.fin = true; return end
  if reaper.AnyTrackSolo(0) then estado = "QUITA EL SOLO DE LAS PISTAS ANTES DE MEDIR"; return end
  local _, por = todas_las_pistas()
  local hay = false
  for _, f in ipairs(filas) do if #pistas_de(f, por) > 0 then hay = true end end
  if not hay then estado = "ELIGE LAS PISTAS PINCHANDO EN CADA ELEMENTO"; return end
  if reaper.GetPlayState() & 1 == 0 then reaper.OnPlayButton() end
  estado = nil
  escucha = { espera = reaper.time_precise() }
end

-- paso 2: el trozo que ha sonado pasa a medirse
local function medir_trozo(a, b)
  escucha = nil
  reaper.OnStopButton()
  if b - a < MINIMO then estado = "DEJA SONAR AL MENOS " .. MINIMO .. " SEGUNDOS"; return end
  local _, por = todas_las_pistas()
  local cola = {}
  for _, f in ipairs(filas) do
    for _, p in ipairs(pistas_de(f, por)) do cola[#cola + 1] = { clave = Core.clave(f.nombre), nombre = f.nombre, tr = p.tr, num = p.num } end
  end
  midiendo = { cola = cola, i = -1, partes = {}, tonos = {}, crudos = {}, n = {}, a = a, b = b }
end

local function seguir_escucha()
  local e = escucha
  local sonando = reaper.GetPlayState() & 1 == 1
  if not e.a then
    if sonando then e.a = reaper.GetPlayPosition(); e.b = e.a
    elseif reaper.time_precise() - e.espera > 2 then escucha, estado = nil, "NO HA EMPEZADO A SONAR" end
    return
  end
  local p = reaper.GetPlayPosition()
  if not sonando or e.fin or p < e.b - 0.2 or p > e.b + 3 then   -- parado, terminado a mano, o ha saltado (bucle)
    medir_trozo(e.a, e.b); return
  end
  e.b = math.max(e.b, p)
  if e.b - e.a >= ESCUCHA then medir_trozo(e.a, e.a + ESCUCHA) end
end

local function sumar_curvas(t)
  if #t == 0 then return nil end
  local r = {}
  for i = 1, Core.NB do local s = 0; for _, c in ipairs(t) do s = s + 10 ^ (c[i] / 10) end; r[i] = 10 * math.log(s, 10) end
  return r
end

local function seguir_medida()
  local m = midiendo
  m.i = m.i + 1
  if m.i == 0 then
    local trs, ya = {}, {}
    for _, q in ipairs(m.cola) do if not ya[q.num] then ya[q.num] = true; trs[#trs + 1] = q.tr end end
    m.archivos = sacar_pistas(trs, m.a, m.b)
    if not next(m.archivos) then midiendo, estado = nil, "MEDIDA CANCELADA"; borrar_tmp() end
    return
  end
  local q = m.cola[m.i]
  if q then
    local c = q.clave
    m.partes[c] = m.partes[c] or {}; m.tonos[c] = m.tonos[c] or {}; m.crudos[c] = m.crudos[c] or {}
    if not reaper.ValidatePtr2(0, q.tr, "MediaTrack*") then midiendo, estado = nil, "MEDIDA CANCELADA: HA CAMBIADO EL PROYECTO"; borrar_tmp(); return end
    local db, muda, corta = camino(q.tr)
    m.n[c] = (m.n[c] or 0) + (corta and 2 or 1)
    local ruta = m.archivos[q.num]
    if not muda and ruta then
      local l = lufs_de(ruta)
      if l and l > Core.SILENCIO then
        table.insert(m.partes[c], l + db)
        local w = Core.wav(ruta)
        local e = w and Core.espectro(w, fft)
        if w then w.cerrar() end
        if e then
          local s, cr = {}, {}
          for i = 1, Core.NB do s[i] = e[i] + db; cr[i] = s[i] end
          for _, mo in ipairs((mirar_pista(q.tr))) do if mo.on then   -- la curva "cruda" no cuenta lo que ya corrige EQ MATCH
            local v = leer_modulo(q.tr, mo)
            local r = Core.respuesta(Core.de_mandos(v), v[0])
            for i = 1, Core.NB do cr[i] = cr[i] - r[i] end
          end end
          table.insert(m.tonos[c], s); table.insert(m.crudos[c], cr)
        end
      end
    end
    return
  end
  borrar_tmp()
  local r = { lufs = {}, aprox = {}, callados = {}, suena = {}, cruda = {}, vieja = {} }
  for c, t in pairs(m.partes) do
    r.lufs[c] = Core.sumar(t)
    r.aprox[c] = m.n[c] > 1
    r.callados[c] = not r.lufs[c]
    r.suena[c] = sumar_curvas(m.tonos[c]); r.cruda[c] = sumar_curvas(m.crudos[c])
  end
  medida, midiendo, calculo = r, nil, {}
  if not next(r.lufs) then olvidar_medida(); estado = "NO SUENA NADA EN ESE TROZO"
  elseif not r.lufs[ancla] then estado = "LA REFERENCIA NO SUENA EN ESE TROZO: ELIGE OTRA" end
end

local function comparar()
  local claves = {}
  for i, f in ipairs(filas) do claves[i] = Core.clave(f.nombre) end
  local r, aviso = Core.comparar(claves, ancla, medida and medida.lufs or {}, ref and ref.lufs, ref and ref.zonas)
  return r, aviso, claves
end
---------------------------------------------------------------------------
-- DIBUJO
---------------------------------------------------------------------------
local W1, W2, H = 518, 1000, 690
local IMG_FONDO, IMG_PG, IMG_PZ = 901, 902, 904
local CR, GR, AM, TU, AM2 = { 232, 232, 230 }, { 150, 150, 152 }, { 255, 166, 48 }, { 111, 214, 208 }, { 176, 124, 54 }
local COL5 = { { 184, 184, 190 }, { 64, 128, 242 }, { 51, 184, 97 }, { 255, 173, 51 }, { 230, 72, 51 } }
local S = 1

cargar_proyecto()
cargar_refs(reaper.GetExtState(EXT, "preset"))
local rmx, rmy = reaper.GetMousePosition()
local vx, vy = rmx - 60, rmy - 300
if reaper.my_getViewport then      -- entera en la pantalla donde está el ratón, con sitio para EQ MATCH
  local z = tonumber(reaper.GetExtState("GarselTools", "zoom_" .. NOMBRE)) or 1
  local ok, iz, ar, de, ab = pcall(reaper.my_getViewport, 0, 0, 0, 0, rmx, rmy, rmx + 1, rmy + 1, true)
  if ok and iz and de > iz then
    local arriba, abajo = math.min(ar, ab), math.max(ar, ab)
    vx = math.max(iz + 10, math.min(vx, de - W2 * z - 30))
    vy = math.max(arriba + 40, math.min(vy, abajo - H * z - 60))
  end
end
UI.abrir(NOMBRE, abierto and W2 or W1, H, math.floor(vx), math.floor(vy))
local function cargar_imagenes()
  return gfx.loadimg(IMG_FONDO, DIR .. "balance_fondo.jpg") >= 0 and gfx.loadimg(IMG_PG, DIR .. "autogain_perilla_g.png") >= 0
    and gfx.loadimg(IMG_PZ, DIR .. "autogain_piezas.png") >= 0
    and gfx.loadimg(906, DIR .. "balance_led.png") >= 0
end
UI.recargar = cargar_imagenes
if not cargar_imagenes() then reaper.MB("Faltan imágenes de Garsel Balance. Reinstala Garsel Tools con ReaPack.", NOMBRE, 0) end

local MAPA = {}
for i, cp in ipairs(P.chars) do MAPA[cp] = i end
local function texto(x, yc, s, estilo, alinear, maxw, alpha)
  local m, r = P["m_" .. estilo], P["txt_" .. estilo]
  local cps = {}
  if not pcall(function() for _, cp in utf8.codes(s) do cps[#cps + 1] = cp end end) then cps = {}; for i = 1, #s do cps[i] = s:byte(i) end end
  local function largo(l) local w = 0; for _, cp in ipairs(l) do w = w + m.ws[MAPA[cp] or MAPA[63]] / P.K end; return w end
  local w = largo(cps)
  if maxw and w > maxw then
    while #cps > 0 and largo(cps) + m.ws[MAPA[8230]] / P.K > maxw do table.remove(cps) end
    cps[#cps + 1] = 8230; w = largo(cps)
  end
  if alinear == "centro" then x = x - w / 2 elseif alinear == "der" then x = x - w end
  local y = yc - m.h / P.K / 2
  gfx.a = alpha or 1
  for _, cp in ipairs(cps) do
    local i = MAPA[cp] or MAPA[63]
    local gw = m.ws[i]
    if gw > 0 then gfx.blit(IMG_PZ, 1, 0, r.x + m.xs[i], r.y, math.ceil(gw) + 1, m.h, x * S, y * S, (math.ceil(gw) + 1) / P.K * S, m.h / P.K * S) end
    x = x + gw / P.K
  end
end
local function col(c, a) gfx.set(c[1] / 255, c[2] / 255, c[3] / 255, a or 1) end
local function rect(x, y, w, h, c, a, lleno) col(c, a); gfx.rect(x * S, y * S, w * S, h * S, lleno == false and 0 or 1) end
local function punto(x, y, r, c, a) col(c, a); gfx.circle(x * S, y * S, r * S, 1, 1) end
-- led verde: encendido si el instrumento tiene su EQ MATCH en Garsel Strip, apagado si no
local function led(x, y, on)
  gfx.a = 1
  gfx.blit(906, 1, 0, on and 48 or 0, 0, 48, 48, (x - 12) * S, (y - 12) * S, 24 * S, 24 * S)
end
local function pozo(x, y, w, h, sobre) rect(x, y, w, h, { 9, 10, 11 }); rect(x, y, w, h, sobre and AM or { 92, 92, 94 }, 1, false) end
local function flecha(cx, cy) col(CR); gfx.triangle((cx - 5) * S, (cy - 3) * S, (cx + 5) * S, (cy - 3) * S, cx * S, (cy + 4) * S) end

local function limpio(s) return (s:gsub("[|#!<>]", " ")) end   -- signos con significado en los menús
local function menu(x, y, s)
  gfx.x, gfx.y = x * UI.S, y * UI.S
  local r = gfx.showmenu(s)
  UI.raton_antes = 1; UI.clic = false
  return r
end
local function dB(v) return (v > 0 and "+" or (v < 0 and "-" or "")) .. string.format("%.1f", math.abs(v)) end
local function hz(f) return f < 1000 and string.format("%.0f Hz", f) or string.format("%.1f kHz", f / 1000) end
local function pedir(titulo, def)
  local ok, s = reaper.GetUserInputs(NOMBRE, 1, titulo .. ",extrawidth=100,separator=\n", def)
  if not ok then return nil end
  s = s:gsub("[\t\n=]", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if Core.clave(s) == "" then return nil end
  return s
end

local function campo(x, y, w, s)
  local sobre = UI.dentro(x, y, w, 26)
  pozo(x, y, w, 26, sobre)
  texto(x + 10, y + 13, s, "blanco15", nil, w - 36)
  flecha(x + w - 14, y + 13)
  return sobre and UI.clic
end
-- botón cuadrado con luz (los de Autogain); la etiqueta va encima
local function boton(cx, cy, s, luz)
  texto(cx, cy - 34, s, "gris12", "centro")
  local r = P[luz and "start_on" or "start_off"]
  gfx.a = UI.dentro(cx - 26, cy - 21, 52, 42) and not luz and 0.8 or 1
  gfx.blit(IMG_PZ, 1, 0, r.x, r.y, r.w, r.h, (cx - r.w / P.K / 2) * S, (cy - r.h / P.K / 2) * S, r.w / P.K * S, r.h / P.K * S)
  return UI.clic and UI.dentro(cx - 28, cy - 42, 56, 66)
end

---------------------------------------------------------------------------
-- PARTE IZQUIERDA: VOLÚMENES
---------------------------------------------------------------------------
local function anadir_fila()
  local n = pedir("Nombre del elemento:", "Teclado")
  if not n then return end
  if fila_de(Core.clave(n)) then estado = "YA EXISTE ESE ELEMENTO"; return end
  filas[#filas + 1] = { nombre = n, pistas = {} }
  guardar()
end

local function menu_fila(i, x, y)
  local f = filas[i]
  local clave = Core.clave(f.nombre)
  while true do
    local lista = todas_las_pistas()
    local puestas = {}
    for _, g in ipairs(f.pistas) do puestas[g] = true end
    local nsel = reaper.CountSelectedTracks(0)
    local t = { (nsel == 0 and "#" or "") .. "Asignar las pistas seleccionadas en REAPER (" .. nsel .. ")", ">Elegir pistas (una o varias)" }
    for k, p in ipairs(lista) do
      t[#t + 1] = (k == #lista and "<" or "") .. (puestas[p.id] and "!" or "") .. string.rep("   ", p.nivel) .. k .. "  " .. limpio(p.nombre)
    end
    if #lista == 0 then t[#t + 1] = "<#No hay pistas" end
    t[#t + 1] = (#f.pistas == 0 and "#" or "") .. "Quitar sus pistas"
    t[#t + 1] = ""
    t[#t + 1] = (clave == ancla and "!" or "") .. "Usar como dBs referencia (vale 0)"
    t[#t + 1] = "Cambiar el nombre..."
    t[#t + 1] = (#filas <= 2 and "#" or "") .. "Eliminar el elemento"
    local r = menu(x, y, table.concat(t, "|"))
    if r == 0 then return end
    estado = nil
    local n = math.max(1, #lista)
    if r > 1 and r <= 1 + n then
      -- marca o desmarca una pista y vuelve a abrir el menú, para poder elegir varias seguidas
      local p = lista[r - 1]
      if p then
        if puestas[p.id] then
          for k = #f.pistas, 1, -1 do if f.pistas[k] == p.id then table.remove(f.pistas, k) end end
        else f.pistas[#f.pistas + 1] = p.id end
        olvidar_medida(); guardar(); mirar_mandados(true)
      end
    else
      if r == 1 then
        f.pistas = {}
        for k = 0, nsel - 1 do f.pistas[#f.pistas + 1] = reaper.GetTrackGUID(reaper.GetSelectedTrack(0, k)) end
        olvidar_medida()
      elseif r == n + 2 then f.pistas = {}; olvidar_medida()
      elseif r == n + 3 then ancla = clave
      elseif r == n + 4 then
        local nuevo = pedir("Nombre del elemento:", f.nombre)
        if nuevo then
          local otra = fila_de(Core.clave(nuevo))
          if otra and otra ~= f then estado = "YA EXISTE ESE ELEMENTO"; return end
          f.nombre = nuevo
          if clave == ancla then ancla = Core.clave(nuevo) end
          if clave == sel then sel = Core.clave(nuevo) end
          olvidar_medida()
        end
      elseif r == n + 5 then
        table.remove(filas, i)
        if clave == ancla then ancla = Core.clave(filas[1].nombre) end
        if clave == sel then sel = nil end
      end
      guardar(); mirar_mandados(true)
      return
    end
  end
end

local function menu_ref(x, y)
  local t = {}
  for _, r in ipairs(refs) do t[#t + 1] = (r == ref and "!" or "") .. limpio(r.nombre) end
  if #refs == 0 then t[1] = "#No hay presets: actualiza Garsel Tools con ReaPack" end
  local r = menu(x, y, table.concat(t, "|"))
  if refs[r] then elegir_ref(refs[r]); estado = nil end
end

local function menu_ancla(x, y)
  local t = {}
  for _, f in ipairs(filas) do t[#t + 1] = (Core.clave(f.nombre) == ancla and "!" or "") .. limpio(f.nombre) end
  local r = menu(x, y, table.concat(t, "|"))
  if r > 0 then ancla = Core.clave(filas[r].nombre); estado = nil; guardar() end
end

local function nombres_pistas(f, por)
  local t = {}
  for _, g in ipairs(f.pistas) do if por[g] then t[#t + 1] = por[g].nombre end end
  return t
end

-- escala común a todas las filas: abarca todos los valores que se ven
local function escala(r)
  local lo, hi = -6, 2
  for _, e in pairs(r) do for _, k in ipairs({ "yo", "ref" }) do
    if e[k] then lo = math.min(lo, e[k] - 1.5); hi = math.max(hi, e[k] + 1.5) end
  end end
  return lo, hi
end

-- línea de abajo: solo mientras mide o si hay un aviso
local function linea_estado()
  if escucha then return "ESCUCHANDO… " .. math.floor((escucha.b or 0) - (escucha.a or 0)) .. " / " .. ESCUCHA .. " s" end
  if midiendo then
    if midiendo.i < 0 then return "CALCULANDO…" end
    return "CALCULANDO… " .. math.min(midiendo.i + 1, #midiendo.cola) .. " / " .. #midiendo.cola
  end
  return estado
end

local FY = 178
local function izquierda(ocupado)
  texto(52, 104, "PRESET", "gris12"); texto(332, 104, "dBs REFERENCIA", "gris12")
  local c_ref = campo(50, 115, 268, ref and ref.nombre or "No hay presets")
  local c_anc = campo(330, 115, 138, (fila_de(ancla) or filas[1]).nombre)
  if c_ref then menu_ref(50, 141) elseif c_anc then menu_ancla(330, 141) end

  texto(56, FY - 12, "ELEMENTO", "gris12"); texto(214, FY - 12, "dB", "gris12", "der")
  punto(231, FY - 12, 4, AM); texto(240, FY - 12, "RAW", "gris12"); rect(284, FY - 17, 9, 10, { 40, 92, 90 }); rect(284, FY - 17, 9, 10, TU, 1, false); texto(299, FY - 12, "TARGET", "gris12")
  local r, _, claves = comparar()
  local lo, hi = escala(r)
  local _, por = todas_las_pistas()
  local alto = math.min(48, math.floor(318 / math.max(#filas, 1)))
  local function X(v) return 226 + (v - lo) / (hi - lo) * 172 end
  for i, f in ipairs(filas) do
    local y, c = FY + (i - 1) * alto, claves[i]
    local cy, e = y + alto / 2, r[c]
    if abierto and c == sel then rect(48, y + 1, 422, alto - 2, AM, 0.12); rect(48, y + 1, 422, alto - 2, AM, 0.8, false)
    elseif i > 1 then rect(52, y, 414, 1, { 62, 62, 64 }) end
    local ps = nombres_pistas(f, por)
    -- pinchar en la fila la elige en EQ Match; las pistas se cambian con la flecha (o en "Elegir pista…")
    local en_fila = UI.dentro(48, y, 358, alto)
    local en_pista = UI.dentro(156, cy - 1, 22, alto / 2) or (#ps == 0 and UI.dentro(48, cy, 130, alto / 2))
    if en_fila and not (abierto and c == sel) then rect(50, y + 3, 352, alto - 6, { 255, 255, 255 }, en_pista and 0.03 or 0.07) end
    texto(58, cy - 8, f.nombre, "blanco15", nil, 116)
    texto(58, cy + 9, #ps == 0 and "Elegir pista…" or table.concat(ps, " + "), #ps == 0 and "ambar12" or "gris12", nil, 100)
    col(en_pista and AM or { 150, 150, 152 }); gfx.triangle(162 * S, (cy + 7) * S, 172 * S, (cy + 7) * S, 167 * S, (cy + 12) * S)
    local viejo = medida and medida.vieja[c]
    local al = viejo and 0.45 or 1
    if e.yo then texto(214, cy, (medida.aprox[c] and "~" or "") .. dB(e.yo), "blanco15", "der", nil, al)
    elseif medida and medida.callados[c] then texto(214, cy, "--", "gris12", "der") end
    rect(226, cy - 1, 172, 2, { 80, 80, 82 })
    if e.ref then
      local z = c == ancla and 0.6 or math.max(Core.MARGEN, ref.zonas[c] or 0)
      local a, b = math.max(226, X(e.ref - z)), math.min(398, X(e.ref + z))
      rect(a, cy - 7, b - a, 14, { 40, 92, 90 }); rect(a, cy - 7, b - a, 14, TU, 1, false)
    end
    if e.yo then punto(X(e.yo), cy, 5, AM, al) end
    -- botón EQ de la fila: abre EQ Match a la derecha con este instrumento; si ya estaba abierto con él, lo cierra
    local activo, en_eq = abierto and c == sel, UI.dentro(406, y, 64, alto)
    rect(410, cy - 12, 34, 24, activo and AM or { 12, 12, 13 }); rect(410, cy - 12, 34, 24, (activo or en_eq) and AM or { 100, 100, 102 }, 1, false)
    texto(427, cy, "EQ", activo and "nota12" or "blanco15", "centro")
    led(458, cy, Vinculo.ok[c])
    if UI.clic and en_pista then menu_fila(i, 58, y + alto); return true
    elseif UI.clic and en_eq then
      estado = nil
      if activo then return true, true end
      sel = c
      if not abierto then return true, true end
    elseif UI.clic and en_fila then
      sel, estado = c, nil
      if not abierto then return true, true end
    end
  end
  local ya = FY + #filas * alto + 14
  if #filas < MAX_FILAS then
    local sobre = UI.dentro(54, ya - 10, 130, 20)
    texto(58, ya, "+ AÑADIR ELEMENTO", sobre and "ambar12" or "gris12")
    if sobre and UI.clic then anadir_fila() end
  end
  local s = linea_estado()
  if s then texto(259, 541, s, "ambar12", "centro", 430) end
  if boton(259, 600, escucha and "TERMINAR" or "MEDIR", ocupado or escucha ~= nil) then empezar_medida() end
end

---------------------------------------------------------------------------
-- PARTE DERECHA: EQ MATCH
---------------------------------------------------------------------------
local GX, GW = 542, 398
local function Xf(f) return GX + GW * math.log(f / 25) / math.log(800) end
-- curva c (una por banda) -> altura en cada pixel, con interpolación cúbica (sin esquinas)
local function por_pixel(c, x0, n)
  local r, NB = {}, Core.NB
  for i = 0, n - 1 do
    local t = (i + 0.5) / n * (NB - 1) + 1
    local k = math.min(NB - 1, math.floor(t)); t = t - k
    local a, b, d, e = c[math.max(1, k - 1)], c[k], c[k + 1], c[math.min(NB, k + 2)]
    r[i] = b + 0.5 * t * (d - a + t * (2 * a - 5 * b + 4 * d - e + t * (3 * (b - d) + e - a)))
  end
  return r
end
-- franja vertical de y0 a y1 (con decimales) en la columna x: los extremos se pintan con la parte de pixel que tapan
local function franja(x, y0, y1, a)
  local p, u = math.floor(y0), math.floor(y1)
  if p == u then gfx.a = a * (y1 - y0); gfx.rect(x, p, 1, 1, 1); return end
  gfx.a = a * (p + 1 - y0); gfx.rect(x, p, 1, 1, 1)
  if u > p + 1 then gfx.a = a; gfx.rect(x, p + 1, 1, u - p - 1, 1) end
  if y1 > u then gfx.a = a * (y1 - u); gfx.rect(x, u, 1, 1, 1) end
end
local function linea(c, x0, n, cy, k, tope, color, grueso, w)
  local v, pw = por_pixel(c, x0, n), w and por_pixel(w, x0, n)
  local function Y(i) return cy - math.max(-tope, math.min(tope, v[math.max(0, math.min(n - 1, i))])) * k end
  col(color)
  for i = 0, n - 1 do
    local al = pw and math.max(0, math.min(1, pw[i] * 8)) or 1
    if al > 0 then
      local y, m = Y(i), (Y(i + 1) - Y(i - 1)) / 2
      local g = grueso / 2 * math.sqrt(1 + m * m)
      franja(x0 + i, y - g, y + g, al)
    end
  end
end

local desplegado, arr, graf_clave = false, nil, nil
local function derecha(ocupado)
  local clic = UI.clic
  if not sel or not fila_de(sel) then
    for _, f in ipairs(filas) do if #f.pistas > 0 then sel = Core.clave(f.nombre); break end end
    sel = sel and fila_de(sel) and sel or Core.clave(filas[1].nombre)
  end
  local f = fila_de(sel)
  local _, por = todas_las_pistas()
  local ps = pistas_de(f, por)
  texto(532, 104, "INSTRUMENTO", "gris12")
  local nom = {}
  for _, p in ipairs(ps) do nom[#nom + 1] = p.nombre end
  texto(950, 104, #ps == 0 and "SIN PISTA: ELÍGELA A LA IZQUIERDA" or "PISTA: " .. table.concat(nom, " + "), #ps == 0 and "ambar12" or "gris12", "der", 320)
  if desplegado then UI.clic = false end
  local abrir = campo(530, 115, 422, f.nombre)
  led(910, 128, Vinculo.ok[sel])
  local k = corregir(sel)
  local q = cantidad(sel)

  -- curvas (en la imagen 905; se rehace solo si cambia algo)
  local corr = k.puntos and Core.respuesta(k.puntos, q)
  pozo(530, 150, 422, 196); pozo(530, 372, 422, 88)
  for _, g in ipairs({ { 100, "100" }, { 300, "300" }, { 1000, "1k" }, { 3000, "3k" }, { 10000, "10k" } }) do texto(Xf(g[1]), 337, g[2], "gris12", "centro") end
  if k.puntos then
    local gw, g1, g2 = math.floor(GW * S + 0.5), math.floor(152 * S + 0.5), math.floor(84 * S + 0.5)
    local clave = table.concat({ sel, string.format("%.4f", q), gw, g1, tostring(k) }, "|")
    if clave ~= graf_clave then
      graf_clave = clave
      gfx.setimgdim(905, -1, -1); gfx.setimgdim(905, gw, g1 + g2)
      gfx.dest = 905
      gfx.set(9 / 255, 10 / 255, 11 / 255, 1); gfx.rect(0, 0, gw, g1 + g2, 1)
      gfx.set(42 / 255, 43 / 255, 46 / 255, 1)
      for _, f0 in ipairs({ 100, 300, 1000, 3000, 10000 }) do gfx.rect(math.floor((Xf(f0) - GX) * S), 0, 1, g1, 1) end
      for g = -1, 1 do gfx.rect(0, math.floor(g1 / 2 - g * 38 * S), gw, 1, 1) end
      local cen, sw = 0, 0
      for i = 1, Core.NB do cen = cen + k.mia[i] * k.w[i]; sw = sw + k.w[i] end
      cen = cen / sw
      local a, b, n, pico = {}, {}, {}, 9
      for i = 1, Core.NB do
        a[i] = k.mia[i] - cen; b[i] = k.obj[i] - cen; n[i] = a[i] + corr[i]
        if k.w[i] > 0.02 then pico = math.max(pico, math.min(30, math.abs(a[i])), math.min(30, math.abs(b[i]))) end
      end
      local z = (g1 / 2 - 4 * S) / pico
      linea(a, 0, gw, g1 / 2, z, pico, AM2, 1.5 * S, k.w); linea(b, 0, gw, g1 / 2, z, pico, TU, 2 * S, k.w); linea(n, 0, gw, g1 / 2, z, pico, AM, 2.6 * S, k.w)
      -- corrección: relleno y línea
      local cy2, z2 = g1 + g2 / 2, 6 * S
      gfx.set(90 / 255, 90 / 255, 92 / 255, 1); gfx.rect(0, math.floor(cy2), gw, 1, 1)
      local v = por_pixel(corr, 0, gw)
      col(AM)
      for i = 0, gw - 1 do local y = cy2 - math.max(-6.5, math.min(6.5, v[i])) * z2; franja(i, math.min(y, cy2), math.max(y, cy2), 0.22) end
      linea(corr, 0, gw, cy2, z2, 6.5, AM, 2.2 * S)
      gfx.dest = -1
    end
    gfx.a = 1
    gfx.blit(905, 1, 0, 0, 0, gw, g1, math.floor(GX * S + 0.5), math.floor(174 * S + 0.5), gw, g1)
    gfx.blit(905, 1, 0, 0, g1, gw, g2, math.floor(GX * S + 0.5), math.floor(374 * S + 0.5), gw, g2)
    punto(546, 163, 3.5, AM2); texto(554, 163, "TUYA", "gris12"); punto(600, 163, 3.5, TU); texto(608, 163, "OBJETIVO", "gris12"); punto(680, 163, 3.5, AM); texto(688, 163, "CORREGIDA", "gris12")
    if k.err > 2 then texto(944, 163, "APROXIMADA", "gris12", "der") end
    for i, p in ipairs(k.puntos) do
      local x = 530 + (i - 0.5) * 84.4
      if p.on then
        local fi = math.log(p.f / 25) / math.log(800) * (Core.NB - 1) + 1
        local j = math.max(1, math.min(Core.NB, math.floor(fi + 0.5)))
        punto(Xf(math.max(25, p.f)), 416 - math.max(-6.5, math.min(6.5, corr[j])) * 6, 6, CR); punto(Xf(math.max(25, p.f)), 416 - math.max(-6.5, math.min(6.5, corr[j])) * 6, 4.6, COL5[i])
        punto(x - 32, 478, 4, COL5[i])
        texto(x - 24, 478, hz(p.f), "blanco15", nil, 66); texto(x - 24, 494, dB(p.g * q) .. " dB", "ambar12")
      else punto(x - 32, 478, 4, COL5[i], 0.3); texto(x - 24, 478, "OFF", "gris12") end
    end
  else
    texto(741, 250, ocupado and "MIDIENDO…" or not medida and "PULSA MEDIR PARA VER TU CURVA" or not medida.cruda[sel] and "ESTE INSTRUMENTO NO SUENA EN ESE TROZO"
      or not ref and "ELIGE UN PRESET PARA COMPARAR" or not ref.curvas[sel] and "EL PRESET NO TRAE EQ PARA ESTE INSTRUMENTO" or "NO HAY SEÑAL SUFICIENTE PARA COMPARAR", "gris12", "centro", 390)
  end
  texto(534, 361, "CORRECCIÓN", "gris12"); texto(948, 361, "MÁX. 6 dB", "gris12", "der")

  -- CANTIDAD: el mismo mando que AMOUNT del módulo cuando ya se ha mandado
  local cx, cy = 600, 590
  texto(cx, 526, "CANTIDAD", "gris12", "centro")
  for i = 0, 10 do
    local a = math.rad(135 + 27 * i); col(i / 10 <= q + 0.001 and AM or GR)
    gfx.line((cx + 48 * math.cos(a)) * S, (cy + 48 * math.sin(a)) * S, (cx + 53 * math.cos(a)) * S, (cy + 53 * math.sin(a)) * S, 1)
  end
  gfx.a = 1
  gfx.blit(IMG_PG, 1, 0, 0, math.floor(q * 48 + 0.5) * 168, 168, 168, (cx - 42) * S, (cy - 42) * S, 84 * S, 84 * S)
  pozo(664, 574, 62, 30); texto(695, 589, string.format("%.0f%%", q * 100), "ambar12", "centro")
  local en = UI.dentro(cx - 46, cy - 46, 92, 92)
  if UI.clic and en and not desplegado then arr = { y = UI.my, v = q, c = sel } end
  if arr then
    if not UI.pulsado then
      if arr.movido and mandado[arr.c] then reaper.Undo_OnStateChangeEx("Garsel EQ Match: cantidad", 2, -1) end
      arr = nil
    else
      local v = math.max(0, math.min(1, arr.v + (arr.y - UI.my) / (UI.ctrl and 600 or 160)))
      if math.abs(v - cantidad(arr.c)) > 0.0005 then poner_cantidad(arr.c, v); arr.movido = true end
    end
  elseif en and UI.rueda ~= 0 and not desplegado then poner_cantidad(sel, math.max(0, math.min(1, q + (UI.rueda > 0 and 0.05 or -0.05)))) end

  texto(846, 550, "LINK GARSEL STRIP", "gris12", "centro")
  if boton(846, 594, "", Vinculo.ok[sel]) and not ocupado then mandar(sel) end

  -- desplegable de instrumentos, encima de todo
  if desplegado then
    local h = #filas * 32
    rect(530, 141, 422, h, { 16, 17, 19 }); rect(530, 141, 422, h, { 120, 120, 124 }, 1, false)
    for i, g in ipairs(filas) do
      local y, c = 141 + (i - 1) * 32, Core.clave(g.nombre)
      if UI.dentro(530, y, 422, 32) then rect(533, y + 2, 416, 28, AM, 0.22) end
      texto(544, y + 16, g.nombre, "blanco15")
      led(850, y + 16, Vinculo.ok[c])
      if mandado[c] then texto(938, y + 16, string.format("%.0f%%", mandado[c] * 100), "blanco15", "der")
      else texto(938, y + 16, #g.pistas == 0 and "sin pista" or "sin añadir", "gris12", "der") end
      if clic and UI.dentro(530, y, 422, 32) then sel = c; estado = nil end
    end
    if clic then desplegado = false end
  elseif abrir then desplegado = true end
  UI.clic = false
end

local function fondo()
  gfx.a = 1
  if abierto then gfx.blit(IMG_FONDO, 1, 0, 0, 0, 2000, 1380, 0, 0, W2 * S, H * S); return end
  gfx.blit(IMG_FONDO, 1, 0, 0, 0, 1000, 1380, 0, 0, 500 * S, H * S)
  gfx.blit(IMG_FONDO, 1, 0, 1964, 0, 36, 1380, 500 * S, 0, 18 * S, H * S)
end

---------------------------------------------------------------------------
-- AYUDAS: panel amarillo al dejar el ratón quieto sobre un control
---------------------------------------------------------------------------
local Ayuda = { t0 = 0, mx = 0, my = 0 }
function Ayuda.zona(x, y, w, h, txt) if UI.dentro(x, y, w, h) then Ayuda.id, Ayuda.txt = x .. "," .. y, txt end end
function Ayuda.buscar()
  local zona = Ayuda.zona
  Ayuda.id = nil
  zona(50, 115, 268, 26, "Estilo con el que te comparas. Cada preset es el promedio de varias canciones.")
  zona(330, 115, 138, 26, "dBs REFERENCIA: el elemento que vale 0 dB. Los demás se miden respecto a él. Lo normal es la voz.")
  zona(190, FY - 22, 32, 20, "Volumen de tu pista respecto a la de dBs REFERENCIA.")
  zona(224, FY - 22, 54, 20, "RAW: cómo está tu pista ahora.")
  zona(280, FY - 22, 64, 20, "TARGET: la zona donde está ese elemento en el preset.")
  local alto = math.min(48, math.floor(318 / math.max(#filas, 1)))
  for i, f in ipairs(filas) do
    local y = FY + (i - 1) * alto
    zona(50, y, 130, alto, #f.pistas == 0 and "Elige aquí la pista o pistas de este elemento." or "La flecha cambia las pistas. Pinchar en el nombre abre su EQ Match.")
    zona(182, y, 224, alto, "Círculo = tu pista. Cuadro verde = el preset. Si el círculo queda a la izquierda, sube la pista; a la derecha, bájala.")
    zona(406, y, 64, alto, "Abre o cierra EQ Match con este instrumento. Led verde encendido = vinculado con su EQ de Garsel Strip. Apagado = sin añadir, o has tocado esa EQ a mano.")
  end
  if #filas < MAX_FILAS then zona(54, FY + #filas * alto + 4, 130, 20, "Añade otro elemento a la lista, por ejemplo teclados.") end
  zona(225, 566, 68, 68, escucha and "Termina ya y calcula con lo que ha sonado." or "Reproduce desde el cursor hasta 1 minuto y mide las pistas elegidas. Ponte en un estribillo donde suene todo. Esc cancela.")
  for k = 1, 3 do zona(321 + k * 42, H - 24, 38, 22, "Tamaño de la ventana.") end
  if abierto then
    zona(926, 50, 30, 28, "Cierra EQ Match.")
    zona(530, 115, 422, 26, "Instrumento que estás ajustando. Va a la par con la lista de la izquierda.")
    zona(530, 150, 422, 196, "TUYA: tu pista sin corregir. OBJETIVO: la del preset. CORREGIDA: cómo queda con la CANTIDAD elegida.")
    zona(530, 372, 422, 88, "La EQ que se va a añadir. La curva no pasa de 6 dB.")
    zona(530, 466, 422, 38, "Los 5 puntos: frecuencia y ganancia con la CANTIDAD actual. Un punto puede pasar de 6 dB porque se compensa con los de al lado.")
    zona(545, 535, 182, 110, "CANTIDAD: cuánto te acercas al preset. Empieza en 50 %. Ctrl = ajuste fino. Es el AMOUNT del módulo.")
    zona(812, 560, 68, 68, Vinculo.ok[sel] and "Encendido: la EQ de Garsel Strip está tal como se añadió desde aquí. Si tocas algo en ella, se apaga."
      or mandado[sel] and "Apagado: has tocado esa EQ en Garsel Strip. Si pulsas, se vuelve a poner la corrección de aquí y abre la ventana."
      or "Añade el módulo EQ MATCH al Garsel Strip de la pista y abre su ventana. Si la pista no tiene Garsel Strip, lo pone.")
  end
end
function Ayuda.ancho(l)
  local w, m = 0, P.m_nota12
  for _, cp in utf8.codes(l) do w = w + m.ws[MAPA[cp] or MAPA[63]] / P.K end
  return w
end
function Ayuda.dibujar()
  Ayuda.buscar()
  if not Ayuda.id or UI.pulsado or desplegado then Ayuda.ant = nil; return end
  if Ayuda.id ~= Ayuda.ant or math.abs(UI.mx - Ayuda.mx) > 3 or math.abs(UI.my - Ayuda.my) > 3 then
    Ayuda.ant, Ayuda.t0, Ayuda.mx, Ayuda.my = Ayuda.id, reaper.time_precise(), UI.mx, UI.my; return
  end
  if reaper.time_precise() - Ayuda.t0 < 0.6 then return end
  local lineas, cur, w = {}, "", 0
  for pal in Ayuda.txt:gmatch("%S+") do
    local prueba = cur == "" and pal or (cur .. " " .. pal)
    if Ayuda.ancho(prueba) > 230 and cur ~= "" then lineas[#lineas + 1] = cur; cur = pal else cur = prueba end
  end
  lineas[#lineas + 1] = cur
  for _, l in ipairs(lineas) do w = math.max(w, Ayuda.ancho(l)) end
  w = w + 20; local h = #lineas * 16 + 12
  local x, y = math.min(UI.mx + 14, (abierto and W2 or W1) - w - 8), UI.my + 18
  if y + h > H - 8 then y = UI.my - h - 10 end
  rect(x + 3, y + 4, w, h, { 0, 0, 0 }, 0.35)
  rect(x, y, w, h, { 255, 226, 120 })
  rect(x, y, w, h, { 170, 128, 40 }, 1, false)
  for i, l in ipairs(lineas) do texto(x + 10, y + 6 + (i - 0.5) * 16, l, "nota12") end
end

local function bucle()
  if reaper.EnumProjects(-1) ~= proyecto then cargar_proyecto() end
  UI.empezar(); S = UI.S
  fondo()
  mirar_mandados()
  local ocupado = midiendo ~= nil
  if ocupado then UI.clic = false end
  if desplegado and abierto then
    -- con la lista abierta, un clic fuera de ella solo la cierra
    if UI.clic and not UI.dentro(530, 115, 422, 26 + #filas * 32) then desplegado = false; UI.clic = false end
  end
  local clic = UI.clic
  if desplegado and abierto then UI.clic = false end
  local _, cambiar = izquierda(ocupado)
  if abierto then   -- cerrar EQ Match
    local en = UI.dentro(926, 50, 30, 28)
    rect(928, 52, 26, 24, { 12, 12, 13 }); rect(928, 52, 26, 24, en and AM or { 100, 100, 102 }, 1, false)
    texto(941, 64, "X", en and "ambar12" or "gris12", "centro")
    if clic and en and not desplegado then cambiar = true end
  end
  if desplegado and abierto then UI.clic = clic end
  if abierto then derecha(ocupado) end
  for k, z in ipairs({ 1, 1.25, 1.5 }) do
    local cx = 340 + k * 42
    texto(cx, H - 14, math.floor(z * 100 + 0.5) .. "%", "nota12", "centro", nil, UI.zoom == z and 1 or 0.6)
    if UI.zoom == z then rect(cx - 13, H - 6, 26, 1, { 20, 20, 22 }) end
    if clic and not cambiar and UI.dentro(cx - 19, H - 24, 38, 22) then UI.poner_zoom(z) end
  end
  if cambiar then
    abierto = not abierto; desplegado = false
    reaper.SetExtState(EXT, "eqmatch", abierto and "1" or "0", true)
    UI.base_w = abierto and W2 or W1
    UI.reabrir(math.floor(UI.base_w * UI.zoom + 0.5), math.floor(H * UI.zoom + 0.5))
  end
  Ayuda.dibujar()
  UI.aviso(texto)
  local ch = UI.terminar()
  if revisar_version and reaper.time_precise() > revisar_version then
    revisar_version = nil
    if reaper.gmem_read(49980) < VER_STRIP then
      reaper.MB("Tu GarselStrip es anterior a la 3.28 y no tiene el módulo EQ MATCH, así que la corrección no se oye.\n\nActualízalo con Extensions > ReaPack > Synchronize packages y reinicia REAPER.", NOMBRE, 0)
    end
  end
  -- se mide después de pintar, para que se vea por dónde va
  if escucha then
    if ch == 27 then escucha, estado, ch = nil, "MEDIDA CANCELADA", 0; reaper.OnStopButton() else seguir_escucha() end
  elseif ocupado and midiendo then
    if ch == 27 then midiendo, estado, ch = nil, "MEDIDA CANCELADA", 0; borrar_tmp() else seguir_medida() end
  elseif ch == 13 then empezar_medida() end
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
