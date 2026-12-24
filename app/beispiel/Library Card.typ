#set document(title: "Library Card Application")
#set page(paper: "a5", margin: 1.8cm)
#set text(font: "Libertinus Serif", size: 11.5pt, lang: "en")
#text(size: 24pt, weight: "bold")[Library Card] #v(-9pt) Application form, one per animal #v(2pt) #line(length: 100%, stroke: 1.2pt)
#for (y, t) in ((4.6, "Full name"), (6.3, "Street"), (8.0, "City")) { place(top + left, dy: y * 1cm - 1.8cm, t) }
#place(top + left, dy: 8.3cm)[I will return books]
#for (x, t) in ((0.75, "on time"), (4.25, "eventually")) { place(top + left, dx: x * 1cm, dy: 9.25cm, t); place(top + left, dx: (x - 0.75) * 1cm, dy: 9.2cm, rect(width: 0.5cm, height: 0.5cm, stroke: 0.7pt)) }
#place(top + left, dy: 10.6cm)[Reason, if you must]
#place(bottom + left)[#line(length: 6cm, stroke: 0.6pt) #v(-6pt) #text(size: 9pt)[Signature]]
