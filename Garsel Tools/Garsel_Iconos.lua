-- @noindex
-- Garsel Audio · copia los iconos de barra de Garsel Tools a <REAPER>/Data/toolbar_icons
-- (100 %, 150 % y 200 %). Solo escribe si el icono falta o ha cambiado.
return function(dir)
  local src = dir .. "toolbar_icons/"
  local dst = reaper.GetResourcePath() .. "/Data/toolbar_icons/"
  for _, sub in ipairs({ "", "150/", "200/" }) do
    local i = 0
    while true do
      local name = reaper.EnumerateFiles(src .. sub, i)
      if not name then break end
      i = i + 1
      if name:lower():match("%.png$") then
        local f = io.open(src .. sub .. name, "rb")
        if f then
          local data = f:read("*a"); f:close()
          local g = io.open(dst .. sub .. name, "rb")
          local old = g and g:read("*a"); if g then g:close() end
          if old ~= data then
            reaper.RecursiveCreateDirectory(dst .. sub, 0)
            g = io.open(dst .. sub .. name, "wb"); if g then g:write(data); g:close() end
          end
        end
      end
    end
  end
end
-- Required Notice: Copyright (c) 2026 Garsel Audio (https://github.com/GarciaEtxeberria/garsel-strip)
-- Licencia: PolyForm Noncommercial 1.0.0 (prohibido venderlo). Ver LICENSE en el repositorio.
