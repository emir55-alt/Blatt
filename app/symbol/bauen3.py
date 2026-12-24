#!/usr/bin/env python3
"""Symbol von Blatt: ein Zebra, die Mähne sind Seiten mit Eselsohren, ein Streifen ist mit Textmarker angestrichen.
Glas-Technik wie beim Raben von Heft.
Aufruf: python3 bauen3.py   -> Blatt.png, Blatt-klein.png (eigene Fassung bis 64 px) und Blatt.icns"""
import os,subprocess,sys,tempfile,numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as G, distance_transform_edt as EDT, map_coordinates as MC
N=2048; K=N/1024
yy,xx=np.mgrid[0:N,0:N].astype(np.float32)
Q='M330 100H694C 850 100 924 174 924 330V694C 924 850 850 924 694 924H330C 174 924 100 850 100 694V330C 100 174 174 100 330 100Z'
def P(d): return f'<path d="{d}"/>'
def S(d,w): return f'<path d="{d}" fill="none" stroke="#fff" stroke-width="{w}" stroke-linecap="round"/>'
def C(x,y,r): return f'<circle cx="{x}" cy="{y}" r="{r}"/>'
c=lambda h: np.array([int(h[i:i+2],16) for i in (1,3,5)],np.float32)/255
mix=lambda a,b,t: a*(1-t)+b*t
def glas(img,m,oben,unten,dicht,rand=26,brech=26,schatten=.45,sx=6,sy=14,sb=16,glanz=.9,clip=1,innen=.28,scol='#000000'):
    """Eine Glasscheibe: Schatten, Brechung am Rand, Tönung, Lichtkante oben links und schwächer unten rechts."""
    sh=np.roll(G(m,sb*K),(int(sy*K),int(sx*K)),(0,1))*schatten*clip
    kont=np.roll(G(m,4*K),(int(4*K),int(2*K)),(0,1))*schatten*.6*clip
    img=mix(img,c(scol),np.maximum(sh,kont)[...,None])
    d=EDT(m>.5).astype(np.float32)/K; t=np.clip(d/rand,0,1); h=G(np.sqrt(1-(1-t)**2)*rand,2.2*K)
    gy,gx=np.gradient(h); gx*=K; gy*=K; L=np.sqrt(gx*gx+gy*gy)+1e-6; s=np.clip(L,0,1.6)/1.6
    nx,ny=-gx/L,-gy/L
    weich=np.stack([G(img[...,i],3*K) for i in range(3)],-1)
    co=[yy-ny*s*brech*K,xx-nx*s*brech*K]
    ref=np.stack([MC(weich[...,i],co,order=1,mode='nearest') for i in range(3)],-1)
    ys=np.where(m.max(1)>.5)[0]; a,b=ys[0],min(ys[-1],int(924*K)); v=np.clip((yy-a)/(b-a),0,1)[...,None]
    ton=mix(c(oben),c(unten),v)
    di=dicht*(1-.35*s)
    g=mix(ref,ton,di[...,None])
    li=nx*-.55+ny*-.835                       # Licht von oben links
    g=g*(1-innen*(np.clip(-li,0,1)*s**2)[...,None])   # Rand gegenüber dunkler
    g=g+(np.clip(li,0,1)*s*.22*glanz)[...,None]*(ton*.6+.4)
    kante=np.exp(-((d-2.2)/1.7)**2)
    g=mix(g,np.ones(3,np.float32),(kante*(np.clip(li,0,1)**1.3*.95+np.clip(-li,0,1)**2.5*.5+.06)*glanz)[...,None].clip(0,1))
    return mix(img,g.clip(0,1),(m*clip)[...,None])
def keil(p0,p1,p2,w0,w1,n=40):
    """Zebrastreifen: Bogen p0-p1-p2, Breite läuft von w0 nach w1 aus."""
    t=np.linspace(0,1,n)[:,None]; a,b,d=(np.array(p,float) for p in (p0,p1,p2))
    m=(1-t)**2*a+2*t*(1-t)*b+t*t*d; v=2*(1-t)*(b-a)+2*t*(d-b); v/=np.hypot(v[:,0],v[:,1])[:,None]; q=np.stack([-v[:,1],v[:,0]],1)
    w=(w0+(w1-w0)*t**1.6)/2; k=np.vstack([m+q*w,(m-q*w)[::-1]])
    return P('M'+' L'.join(f'{x:.1f} {y:.1f}' for x,y in k)+'Z')
HALS='M420 214 C 330 270 262 400 232 560 C 212 680 206 820 206 980 L 636 980 C 590 880 540 790 520 690 L 560 420Z'
HKOPF='M404 226 C 440 200 492 206 540 240 C 612 292 664 366 716 446 C 756 508 800 548 836 594 C 866 634 862 682 832 706 C 826 734 800 756 766 754 C 738 752 724 734 700 722 C 660 704 626 700 590 694 C 510 690 436 640 414 566 C 384 500 366 300 404 226Z'
def seite(x,y,r,l=158,b=112):
    # ein Blatt der Mähne, steht im Winkel r vom Kamm ab, obere Ecke umgeknickt
    return f'<g transform="translate({x} {y}) rotate({r})">'+P(f'M0 {-b/2} L {-l+34} {-b/2} L {-l} {-b/2+34} L {-l} {b/2-8} Q {-l} {b/2} {-l+8} {b/2} L 40 {b/2} L 40 {-b/2}Z')+'</g>'
