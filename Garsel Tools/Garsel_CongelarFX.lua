-- @description Garsel Tools - Congelar FX de pistas
-- @version 1.0
-- @author Garsel Audio
-- @about
--   Abre una ventana tipo desplegable junto al ratón con todas las pistas del proyecto.
--   Cada pista tiene una casilla "Congelada": al marcarla se hace bypass de TODA la
--   cadena de FX de la pista (igual que el botón FX de la pista), conservando los
--   parámetros y el bypass individual de cada plugin. Fader, pan, mute y envíos
--   siguen funcionando con normalidad.
--   - Clic en una fila: congela/descongela.
--   - Clic y arrastrar sobre varias filas: aplica lo mismo a todas.
--   - Rueda del ratón: desplazar. Esc o volver a pulsar el botón: cerrar.
--   Sin dependencias (no necesita ReaImGui ni SWS).

local r = reaper
local TITLE = "Congelar FX de pistas"
local ROW_H, HEADER_H = 22, 62
local W = 440

-- Pulsar otra vez el botón cierra la ventana (REAPER 7+)
if r.set_action_options then r.set_action_options(1) end
local _, _, sec, cmd = r.get_action_context()
r.SetToggleCommandState(sec, cmd, 1)
r.RefreshToolbar2(sec, cmd)

---------------------------------------------------------------- datos
local function get_tracks()
  local t = {}
  for i = 0, r.CountTracks(0) - 1 do
    local tr = r.GetTrack(0, i)
    local _, name = r.GetTrackName(tr)
    t[#t + 1] = {
      tr = tr, idx = i + 1, name = name,
      depth = r.GetTrackDepth(tr),
      fx = r.TrackFX_GetCount(tr),
      inst = r.TrackFX_GetInstrument(tr) >= 0,
      frozen = r.GetMediaTrackInfo_Value(tr, "I_FXEN") == 0,
      col = r.GetTrackColor(tr),
    }
  end
  return t
end

local function set_frozen(tr, state)
  r.SetMediaTrackInfo_Value(tr, "I_FXEN", state and 0 or 1)
end

---------------------------------------------------------------- dibujo
local function col(R, G, B, a) gfx.set(R / 255, G / 255, B / 255, a or 1) end
local function inside(x, y, w, h)
  return gfx.mouse_x >= x and gfx.mouse_x < x + w and gfx.mouse_y >= y and gfx.mouse_y < y + h
end
local function text(s, x, y) gfx.x, gfx.y = x, y; gfx.drawstr(s) end

local press = false
local function button(label, x, y, w, h)
  local hov = inside(x, y, w, h)
  if hov then col(78, 78, 88) else col(58, 58, 66) end
  gfx.rect(x, y, w, h, 1)
  col(225, 225, 225)
  local tw, th = gfx.measurestr(label)
  text(label, x + (w - tw) / 2, y + (h - th) / 2)
  return hov and press
end

local function checkbox(x, y, on)
  if on then
    col(80, 160, 230); gfx.rect(x, y, 14, 14, 1)
    col(255, 255, 255)
    gfx.line(x + 3, y + 7, x + 6, y + 10); gfx.line(x + 3, y + 8, x + 6, y + 11)
    gfx.line(x + 6, y + 10, x + 11, y + 3); gfx.line(x + 6, y + 11, x + 11, y + 4)
  else
    col(150, 150, 160); gfx.rect(x, y, 14, 14, 0)
  end
end

---------------------------------------------------------------- ventana
local n0 = r.CountTracks(0)
local H = math.max(200, math.min(HEADER_H + n0 * ROW_H + 6, 640))
local mx, my = r.GetMousePosition()
gfx.init(TITLE, W, H, 0, mx - 20, my + 10)
gfx.setfont(1, "Arial", 15)

local scroll, prev_down, drag_target, pending_undo = 0, false, nil, false

