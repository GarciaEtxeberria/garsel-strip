"""Genera index.xml de ReaPack apuntando a un commit concreto.
Uso: python3 tools/gen_index.py <hash_del_commit> <version_plugin> "<changelog>" [<version_script> "<changelog_script>"]
Incluye todo lo que haya en GarselStrip/ (el jsfx y sus data/img/IR); el .lua va como script aparte.
"Garsel Tools/" se publica como un solo paquete (ver mas abajo)."""
import os, sys, datetime, re, urllib.parse
import xml.dom.minidom
from xml.sax.saxutils import escape

C, VER, CL = sys.argv[1], sys.argv[2], sys.argv[3]
SVER = sys.argv[4] if len(sys.argv) > 4 else "1.1"
SCL = sys.argv[5] if len(sys.argv) > 5 else "Funciona instalado por ReaPack: actualiza la linea de arranque en __startup.lua si apuntaba a otra copia."
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PK = os.path.join(ROOT, "GarselStrip")
base = f"https://raw.githubusercontent.com/GarciaEtxeberria/garsel-strip/{C}/GarselStrip/"
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

files = []
for r, _, fs in os.walk(PK):
    for f in fs:
        p = os.path.relpath(os.path.join(r, f), PK).replace(os.sep, "/")
        if p not in ("GarselStrip.jsfx", "GarselStrip_Presets.lua"): files.append(p)
files.sort()
src = [f'        <source file="GarselStrip.jsfx">{base}GarselStrip.jsfx</source>']
# las rutas pueden llevar espacios o acentos (ediciones de presets): URL codificada y atributo escapado
# garsel/<MODULO>/...gsp (familia GARSEL del navegador) se instala en Data/GarselStrip/garsel: dentro de Effects saldrian como efectos
src += [(f'        <source type="data" file="GarselStrip/{escape(p, {chr(34): "&quot;"})}">' if p.startswith("garsel/") else f'        <source file="{escape(p, {chr(34): "&quot;"})}">')
        + f'{base}{urllib.parse.quote(p)}</source>' for p in files]
NL = "\n"

TD = os.path.join(ROOT, "Garsel Tools")
tbase = f"https://raw.githubusercontent.com/GarciaEtxeberria/garsel-strip/{C}/" + urllib.parse.quote("Garsel Tools") + "/"
# Garsel Tools va como UN solo paquete: al instalarlo una vez, las herramientas nuevas llegan solas con Synchronize.
# - cada .lua con @description (y sin @noindex) es una accion (main)
# - el resto (librerias @noindex, imagenes) se instala al lado
# - version y changelog del paquete: "Garsel Tools/version.txt" (linea 1 = version, resto = changelog)
tsrc, tdesc = [], []
for f in sorted(os.listdir(TD)) if os.path.isdir(TD) else []:
    full = os.path.join(TD, f)
    if f == "toolbar_icons":  # iconos de barra (100/150/200 %), los copia Garsel_Iconos.lua
        for r_, _, fs in os.walk(full):
            for g in sorted(fs):
                rel = os.path.relpath(os.path.join(r_, g), TD).replace(os.sep, "/")
                tsrc.append(f'        <source file="{rel}">{tbase}{urllib.parse.quote(rel)}</source>')
        continue
    if os.path.isdir(full) or f == "version.txt": continue
    url = tbase + urllib.parse.quote(f)
    if f.endswith(".lua"):
        head = open(full, encoding="utf-8").read(4000)
        m = re.search(r"^-- @description\s+(.+)$", head, re.M)
        if "@noindex" not in head and m:
            tsrc.append(f'        <source main="main" file="{f}">{url}</source>')
            tdesc.append(m[1].strip())
            continue
    tsrc.append(f'        <source file="{f}">{url}</source>')
tcat = ""
if tsrc:
    vt = open(os.path.join(TD, "version.txt"), encoding="utf-8").read().split("\n", 1)
    tver, tcl = vt[0].strip(), (vt[1].strip() if len(vt) > 1 else "")
    tcat = f'''
  <category name="Garsel Tools">
    <reapack name="Garsel Tools" type="script" desc="Garsel Tools - herramientas para REAPER">
      <metadata>
        <description><![CDATA[{"; ".join(tdesc)}]]></description>
      </metadata>
      <version name="{tver}" author="Garsel Audio" time="{now}">
        <changelog><![CDATA[{tcl}]]></changelog>
{NL.join(tsrc)}
      </version>
    </reapack>
  </category>'''
tools = tsrc

x = f'''<?xml version="1.0" encoding="utf-8"?>
<index version="1" name="Garsel Strip">
  <category name="GarselStrip">
    <reapack name="GarselStrip.jsfx" type="effect" desc="Garsel Strip">
      <metadata>
        <description><![CDATA[Rack de channel strip serie 500: 8 ranuras, 19 modulos. Uso educativo, sin uso comercial.]]></description>
      </metadata>
      <version name="{VER}" author="Garsel Audio" time="{now}">
        <changelog><![CDATA[{CL}]]></changelog>
{NL.join(src)}
      </version>
    </reapack>
    <reapack name="GarselStrip_Presets.lua" type="script" desc="GarselStrip - Preset manager">
      <version name="{SVER}" author="Garsel Audio" time="{now}">
        <changelog><![CDATA[{SCL}]]></changelog>
        <source main="main">{base}GarselStrip_Presets.lua</source>
        <source file="ui/Garsel_UI.lua">{tbase}Garsel_UI.lua</source>
        <source file="ui/garsel_ui.png">{tbase}garsel_ui.png</source>
      </version>
    </reapack>
  </category>{tcat}
  <metadata>
    <link rel="website" href="https://github.com/GarciaEtxeberria/garsel-strip">Repositorio</link>
  </metadata>
</index>
'''
out = os.path.join(ROOT, "index.xml")
# Versiones anteriores: se conservan las KEEP ultimas de cada paquete, para poder volver atras desde ReaPack.
# La nueva va SIEMPRE la primera: el aviso de actualizacion (GarselStrip_Presets.lua) lee la primera de cada paquete.
KEEP = 5
PKG = re.compile(r'(<reapack name="([^"]+)".*?)(    </reapack>)', re.S)
VRE = re.compile(r'      <version name="([^"]+)".*?</version>\n', re.S)
old = {}
if os.path.exists(out):
    for m in PKG.finditer(open(out, encoding="utf-8").read()):
        old[m[2]] = [(v[1], v[0]) for v in VRE.finditer(m[1])]
def keep(m):
    new = {v[1] for v in VRE.finditer(m[1])}
    prev = [t for n, t in old.get(m[2], []) if n not in new][:KEEP]
    return m[1] + "".join(prev) + m[3]
x = PKG.sub(keep, x)
open(out, "w", encoding="utf-8").write(x)
xml.dom.minidom.parse(out); print("index.xml ok:", len(files) + 1, "archivos, version", VER, "|", len(tools), "herramientas")
