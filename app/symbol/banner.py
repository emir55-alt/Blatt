#!/usr/bin/env python3
"""README-Banner: ein Textfeld wird breiter gezogen, der Text rückt nach, dann streicht der Marker ihn an. Das Zebra schaut zu.
Eine animierte SVG ohne Skript. Text und Glas-Technik wie beim Banner von Heft.
Aufruf: python3 banner.py <ziel.svg> <LibertinusSerif-Bold.otf> <LibertinusSerif-Regular.otf>   (Schriften: github.com/typst/typst-assets)
Grundzustand ohne Animation = fertiges Bild (reduzierte Bewegung, Vorschaubild)."""
import sys,os,io,base64,subprocess,tempfile
import numpy as np, bauen3 as B
from PIL import Image
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
W,H=1280,460; hier=os.path.dirname(os.path.abspath(__file__)); TF=.9,20,-20       # Rohmaß -> 1024er Bild

def text(datei,s,x,y,px,enger=0):
    f=TTFont(datei); g=f.getGlyphSet(); cm=f.getBestCmap(); k=px/f['head'].unitsPerEm; p=SVGPathPen(g,ntos=lambda v:f'{v:.1f}'.rstrip('0').rstrip('.'))
    for c in s: n=cm[ord(c)]; g[n].draw(TransformPen(p,(k,0,0,-k,x,y))); x+=g[n].width*k+enger
    return p.getCommands(),x

def tier():
    """Zebra ohne Platte, Hals nach unten verlängert. Ohr und Pupille kommen getrennt, damit sie sich bewegen können."""
    B.HALS=B.HALS.replace('206 980 L 636 980','206 980 L 206 1150 L 700 1150 L 636 980'); B.KAMM=[(222,1000,-10),(228,900,-4)]+B.KAMM
    auf=lambda v:f'<g transform="translate({TF[1]} {TF[2]}) scale({TF[0]})">'+v.split('>',1)[1]
    l=[(k,auf(v),*r) for k,v,*r in B.zebra(False) if k not in('pupille','glanz')]
    l=[(k,v.replace('</g>',B.keil((180,1016),(380,1004),(680,1080),60,4)+'</g>') if k=='streifen' else v,*r) for k,v,*r in l]
    with tempfile.TemporaryDirectory() as t:
        os.chdir(t); subprocess.run(['swiftc','-O',hier+'/svg2png.swift','-o','svg2png'],check=True)
        for k,v,*_ in l: open(f'm_{k}.svg','w').write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill="#fff">{v}</svg>')
        subprocess.run(['./svg2png']+[f'm_{k}.svg' for k,*_ in l],check=True)
        img=np.zeros((B.N,B.N,3),np.float32); a=np.zeros((B.N,B.N),np.float32); aus=[]
        for k,_,art,clip,p in l:
            if art=='nur': continue
            if k=='ohr':
                o=B.maske('ohr',5); aus.append((B.mix(img,B.c('#05060c'),(np.roll(B.G(o,14*B.K),int(10*B.K),0)*.5)[...,None]),a.copy())); a=o
            cl=1 if clip in(None,'grund') else B.maske(clip,8 if clip=='kopf' else 0)
            if art=='farbe': img=B.mix(img,B.c(p),(B.maske(k,0)*cl)[...,None]); continue
            p=dict(p); m=B.maske(k,p.pop('rund',0)); img=B.glas(img,m,clip=cl,**p)
            if k!='ohr': a=np.maximum(a,m*cl)
        aus.append((img,a))
    def webp(img,a):
        b=io.BytesIO(); Image.fromarray((np.dstack([img,a]).clip(0,1)*255+.5).astype(np.uint8)).resize((1024,1024),1).save(b,'WEBP',quality=88,method=6)
        return base64.b64encode(b.getvalue()).decode()
    return [webp(*x) for x in aus]

def bau(ziel,fett,normal,bilder,oben=0,H=H):
    X,Y,PX,Z=104,82,196,172; GR=Y+Z-20                                  # Textfeld: links, oben, Schrift, Zeilenhöhe, Grundlinie
    eins,ende=text(fett,'Blatt',X+22,GR,PX,-2); a1,schmal=text(fett,'Bla',X+22,GR,PX,-2); a2,_=text(fett,'tt',X+22,GR+Z,PX,-2)
    R=ende+26; r=schmal+26; d=r-R; HO=Z+20                              # rechter Rand breit/schmal, Höhe einzeilig
    z1,_=text(normal,'Drag a text box. It moves.',X+4,344,43); z2,_=text(normal,'That should not be news.',X+4,398,43)
    ml,mr=X+10,R-8; mw=mr-ml+20
    g=lambda x,y:f'<rect x="{x-7:.1f}" y="{y-7:.1f}" width="14" height="14" rx="2" fill="#fff" stroke="#000" stroke-width="3"/>'
    u=Y+HO; m=Y+HO/2; hx,hy=R,m                                          # Ruheplatz des Zeigers: rechter Griff
    ew='animation-timing-function:cubic-bezier(.45,0,.2,1)'; f=lambda v:f'{v:.1f}'
    S=.54; IW=1024/TF[0]; ix,iy=-TF[1]/TF[0],-TF[2]/TF[0]
    svg=f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 {-oben} {W} {H}" role="img" aria-label="Blatt: a text box on a page is dragged wider, the word Blatt flows back onto one line and gets highlighted in yellow, while a grumpy zebra with a mane of dog-eared pages watches">
