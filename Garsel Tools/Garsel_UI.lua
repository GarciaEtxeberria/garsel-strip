-- @noindex
-- Garsel Audio · piel común de las ventanas de los scripts.
-- Todo el texto sale de garsel_ui.png (letras ya dibujadas), así que se ve igual en
-- cualquier ordenador sin instalar fuentes. Fuentes de origen: Oswald y Spectral (SIL OFL).
-- Este archivo lo genera gen_garsel_ui.py: no editar las métricas a mano.

local M = { K = 2, chars = {32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,57,58,59,60,61,62,63,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,82,83,84,85,86,87,88,89,90,91,92,93,94,95,96,97,98,99,100,101,102,103,104,105,106,107,108,109,110,111,112,113,114,115,116,117,118,119,120,121,122,123,124,125,126,193,201,205,211,218,209,220,199,192,200,210,225,233,237,243,250,241,252,231,224,232,242,239,191,161,186,170,176,183,8230,8211,8212,8217}, tam = {}, extra = {} }
M.tam[12] = { h = 38, xs = {1,10,18,28,43,58,83,101,108,119,129,142,155,163,174,182,194,210,223,238,253,268,283,299,312,327,343,351,360,372,385,397,412,437,452,468,484,500,513,526,542,559,568,579,594,607,626,642,658,673,689,705,720,733,750,766,787,802,817,831,843,855,866,880,892,902,915,929,942,956,970,980,1,15,24,33,47,56,76,90,104,118,132,143,155,166,180,193,211,224,237,249,260,269,280,294,309,322,331,347,364,380,397,413,428,441,457,470,484,493,507,521,535,549,562,575,589,603,612,627,635,649,661,675,683,700,717,745}, ys = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38,38}, ws = {5.5,4.98,6.39,11.66,11.78,21.39,14.55,3.05,7.16,6.23,9.55,9.95,4.48,7.27,4.52,8.86,12.41,9.08,11.47,11.45,11.59,11.42,12.08,9.27,11.97,12.05,4.73,5.16,8.95,9.95,8.95,11.59,21.7,11.81,12.58,12.36,12.64,9.77,9.39,12.84,13.47,5.95,7.22,11.88,9.53,15.84,12.67,12.94,11.52,12.98,12.45,11.36,9.91,13.03,12.12,17.5,11.56,11.55,10.02,8.16,8.86,7.44,10.62,8.25,6.67,9.81,10.73,9.86,10.61,10.11,6.89,10.58,10.69,5.5,5.52,10.3,5.5,16.31,10.53,10.2,10.7,10.62,7.7,8.97,7.39,10.56,9.23,14.11,9.34,9.41,8.33,7.2,5.73,7.7,10.73,11.81,9.77,5.95,12.94,13.03,12.67,13.03,12.36,11.81,9.77,12.94,9.81,10.11,5.38,10.2,10.56,10.53,10.56,9.86,9.81,10.11,10.2,5.38,11.52,4.98,10.06,8.95,10.88,4.22,13.27,13.42,24.72,4.27}, y = {crema=0,gris=77,ambar=154,oscuro=231,tinta=308,tinta_suave=385,ocre=462,verde_osc=539} }
M.tam[14] = { h = 45, xs = {1,11,20,31,48,65,93,113,120,132,143,158,173,182,194,203,217,235,249,266,283,300,317,335,349,366,384,393,403,417,432,446,463,492,509,527,545,563,578,592,610,629,639,651,668,683,705,723,742,759,778,796,813,828,847,865,889,906,923,938,951,965,977,1,14,25,40,56,71,87,102,114,130,146,156,166,182,192,215,231,246,262,278,290,304,316,332,346,366,380,394,407,419,429,441,457,474,489,499,518,537,555,574,592,609,624,643,658,673,683,698,714,730,746,761,776,791,806,816,833,842,857,871,887,895,914,933,965}, ys = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45,45}, ws = {6.41,5.83,7.45,13.61,13.75,24.95,16.97,3.56,8.34,7.28,11.14,11.62,5.23,8.48,5.27,10.33,14.47,10.58,13.39,13.36,13.53,13.33,14.08,10.81,13.97,14.06,5.52,6.02,10.44,11.62,10.44,13.53,25.31,13.78,14.67,14.42,14.75,11.39,10.95,14.98,15.7,6.94,8.42,13.86,11.11,18.48,14.78,15.09,13.44,15.14,14.53,13.25,11.56,15.2,14.14,20.41,13.5,13.47,11.67,9.52,10.33,8.69,12.41,9.62,7.78,11.45,12.52,11.52,12.38,11.78,8.03,12.34,12.45,6.41,6.44,12.02,6.41,19.05,12.3,11.91,12.48,12.41,8.98,10.47,8.62,12.31,10.78,16.47,10.89,10.97,9.72,8.41,6.69,8.98,12.52,13.78,11.39,6.94,15.09,15.2,14.78,15.2,14.42,13.78,11.39,15.09,11.45,11.78,6.27,11.91,12.31,12.3,12.31,11.52,11.45,11.78,11.91,6.27,13.44,5.83,11.73,10.44,12.69,4.92,15.48,15.66,28.84,4.98}, y = {crema=616,gris=707,ambar=798,oscuro=889,tinta=980,tinta_suave=1071,ocre=1162,verde_osc=1253} }
M.tam[18] = { h = 56, xs = {1,13,25,40,62,83,121,146,155,170,184,202,221,232,247,258,276,299,316,337,358,380,401,423,441,463,485,497,510,527,546,563,584,621,643,667,690,714,733,751,775,800,813,828,851,870,898,921,945,967,1,25,46,65,89,111,140,161,182,201,217,235,250,270,286,300,319,340,359,380,400,414,434,455,467,479,499,512,541,562,582,603,624,640,658,673,694,712,737,755,774,791,807,820,836,856,878,897,910,934,958,1,25,48,70,89,113,132,152,165,185,206,227,248,267,286,306,326,339,360,372,391,409,430,441,466,490,531}, ys = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,56,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112,112}, ws = {8.75,8.39,11.34,18.39,17.56,34.2,21.12,5.36,11.48,10.62,14.8,15.59,7.67,11.3,7.81,14.25,19.22,13.75,17.89,17.86,18.14,17.75,18.75,14.88,18.36,18.75,8.61,9.03,13.89,15.44,13.89,17.39,33.41,18.8,20.05,19.44,20.05,15.41,14.88,20.12,21.09,9.91,11.73,19.16,15.16,24.59,19.62,20.27,18.97,20.3,20.2,17.78,15.48,20.38,18.58,25.62,17.97,17.53,15.3,12.09,14.25,11.41,16.56,12.81,10.55,15.66,17.17,15.84,17.03,16.06,10.94,16.98,17.2,8.92,9,16.95,9.08,25.84,17.06,16.38,17.14,17.06,12.7,14.41,11.88,17.03,14.55,21.34,14.97,15.16,13.31,12.17,9.03,12.64,16.73,18.8,15.41,9.91,20.27,20.38,19.62,20.38,19.44,18.8,15.41,20.27,15.66,16.06,9.11,16.38,17.03,17.06,17.03,15.84,15.66,16.06,16.38,9.11,17.31,8.03,15.34,14.69,17.92,7.27,21.95,20.09,37.47,6.88}, y = {crema=1344,gris=1513,ambar=1682,oscuro=1851,tinta=2020,tinta_suave=2189,ocre=2358,verde_osc=2527} }
M.extra.panel = { x = 0, y = 2696, w = 128, h = 128 }
M.extra.panel_voz = { x = 130, y = 2696, w = 128, h = 128 }
M.extra.panel_guitarra = { x = 260, y = 2696, w = 128, h = 128 }
M.extra.sello = { x = 390, y = 2696, w = 409, h = 44 }
M.extra.sello_osc = { x = 0, y = 2826, w = 409, h = 44 }
M.extra.tornillo = { x = 411, y = 2826, w = 18, h = 18 }
M.extra.micro_tinta = { x = 431, y = 2826, w = 80, h = 80 }
M.extra.micro_crema = { x = 513, y = 2826, w = 80, h = 80 }
M.extra.pala_tinta = { x = 595, y = 2826, w = 80, h = 80 }
M.extra.pala_crema = { x = 677, y = 2826, w = 80, h = 80 }

