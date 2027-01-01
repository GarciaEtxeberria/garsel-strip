# Iconos de barra Garsel: 3 estados en horizontal (normal, ratón encima, pulsado/encendido)
import math, os
from PIL import Image, ImageDraw
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Garsel Tools", "toolbar_icons")
VERDE, AMBAR, NAR, AZUL, FONDO = (93,202,165), (239,159,39), (216,90,48), (133,183,235), (44,44,42)
def onda(d, y, col, s, w):
    pts = [(s*(8+i*0.5), s*(y + 6*math.sin(i*0.16))) for i in range(0, 97)]
    d.line(pts, fill=col, width=w, joint="curve")
def alinear(d, s, est):
    onda(d, 22, VERDE, s, int(3*s)); onda(d, 42, AMBAR, s, int(3*s))
    d.line([(32*s, 9*s), (32*s, 56*s)], fill=NAR, width=int(2.5*s))
    d.polygon([(27*s, 6*s), (37*s, 6*s), (32*s, 12*s)], fill=NAR)
def congelar(d, s, est):
    col = (30,40,52) if est == 2 else AZUL
    for k in range(3):
        a = k*math.pi/3; dx, dy = math.cos(a)*20*s, math.sin(a)*20*s
        d.line([(32*s-dx, 32*s-dy), (32*s+dx, 32*s+dy)], fill=col, width=int(3*s))
        for sg in (1, -1):
            ex, ey = 32*s+sg*dx*0.75, 32*s+sg*dy*0.75
            for b in (a+math.pi/2*0.6, a-math.pi/2*0.6):
                pass
    for sg in (1,-1):
        for k in range(6):
            a = k*math.pi/3; ex, ey = 32*s+math.cos(a)*14*s, 32*s+math.sin(a)*14*s
            for b in (a+2.4, a-2.4):
                d.line([(ex, ey), (ex+math.cos(b)*6*s, ey+math.sin(b)*6*s)], fill=col, width=int(2.5*s))
def gain(d, s, est):
    # Autogain: pantalla verde con la línea objetivo ámbar y la curva azul con puntos
    d.rounded_rectangle([8*s, 12*s, 56*s, 52*s], radius=5*s, fill=(150,152,152), outline=(20,20,20), width=int(1.5*s))
    d.rounded_rectangle([12*s, 16*s, 52*s, 48*s], radius=3*s, fill=(30,52,44))
    x = 14
    while x < 50:
        d.line([(x*s, 25*s), (min(x+3, 50)*s, 25*s)], fill=AMBAR, width=int(2*s)); x += 6
    pts = [(15, 40), (23, 40), (28, 27), (35, 27), (40, 35), (49, 33)]
    d.line([(x*s, y*s) for x, y in pts], fill=AZUL, width=int(2.5*s), joint="curve")
    for x, y in pts[::1]:
        d.ellipse([(x-2.6)*s, (y-2.6)*s, (x+2.6)*s, (y+2.6)*s], fill=AZUL)
def balance(d, s, est):
    # Balance: tres niveles con su referencia turquesa
    for x, yo, ref in ((17, 26, 20), (32, 38, 38), (47, 22, 32)):
        d.line([(x*s, 11*s), (x*s, 53*s)], fill=(110,108,102), width=int(2.5*s))
        d.line([((x-6)*s, ref*s), ((x+6)*s, ref*s)], fill=(111,214,208), width=int(3*s))
        d.ellipse([(x-4.5)*s, (yo-4.5)*s, (x+4.5)*s, (yo+4.5)*s], fill=AMBAR)
ICONOS = {"Garsel_AlinearVoces": alinear, "Garsel_Congelar": congelar, "Garsel_AutoGainStaging": gain, "Garsel_Balance": balance}
def estado(fn, est, px):
    S = 4; big = 64*S
    im = Image.new("RGBA", (big, big), (0,0,0,0)); d = ImageDraw.Draw(im)
    fondo = {0: FONDO, 1: (62,60,56), 2: (190,215,240) if fn is congelar else (80,76,68)}[est]
    d.rounded_rectangle([2*S, 2*S, big-2*S, big-2*S], radius=9*S, fill=fondo)
    fn(d, S, est)
    return im.resize((px, px), Image.LANCZOS)
for nombre, fn in ICONOS.items():
    for carpeta, px in (("", 30), ("150", 45), ("200", 60)):
        tira = Image.new("RGBA", (px*3, px), (0,0,0,0))
        for est in range(3): tira.alpha_composite(estado(fn, est, px), (px*est, 0))
        os.makedirs(os.path.join(OUT, carpeta), exist_ok=True)
        tira.save(os.path.join(OUT, carpeta, nombre + ".png"))
prev = Image.new("RGBA", (60*3+40, 62*len(ICONOS)+40), (240,238,232,255))
for i, n in enumerate(ICONOS):
    prev.alpha_composite(Image.open(os.path.join(OUT, "200", n + ".png")), (20, 20 + i*62))
print("ok")
