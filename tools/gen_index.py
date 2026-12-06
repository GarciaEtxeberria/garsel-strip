"""Genera index.xml de ReaPack apuntando a un commit concreto.
Uso: python3 tools/gen_index.py <hash_del_commit> <version_plugin> "<changelog>" [<version_script> "<changelog_script>"]
Incluye todo lo que haya en GarselStrip/ (el jsfx y sus data/img/IR); el .lua va como script aparte.
Cada .lua de "Garsel Tools/" se publica como script propio en la categoria Garsel Tools,
con nombre, version y changelog leidos de su cabecera (@description, @version, @changelog)."""
import os, sys, datetime, re, urllib.parse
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

TD = os.path.join(ROOT, "Garsel Tools")
tbase = f"https://raw.githubusercontent.com/GarciaEtxeberria/garsel-strip/{C}/" + urllib.parse.quote("Garsel Tools") + "/"
tools = []
for f in sorted(os.listdir(TD)) if os.path.isdir(TD) else []:
    if not f.endswith(".lua"): continue
    head = open(os.path.join(TD, f), encoding="utf-8").read(4000)
    tag = lambda k, d="": (re.search(rf"^-- @{k}\s+(.+)$", head, re.M) or [None, d])[1].strip()
    tools.append(f'''    <reapack name="{f}" type="script" desc="{tag("description", f)}">
      <version name="{tag("version", "1.0")}" author="Garsel Audio" time="{now}">
        <changelog><![CDATA[{tag("changelog", "Primera version.")}]]></changelog>
        <source main="main">{tbase}{urllib.parse.quote(f)}</source>
      </version>
    </reapack>''')
tcat = (f'''
  <category name="Garsel Tools">
{NL.join(tools)}
  </category>''') if tools else ""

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
  </category>{tcat}
  <metadata>
    <link rel="website" href="https://github.com/GarciaEtxeberria/garsel-strip">Repositorio</link>
  </metadata>
</index>
'''
out = os.path.join(ROOT, "index.xml"); open(out, "w").write(x)
xml.dom.minidom.parse(out); print("index.xml ok:", len(files) + 1, "archivos, version", VER, "|", len(tools), "herramientas")