local UI = {}
local IMG = 900
local K = M.K
local mapa = {}
for i, cp in ipairs(M.chars) do mapa[cp] = i end

UI.C = {
  crema = { 235, 225, 205 }, gris = { 143, 136, 123 }, ambar = { 239, 159, 39 }, oscuro = { 31, 30, 28 },
  verde = { 93, 202, 165 },
  fila_guia = { 30, 70, 60 }, fila_marca = { 70, 55, 24 }, boton = { 52, 50, 46 }, boton_sobre = { 66, 63, 57 },
  borde = { 200, 150, 60 }, primario = { 200, 150, 60 }, primario_sobre = { 222, 170, 78 }, fondo = { 31, 30, 28 },
  casilla = { 239, 159, 39 }, lista = { 40, 39, 36 }, barra = { 143, 136, 123 },
}

-- temas: "oscuro" (por defecto), "voz" (amarillo crema), "guitarra" (verde crema)
local TEMAS = {
  oscuro = {
    panel = "panel", sello = "sello", texto = "crema", suave = "gris", titulo = "ambar", texto_primario = "oscuro",
    C = { fila_marca = { 70, 55, 24 }, fila_guia = { 30, 70, 60 }, boton = { 52, 50, 46 }, boton_sobre = { 66, 63, 57 },
          borde = { 200, 150, 60 }, primario = { 200, 150, 60 }, primario_sobre = { 222, 170, 78 }, casilla = { 239, 159, 39 },
          lista = { 40, 39, 36 }, barra = { 143, 136, 123 } },
  },
  voz = {
    panel = "panel_voz", sello = "sello_osc", texto = "tinta", suave = "tinta_suave", titulo = "ocre", texto_primario = "crema",
    C = { fila_marca = { 222, 200, 132 }, fila_guia = { 214, 190, 120 }, boton = { 228, 214, 166 }, boton_sobre = { 218, 202, 150 },
          borde = { 62, 50, 34 }, primario = { 62, 50, 34 }, primario_sobre = { 88, 72, 50 }, casilla = { 62, 50, 34 },
          lista = { 242, 233, 200 }, barra = { 122, 104, 78 } },
  },
  guitarra = {
    panel = "panel_guitarra", sello = "sello_osc", texto = "tinta", suave = "tinta_suave", titulo = "verde_osc", texto_primario = "crema",
    C = { fila_marca = { 178, 204, 160 }, fila_guia = { 170, 198, 152 }, boton = { 194, 212, 176 }, boton_sobre = { 182, 202, 164 },
          borde = { 62, 50, 34 }, primario = { 62, 50, 34 }, primario_sobre = { 88, 72, 50 }, casilla = { 62, 50, 34 },
          lista = { 216, 230, 202 }, barra = { 122, 104, 78 } },
  },
}
UI.T = TEMAS.oscuro
function UI.tema(nombre)
  UI.T = TEMAS[nombre] or TEMAS.oscuro
  for k, v in pairs(UI.T.C) do UI.C[k] = v end