def ecke(x,y,r,l=158,b=112):
    return f'<g transform="translate({x} {y}) rotate({r})">'+P(f'M {-l+34} {-b/2} L {-l+34} {-b/2+26} Q {-l+34} {-b/2+34} {-l+26} {-b/2+34} L {-l} {-b/2+34}Z')+'</g>'
KAMM=[(232,800,2),(236,700,8),(246,604,15),(264,512,22),(290,426,30),(326,346,40),(372,280,52)]
def zebra(klein):
    hell=dict(oben='#ffffff',unten='#c9d0e0'); dunkel=dict(oben='#5a6074',unten='#1f222c')
    l=[]
    for i,(x,y,r) in enumerate(KAMM):
        l.append((f'm{i}',seite(x,y,r),'glas','grund',dict(**(hell if i%2 else dunkel),dicht=.96,rand=12,brech=14,sb=12,sx=2,sy=8,schatten=.55,rund=4,innen=.12)))
        if not klein: l.append((f'e{i}',ecke(x,y,r),'glas',f'm{i}',dict(oben='#ffffff' if i%2 else '#8d94aa',unten='#aab3c9' if i%2 else '#5a6076',dicht=1,rand=6,brech=3,sb=5,sx=2,sy=4,schatten=.4,rund=2)))
    OHR=lambda t:f'<g transform="{t}">'+P('M-12 66 C -34 50 -46 20 -52 -20 C -60 -84 -40 -140 6 -176 C 50 -130 62 -76 54 -16 C 48 24 34 52 14 68 Q 0 76 -12 66Z')+'</g>'
    l+=[
     ('ohrh',OHR('translate(486 236) rotate(24) scale(.86)'),'glas','grund',dict(oben='#8c93a8',unten='#3a3e4c',dicht=1,rand=14,brech=10,sb=12,rund=4)),
     ('hals',P(HALS),'glas','grund',dict(oben='#ffffff',unten='#cdd4e3',dicht=1,rand=22,brech=24,sb=20,sy=14,schatten=.55,rund=6,innen=.12)),
     ('markerclip',P('M196 640 L 1000 640 L 1000 980 L 180 980 L 190 720Z'),'nur',None,None),
     ('marker',P('M196 716 C 330 706 520 730 800 792 L 758 884 C 560 838 360 812 188 818Z'),'glas','markerclip',dict(oben='#ffec3d',unten='#ffbe00',dicht=1,rand=12,brech=12,sb=14,sy=9,schatten=.4,rund=5)),
     ('streifen',(keil((225,436),(340,448),(500,510),52,30)+keil((205,528),(330,545),(500,620),54,26)+keil((190,628),(330,640),(508,706),56,3)
       +keil((180,900),(360,892),(620,958),60,4)) if not klein else keil((222,470),(340,482),(500,540),74,40)+keil((190,618),(330,628),(530,700),74,4)+keil((180,916),(360,908),(640,970),70,6),'farbe','hals','#0f1015'),
     ('zeile',keil((180,768),(340,760),(548,788),46,3) if not klein else '','farbe','hals','#0f1015'),
     ('kopf',P(HKOPF),'glas','grund',dict(oben='#ffffff',unten='#dde2ee',dicht=1,rand=26,brech=26,sb=26,sx=2,sy=20,schatten=.62,rund=7,innen=.12,scol='#05060c')),
     ('gesicht',(keil((360,326),(470,326),(550,380),48,4)+keil((366,420),(470,416),(556,492),48,3)+keil((376,514),(480,512),(600,590),46,3)+keil((396,606),(520,606),(664,652),44,3)
       +keil((462,190),(560,280),(640,400),34,4)+keil((770,452),(700,470),(606,528),50,3)+keil((800,540),(720,556),(622,600),44,3))
       if not klein else keil((360,350),(470,346),(560,410),70,6)+keil((366,490),(480,486),(610,566),70,4)+keil((400,616),(520,612),(670,650),50,4)+keil((790,480),(710,505),(630,545),56,4),'farbe','kopf','#0f1015'),
     ('maul',P('M770 470 C 720 540 700 600 690 660 C 686 690 684 720 660 800 L 920 800 L 920 470Z'),'glas','kopf',dict(oben='#565b6d',unten='#171920',dicht=1,rand=22,brech=10,sb=8,sx=-3,sy=3,schatten=.2,rund=4)),
     ('nuester',P('M786 612 C 800 590 830 602 832 630 C 822 644 806 640 800 630 C 796 622 790 620 786 612Z'),'farbe','kopf','#050609'),
     ('mund',S('M842 700 C 812 694 788 696 758 712',8),'farbe','kopf','#050609'),
     ('lid',P('M536 372 C 580 356 640 380 664 430 C 652 474 610 496 572 482 C 540 468 526 420 536 372Z'),'farbe','kopf','#0f1015'),
     ('auge',P('M552 414 L 648 436 C 640 466 612 480 586 472 C 562 464 550 440 552 414Z'),'glas','kopf',dict(oben='#ffffff',unten='#e3e8f4',dicht=1,rand=10,brech=6,sb=4,sy=3,schatten=.3,rund=2)),
     ('pupille',C(618,446,19),'farbe','auge','#07080c'),('glanz',C(612,440,5),'farbe',None,'#ffffff'),
     ('ohr',OHR('translate(430 256) rotate(-4)'),'glas','grund',dict(oben='#ffffff',unten='#cfd6e6',dicht=1,rand=16,brech=14,sb=14,sy=10,schatten=.5,rund=5)),
     ('ohrin',f'<g transform="translate(430 256) rotate(-4)">'+P('M-6 30 C -46 -20 -40 -92 6 -136 C 14 -84 10 -20 -6 30Z')+'</g>','farbe','ohr','#0f1015'),
    ]
    AN='<g transform="translate(100 924) scale(.93) translate(-100 -924)">' if not klein else '<g transform="translate(4 34)">'
    l=[(k,AN+v+'</g>',*r) for k,v,*r in l]
    return l
