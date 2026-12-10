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

## Garsel Tools

Herramientas para REAPER en **un solo paquete** (categoría **Garsel Tools** en *Browse packages*): se instala una vez y las herramientas nuevas llegan solas con *Synchronize packages*. Aparecen en *Actions → Show action list* y se pueden poner como botón en la barra (*clic derecho en la barra → Customize toolbar → Add*).

**Iconos:** cada herramienta copia su icono a `Data/toolbar_icons` la primera vez que se ejecuta. Para ponérselo al botón: *clic derecho en la barra → Customize toolbar*, selecciona el botón → **Icon…** → elige `Garsel_….png`. Las ventanas se ven igual en cualquier ordenador: no hace falta instalar fuentes.

| Script | Qué hace |
|---|---|
| `Garsel_AlinearVoces.lua` | **Garsel Align**. Modo VOZ: eliges la pista de referencia y las pistas a cuadrar, y pone stretch markers dentro de los items (estilo VocAlign), también para coros a otra altura. Modo GUITARRA · BAJO (pensado para señal DI): cuantiza la referencia a tempo (1/8, 1/16, 1/32 y fuerza) y pega las demás a ella; DETECTAR marca sin tocar el audio lo que se va de la referencia (rojo) o del tempo (ámbar). Todo se corrige luego moviendo los stretch markers. |
| `Garsel_Congelar.lua` | Ventana con todas las pistas, cada una CONGELADA (azul) o ACTIVA. Clic en una pista = congelar/descongelar con el Freeze de REAPER. Fader, paneo y envíos siguen funcionando en el mezclador. |
| `Garsel_AutoGainStaging.lua` | Un clic: borra las partes sin señal de los items seleccionados (o de las pistas seleccionadas) y ajusta la ganancia de item a -18 dBFS RMS sin pasar de -6 dBFS de pico. |

## Presets

- **Tus presets**: se guardan con *Save* en `<REAPER>/Effects/GarselStrip/presets/<MÓDULO>/…` (archivos `.gsp`). ReaPack nunca toca esta carpeta.
- **Ediciones de Garsel Audio**: salen en el menú de presets dentro de **GARSEL EDICIONES** y llegan solas con *Synchronize packages*. Son de solo lectura: si cambias una y le das a *Save* (con el mismo nombre o con otro), se guarda como preset tuyo y la edición queda igual.

### Publicar una edición (para el autor)

1. En el plugin, guarda los presets con *Save* en una carpeta con el nombre de la edición (p. ej. `Pop Punk`).
2. Copia esa carpeta de `presets/<MÓDULO>/` a `GarselStrip/editions/<MÓDULO>/` en este repo (mismo nombre de módulo).
3. Commit + push, `python3 tools/gen_index.py <hash> <versión nueva> "<changelog>" <versión Presets.lua> "<changelog Presets.lua>"`, commit + push del `index.xml`. La versión del plugin tiene que subir para que *Synchronize* traiga los archivos.

## Contenido

- `GarselStrip/GarselStrip.jsfx`: el plugin
- `GarselStrip/data/`: constantes (se cargan al abrir)
- `GarselStrip/img/`: caras de los módulos y del rack
- `GarselStrip/IR/`: respuestas de impulso del CABINET de JIMMY BASS
- `GarselStrip/editions/`: ediciones de presets de Garsel Audio (solo lectura)
- `GarselStrip/GarselStrip_Presets.lua`: gestor de presets
- `Garsel Tools/`: scripts de utilidad para REAPER

Créditos en [CREDITS.md](CREDITS.md).
