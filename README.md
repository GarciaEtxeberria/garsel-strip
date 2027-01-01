# Garsel Strip

Rack de channel strip en JSFX para REAPER: caja serie 500 con 8 ranuras y 21 módulos (EQ, compresores, previo, drive, de-esser, gate, imager estéreo, EQ MATCH, JIMMY BASS…).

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

Para actualizar: cuando haya versión nueva, el plugin enseña un botón **ACTUALIZAR** abajo a la derecha (necesita el gestor de presets en marcha). También puedes hacerlo a mano con **Extensions → ReaPack → Synchronize packages**. Después, reinicia REAPER.

**Volver a una versión anterior:** *Browse packages*, clic derecho en **Garsel Strip** y elige la versión en el menú. ReaPack guarda las últimas versiones a partir de la 3.14.

## Uso rápido

- **+** añade un módulo. Arrástralo por la cara para cambiarlo de sitio; la **X** lo quita.
- **Ayudas:** deja el ratón quieto sobre un mando y sale una ventanita amarilla que explica qué hace.
- **LEARN** (panel derecho, opcional): ajusta la entrada para que los presets trabajen como se calibraron, sea cual sea el nivel de tu pista. Reproduce la parte **más fuerte**, pulsa LEARN y deja que suene unos 8 segundos. El volumen de la pista no cambia. Clic derecho = volver a 0 dB.
- **ECO / 2x:** ECO gasta menos CPU; 2x da más calidad en los módulos que saturan.
- **VIEW:** tamaño de la ventana al 100, 125 o 150 % (necesita la extensión SWS o js_ReaScriptAPI).
- **POWER:** apaga la caja entera para comparar, sin desplazar la pista.

## Garsel Tools

Herramientas para REAPER en **un solo paquete** (categoría **Garsel Tools** en *Browse packages*): se instala una vez y las herramientas nuevas llegan solas con *Synchronize packages*. Aparecen en *Actions → Show action list* y se pueden poner como botón en la barra (*clic derecho en la barra → Customize toolbar → Add*).

**Iconos:** cada herramienta copia su icono a `Data/toolbar_icons` la primera vez que se ejecuta. Para ponérselo al botón: *clic derecho en la barra → Customize toolbar*, selecciona el botón → **Icon…** → elige `Garsel_….png`. Las ventanas se ven igual en cualquier ordenador: no hace falta instalar fuentes.

| Herramienta | Qué hace |
|---|---|
| **Autoalign** (`Garsel_AlinearVoces.lua`) | Cuadra pistas con una de referencia poniendo stretch markers dentro de los items. Modo VOZ para coros y dobles, también a otra altura. Modo GUITARRA · BAJO (pensado para señal DI), que además puede cuantizar a tempo. DETECTAR marca lo que se va sin tocar el audio; ALINEAR lo corrige. Se retoca a mano moviendo los stretch markers. |
| **Autogain** (`Garsel_AutoGainStaging.lua`) | Iguala el nivel de la pista como un técnico moviendo el fader, para que el compresor reciba la señal ya nivelada. Escribe una curva de volumen en cada item, sin cortar nada y editable a mano. |
| **Freezer** (`Garsel_Congelar.lua`) | Ventana con todas las pistas para congelarlas y descongelarlas con el Freeze de REAPER. El fader, el paneo y los envíos siguen funcionando. |

## Presets

- Pincha en el nombre del preset (del rack o de un módulo) y se abre el navegador. Se queda abierto mientras pruebas; las flechas arriba y abajo pasan al siguiente.
- **DRUMS, BASS, GUITARS, VOCALS…**: presets de fábrica.
- **GARSEL**: presets de Garsel Audio. Llegan solos con *Synchronize packages* y son de solo lectura.
- **USER**: los tuyos, con las carpetas y subcarpetas que quieras. En **Favorites** aparece todo lo que marques con la estrella. Están en `<REAPER>/Data/GarselStrip/presets/<MÓDULO>/…` (archivos `.gsp`); ReaPack nunca toca esa carpeta.

### Publicar presets en GARSEL (para el autor)

1. Copia los `.gsp` a `GarselStrip/garsel/<MÓDULO>/` en este repo (el rack es `RACK`), sin carpetas: en el navegador salen todos en una lista por nombre.
2. Commit + push, `python3 tools/gen_index.py <hash> <versión nueva> "<changelog>" <versión Presets.lua> "<changelog Presets.lua>"`, commit + push del `index.xml`. La versión del plugin tiene que subir para que *Synchronize* traiga los archivos.

## Contenido

- `GarselStrip/GarselStrip.jsfx`: el plugin
- `GarselStrip/data/`: constantes (se cargan al abrir)
- `GarselStrip/img/`: caras de los módulos y del rack
- `GarselStrip/IR/`: respuestas de impulso del CABINET de JIMMY BASS
- `GarselStrip/garsel/`: presets de la familia GARSEL (la carpeta aparece con los primeros)
- `GarselStrip/GarselStrip_Presets.lua`: gestor de presets
- `Garsel Tools/`: scripts de utilidad para REAPER

## Licencia

© 2026 Garsel Audio. **Gratis para usar y compartir; prohibido venderlo.**

| | |
|---|---|
| ✅ Puedes | Usarlo, estudiarlo, modificarlo y pasarlo gratis, citando a Garsel Audio y con esta misma licencia. |
| ✅ Puedes | Usarlo en tu música y en tus mezclas, también en trabajos cobrados. Es un permiso adicional de Garsel Audio: lo que hagas *con* el plugin es tuyo. |
| ❌ No puedes | Vender el plugin, sus módulos, scripts, caras, presets o impulsos, ni meterlos en un producto o servicio de pago, ni enteros ni modificados. |

- **Código** (plugin, scripts, herramientas y presets): [PolyForm Noncommercial 1.0.0](LICENSE).
- **Arte e impulsos** (caras, fondos, iconos, logo e IR): [CC BY-NC 4.0](LICENSE-ART.md).

Créditos en [CREDITS.md](CREDITS.md).