end

local function carpeta()
  local src = debug.getinfo(1, "S").source:sub(2)
  return src:match("^(.*[/\\])") or ""
end

local function col(c, a) gfx.set(c[1] / 255, c[2] / 255, c[3] / 255, a or 1) end
UI.col = col

-- puntos de código de una cadena (tolera UTF-8 roto)
local function codigos(s)
  local t = {}
  local ok = pcall(function() for _, cp in utf8.codes(s) do t[#t + 1] = cp end end)
  if not ok then t = {}; for i = 1, #s do t[#t + 1] = s:byte(i) end end
  return t
end

local MAYUS = { ["á"] = "Á", ["é"] = "É", ["í"] = "Í", ["ó"] = "Ó", ["ú"] = "Ú", ["ñ"] = "Ñ", ["ü"] = "Ü", ["ç"] = "Ç" }
function UI.mayus(s) return (s:upper():gsub("[\xC3][\xA0-\xBF]", function(c) return MAYUS[c] or c end)) end

-- tamaño de la ventana (100 / 125 / 150 %), guardado por herramienta
UI.zoom = 1
function UI.abrir(titulo, w, h, x, y)
  UI.clave_zoom = "zoom_" .. titulo
  UI.titulo = titulo
  UI.zoom = tonumber(reaper.GetExtState("GarselTools", UI.clave_zoom)) or 1
  UI.base_w, UI.base_h = w, h
  local extra = UI.alto_libre and (tonumber(reaper.GetExtState("GarselTools", "extra_" .. titulo)) or 0) or 0
  gfx.ext_retina = 1
  gfx.init(titulo, math.floor(w * UI.zoom + 0.5), math.floor((h + extra) * UI.zoom + 0.5), 0, x or 200, y or 200)
  UI.ret = (gfx.ext_retina and gfx.ext_retina > 0) and gfx.ext_retina or 1
  UI.S = UI.ret * UI.zoom
  UI.atlas = gfx.loadimg(IMG, carpeta() .. "garsel_ui.png") >= 0
  UI.raton_antes = 0
  return UI.atlas
end

local function blit(r, x, y, w, h, alpha)
  local S = UI.S
  gfx.a = alpha or 1
  gfx.blit(IMG, 1, 0, r.x, r.y, r.w, r.h, x * S, y * S, (w or r.w / K) * S, (h or r.h / K) * S)
end

local function glifos(s, tam)
  local m = M.tam[tam]
  local lista = {}
  for _, cp in ipairs(codigos(s)) do
    local i = mapa[cp]
    if i and m.ws[i] > 0 then
      lista[#lista + 1] = { i = i, w = m.ws[i] / K }
    else
      gfx.setfont(1, "Arial", tam * UI.S)
      local ch = utf8.char(cp)
      lista[#lista + 1] = { ch = ch, w = gfx.measurestr(ch) / UI.S }
    end
  end
  return lista
end

function UI.ancho(s, tam, track)
  local w = 0
  local g = glifos(s, tam)
  for k, gl in ipairs(g) do w = w + gl.w + ((k < #g) and (track or 0) or 0) end
  return w
end

-- opt: color, track, maxw, alinear ("izq" | "centro" | "der")
function UI.texto(x, y, s, tam, opt)
  opt = opt or {}
  local m = M.tam[tam]
  local color = opt.color or UI.T.texto
  local track = opt.track or 0
  local g = glifos(s, tam)
  if opt.maxw then
    local total = 0
    for k, gl in ipairs(g) do total = total + gl.w + ((k < #g) and track or 0) end
    if total > opt.maxw then
      local puntos = glifos("…", tam)[1]
      local w, corte = puntos.w, 0
      for k, gl in ipairs(g) do
        if w + gl.w + track > opt.maxw then break end
        w = w + gl.w + track; corte = k
      end
      local n = {}
      for k = 1, corte do n[k] = g[k] end
      n[#n + 1] = puntos
      g = n
    end
  end
  local ancho = 0
  for k, gl in ipairs(g) do ancho = ancho + gl.w + ((k < #g) and track or 0) end
  if opt.alinear == "centro" then x = x - ancho / 2 elseif opt.alinear == "der" then x = x - ancho end
  local fy = m.y[color] or m.y.crema
  local h = m.h / K
  for _, gl in ipairs(g) do
    if gl.i and UI.atlas then
      blit({ x = m.xs[gl.i], y = fy + m.ys[gl.i], w = math.ceil(m.ws[gl.i]) + 1, h = m.h }, x, y, nil, nil, opt.alpha)
    else
      gfx.setfont(1, "Arial", tam * UI.S)
      col(UI.C[color] or UI.C.crema, opt.alpha)
      gfx.x, gfx.y = x * UI.S, (y + h * 0.12) * UI.S
      gfx.drawstr(gl.ch or "?")
    end
    x = x + gl.w + track
  end
  return ancho
end

function UI.rect(x, y, w, h, c, a, lleno)
  local S = UI.S
  col(c, a)
  gfx.rect(x * S, y * S, w * S, h * S, lleno == false and 0 or 1)
end

function UI.dentro(x, y, w, h) return UI.mx >= x and UI.mx < x + w and UI.my >= y and UI.my < y + h end

-- empieza un fotograma: lee ratón y pinta panel con tornillos
function UI.empezar()
  if UI.base_w and gfx.w > 0 and gfx.h > 0 then
    UI.S = UI.alto_libre and gfx.w / UI.base_w or math.min(gfx.w / UI.base_w, gfx.h / UI.base_h)
  end
  local S = UI.S
  UI.W, UI.H = gfx.w / S, gfx.h / S
  UI.mx, UI.my = gfx.mouse_x / S, gfx.mouse_y / S
  local cap = gfx.mouse_cap
  UI.clic = (cap & 1 == 1) and (UI.raton_antes & 1 == 0)
  UI.clic_der = (cap & 2 == 2) and (UI.raton_antes & 2 == 0)
  UI.pulsado = cap & 1 == 1
  UI.ctrl = cap & 4 == 4
  UI.rueda = gfx.mouse_wheel; gfx.mouse_wheel = 0
  if UI.base_w then
    -- herramientas con piel propia: fuera del módulo, negro (la piel se pinta encima)
    gfx.set(0, 0, 0, 1); gfx.rect(0, 0, gfx.w, gfx.h, 1)
    return
  end
  if UI.atlas then
    local p = M.extra[UI.T.panel] or M.extra.panel
    local tw = p.w / K
    for yy = 0, UI.H, tw do for xx = 0, UI.W, tw do blit(p, xx, yy) end end
  else
    UI.rect(0, 0, UI.W, UI.H, UI.C.fondo)
  end
  local t = M.extra.tornillo
  local d = t.w / K
  if UI.atlas then
    for _, q in ipairs({ { 6, 6 }, { UI.W - 6 - d, 6 }, { 6, UI.H - 6 - d }, { UI.W - 6 - d, UI.H - 6 - d } }) do
      blit(t, q[1], q[2])
    end
  end
end

function UI.poner_zoom(z)
  if z == UI.zoom then return end
  UI.zoom = z
  reaper.SetExtState("GarselTools", UI.clave_zoom, tostring(z), true)
  local alto = UI.alto_libre and math.max(UI.base_h, UI.H or UI.base_h) or UI.base_h
  local w, h = math.floor(UI.base_w * z + 0.5), math.floor(alto * z + 0.5)
  UI.reabrir(w, h)
end

-- cierra y vuelve a abrir la ventana en el mismo sitio con el tamaño nuevo
-- (gfx.init("", ...) no siempre cambia el tamaño en Windows); vuelve a cargar las imágenes
function UI.reabrir(w, h)
  local _, wx, wy = gfx.dock(-1, 0, 0, 0, 0)
  gfx.quit()
  gfx.ext_retina = 1
  gfx.init(UI.titulo, w, h, 0, wx, wy)
  UI.ret = (gfx.ext_retina and gfx.ext_retina > 0) and gfx.ext_retina or 1
  UI.raton_antes = 1   -- que el clic que ha cambiado el tamaño no cuente otra vez
  if UI.recargar then UI.recargar() end
  UI.atlas = gfx.loadimg(IMG, carpeta() .. "garsel_ui.png") >= 0
end

-- asa para estirar la ventana hacia abajo (esquina inferior derecha, herramientas con alto libre)
local asa = nil
function UI.asa_estirar()
  local x, y, t = UI.W - 26, UI.H - 26, 22
  local sobre = UI.dentro(x, y, t, t)
  -- tres rayitas en diagonal, como las de cualquier ventana
  for k = 0, 2 do
    local d = 6 + k * 5
    local a = (sobre or asa) and 0.95 or 0.6
    gfx.set(0.12, 0.12, 0.13, a)
    gfx.line((x + t - 3) * UI.S, (y + t - 3 - d) * UI.S, (x + t - 3 - d) * UI.S, (y + t - 3) * UI.S, 1)
    gfx.line((x + t - 2) * UI.S, (y + t - 3 - d) * UI.S, (x + t - 2 - d) * UI.S, (y + t - 3) * UI.S, 1)
    gfx.set(1, 1, 1, a * 0.45)
    gfx.line((x + t - 3) * UI.S, (y + t - 2 - d) * UI.S, (x + t - 2 - d) * UI.S, (y + t - 3) * UI.S, 1)
  end
  if UI.clic and sobre then asa = { y0 = gfx.mouse_y, h0 = gfx.h }; UI.clic = false end
  if asa then
    local ret = UI.ret or 1
    local minh = (UI.base_h - 260) * UI.S
    local hfis = math.max(minh, asa.h0 + (gfx.mouse_y - asa.y0))
    local w, h = math.floor(gfx.w / ret + 0.5), math.floor(hfis / ret + 0.5)
    if gfx.mouse_cap & 1 == 1 then
      if math.abs(hfis - gfx.h) > 3 then gfx.init("", w, h) end   -- en directo, si la ventana se deja
    else
      if math.abs(hfis - gfx.h) > 3 then UI.reabrir(w, h) end     -- si no se ha dejado, al soltar
      asa = nil
      UI.guardar_alto()
    end
  end
  return sobre or asa ~= nil
end


---------------------------------------------------------------------------
-- AVISO DE ACTUALIZACIÓN: como mucho una vez al día mira en GitHub si hay
-- una versión nueva de Garsel Tools y enseña una franja naranja arriba.
-- Sin internet no hace nada. La ✕ la oculta hasta la siguiente versión.
---------------------------------------------------------------------------
UI.VERSION = "3.4"   -- versión de este paquete (por si ReaPack no la da)
local URL_VERSION = "https://raw.githubusercontent.com/GarciaEtxeberria/garsel-strip/main/Garsel%20Tools/version.txt"
local av = { estado = "inicio" }

local function partes(v) local t = {}; for n in tostring(v):gmatch("%d+") do t[#t + 1] = tonumber(n) end; return t end
local function mas_nueva(a, b)   -- ¿a es más nueva que b?
  local x, y = partes(a), partes(b)
  for i = 1, math.max(#x, #y) do
    local p, q = x[i] or 0, y[i] or 0
    if p ~= q then return p > q end
  end
  return false
end
local function version_local()
  if reaper.ReaPack_GetOwner then
    local ok, entry = pcall(reaper.ReaPack_GetOwner, carpeta() .. "Garsel_UI.lua")
    if ok and entry then
      local ok2, r, _, _, _, _, _, ver = pcall(reaper.ReaPack_GetEntryInfo, entry)
      pcall(reaper.ReaPack_FreeEntry, entry)
      if ok2 and r and ver and ver ~= "" then return ver end
    end
  end
  return UI.VERSION
end

local function comprobar()
  if av.estado == "inicio" then
    av.local_v = version_local()
    av.remota = reaper.GetExtState("GarselTools", "version_remota")
    local hoy = os.date("%Y%m%d")
    if reaper.GetExtState("GarselTools", "comprobado") ~= hoy then
      av.tmp = reaper.GetResourcePath() .. "/Data/garsel_tools_version.txt"
      os.remove(av.tmp)
      -- curl viene con Windows 10/11 y con macOS; -1 = no esperar (no frena la ventana)
      reaper.ExecProcess('curl -s -m 8 -o "' .. av.tmp .. '" "' .. URL_VERSION .. '"', -1)
      av.t0 = reaper.time_precise()
      av.estado = "esperando"
    else
      av.estado = "listo"
    end
  elseif av.estado == "esperando" then
    local fh = io.open(av.tmp, "r")
    local linea = fh and fh:read("l")
    if fh then fh:close() end
    if linea and linea:match("^%s*%d+%.%d+") then
      av.remota = linea:match("^%s*([%d%.]+)")
      reaper.SetExtState("GarselTools", "version_remota", av.remota, true)
      reaper.SetExtState("GarselTools", "comprobado", os.date("%Y%m%d"), true)
      os.remove(av.tmp)
      av.estado = "listo"
    elseif reaper.time_precise() - av.t0 > 15 then
      av.estado = "listo"   -- sin internet o sin curl: no pasa nada
    end
  end
end

-- texto: la función de letras de cada herramienta (x, y_centro, cadena, estilo)
function UI.aviso(texto)
  if not pcall(comprobar) then av.estado = "listo" end   -- pase lo que pase, la herramienta sigue
  if av.estado ~= "listo" then return end
  local r = av.remota
  if not r or r == "" or not mas_nueva(r, av.local_v) then return end
  if reaper.GetExtState("GarselTools", "descartada") == r then return end
  local S = UI.S
  local x, y, w, h = 14, 5, (UI.W or UI.base_w) - 28, 36
  gfx.set(0, 0, 0, 0.35); gfx.rect((x + 3) * S, (y + 4) * S, w * S, h * S, 1)
  gfx.set(1, 0.70, 0.27, 0.95); gfx.rect(x * S, y * S, w * S, h * S, 1)
  gfx.set(0.59, 0.35, 0.08, 1); gfx.rect(x * S, y * S, w * S, h * S, 0)
  texto(x + 12, y + 11, "NUEVA VERSIÓN " .. r .. " DISPONIBLE", "nota12")
  texto(x + 12, y + 25, "Extensions > ReaPack > Synchronize packages", "nota12")
  local cx, cy = x + w - 16, y + h / 2
  local sobre_x = UI.dentro(cx - 12, y, 24, h)
  gfx.set(0.16, 0.10, 0.03, sobre_x and 1 or 0.75)
  for d = -1, 1 do
    gfx.line((cx - 5) * S + d, (cy - 5) * S, (cx + 5) * S + d, (cy + 5) * S, 1)
    gfx.line((cx - 5) * S + d, (cy + 5) * S, (cx + 5) * S + d, (cy - 5) * S, 1)
  end
  if UI.clic and UI.dentro(x, y, w, h) then
    if sobre_x then
      reaper.SetExtState("GarselTools", "descartada", r, true)
    else
      local cmd = reaper.NamedCommandLookup("_REAPACK_SYNC")
      if cmd and cmd ~= 0 then
        reaper.SetExtState("GarselTools", "descartada", r, true)
        reaper.Main_OnCommand(cmd, 0)
      end
    end
    UI.clic = false
  end
end

-- guarda cuánto se ha estirado la ventana hacia abajo (herramientas con alto libre)
function UI.guardar_alto()
  if UI.alto_libre and UI.H and UI.base_h then
    reaper.SetExtState("GarselTools", "extra_" .. UI.titulo, tostring(math.floor(math.max(-260, UI.H - UI.base_h))), true)
  end
end

-- ¿ha cambiado el proyecto (deshacer, edición…) desde la última vez que se preguntó?
local ultimo_cambio = -1
function UI.proyecto_cambiado()
  local c = reaper.GetProjectStateChangeCount(0)
  if c ~= ultimo_cambio then ultimo_cambio = c; return true end
  return false
end

function UI.terminar()
  UI.raton_antes = gfx.mouse_cap
  local ch = gfx.getchar()
  -- con la ventana delante, Ctrl+Z / Ctrl+Y (o Ctrl+Mayús+Z) se los pasa a REAPER: deshacer / rehacer
  if ch == 26 then
    reaper.Main_OnCommand((gfx.mouse_cap & 8 == 8) and 40030 or 40029, 0); ch = 0
  elseif ch == 25 then
    reaper.Main_OnCommand(40030, 0); ch = 0
  end
  gfx.update()
  return ch
end

function UI.sello(cx, y)
  local s = M.extra[UI.T.sello] or M.extra.sello
  if UI.atlas then blit(s, cx - s.w / K / 2, y)
  else UI.texto(cx, y, "GARSEL AUDIO", 12, { alinear = "centro", track = 3 }) end
end

function UI.boton(x, y, w, h, txt, primario)
  local sobre = UI.dentro(x, y, w, h)
  if primario then
    UI.rect(x, y, w, h, sobre and UI.C.primario_sobre or UI.C.primario)
  else
    UI.rect(x, y, w, h, sobre and UI.C.boton_sobre or UI.C.boton)
    UI.rect(x, y, w, h, UI.C.borde, 1, false)
  end
  local th = M.tam[14].h / K
  UI.texto(x + w / 2, y + (h - th) / 2, txt, 14, { alinear = "centro", track = 1, color = primario and UI.T.texto_primario or UI.T.texto })
  return sobre and UI.clic
end

-- imagen del atlas (iconos): nombre de M.extra, en tamaño lógico
function UI.imagen(nombre, x, y, w, h, alpha)
  local r = M.extra[nombre]
  if r and UI.atlas then blit(r, x, y, w, h, alpha) end
end

-- interruptor tipo palanca (pastilla de 36 x 18)
function UI.interruptor(x, y, on)
  local S = UI.S
  local function pastilla(c, lleno)
    col(c)
    gfx.circle((x + 9) * S, (y + 9) * S, 9 * S, lleno and 1 or 0, 1)
    gfx.circle((x + 27) * S, (y + 9) * S, 9 * S, lleno and 1 or 0, 1)
    if lleno then gfx.rect((x + 9) * S, y * S, 18 * S, 18 * S, 1)
    else gfx.line((x + 9) * S, y * S, (x + 27) * S, y * S, 1); gfx.line((x + 9) * S, (y + 18) * S, (x + 27) * S, (y + 18) * S, 1) end
  end
  if on then
    pastilla(UI.C.primario, true)
    col(UI.C.lista); gfx.circle((x + 27) * S, (y + 9) * S, 6 * S, 1, 1)
  else
    pastilla(UI.C.boton, true); pastilla(UI.C.borde, false)
    col(UI.C.borde); gfx.circle((x + 9) * S, (y + 9) * S, 6 * S, 1, 1)
  end
  return UI.clic and UI.dentro(x - 4, y - 4, 44, 26)
end

-- deslizador horizontal (valor 0..1); devuelve el valor nuevo
function UI.deslizador(id, x, y, w, v, alpha)
  local a = alpha or 1
  UI.rect(x, y + 7, w, 4, UI.C.barra, 0.5 * a)
  UI.rect(x, y + 7, w * v, 4, UI.C.primario, a)
  UI.rect(x + w * v - 3, y + 1, 6, 16, UI.C.primario, a)
  if UI.clic and UI.dentro(x - 6, y - 4, w + 12, 26) then UI.arrastre = id end
  if not UI.pulsado and UI.arrastre == id then UI.arrastre = nil end
  if UI.arrastre == id then v = math.max(0, math.min(1, (UI.mx - x) / w)) end
  return v
end

function UI.radio(cx, cy, on)
  local S = UI.S
  col(UI.C.verde)
  gfx.circle(cx * S, cy * S, 7 * S, 0, 1)
  gfx.circle(cx * S, cy * S, 6 * S, 0, 1)
  if on then gfx.circle(cx * S, cy * S, 3 * S, 1, 1) end
end

function UI.casilla(x, y, on, apagada)
  local a = apagada and 0.25 or 1
  local c = UI.C.casilla or UI.C.ambar
  UI.rect(x, y, 13, 13, c, a, false)
  UI.rect(x + 1, y + 1, 11, 11, c, a, false)
  if on and not apagada then UI.rect(x + 3, y + 3, 7, 7, c) end
end

UI.M = M
return UI
-- Required Notice: Copyright (c) 2026 Garsel Audio (https://github.com/GarciaEtxeberria/garsel-strip)
-- Licencia: PolyForm Noncommercial 1.0.0 (prohibido venderlo). Ver LICENSE en el repositorio.
