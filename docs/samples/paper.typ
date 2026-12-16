// Two-column sample for OptiReader's screenshots. Written for this project; MIT like the rest.
#set document(title: "The Michelson Interferometer as a Fourier Machine", author: "OptiReader Samples")
#set page(paper: "us-letter", margin: (x: 18mm, y: 20mm), columns: 2, numbering: "1")
#set columns(gutter: 7mm)
#set text(font: "New Computer Modern", size: 9.6pt, lang: "en")
#set par(justify: true, first-line-indent: 1em, spacing: 0.62em)
#set heading(numbering: "I.")
#show heading: it => { v(3mm); align(center, text(9.6pt, weight: "bold", upper(it))); v(1.5mm) }
#set math.equation(numbering: "(1)", supplement: [Eq.])
#show ref: it => if it.element != none and it.element.func() == math.equation { link(it.element.location())[Eq. (#counter(math.equation).at(it.element.location()).first())] } else { it }
#set figure(supplement: [Fig.])
#show figure.caption: set text(size: 8.4pt)
#place(top + center, scope: "parent", float: true, clearance: 7mm)[
  #text(15pt, weight: "bold")[The Michelson Interferometer as a Fourier Machine] #v(1mm)
  #text(10pt)[OptiReader Samples] #v(0.5mm) #text(8.6pt, style: "italic")[A teaching note written to demonstrate a PDF reader. It reports no experimental data.] #v(2mm)
  #block(width: 84%)[#set text(9pt); #set align(left); #set par(first-line-indent: 0pt)
  Moving one mirror of a Michelson interferometer records the autocorrelation of a light field. We review why the recorded interferogram and the optical spectrum form a Fourier pair, how the travel of the mirror limits the resolution, and how the step between samples limits the bandwidth.]
]
= Introduction
A Michelson interferometer splits a beam in two, delays one copy and adds them again. A slow detector at the output sees fringes whose visibility falls as the delay grows. The fringes are more than a demonstration of interference: they contain the complete power spectrum of the source.

The argument takes three steps. Section II writes the detected intensity. Section III inverts it. Section IV turns the mirror travel into a resolution.

= The interferogram
Let the two arms differ in length by $x$, so that the delay is $tau = 2 x slash c$. With balanced arms the output field is $[E(t) + E(t + tau)] slash 2$, and a slow detector measures
$ I(tau) = I_0 / 2 [1 + "Re" g^((1))(tau)], $ <int>
where $g^((1))$ is the degree of first-order coherence @glauber. For a source with normalised spectrum $S(omega)$,
$ "Re" g^((1))(tau) = integral_0^oo S(omega) cos(omega tau) dif omega. $ <cos>
Each colour writes its own cosine, and @int adds them all. @fringe shows the result for two spectral lines of equal strength: a fast fringe under a slow beat.
#figure(box(width: 100%, height: 41mm, inset: (top: 5mm), {
  let w = 78mm; let h = 30mm
  place(line(start: (2mm, h), end: (2mm + w, h), stroke: .5pt)); place(line(start: (2mm, 0mm), end: (2mm, h), stroke: .5pt))
  let f = x => 0.5 * (1 + calc.exp(-x * x / 60) * calc.cos(x * 6.0) * calc.cos(x * 0.55))
  let p = range(0, 501).map(i => { let x = 12 * i / 500; (2mm + w * i / 500, h - h * 0.95 * f(x)) })
  for i in range(500) { place(line(start: p.at(i), end: p.at(i + 1), stroke: .8pt + rgb("#1d4ed8"))) }
  place(dx: 66mm, dy: h + 1.5mm, text(8pt)[delay $tau$]); place(dx: 4mm, dy: -4mm, text(8pt)[$I(tau) slash I_0$])
}), caption: [Calculated interferogram of two close spectral lines. The beat gives their separation; the envelope gives their width.]) <fringe>

= Recovering the spectrum
Multiplying @cos by $cos(omega' tau)$ and integrating over the delay gives
$ S(omega) = 2 / pi integral_0^oo [frac(2 I(tau), I_0) - 1] cos(omega tau) dif tau. $ <inv>
The bracket is what the detector records once its constant level is removed. @inv is the working equation of Fourier-transform spectroscopy. Every sample of the interferogram contributes to every point of the spectrum, so a single detector measures all colours at once.

= Resolution and bandwidth
The mirror travels a finite distance $L$, so the integral in @inv stops at $tau_"max" = 2 L slash c$. Two lines can be told apart when their beat completes about one cycle within the scan:
$ delta nu approx 1 / tau_"max" = c / (2 L). $ <res>
A travel of 1 cm resolves 15 GHz. The step between samples sets the other limit. Sampling every $Delta x$ avoids aliasing up to
$ nu_"max" = c / (4 Delta x), $ <nyq>
so visible light near 500 nm needs steps no larger than 125 nm. Together, @res and @nyq fix the number of samples:
$ N = L / (Delta x) = 2 nu_"max" / (delta nu). $ <samples>

= Beyond the first order
The interferometer measures only $g^((1))$. Two sources with the same spectrum give the same @int even when their photon statistics differ. Telling them apart requires correlations between intensities, as in the experiment of Hanbury Brown and Twiss @hbt, and for single emitters a quantum description of detection @glauber @kimble.

= Conclusion
Distance is the only thing the instrument controls. @res says that a long travel buys resolution, and @nyq says that a fine step buys bandwidth. The rest is a Fourier transform.
#bibliography("refs.bib", title: "References", style: "american-physics-society")
