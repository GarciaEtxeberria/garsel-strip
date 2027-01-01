"""Crea un preset de Garsel Balance (balance_preset_<estilo>.txt) con el promedio de varias canciones.
Uso: hacer_preset.py "Pop-punk moderno" <carpeta de trabajo> cancion1.wav cancion2.wav ...
Necesita: pip install "audio-separator[cpu]" pyloudnorm lupa soundfile, y ffmpeg.
Cada cancion se separa en 8 elementos y se mide igual que en REAPER: LUFS y curva (Core de Garsel_Balance.lua).
En <carpeta>/<cancion>/ quedan los 8 WAV del estribillo, para escuchar si la separacion es buena."""
import os, sys, re, json, unicodedata
import numpy as np, soundfile as sf
AQUI = os.path.dirname(os.path.abspath(__file__)); GT = os.path.join(AQUI, "..", "Garsel Tools")
ELEM = ["Bombo", "Caja", "Timbales", "Aéreos", "Bajo", "Guitarras", "Voz", "Coros"]
M_TODO, M_BAT, M_VOZ = "BS-Roformer-SW.ckpt", "MDX23C-DrumSep-aufr33-jarredou.ckpt", "mel_band_roformer_karaoke_aufr33_viperx_sdr_10.1956.ckpt"
SR = 44100

def separar(modelo, entradas, salida, modelos):
    """entradas: {clave: wav}. Devuelve {clave: {pista: audio}}"""
    from audio_separator.separator import Separator
    os.makedirs(salida, exist_ok=True)
    s = Separator(output_dir=salida, model_file_dir=modelos, output_format="WAV", normalization_threshold=1.0, log_level=30,
                  mdxc_params={"segment_size": 256, "override_model_segment_size": False, "batch_size": 1, "overlap": 2, "pitch_shift": 0})
    s.load_model(modelo); r = {}
    for c, ruta in entradas.items():
        r[c] = {}
        for f in s.separate(ruta):
            f = os.path.join(salida, os.path.basename(f)); p = re.findall(r"_\(([^)]+)\)", os.path.basename(f))[-1].lower()
            r[c][p] = sf.read(f, always_2d=True, dtype="float32")[0]
    return r