def maske(k,rund):
    m=np.asarray(Image.open(f'm_{k}.png').convert('RGBA').resize((N,N),1))[...,3].astype(np.float32)/255
    return np.clip((G(m,rund*K)-.5)*rund*K*1.6+.5,0,1) if rund else m
def baue(n,schichten):
    e=dict(g=('#24262d','#0a0b0f'),l=schichten); F={'grund':P(Q)}; F.update({l[0]:l[1] for l in e['l']})
    for k,v in F.items(): open(f'm_{n}_{k}.svg','w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill="#fff">{v}</svg>')
    subprocess.run(['./svg2png']+[f'm_{n}_{k}.svg' for k in F],check=True)
    m={}
    def ma(k,r=0):
        if (k,r) not in m: m[k,r]=maske(f'{n}_{k}',r)
        return m[k,r]
    q=ma('grund'); g=mix(c(e['g'][0]),c(e['g'][1]),np.clip((yy/K-100)/824,0,1)[...,None])
    img=g
    for name,_,art,clip,p in e['l']:
        if art=='nur': continue
        cl=q*(1 if clip in(None,'grund') else ma(clip,8 if clip=='kopf' else 0))
        if art=='farbe': img=mix(img,c(p),(ma(name)*cl)[...,None])
        else:
            p=dict(p); r=p.pop('rund',0); img=glas(img,ma(name,r),clip=cl,**p)
    d=EDT(q>.5).astype(np.float32)/K; gy,gx=np.gradient(G(q,6*K)); L=np.sqrt(gx**2+gy**2)+1e-6
    l=(-gx*-.55-gy*-.835)/L; k=np.exp(-((d-2)/1.8)**2)*(np.clip(l,0,1)*.6+np.clip(-l,0,1)**2*.32+.08); img=mix(img,np.ones(3),k[...,None])
    sh=np.roll(G(q,12*K),int(10*K),0)*.38; a=q+sh*(1-q); rgb=img*(q/np.maximum(a,1e-6))[...,None]
    return Image.fromarray((np.dstack([rgb,a]).clip(0,1)*255+.5).astype(np.uint8)).resize((1024,1024),1)
if __name__=='__main__':
    ziel=os.path.dirname(os.path.abspath(__file__))
    if len(sys.argv)==2:      # Unteraufruf: eine Fassung rechnen
        baue(sys.argv[1],zebra(sys.argv[1]=='klein')).save(sys.argv[1]+'.png'); sys.exit()
    with tempfile.TemporaryDirectory() as t:
        os.chdir(t); subprocess.run(['swiftc','-O',ziel+'/svg2png.swift','-o','svg2png'],check=True)
        ps=[subprocess.Popen([sys.executable,ziel+'/bauen3.py',n]) for n in ('gross','klein')]
        assert not any([p.wait() for p in ps])
        gr,kl=Image.open('gross.png'),Image.open('klein.png'); os.mkdir('Blatt.iconset')
        for g in (16,32,128,256,512):
            for f,x in ((1,''),(2,'@2x')): (kl if g*f<=64 else gr).resize((g*f,g*f),1).save(f'Blatt.iconset/icon_{g}x{g}{x}.png')
        subprocess.run(['iconutil','-c','icns','Blatt.iconset','-o',ziel+'/Blatt.icns'],check=True)
        gr.save(ziel+'/Blatt.png'); kl.save(ziel+'/Blatt-klein.png')
