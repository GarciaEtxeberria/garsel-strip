"""Atlas del modulo EQ MATCH (GarselStrip) y piezas de Garsel Balance: aluminio, negro y ambar.
Uso: gen_eqmatch.py <carpeta con saira400/500/600.ttf, michroma.ttf y spectral.ttf> (Google Fonts, SIL OFL; van pintadas en la imagen)."""
import os, sys, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageOps
FD = sys.argv[1]; ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
GT = os.path.join(ROOT, "Garsel Tools")
def F(n, s): return ImageFont.truetype(os.path.join(FD, n + ".ttf"), int(s))
al = Image.open(os.path.join(GT, "autoalign_fondo_voz.jpg")).convert("RGB")
def tile(t, w, h):
    o = Image.new("RGB", (w, h))
    for j in range(h//t.height+1):
        for i in range(w//t.width+1):
            k = ImageOps.mirror(t) if i % 2 else t; k = ImageOps.flip(k) if j % 2 else k
            o.paste(k, (i*t.width, j*t.height))
    return o
METAL = al.crop((60, 6, 380, 30)); NEGRO = al.crop((120, 1330, 700, 1440))
AM, TU, GR, CR = (255, 166, 48), (111, 214, 208), (158, 158, 160), (232, 232, 230)
def T(d, x, y, s, f, c, a="l", sp=2):
    tw = sum(f.getlength(q) for q in s) + sp*(len(s)-1); x -= tw if a == "r" else tw/2 if a == "m" else 0
    for q in s: d.text((x, y), q, font=f, fill=c, anchor="lm"); x += f.getlength(q) + sp
# perilla plateada sin marca (mediana de los fotogramas de la de Autogain) + marca nueva
st = np.asarray(Image.open(os.path.join(GT, "autogain_perilla_g.png")).convert("RGBA")).reshape(49, 168, 168, 4)
BASE = Image.fromarray(np.median(st, axis=0).astype("uint8"), "RGBA")
def perilla(lado, diam, frac):
    k = 4; n = lado*k; o = Image.new("RGBA", (n, n), (0, 0, 0, 0)); d = ImageDraw.Draw(o); c = n/2; r = diam*k/2
    s = Image.new("RGBA", (n, n), (0, 0, 0, 0)); ImageDraw.Draw(s).ellipse([c-r, c-r+r*.12, c+r, c+r+r*.12], fill=(0, 0, 0, 190)); s = s.filter(ImageFilter.GaussianBlur(r*.09))
    o = Image.alpha_composite(o, s); z = int(round(168*diam/150*k)); b = BASE.resize((z, z), Image.LANCZOS)
    capa = Image.new("RGBA", (n, n), (0, 0, 0, 0)); capa.paste(b, (int(c-z/2), int(c-z/2))); o = Image.alpha_composite(o, capa); d = ImageDraw.Draw(o)
    a = math.radians(-225+270*frac)
    d.line([c+math.cos(a)*r*.60, c+math.sin(a)*r*.60, c+math.cos(a)*r*.93, c+math.sin(a)*r*.93], fill=(255, 255, 255, 255), width=int(r*.085))
    return o.resize((lado, lado), Image.LANCZOS)
COL = [(184, 184, 190), (64, 128, 242), (51, 184, 97), (255, 173, 51), (230, 72, 51)]
def tecla(w, h, txt, col, on, tam):
    k = 3; o = Image.new("RGBA", (w*k, h*k), (0, 0, 0, 0)); m = 8*k
    if on:
        g = Image.new("RGBA", o.size, (0, 0, 0, 0)); ImageDraw.Draw(g).rounded_rectangle([m, m, w*k-m, h*k-m], 8*k, fill=col+(150,)); o = Image.alpha_composite(o, g.filter(ImageFilter.GaussianBlur(4*k)))
    d = ImageDraw.Draw(o); d.rounded_rectangle([m*.7, m*.7, w*k-m*.7, h*k-m*.7], 7*k, fill=(12, 12, 13, 255), outline=(86, 86, 88, 255), width=k)
    q = m*1.45; f = col if on else tuple(int(x*.2+8) for x in col)
    d.rounded_rectangle([q, q, w*k-q, h*k-q], 4*k, fill=f+(255,))
    if on:
        g = Image.new("RGBA", o.size, (0, 0, 0, 0)); ImageDraw.Draw(g).ellipse([w*k*.28, h*k*.25, w*k*.72, h*k*.75], fill=(255, 255, 255, 90)); o = Image.alpha_composite(o, g.filter(ImageFilter.GaussianBlur(7*k))); d = ImageDraw.Draw(o)
    d.text((w*k/2, h*k/2), txt, font=F("saira600", tam*k), fill=(18, 18, 20, 255) if on else tuple(int(x*.55+30) for x in col)+(255,), anchor="mm")
    return o.resize((w, h), Image.LANCZOS)
def bombilla(w, h, col, on):
    """LED redondo de 5 mm: aro metalico, lente con volumen y, encendido, nucleo claro y resplandor."""
    k = 6; W, H = w*k, h*k; yy, xx = np.mgrid[0:H, 0:W]; dx, dy = (xx+.5)/k-w/2, (yy+.5)/k-h/2; r = np.hypot(dx, dy)
    c = np.array(col, float); im = np.zeros((H, W, 3)); al = np.zeros((H, W))
    borde = lambda R: np.clip((R-r)*k+.5, 0, 1)
    def pon(color, m):
        nonlocal im, al
        n = m+al*(1-m); im = np.where(n[..., None] > 0, (color*m[..., None]+im*(al*(1-m))[..., None])/np.maximum(n, 1e-6)[..., None], 0); al = n
    if on:
        t = np.clip((35-r)/(35-19), 0, 1); pon(np.broadcast_to(c, im.shape), .85*t**2)          # resplandor sobre el panel
    aro = np.clip(.5-(dx+dy)/52, 0, 1)[..., None]
    pon(np.array([48, 48, 51])+aro*np.array([150, 150, 152]), borde(22)); pon(np.zeros_like(im)+9, borde(19))
    R = 17.; q = np.clip(r/R, 0, 1)[..., None]
    if on:
        lente = c*(1.08-.38*q**3); nucleo = np.exp(-(np.hypot(dx, dy-1)/8.5)**2)[..., None]; lente = lente*(1-.82*nucleo)+255*.82*nucleo
    else:
        lente = (c*.26+8)*(1.1-.6*q**2); fondo = np.exp(-(np.hypot(dx, dy-7)/7)**2)[..., None]; lente = lente+c*.16*fondo
    pon(np.clip(lente, 0, 255), borde(R))
    br = np.exp(-(((dx+5.5)/5)**2+((dy+8)/2.9)**2)**1.5)*borde(R-1); pon(np.zeros_like(im)+255, br*(.75 if on else .34))   # brillo de la lente
    return Image.fromarray(np.dstack([np.clip(im, 0, 255), al*255]).astype("uint8"), "RGBA").resize((w, h), Image.LANCZOS)
def led(n, on):
    k = 4; o = Image.new("RGBA", (n*k, n*k), (0, 0, 0, 0)); c = n*k/2
    if on:
        g = Image.new("RGBA", o.size, (0, 0, 0, 0)); ImageDraw.Draw(g).ellipse([c-13*k, c-13*k, c+13*k, c+13*k], fill=AM+(170,)); o = Image.alpha_composite(o, g.filter(ImageFilter.GaussianBlur(5*k)))
    d = ImageDraw.Draw(o); d.ellipse([c-10*k, c-10*k, c+10*k, c+10*k], fill=(10, 10, 10, 255)); d.ellipse([c-8*k, c-8*k, c+8*k, c+8*k], fill=(AM if on else (58, 40, 16))+(255,))
    d.ellipse([c-5*k, c-6*k, c-1*k, c-2*k], fill=(255, 255, 255, 210 if on else 50)); return o.resize((n, n), Image.LANCZOS)
def tornillo(im, cx, cy):
    s = al.crop((392, 16, 448, 72)).resize((44, 44), Image.LANCZOS); m = Image.new("L", s.size, 0); ImageDraw.Draw(m).ellipse([6, 6, 38, 38], fill=255); im.paste(s, (int(cx-22), int(cy-22)), m)
def panel(im, b, r):
    m = Image.new("L", im.size, 0); ImageDraw.Draw(m).rounded_rectangle([b[0]-4, b[1]-4, b[2]+4, b[3]+4], r+4, fill=255); im.paste((12, 12, 14), (0, 0), m.filter(ImageFilter.GaussianBlur(2)))
    m = Image.new("L", im.size, 0); ImageDraw.Draw(m).rounded_rectangle(b, r, fill=255); im.paste(tile(NEGRO, *im.size), (0, 0), m)
def marcas(d, cx, cy, r, n, c=GR):
    for i in range(n):
        a = math.radians(-225+270*i/(n-1)); d.line([cx+math.cos(a)*r, cy+math.sin(a)*r, cx+math.cos(a)*(r+9), cy+math.sin(a)*(r+9)], fill=c, width=2)
def cara():
    im = tile(METAL.resize((320, 1800)), 600, 1800); panel(im, (22, 40, 578, 1760), 56); d = ImageDraw.Draw(im)
    for x, y in ((300, 20), (300, 1780)): tornillo(im, x, y)
    d.text((300, 100), "EQ MATCH", font=F("michroma", 58), fill=(224, 224, 220), anchor="mm")
    T(d, 98, 170, "MATCH", F("saira500", 25), CR)
    d.rounded_rectangle([462, 148, 572-14, 192], 6, fill=(10, 11, 12), outline=(110, 110, 112), width=2); T(d, 480, 170, "EQ", F("saira600", 25), CR); d.polygon([(528, 164), (546, 164), (537, 177)], fill=CR)
    f = F("saira500", 25)
    marcas(d, 300, 360, 84, 11); T(d, 300, 240, "AMOUNT", F("saira600", 29), CR, "m"); T(d, 222, 448, "0", F("saira500", 20), GR, "m"); T(d, 380, 448, "100", F("saira500", 20), GR, "m")
    for x, s in ((105, "LOW CUT"), (495, "HIGH CUT")): marcas(d, x, 372, 58, 7); T(d, x, 290, s, f, CR, "m", 1)
    d.line([50, 524, 550, 524], fill=(92, 92, 95), width=2)
    for x, s in ((205, "FREQ"), (355, "GAIN"), (505, "Q")): T(d, x, 556, s, f, CR, "m")
    for i in range(5):
        y = 652+i*188
        for x in (205, 355, 505): marcas(d, x, y, 58, 7)
        T(d, 68, y-46, str(i+1), F("saira600", 24), CR, "m")
        if i: d.line([50, y-91, 550, y-91], fill=(56, 56, 59), width=2)
    d.line([50, 1540, 550, 1540], fill=(92, 92, 95), width=2)
    marcas(d, 300, 1640, 58, 7); T(d, 218, 1640, "OUTPUT", f, CR, "r")
    f = F("spectral", 22); T(d, 300, 1734, "GARSEL AUDIO", f, (176, 176, 172), "m", 6)
    for s in (-1, 1): d.line([300+s*128, 1734, 300+s*180, 1734], fill=(150, 150, 146), width=2)
    return im
A = Image.new("RGBA", (2456, 3056), (0, 0, 0, 0))
for i in range(64):
    A.paste(perilla(232, 136, i/63), (i % 8*232, i//8*232)); A.paste(perilla(150, 92, i/63), (i % 8*150, 1856+i//8*150))
for i in range(5):
    for on in (0, 1): A.paste(bombilla(80, 72, COL[i], on), (1220+on*80, 1870+i*80))
for on in (0, 1): A.paste(tecla(96, 40, "SHELF", AM, on, 17), (1400+on*96, 1870)); A.paste(led(44, on), (1400+on*44, 1930))
A.paste(cara(), (1856, 0)); A.save(os.path.join(ROOT, "GarselStrip", "img", "atlas_eqmatch_n1.png"), optimize=True)
# fondo de Garsel Balance: panel de volumenes y panel de EQ Match
b = tile(METAL.resize((320, 1380)), 2000, 1380)
panel(b, (44, 60, 992, 1320), 92); panel(b, (1008, 60, 1956, 1320), 92); d = ImageDraw.Draw(b)
for cx, s in ((518, "BALANCE"), (1482, "EQ MATCH")):
    tornillo(b, cx, 30); tornillo(b, cx, 1350)
    d.text((cx, 136), s, font=F("michroma", 60), fill=(224, 224, 220), anchor="mm")
    T(d, cx, 1296, "GARSEL AUDIO", F("spectral", 21), (176, 176, 172), "m", 6)
    for k in (-1, 1): d.line([cx+k*124, 1296, cx+k*170, 1296], fill=(150, 150, 146), width=2)
b.save(os.path.join(GT, "balance_fondo.jpg"), quality=90)
