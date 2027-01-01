"""Cara usada del IMAGER (V3.29): cinta amarilla con la esquina doblada, bordes pelados, aranazos y manchas; fuera el rotulo STEREO IMAGER STYLE.
Uso: gen_imager_usado.py <atlas_imager_n1.png de la V3.28> <atlas_vcaone_n1.png> <salida.png>"""
import sys
import numpy as np, scipy.ndimage as N
from PIL import Image, ImageDraw, ImageFilter
A=Image.open(sys.argv[1]).convert('RGBA'); f=np.asarray(A.crop((1856,0,2456,1800)).convert('RGB')).astype(float)
v=np.asarray(Image.open(sys.argv[2]).convert('RGB').crop((1440,0,2040,1800))).astype(float)
rg=np.random.default_rng(29); H,W=1800,600; yy,xx=np.mgrid[0:H,0:W]
def nz(s,h=H,w=W):
    n=N.gaussian_filter(rg.normal(size=(h,w)),s,mode='wrap'); return (n-n.mean())/n.std()
def lay(im,rgb,m): return im*(1-m[...,None])+np.asarray(rgb,float)*m[...,None]
# 1. fuera el rotulo: trozo limpio de placa de justo debajo (1712-1728) en espejo
p=f[1706:1722,190:410]; zona=np.concatenate([p,p[::-1]],0)[:26]
m=np.zeros((H,W)); m[1683:1705,206:394]=1; m=np.clip(N.gaussian_filter(m,1.5)*1.3,0,1)
q=f.copy(); q[1681:1707,190:410]=zona; f=f*(1-m[...,None])+q*m[...,None]
# 2. cinta: se separa de la placa, se tine y se vuelve a pegar algo torcida
y0,y1,x0,x1=70,262,36,564; t=f[y0:y1,x0:x1].copy()
c=(t[...,0]>t[...,2]+8)&(t[...,0]>120); l,n=N.label(c); k=1+np.argmax(N.sum(c,l,range(1,n+1))); mk=N.binary_fill_holes(l==k)
tape=t.copy()
base=f[30:66,90:510]; til=np.concatenate([base,base[::-1]],0); til=np.concatenate([til,til[:,::-1]],1)
rep=np.tile(til,(4,2,1))[:y1-y0,:x1-x0]; lo=lambda a:np.stack([N.gaussian_filter(a[...,i],12) for i in range(3)],-1)
borde=np.concatenate([f[52:66,80:520],f[262:264,80:520]]); placa=np.median(borde.reshape(-1,3),0); f[y0:y1,x0:x1]=rep-lo(rep)+placa
L=t.mean(-1)/215.; h,w=mk.shape
b=np.clip(.5+.42*nz(26,h,w)+.10*nz(7,h,w),0,1)[...,None]
col=np.array([220,191,92.])*(1-b)+np.array([194,165,112.])*b
tej=1+.035*np.sin(np.arange(w)*2*np.pi/4)[None,:]*(.6+.4*nz(9,h,w))+.02*nz(.7,h,w)
ink=np.clip((.80-L)/.55,0,1)
yel=np.clip(col*((L/.985)**1.25)[...,None]*tej[...,None],0,255); yel=yel*(1-ink[...,None])+np.array([14,13,16.])*ink[...,None]
S=4; im=Image.fromarray(np.dstack([yel,mk*255]).astype('uint8'),'RGBA').resize((w*S,h*S),Image.BICUBIC)
ys,xs=np.where(mk); bx,by=np.percentile(xs,99.2),ys.max(); d=ImageDraw.Draw(im)      # esquina doblada
a,bb,cc=(bx-33,by-33),(bx-1,by-41),(bx-38,by-2)
sh=Image.new('RGBA',im.size,(0,0,0,0)); ImageDraw.Draw(sh).polygon([((x-1.5)*S,(y-2)*S) for x,y in (a,bb,cc)],fill=(60,40,10,120)); im=Image.alpha_composite(im,sh.filter(ImageFilter.GaussianBlur(1.6*S)))
d=ImageDraw.Draw(im); d.polygon([(x*S,y*S) for x,y in (a,bb,cc)],fill=(207,193,152,255)); d.line([(cc[0]*S,cc[1]*S),(bb[0]*S,bb[1]*S)],fill=(224,211,170,255),width=2*S); d.line([(cc[0]*S,cc[1]*S),(a[0]*S,a[1]*S),(bb[0]*S,bb[1]*S)],fill=(228,216,178,255),width=S)
im=im.rotate(1.6,Image.BICUBIC,expand=False,center=(w*S/2,h*S/2)).resize((w,h),Image.LANCZOS); im=np.asarray(im).astype(float); al=im[...,3]/255
Lt=np.zeros((H,W)); Lt[y0:y1,x0:x1]=al; f0=f.copy()
# 3. placa usada: metal a la vista en los bordes (del VCA ONE, en espejo), manchas y aranazos
v=v[:,::-1]; sat=(v.max(-1)-v.min(-1))/np.maximum(v.max(-1),1); met=np.clip((.50-sat)/.22,0,1)
e=np.minimum(np.minimum(xx,W-1-xx),np.minimum(yy,H-1-yy)); cand=(met>.35)&(e<40)
for cx,cy in ((43,43),(557,43),(43,1757),(557,1757)): cand&=np.hypot(xx-cx,yy-cy)>27
l,n=N.label(cand); tc=set(np.unique(np.concatenate([l[:3].ravel(),l[-3:].ravel(),l[:,:3].ravel(),l[:,-3:].ravel()])))-{0}
mm=np.isin(l,list(tc)); mm=N.gaussian_filter(mm.astype(float),.8)*np.clip(met*1.4,0,1)
v=v.mean(-1)[...,None]*np.array([1.0,.995,.975]); var=1+.032*nz(75)+.018*nz(20); g=f*var[...,None]
g=g*(1+.03*nz(.8))[...,None]
som=np.clip(N.gaussian_filter(mm,3.5)*1.1,0,1)*(1-mm); g*=(1-.38*som)[...,None]; g=g*(1-mm[...,None])+v*mm[...,None]
def mancha(x,y,r,a):
    global g
    d=np.hypot(xx-x,yy-y)+2.0*N.gaussian_filter(rg.normal(size=(H,W)),9)*9; k=np.clip((r-d)/3,0,1)*a; an=np.exp(-((d-r+2)/2.2)**2)*a*.9; g=g*(1-(k+an)*.55)[...,None]
