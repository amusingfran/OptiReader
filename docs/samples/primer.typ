// Sample document for OptiReader's screenshots. Written for this project; MIT like the rest.
#set document(title: "Counting Light: A Short Primer on Optical Coherence", author: "OptiReader Samples")
#set page(width: 170mm, height: 240mm, margin: (x: 22mm, y: 22mm), numbering: "1")
#set text(font: "New Computer Modern", size: 10.5pt, lang: "en")
#set par(justify: true, first-line-indent: 1.2em, spacing: 0.65em)
#set heading(numbering: "1.1")
#show heading: set par(first-line-indent: 0pt)
#show heading.where(level: 1): it => { pagebreak(weak: true); counter(math.equation).update(0); counter(figure.where(kind: image)).update(0)
  v(8mm); if it.numbering != none { text(size: 11pt, fill: rgb("#c2410c"))[Chapter #counter(heading).display("1")]; v(1mm) }; text(size: 20pt, it.body); v(6mm) }
#show heading.where(level: 2): it => { v(4mm); text(size: 12.5pt)[#counter(heading).display("1.1") #h(2mm) #it.body]; v(2mm) }
#let chap() = counter(heading).get().first()
#set math.equation(numbering: n => [(#chap().#n)], supplement: [Eq.])
#show ref: it => if it.element != none and it.element.func() == math.equation { link(it.element.location())[Eq. (#numbering("1", counter(heading).at(it.element.location()).first()).#counter(math.equation).at(it.element.location()).first())] } else { it }
#set figure(numbering: n => [#chap().#n], supplement: [Fig.])
#show figure.caption: set text(size: 9pt)

#let plot(w, h, xmax, ymax, curves, xl, yl, yt: (0, 1, 2)) = box(width: w + 16mm, height: h + 12mm, {
  let ox = 10mm; let oy = h
  place(line(start: (ox, oy), end: (ox + w, oy), stroke: .6pt)); place(line(start: (ox, 0mm), end: (ox, oy), stroke: .6pt))
  for t in yt { let y = oy - h * (t / ymax); place(line(start: (ox - 1mm, y), end: (ox, y), stroke: .6pt)); place(dx: ox - 5mm, dy: y - 1.6mm, text(8pt)[#t]) }
  place(dx: ox + w - 14mm, dy: oy + 2.5mm, text(9pt, xl)); place(dx: ox + 2mm, dy: -1mm, text(9pt, yl))
  for (f, c, lab, lx, ly) in curves {
    let pts = range(0, 121).map(i => { let x = xmax * i / 120; (ox + w * i / 120, oy - h * calc.min(f(x), ymax) / ymax) })
    for i in range(120) { place(line(start: pts.at(i), end: pts.at(i + 1), stroke: 1.3pt + c)) }
    place(dx: ox + w * lx, dy: oy - h * ly, text(8.5pt, fill: c, lab))
  }
})

#page(numbering: none, fill: rgb("#12243f"), margin: 24mm)[
  #set par(first-line-indent: 0pt)
  #set text(fill: white)
  #v(30mm) #text(30pt, weight: "bold")[Counting Light] #v(2mm)
  #text(14pt)[A short primer on optical coherence] #v(30mm)
  #align(center, box(width: 90mm, height: 50mm, for i in range(26) { let r = 2mm + i * 1.9mm; place(center + horizon, circle(radius: r, stroke: (paint: rgb("#f59e7b").transparentize(i * 3.6%), thickness: .8pt))) }))
  #v(1fr) #text(10pt, fill: rgb("#cbd5e1"))[A sample document written for OptiReader]
]
#{ set heading(numbering: none); outline(depth: 2) }

= Waves that remember
== The field at two times
A light wave is never perfectly regular. Atoms emit in short bursts, collide and recoil, and the phase of the field drifts as they do. Coherence measures how long the wave remembers its own phase. Write the complex field at one point as $E(t)$ and compare it with itself a time $tau$ later:
$ G^((1))(tau) = lr(chevron.l E^*(t) E(t + tau) chevron.r), $ <G1>
where the brackets are an average over $t$. Dividing by the intensity gives the degree of first-order coherence,
$ g^((1))(tau) = frac(lr(chevron.l E^*(t) E(t + tau) chevron.r), lr(chevron.l |E(t)|^2 chevron.r)), #h(2em) 0 <= |g^((1))(tau)| <= 1. $ <g1>
The value 1 means that the wave at $t + tau$ can be predicted from the wave at $t$. The value 0 means that it has forgotten.

== Coherence time
For a source whose phase is interrupted by random collisions at a mean rate $1 slash tau_c$, the memory decays exponentially,
$ g^((1))(tau) = e^(-i omega_0 tau) e^(-|tau| slash tau_c), $ <lorentz>
and the wave travels a coherence length $ell_c = c tau_c$ before it forgets. A narrow laser keeps its phase for kilometres; sunlight loses it in about a micrometre.

== From memory to colour
The spectrum holds the same information. The Wiener--Khinchin theorem states that the normalised spectrum is the Fourier transform of @g1:
$ S(omega) = frac(1, 2 pi) integral_(-oo)^(oo) g^((1))(tau) e^(i omega tau) dif tau. $ <wk>
Inserting @lorentz into @wk gives a Lorentzian line of full width $2 slash tau_c$. Short memory means broad colour.

= Intensities that gossip
== Two detectors
In 1956 Hanbury Brown and Twiss asked a different question @hbt. Instead of comparing fields, they compared intensities at two detectors. The quantity they measured is
$ g^((2))(tau) = frac(lr(chevron.l I(t) I(t + tau) chevron.r), lr(chevron.l I(t) chevron.r)^2). $ <g2>
A value above 1 says that photons tend to arrive together. For light whose intensity is a classical, non-negative random variable, the Cauchy--Schwarz inequality forces
$ g^((2))(0) >= 1 quad "and" quad g^((2))(0) >= g^((2))(tau). $ <classical>

== Thermal light
Light from many independent atoms has Gaussian field statistics, and fourth-order averages reduce to second-order ones. The result is the Siegert relation,
$ g^((2))(tau) = 1 + |g^((1))(tau)|^2, $ <siegert>
so that $g^((2))(0) = 2$: thermal photons come in bunches. With @lorentz, the bunching fades as $e^(-2|tau| slash tau_c)$. @three compares this case with the two others discussed in this primer.

#figure(plot(86mm, 36mm, 4, 2.3, (
  (x => 1 + calc.exp(-2 * x), rgb("#c2410c"), [thermal], .12, .93),
  (x => 1, rgb("#334155"), [coherent], .72, .52),
  (x => calc.pow(1 - calc.exp(-x), 2), rgb("#1d4ed8"), [single emitter], .42, .30),
), [$tau slash tau_c$], [$g^((2))(tau)$]), caption: [Second-order coherence of three kinds of light. Thermal light is bunched, coherent light is random and a single emitter is antibunched.]) <three>