def cargar(ruta, ini=0, dur=None):
    import subprocess
    t = ["-ss", "%.2f" % ini] + (["-t", "%.2f" % dur] if dur else [])
    b = subprocess.run(["ffmpeg", "-v", "error", *t, "-i", ruta, "-ac", "2", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(b, "<f4").reshape(-1, 2) * 0.5     # -6 dB: que ningun paso recorte ni normalice

DUR = 32.
def estribillo(ruta):
    """Devuelve (segundo donde empieza el trozo mas fuerte y mas repetido, Hz donde el archivo corta los agudos)."""
    import librosa
    b = cargar(ruta).mean(1)*2
    S = np.abs(librosa.stft(b, n_fft=4096, hop_length=8192))**2; p = np.convolve(10*np.log10(S.mean(1)+1e-14), np.ones(15)/15, "same"); df = SR/4096
    caida, hz = min((p[i+30]-p[i], (i+15)*df) for i in range(int(12000/df), int(20500/df)))
    h = 2048; y = librosa.resample(b, orig_sr=SR, target_sr=22050); fps = 22050/h; w, q = int(DUR*fps), int(14*fps)
    C = librosa.feature.chroma_cens(y=y, sr=22050, hop_length=h); e = librosa.feature.rms(y=y, frame_length=4096, hop_length=h)[0]
    n = min(C.shape[1], len(e)); C = C[:, :n]; c = np.cumsum(np.r_[0, 20*np.log10(e[:n]+1e-6)]); M = C.T@C; B = []
    for a in range(int(8*fps), n-w-int(3*fps), int(2*fps)):
        r = sorted(np.trace(M[a:a+q, k:k+q])/q for k in range(0, n-q, 4) if abs(k-a) > q)
        B.append(((c[a+w]-c[a])/w, np.mean(r[-3:]) if r else 0, a/fps))
    if not B: return 0., float(hz if caida < -12 else 20000)
    B = np.array(B); z = lambda x: (x-x.mean())/(x.std()+1e-9)
    return float(B[int((1.2*z(B[:, 0])+z(B[:, 1])).argmax()), 2]), float(hz if caida < -12 else 20000)

def medir_canciones(canciones, trabajo, C, fft):
    """Separa y mide cada cancion una sola vez: el resultado queda en <trabajo>/<cancion>.json"""
    modelos = os.environ.get("MODELOS", os.path.join(trabajo, "modelos")); tmp = os.path.join(trabajo, "tmp"); os.makedirs(tmp, exist_ok=True)
    nom = lambda c: os.path.splitext(os.path.basename(c))[0]; js = lambda c: os.path.join(trabajo, nom(c)+".json")
    faltan = [c for c in canciones if not os.path.exists(js(c))]; T = {c: estribillo(c) for c in faltan}
    for g in range(0, len(faltan), 3):      # de tres en tres, para no perder lo hecho si se corta
        cs = faltan[g:g+3]; mez = {}
        for i, c in enumerate(cs): mez[c] = os.path.join(tmp, "m%d.wav" % i); sf.write(mez[c], cargar(c, T[c][0], DUR), SR, subtype="FLOAT")
        A = separar(M_TODO, mez, os.path.join(tmp, "a"), modelos); eb, ev = {}, {}
        for i, c in enumerate(cs):
            eb[c] = os.path.join(tmp, "bat%d.wav" % i); sf.write(eb[c], A[c]["drums"], SR, subtype="FLOAT")
            ev[c] = os.path.join(tmp, "voz%d.wav" % i); sf.write(ev[c], A[c]["vocals"], SR, subtype="FLOAT")
        B, V = separar(M_BAT, eb, os.path.join(tmp, "b"), modelos), separar(M_VOZ, ev, os.path.join(tmp, "v"), modelos)
        for c in cs:
            a, b, v = A[c], B[c], V[c]; n = min(len(x) for d in (a, b, v) for x in d.values()); S = lambda *l: sum(x[:n] for x in l)
            coros = next(x for k, x in v.items() if k != "vocals"); tecl = S(a["other"], a["piano"])
            st = dict(zip(ELEM, (S(b["kick"]), S(b["snare"]), S(b["toms"]), S(b["hh"], b["ride"], b["crash"]), S(a["bass"]), S(a["guitar"]), S(v["vocals"]), S(coros))))
            st["_sintes"] = tecl; d = os.path.join(trabajo, nom(c)); os.makedirs(d, exist_ok=True); r = {}
            for e, x in st.items():
                sf.write(os.path.join(d, e+".wav"), x, SR, subtype="FLOAT"); m = medir(x, C, fft, tmp)
                if m: r[e] = [m[0], [round(float(k), 2) for k in m[1]]]
            json.dump(dict(ini=T[c][0], corte=T[c][1], medidas=r), open(js(c), "w"), ensure_ascii=False); print("hecha", nom(c), flush=True)
    return [json.load(open(js(c))) for c in canciones]

def nucleo():
    from lupa.lua54 import LuaRuntime
    L = LuaRuntime(unpack_returned_tuples=True); C = L.eval("function(p) return dofile(p) end")(os.path.join(GT, "Garsel_Balance.lua"))
    def fft(t, n):
        a = np.array([t[i] for i in range(1, 2*n+1)]); z = np.fft.fft(a[0::2]+1j*a[1::2]); o = np.empty(2*n); o[0::2] = z.real; o[1::2] = z.imag
        return L.table_from(o.tolist())
    return L, C, fft

def medir(x, C, fft, tmp):
    import pyloudnorm, warnings; warnings.simplefilter("ignore")
    l = pyloudnorm.Meter(SR).integrated_loudness(x.astype("float64"))
    if not np.isfinite(l): return None
    r = os.path.join(tmp, "medir.wav"); sf.write(r, x, SR, subtype="FLOAT"); w = C.wav(r); c = C.espectro(w, fft); w.cerrar()
    return l, np.array([c[i] for i in range(1, C.NB+1)])

def promediar(estilo, datos, L, C):
    """Volumen relativo a la voz (mediana). Las voces dobladas se reparten entre Voz y Coros al separar, asi que cada cancion se
    nivela por la voz completa (Voz + Coros) y despues se resta lo que suele pesar la voz principal. Zona = lo que varian las canciones. Los agudos que el archivo no trae se prolongan."""
    el = []; F = np.array([C.F[i] for i in range(1, C.NB+1)])
    todo = lambda m: 10*np.log10(sum(10**(m["medidas"][k][0]/10) for k in ("Voz", "Coros") if k in m["medidas"]))
    ppal = float(np.median([m["medidas"]["Voz"][0]-todo(m) for m in datos]))
    for e in ELEM:
        v = [(m["medidas"][e][0]-todo(m)-ppal, np.array(m["medidas"][e][1]), m["corte"]) for m in datos if e in m["medidas"] and m["medidas"][e][0]-todo(m) > -20]
        if len(v) < max(1, len(datos)/2): print("  %s: no suena en bastantes canciones, fuera del preset" % e); continue
        d = np.array([x[0] for x in v]); cs = []
        for _, c, corte in v:
            c = c-c.max(); u = int(np.searchsorted(F, .88*corte))
            if u < len(F):
                p = float(np.clip((c[u-1]-c[u-6])/5, -3, 0)); c = c.copy(); c[u:] = c[u-1]+p*np.arange(1, len(F)-u+1)
            cs.append(c)
        cur = np.median([x-np.sort(x)[-15:].mean() for x in cs], axis=0); med = float(np.median(d)); zona = float(np.clip(np.percentile(d, 75)-np.percentile(d, 25) if len(d) > 3 else (d.max()-d.min())/2, 1, 4))
        print("  %-10s %+5.1f dB  zona %.1f  %s  EQ varia %.1f dB" % (e, med, zona, np.round(d, 1), np.std(cs, axis=0)[(F > 60) & (F < 12000)].mean()))
        q = dict(nombre=e, lufs=med-14, zona=zona)
        if e != "Coros": q["curva"] = L.table_from(np.maximum(cur, -90).tolist())     # la EQ de los coros no sale fiable de la separacion
        el.append(L.table_from(q))
    return C.a_texto(L.table_from(dict(nombre=estilo, elementos=L.table_from(el))))

if __name__ == "__main__":
    estilo, trabajo, canciones = sys.argv[1], sys.argv[2], sys.argv[3:]
    L, C, fft = nucleo(); datos = medir_canciones(canciones, trabajo, C, fft)
    if estilo != "-":       # con "-" solo mide
        t = promediar(estilo, datos, L, C)
        n = unicodedata.normalize("NFD", estilo).encode("ascii", "ignore").decode().lower(); n = re.sub("[^a-z0-9]+", "_", n).strip("_")
        f = os.path.join(trabajo, "balance_preset_%s.txt" % n); open(f, "w", encoding="utf-8", newline="\n").write(t); print(f)