local function finish()
  r.SetToggleCommandState(sec, cmd, 0)
  r.RefreshToolbar2(sec, cmd)
  gfx.quit()
end
r.atexit(finish)

local function apply_all(tracks, state)
  r.Undo_BeginBlock()
  for _, t in ipairs(tracks) do set_frozen(t.tr, state) end
  r.Undo_EndBlock(state and "Congelar FX de todas las pistas" or "Descongelar FX de todas las pistas", 1)
end

local function loop()
  local ch = gfx.getchar()
  if ch == -1 or ch == 27 then return end

  local tracks = get_tracks()
  local down = (gfx.mouse_cap & 1) == 1
  press = down and not prev_down
  local release = (not down) and prev_down
  prev_down = down

  if gfx.mouse_wheel ~= 0 then
    scroll = scroll - gfx.mouse_wheel / 120 * ROW_H * 2
    gfx.mouse_wheel = 0
  end
  local max_scroll = math.max(0, #tracks * ROW_H - (gfx.h - HEADER_H))
  scroll = math.max(0, math.min(scroll, max_scroll))

  col(34, 34, 38); gfx.rect(0, 0, gfx.w, gfx.h, 1)

  -- lista de pistas
  for i, t in ipairs(tracks) do
    local y = HEADER_H + (i - 1) * ROW_H - scroll
    if y + ROW_H > HEADER_H and y < gfx.h then
      local hov = gfx.mouse_y >= HEADER_H and inside(0, y, gfx.w, ROW_H)

      if t.frozen then col(38, 58, 84) elseif i % 2 == 0 then col(42, 42, 47) else col(38, 38, 42) end
      gfx.rect(0, y, gfx.w, ROW_H, 1)
      if hov then col(255, 255, 255, 0.07); gfx.rect(0, y, gfx.w, ROW_H, 1) end

      -- interacción: clic o arrastre
      if hov and press then drag_target = not t.frozen end
      if hov and down and drag_target ~= nil and t.frozen ~= drag_target then
        set_frozen(t.tr, drag_target); t.frozen = drag_target; pending_undo = true
      end

      checkbox(12, y + 4, t.frozen)

      if t.col ~= 0 then
        local R, G, B = r.ColorFromNative(t.col)
        col(R, G, B); gfx.rect(34, y + 3, 4, ROW_H - 6, 1)
      end

      col(140, 140, 150); text(tostring(t.idx), 44, y + 3)
      if t.fx == 0 then col(120, 120, 128) else col(230, 230, 230) end
      text(t.name, 74 + t.depth * 12, y + 3)

      local right = gfx.w - 10
      local fxs = t.fx .. " FX"
      local fw = gfx.measurestr(fxs)
      col(150, 150, 160); text(fxs, right - fw, y + 3)
      if t.inst then
        local iw = gfx.measurestr("INSTR")
        col(240, 160, 60); text("INSTR", right - fw - iw - 10, y + 3)
      end
    end
  end

  if release then
    if pending_undo then r.Undo_OnStateChangeEx("Congelar/descongelar FX de pistas", 1, -1) end
    drag_target, pending_undo = nil, false
  end

  -- cabecera (se dibuja encima para tapar el scroll)
  col(28, 28, 32); gfx.rect(0, 0, gfx.w, HEADER_H, 1)
  local nf = 0
  for _, t in ipairs(tracks) do if t.frozen then nf = nf + 1 end end
  col(200, 200, 210)
  text(("Pistas: %d   ·   Congeladas: %d"):format(#tracks, nf), 12, 8)

  local bw = math.floor((gfx.w - 36) / 2)
  if button("Congelar todas", 12, 30, bw, 22) then apply_all(tracks, true) end
  if button("Descongelar todas", 24 + bw, 30, bw, 22) then apply_all(tracks, false) end
  col(70, 70, 80); gfx.line(0, HEADER_H - 1, gfx.w, HEADER_H - 1)

  gfx.update()
  r.defer(loop)
end

loop()
