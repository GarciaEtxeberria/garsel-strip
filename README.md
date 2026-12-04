# Garsel Strip

Rack de channel strip en JSFX para REAPER: caja serie 500 con 8 ranuras y 18 módulos (EQ, compresores, previo, drive, de-esser, gate, JIMMY BASS…).

Proyecto **educativo, sin uso comercial**, de Garsel Audio.

## Instalar con ReaPack

1. Instala [ReaPack](https://reapack.com) si no lo tienes y reinicia REAPER.
2. **Extensions → ReaPack → Import repositories…** y pega:
   ```
   https://raw.githubusercontent.com/GarciaEtxeberria/garsel-strip/main/index.xml
   ```
3. **Extensions → ReaPack → Browse packages**, busca **Garsel Strip**, clic derecho → **Install** y **Apply**.
   Se instalan dos paquetes: el plugin (`JS: Garsel Strip`) y el gestor de presets.
4. **Solo una vez, para poder guardar presets:** *Actions → Show action list*, busca `GarselStrip_Presets`, selecciónalo y pulsa **Run**. A partir de ahí arranca solo con REAPER. Si te lo saltas, al pulsar *Save* el plugin abre una ventana que explica los 3 pasos y se pone en verde cuando ya está.

Para actualizar: **Extensions → ReaPack → Synchronize packages**.

## Presets

Los presets de usuario se guardan en `<REAPER>/Effects/GarselStrip/presets/<MÓDULO>/…` (archivos `.gsp`).

## Contenido

- `GarselStrip/GarselStrip.jsfx`: el plugin
- `GarselStrip/data/`: constantes (se cargan al abrir)
- `GarselStrip/img/`: caras de los módulos y del rack
- `GarselStrip/IR/`: respuestas de impulso del CABINET de JIMMY BASS
- `GarselStrip/GarselStrip_Presets.lua`: gestor de presets

Créditos en [CREDITS.md](CREDITS.md).
