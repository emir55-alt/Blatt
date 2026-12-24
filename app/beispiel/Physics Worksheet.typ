#set document(title: "Worksheet 4: Falling Things")
#set page(paper: "a4", margin: (x: 2.3cm, y: 2.2cm))
#set text(font: "Libertinus Serif", size: 12pt, lang: "en")
#let linie(b) = box(width: b, baseline: 2pt, line(length: 100%, stroke: 0.6pt))
#let feld(h) = block(width: 100%, height: h, stroke: 0.6pt + luma(150), radius: 3pt)
#grid(columns: (1fr, auto), align: bottom, text(size: 25pt, weight: "bold")[Falling Things], text(size: 11pt)[Physics, worksheet 4])
#v(2pt) #line(length: 100%, stroke: 1.2pt) #v(8pt)
Name #linie(7.6cm) #h(1fr) Date #linie(4.2cm)
#v(16pt)
*1. A zebra drops a textbook from a bridge.* The bridge is 20 m high. Ignore the air, and the zebra's reasons.
#v(4pt) a) Write down the formula for the distance after the time $t$.
#feld(2.3cm)
b) How long does the textbook fall?
#feld(2.9cm)
#v(8pt)
*2. True or false?* Tick the true ones.
#v(2pt)
#for s in ([Without air, a feather falls as fast as a hammer.], [Heavy things always fall faster.], [The speed grows by about 9.8 m/s every second.]) [#box(rect(width: 11pt, height: 11pt, stroke: 0.7pt), baseline: 2pt) #h(6pt) #s #linebreak() #v(1pt)]
#v(8pt)
*3. Explain in one sentence why the textbook gets faster.*
#feld(2.6cm)
#v(1fr)
#grid(columns: (1fr, 1fr), column-gutter: 1.6cm, [#v(1.3cm) #line(length: 100%, stroke: 0.6pt) #v(-6pt) #text(size: 10pt)[Signature]], [#v(1.3cm) #line(length: 100%, stroke: 0.6pt) #v(-6pt) #text(size: 10pt)[Points]])