for a_ in ((500,985,27,.20),(92,1310,22,.18),(330,1640,31,.16),(545,690,18,.18)): mancha(*a_)
ov=Image.new('L',(W*3,H*3),0); ob=Image.new('L',(W*3,H*3),0); D,B=ImageDraw.Draw(ov),ImageDraw.Draw(ob)
for i in range(34):
    x,y=rg.uniform(10,590),rg.uniform(280,1780); an=rg.normal(1.0,.5)*rg.choice([-1,1]); ln=rg.uniform(18,120)*(2.0 if i<4 else 1); cu=rg.normal(0,.10); pts=[]
    for s in np.linspace(0,1,14): pts.append(((x+np.cos(an+cu*s)*ln*s)*3,(y+np.sin(an+cu*s)*ln*s)*3))
    o=int(rg.uniform(45,110)) if i>=4 else 165; D.line(pts,fill=o,width=3 if i<4 else 2); B.line([(u+3,z+3) for u,z in pts],fill=int(o*.8),width=3)
claro=np.asarray(ov.resize((W,H),Image.LANCZOS))/255.; osc=np.asarray(ob.resize((W,H),Image.LANCZOS))/255.
pan=np.zeros((H,W),bool); pan=(np.maximum(np.abs(xx-300)-256,0)**2+np.maximum(np.abs(yy-467.5)-182,0)**2)<17.5**2; claro[pan]=0; osc[pan]=0
g=lay(g,(8,38,44),osc*.5); g=lay(g,(150,186,186),claro*.5)
g[pan]=f0[pan]                                                                       # la pantalla no se toca
ly=np.median(f0,axis=(0,1)); txt=np.clip((f0.min(-1)-135)/70,0,1)*(~(mm>.5)); txt[:270]*=0; txt*=(1-.30*np.clip(nz(1.6)-1.2,0,1))
g=g*(1-txt[...,None])+f0*txt[...,None]                                               # rotulos legibles, algo gastados
for cx,cy in ((43,43),(557,43),(43,1757),(557,1757)):                                # tornillos como estaban
    k=np.clip((25-np.hypot(xx-cx,yy-cy))/2,0,1)[...,None]; g=g*(1-k)+f0*k
s=N.shift(Lt,(5,3),order=1); g*=(1-.50*N.gaussian_filter(s,4))[...,None]; z=np.zeros((H,W,3)); z[y0:y1,x0:x1]=im[...,:3]; g=g*(1-Lt[...,None])+z*Lt[...,None]
o=Image.fromarray(np.clip(g,0,255).astype('uint8')).convert('RGBA'); A.paste(o,(1856,0)); A.save(sys.argv[3],optimize=True)
