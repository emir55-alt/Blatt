#set document(title: "Lab Report: Pendulum")
#set page(paper: "a4", margin: 2.6cm)
#set text(font: "Libertinus Serif", size: 11.5pt, lang: "en")
#set par(justify: true, leading: 0.75em)
#v(1cm) #text(size: 30pt, weight: "bold")[The Pendulum] #v(-8pt) #text(size: 13pt)[Lab report, group 3]
#v(8pt) #line(length: 100%, stroke: 1pt) #v(10pt)
We measured how long one swing takes for six different lengths. The mass does not matter, which surprised one of us.
$ T = 2 pi sqrt(l / g) $
#v(10pt)
#align(center, box(width: 13cm, height: 8cm, { place(bottom + left, line(length: 13cm)); place(bottom + left, line(angle: -90deg, length: 8cm))
 for i in range(1, 7) { place(bottom + left, dx: i * 1.9cm, dy: -calc.sqrt(i) * 2.7cm, circle(radius: 4pt, fill: if i == 5 { rgb("#ffd21f") } else { black })) } }))
#v(4pt) #align(center, text(size: 10pt)[Time per swing against length])
#v(10pt) The points follow a square root. Doubling the length does not double the time.
