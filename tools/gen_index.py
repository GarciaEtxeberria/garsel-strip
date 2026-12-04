"""Genera index.xml de ReaPack apuntando a un commit concreto.
Uso: python3 tools/gen_index.py <hash_del_commit> <version_plugin> "<changelog>" [<version_script> "<changelog_script>"]
Incluye todo lo que haya en GarselStrip/ (el jsfx y sus data/img/IR); el .lua va como script aparte."""
import os, sys, datetime
import xml.dom.minidom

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
src += [f'        <source file="{p}">{base}{p}</source>' for p in files]
NL = "\n"
x = f'''<?xml version="1.0" encoding="utf-8"?>
<index version="1" name="Garsel Strip">
  <category name="GarselStrip">
    <reapack name="GarselStrip.jsfx" type="effect" desc="Garsel Strip">
      <metadata>
        <description><![CDATA[Rack de channel strip serie 500: 8 ranuras, 18 modulos. Uso educativo, sin uso comercial.]]></description>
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
      </version>
    </reapack>
  </category>
  <metadata>
    <link rel="website" href="https://github.com/GarciaEtxeberria/garsel-strip">Repositorio</link>
  </metadata>
</index>
'''
out = os.path.join(ROOT, "index.xml"); open(out, "w").write(x)
xml.dom.minidom.parse(out); print("index.xml ok:", len(files) + 1, "archivos, version", VER)