== A warning about detectors
Real detectors have a response time $T$. When $T >> tau_c$ the measured peak shrinks to roughly $1 + tau_c slash T$, which is why the first experiments needed very narrow sources and long averages.

= Photons, one by one
== The quantum version
Glauber wrote the correlation functions with field operators in normal order, which is how absorption detectors work @glauber. For a single mode with annihilation operator $hat(a)$,
$ g^((2))(0) = frac(lr(chevron.l hat(a)^dagger hat(a)^dagger hat(a) hat(a) chevron.r), lr(chevron.l hat(a)^dagger hat(a) chevron.r)^2) = 1 + frac(lr(chevron.l (Delta n)^2 chevron.r) - lr(chevron.l n chevron.r), lr(chevron.l n chevron.r)^2). $ <g2q>
Nothing here requires $g^((2))(0) >= 1$. If the photon number fluctuates less than in a Poisson distribution, @g2q drops below 1 and the bound in @classical is broken.

== Coherent states
A coherent state satisfies $hat(a) |alpha chevron.r = alpha |alpha chevron.r$ and has Poissonian statistics,
$ P(n) = e^(-|alpha|^2) frac(|alpha|^(2n), n!), $ <poisson>
with $lr(chevron.l (Delta n)^2 chevron.r) = lr(chevron.l n chevron.r)$. Then @g2q gives exactly 1. Sudarshan showed that any state of the field can be expanded in coherent states with a weight that may be negative @sudarshan; negativity is the signature of light without a classical description.

== One atom
For a Fock state with $n$ photons, @g2q gives $1 - 1 slash n$, and one photon cannot trigger two detectors. A single atom must be excited again before it emits again. Kimble, Dagenais and Mandel saw this antibunching in resonance fluorescence @kimble. The lowest curve of @three shows the effect for a weakly driven emitter:
$ g^((2))(tau) = (1 - e^(-|tau| slash tau_c))^2. $ <anti>

#pagebreak()
== Summary
A few numbers are enough to tell the three kinds of light apart. The table lists them for a single mode of the field; compare the second column with @g2q.
#v(4mm)
#figure(table(columns: 4, stroke: none, inset: (x: 8pt, y: 5pt), align: (left, center, center, left),
  table.hline(stroke: .8pt), [*Light*], [$g^((2))(0)$], [$(Delta n)^2$], [*Arrival of photons*], table.hline(stroke: .4pt),
  [Thermal], [2], [$n + n^2$], [bunched], [Coherent], [1], [$n$], [random], [Fock state $|n chevron.r$], [$1 - 1 slash n$], [0], [antibunched], table.hline(stroke: .8pt)),
  caption: [Single-mode values. Here $n$ stands for the mean photon number.], kind: image)

#{ set heading(numbering: none); show heading.where(level: 1): it => { pagebreak(weak: true); v(14mm); text(size: 20pt, it.body); v(6mm) }
bibliography("refs.bib", title: "References", style: "american-physics-society") }