<style>
.alt{{opacity:0}}.lid{{transform:translateY(-90px)}}
@media (prefers-reduced-motion:no-preference){{
.inhalt,.neu,.alt,.zug,.halb,.quer,.tief,.mitte,.hoch,.strich,.zeiger,.zeigery,.zeile,.lid,.blick,.ohr,.kopf{{animation:12s linear infinite}}
.inhalt{{animation-name:inhalt}}.neu{{animation-name:neu}}.alt{{animation-name:alt}}.zug{{animation-name:zug}}.halb{{animation-name:halb}}.quer{{animation-name:quer}}
.tief{{animation-name:tief}}.mitte{{animation-name:mitte}}.hoch{{animation-name:hoch}}.strich{{animation-name:strich}}.zeiger{{animation-name:zeiger}}.zeigery{{animation-name:zeigery}}.zeile{{animation-name:zeile}}
.lid{{animation-name:lid}}.blick{{animation-name:blick}}.ohr{{animation-name:ohr;transform-origin:430px 300px}}.kopf{{animation-name:kopf;transform-origin:420px 980px}}
}}
@keyframes inhalt{{0%,93%{{opacity:1}}95%,97.5%{{opacity:0}}99.5%,100%{{opacity:1}}}}
@keyframes zug{{0%,9%{{transform:translateX({f(d)}px);{ew}}}24%,96%{{transform:none}}96.1%,100%{{transform:translateX({f(d)}px)}}}}
@keyframes halb{{0%,9%{{transform:translateX({f(d/2)}px);{ew}}}24%,96%{{transform:none}}96.1%,100%{{transform:translateX({f(d/2)}px)}}}}
@keyframes quer{{0%,9%{{transform:scaleX({(r-X)/(R-X):.4f});{ew}}}24%,96%{{transform:none}}96.1%,100%{{transform:scaleX({(r-X)/(R-X):.4f})}}}}
@keyframes neu{{0%,20%{{opacity:0}}20.1%,96%{{opacity:1}}96.1%,100%{{opacity:0}}}}
@keyframes alt{{0%,20%{{opacity:1}}20.1%,96%{{opacity:0}}96.1%,100%{{opacity:1}}}}
@keyframes tief{{0%,20%{{transform:translateY({Z}px);{ew}}}23%,96%{{transform:none}}96.1%,100%{{transform:translateY({Z}px)}}}}
@keyframes mitte{{0%,20%{{transform:translateY({Z/2}px);{ew}}}23%,96%{{transform:none}}96.1%,100%{{transform:translateY({Z/2}px)}}}}
@keyframes hoch{{0%,20%{{transform:scaleY({(HO+Z)/HO:.4f});{ew}}}23%,96%{{transform:none}}96.1%,100%{{transform:scaleY({(HO+Z)/HO:.4f})}}}}
@keyframes strich{{0%,36%{{transform:translateX({-mw:.0f}px);{ew}}}47%,96%{{transform:none}}96.1%,100%{{transform:translateX({-mw:.0f}px)}}}}
@keyframes zeiger{{0%{{transform:translateX({f(d+70)}px);{ew}}}6%,9%{{transform:translateX({f(d)}px);{ew}}}24%,28%{{transform:none;{ew}}}34%,36%{{transform:translateX({f(ml-hx)}px);{ew}}}47%,50%{{transform:translateX({f(mr-hx)}px);{ew}}}58%,93%{{transform:none;{ew}}}100%{{transform:translateX({f(d+70)}px)}}}}
@keyframes zeigery{{0%{{transform:translateY(150px);{ew}}}6%,20%{{transform:translateY({Z/2}px);{ew}}}23%,28%{{transform:none;{ew}}}34%,36%{{transform:translateY(14px);{ew}}}47%,50%{{transform:translateY(8px);{ew}}}58%,93%{{transform:none;{ew}}}100%{{transform:translateY(150px)}}}}
@keyframes zeile{{0%,25%{{opacity:0;transform:translateY(16px);animation-timing-function:cubic-bezier(.2,.8,.2,1)}}30%,96%{{opacity:1;transform:none}}96.1%,100%{{opacity:0;transform:translateY(16px)}}}}
@keyframes lid{{0%,29%{{transform:translateY(-90px)}}29.8%,30.4%{{transform:none}}31.4%,51%{{transform:translateY(-90px)}}51.8%,52.6%{{transform:none}}53.6%,54.2%{{transform:translateY(-90px)}}55%,55.5%{{transform:none}}56.5%,80%{{transform:translateY(-90px)}}81%,84%{{transform:translateY(-36px)}}85.5%,100%{{transform:translateY(-90px)}}}}
@keyframes blick{{0%,9%{{transform:translate(4px,8px);{ew}}}24%,28%{{transform:translate(-8px,0);{ew}}}34%,36%{{transform:translate(8px,2px);{ew}}}47%,60%{{transform:translate(-6px,0);{ew}}}64%,76%{{transform:translate(-40px,-2px);{ew}}}80%,93%{{transform:none;{ew}}}100%{{transform:translate(4px,8px)}}}}
@keyframes ohr{{0%,22%{{transform:none}}23.2%{{transform:rotate(-13deg)}}24.6%{{transform:rotate(5deg)}}26%,60%{{transform:none}}61.2%{{transform:rotate(14deg)}}62.6%{{transform:rotate(-6deg)}}63.8%{{transform:rotate(9deg)}}65.4%,100%{{transform:none}}}}
@keyframes kopf{{0%,9%{{transform:rotate(.8deg);{ew}}}24%{{transform:rotate(-1deg);{ew}}}34%{{transform:rotate(.9deg);{ew}}}47%{{transform:rotate(-.6deg);{ew}}}56%,93%{{transform:none;{ew}}}100%{{transform:rotate(.8deg)}}}}
</style>
<defs><clipPath id="r"><rect y="{-oben}" width="{W}" height="{H}" rx="{0 if oben else 22}"/></clipPath><clipPath id="a"><path d="M552 414 L 648 436 C 640 466 612 480 586 472 C 562 464 550 440 552 414Z"/></clipPath>
<clipPath id="s"><rect class="strich" x="{ml-10}" y="{Y}" width="{mw:.1f}" height="{HO}"/></clipPath></defs>
<g clip-path="url(#r)">
<rect y="{-oben}" width="{W}" height="{H}"/>
<g transform="rotate(-1.4 400 460)"><rect x="52" y="38" width="700" height="990" fill="#fff"/><g class="inhalt">
<g clip-path="url(#s)"><path fill="#ffd21f" d="M{ml-4} {GR-88} C {ml+120:.0f} {GR-100} {mr-160:.0f} {GR-84} {mr:.0f} {GR-94} L {mr+7:.0f} {GR+4} C {mr-140:.0f} {GR+14} {ml+150:.0f} {GR-2} {ml+4} {GR+12}Z"/></g>
<path class="neu" d="{eins}"/><path class="alt" d="{a1}{a2}"/>
<path class="zeile" d="{z1}{z2}"/>
<g><rect class="quer" style="transform-origin:{X}px 0" x="{X}" y="{Y-1.5}" width="{R-X:.1f}" height="3"/><g class="tief"><rect class="quer" style="transform-origin:{X}px 0" x="{X}" y="{u-1.5}" width="{R-X:.1f}" height="3"/></g>
<rect class="hoch" style="transform-origin:0 {Y}px" x="{X-1.5}" y="{Y}" width="3" height="{HO}"/><g class="zug"><rect class="hoch" style="transform-origin:0 {Y}px" x="{R-1.5:.1f}" y="{Y}" width="3" height="{HO}"/></g>
{g(X,Y)}<g class="tief">{g(X,u)}</g><g class="mitte">{g(X,m)}</g><g class="halb">{g((X+R)/2,Y)}<g class="tief">{g((X+R)/2,u)}</g></g><g class="zug">{g(R,Y)}<g class="tief">{g(R,u)}</g><g class="mitte">{g(R,m)}</g></g></g>
</g><g class="zeiger"><g class="zeigery"><path transform="translate({hx:.1f} {hy}) scale(1.9)" d="M0 0V17.2L4.1 13.4L6.9 19.8L9.9 18.5L7.2 12.2H12.6Z" stroke="#fff" stroke-width="1.6" stroke-linejoin="round"/></g></g></g>
<g transform="translate(1268 -22) scale({-S} {S})"><g class="kopf">
<image x="{ix:.2f}" y="{iy:.2f}" width="{IW:.2f}" height="{IW:.2f}" xlink:href="data:image/webp;base64,{bilder[0]}"/>
<g clip-path="url(#a)"><g class="blick"><circle cx="618" cy="446" r="19" fill="#07080c"/><circle cx="624" cy="440" r="5" fill="#fff"/></g><rect class="lid" x="540" y="400" width="120" height="84" fill="#0f1015"/></g>
<image class="ohr" x="{ix:.2f}" y="{iy:.2f}" width="{IW:.2f}" height="{IW:.2f}" xlink:href="data:image/webp;base64,{bilder[1]}"/>
</g></g>
</g></svg>'''
    open(ziel,'w').write(svg); print(ziel,len(svg)//1024,'KB')
if __name__=='__main__':
    z,f,n=[os.path.abspath(p) for p in sys.argv[1:4]]; b=tier()
    bau(z,f,n,b); bau(z.replace('.svg','-vorschau.svg'),f,n,b,90,640)   # zweite Datei: Grundzustand als PNG abfotografieren
