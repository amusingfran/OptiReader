// OptiReader presentation. Build: typst compile --root .. --input lang=en deck.typ OptiReader-presentation-en.pdf
#let es = sys.inputs.at("lang", default: "en") == "es"
#let t(en, sp) = if es { sp } else { en }
#let navy = rgb("#171d38"); #let coral = rgb("#e8553f"); #let cream = rgb("#f6f1e4"); #let soft = rgb("#5d6377")
#set document(title: t("OptiReader: presentation", "OptiReader: presentación"), author: "amusingfran")
#set page(width: 960pt, height: 540pt, margin: (x: 56pt, top: 44pt, bottom: 40pt), fill: white)
#set text(font: "Avenir Next", size: 19pt, fill: navy, lang: if es { "es" } else { "en" })
#set par(leading: 0.62em)
#let title(b) = { block(below: 0pt, text(font: "New Computer Modern", size: 37pt, weight: "bold", b)); v(1fr) }
#let shot(n, ..a) = image("../screenshots/" + n + ".png", ..a)
#let slide(b) = { b; v(1fr); pagebreak(weak: true) }
#let note(b) = text(size: 15.5pt, fill: soft, b)
#let points(..xs) = stack(spacing: 22pt, ..xs.pos().map(x => grid(columns: (16pt, 1fr), align: top, move(dy: 5pt, circle(radius: 3pt, fill: coral)), x)))
#let side(img, body, w: 625pt) = grid(columns: (w, 1fr), column-gutter: 4pt, align: horizon, move(dx: -28pt, shot(img, width: w)), body)

// 1
#page(fill: navy)[#set text(fill: cream)
  #v(1fr)
  #grid(columns: (190pt, 1fr), column-gutter: 34pt, align: horizon, image("../icon.png", width: 190pt), [
    #text(font: "New Computer Modern", size: 70pt, weight: "bold")[OptiReader]
    #v(-30pt)
    #text(font: "New Computer Modern", size: 27pt, style: "italic", t([Fiat lux: let no equation\ remain in the dark.], [Fiat lux: que ninguna ecuación\ quede en la oscuridad.]))
  ])
  #v(1fr)
  #text(size: 17pt, fill: cream.transparentize(25%), t([A PDF reader for macOS, for people who read papers and textbooks. A gift to the scientific community.], [Un lector de PDF para macOS, para quienes leen artículos y libros de texto. Un regalo para la ciencia.]))
]

// 2
#slide[
  #title(t([The equation you need is 250 pages back], [La ecuación está 250 páginas atrás]))
  #align(center, block(width: 100%, fill: cream, radius: 8pt, inset: 34pt, text(font: "New Computer Modern", size: 29pt, t(
    [… substituting #text(fill: coral)[Eq. (3.14)] into #text(fill: coral)[(7.2)] and using the rates of #text(fill: coral)[Fig. 5.1], as shown in #text(fill: coral)[[12]], we obtain …],
    [… sustituyendo la #text(fill: coral)[Ec. (3.14)] en #text(fill: coral)[(7.2)] y usando las tasas de la #text(fill: coral)[Fig.~5.1], como se muestra en #text(fill: coral)[[12]], obtenemos …]))))
  #v(24pt)
  #set text(size: 22pt)
  #t([One sentence, four trips through the book. Each one costs you the page, the place and the thread of the argument.],
     [Una frase, cuatro viajes por el libro. Cada uno te cuesta la página, el renglón y el hilo del argumento.])
  #v(10pt)
  #t([Links would help, but many papers and older books do not have them.], [Los enlaces ayudarían, pero muchos artículos y libros antiguos no los tienen.])
]

// 3
#slide[
  #title(t([X-ray: the equation comes to you], [Rayos X: la ecuación viene a ti]))
  #side(if es { "xray-es" } else { "xray" }, points(
    t([Rest the pointer on the reference.], [Deja el puntero sobre la referencia.]),
    t([See a sharp crop of the equation, with its context.], [Verás un recorte nítido de la ecuación, con su contexto.]),
    t([Go there, open it alongside, or pin it.], [Ve hasta ella, ábrela al lado o guárdala como pin.]),
    t([Backspace brings you back.], [Retroceso te trae de vuelta.])))
]

// 4
#slide[
  #title(t([It works even when the PDF has no links], [Funciona aunque el PDF no tenga enlaces]))
  #v(8pt)
  #let step(n, hd, b) = block(width: 100%, height: 190pt, stroke: 1pt + navy.transparentize(75%), radius: 8pt, inset: 18pt)[
    #text(font: "New Computer Modern", size: 30pt, fill: coral, weight: "bold", n) #h(6pt) #strong(hd) #v(0pt) #text(size: 18pt, b)]
  #grid(columns: (1fr,) * 3, column-gutter: 18pt,
    step("1", t([Read], [Leer]), t([It reads the text under the pointer and recognizes what it names: "Eq. (2.3)", "Fig. 4", "[12]".], [Lee el texto bajo el puntero y reconoce lo que nombra: «Eq. (2.3)», «Fig. 4», «[12]».])),
    step("2", t([Find], [Buscar]), t([It looks for the place where that equation, figure or entry is defined, not only mentioned.], [Busca el lugar donde esa ecuación, figura o entrada se define, no solo se menciona.])),
    step("3", t([Show], [Mostrar]), t([It crops the page as vectors. If there are several candidates, you step through them.], [Recorta la página como vectores. Si hay varios candidatos, los recorres.])))
  #v(38pt)
  #grid(columns: (auto, 1fr), column-gutter: 26pt, align: horizon,
    text(font: "New Computer Modern", size: 62pt, weight: "bold", fill: coral)[832 / 840],
    t([equation references resolved to a destination in a quantum optics textbook, the author's main test book.], [referencias a ecuaciones encontraron destino en un libro de óptica cuántica, el principal libro de prueba del autor.]))
]

// 5
#slide[
  #title(t([Figures and citations too], [También figuras y citas]))
  #move(dx: -22pt, grid(columns: (446pt, 446pt), column-gutter: 0pt, shot("xray-figure", width: 100%), shot("xray-citation", width: 100%)))
  #v(6pt)
  #grid(columns: (1fr, 1fr), column-gutter: 44pt,
    t([Look at a figure and its caption while you read the paragraph that explains it.], [Mira la figura y su pie mientras lees el párrafo que la explica.]),
    t([See who \[2\] is without visiting the bibliography. Author and year citations work too.], [Mira quién es \[2\] sin visitar la bibliografía. También con citas de autor y año.]))
]

// 6
#slide[
  #title(t([Two places at once], [Dos lugares a la vez]))
  #side("split", points(
    t([Two places in one book, or two different PDFs.], [Dos lugares del mismo libro, o dos PDF distintos.]),
    t([Each pane keeps its own zoom, history and marks.], [Cada panel conserva su zoom, historial y marcas.]),
    t([Send a reference straight to the other pane.], [Manda una referencia directo al otro panel.])))
]

// 7
#slide[
  #title(t([The page adapts to your eyes], [La página se adapta a tus ojos]))
  #move(dx: -22pt, grid(columns: (446pt, 446pt), column-gutter: 0pt, shot("reader-mode", width: 100%), shot("reflow", width: 100%)))
  #v(6pt)
  #grid(columns: (1fr, 1fr), column-gutter: 44pt,
    t([*Reader Mode:* no margins, one column at a time, sepia.], [*Modo lector:* sin márgenes, una columna a la vez, en sepia.]),
    t([*Reflowable text:* fits the window, and equations stay as sharp crops.], [*Texto reajustable:* cabe en la ventana, y las ecuaciones siguen como recortes nítidos.]))
]

// 8
#page(fill: rgb("#14161c"))[#set text(fill: cream)
  #title(t([For reading at 2 a.m.], [Para leer a las dos de la mañana]))
  #side("dark", points(
    t([Dark and sepia pages, separate from the look of the app.], [Páginas oscuras o sepia, aparte del aspecto de la app.]),
    t([Previews follow the same tone.], [Las vistas previas siguen el mismo tono.]),
    t([A reading guide keeps your place on the line.], [Una guía de lectura te mantiene en el renglón.])))
  #v(1fr)
]

// 9
#slide[
  #title(t([Your notes stay yours], [Tus notas siguen siendo tuyas]))
  #side(if es { "notes-es" } else { "notes" }, points(
    t([Highlights, comments and a Markdown summary for each book.], [Resaltados, comentarios y un resumen en Markdown por libro.]),
    t([Your PDF is never modified.], [Tu PDF nunca se modifica.]),
    t([Export to Markdown with links to the exact spot, or to an annotated copy of the PDF.], [Exporta a Markdown con enlaces al punto exacto, o a una copia anotada del PDF.])))
]

// 10
#slide[
  #title(t([Keep the important figure in sight], [Ten a la vista la figura importante]))
  #side("snapshot", points(
    t([Drag a rectangle and it becomes a floating window.], [Arrastra un rectángulo y se convierte en una ventana flotante.]),
    t([It stays on top and stays sharp at any size.], [Se queda encima y sigue nítida a cualquier tamaño.]),
    t([Pin it to keep it with the book.], [Conviértela en pin para guardarla con el libro.])))
]

// 11
#slide[
  #title(t([Your library, old scans included], [Tu biblioteca, con los escaneos viejos]))
  #move(dx: -22pt, grid(columns: (446pt, 446pt), column-gutter: 0pt, shot("library", width: 100%), shot("ocr", width: 100%)))
  #v(6pt)
  #grid(columns: (1fr, 1fr), column-gutter: 44pt,
    t([Recent books or a whole folder, with your progress and Calibre covers.], [Libros recientes o una carpeta entera, con tu avance y las portadas de Calibre.]),
    t([Optional text recognition on your Mac: search, copy and highlight scanned pages.], [Reconocimiento de texto opcional en tu Mac: busca, copia y resalta en páginas escaneadas.]))
]

// 12
#slide[
  #title(t([Light and private by design], [Ligera y privada por diseño]))
  #v(10pt)
  #let num(n, b) = [#text(font: "New Computer Modern", size: 46pt, weight: "bold", fill: coral, n) #v(-22pt) #text(size: 18pt, b)]
  #grid(columns: (1fr,) * 3, column-gutter: 30pt, 
    num(t("3.5 MB", "3,5 MB"), t([to download], [de descarga])),
    num("≤ 147 MB", t([of memory with a 1,363-page textbook], [de memoria con un libro de 1363~páginas])),
    num("0 %", t([CPU while you read without touching anything], [de CPU mientras lees sin tocar nada])))
  #v(36pt)
  #points(
    t([No account, no analytics, no network code at all.], [Sin cuentas, sin analítica y sin ningún código de red.]),
    t([Written in Swift with Apple's own frameworks and no third-party libraries.], [Escrita en Swift con las bibliotecas de Apple, sin dependencias de terceros.]),
    t([Open source under the MIT license, in English and Spanish.], [Código abierto con licencia MIT, en español e inglés.]))
  #v(26pt)
  #note(t([Measured by the author on one Mac during development.], [Medido por el autor en un solo Mac durante el desarrollo.]))
]

// 13
#slide[
  #title(t([Install it in two minutes], [Instálala en dos minutos]))
  #v(6pt)
  #let st(n, b) = (text(font: "New Computer Modern", size: 30pt, fill: coral, weight: "bold", n), b)
  #grid(columns: (34pt, 1fr), row-gutter: 26pt, align: horizon,
    ..st("1", t([Download the DMG and drag OptiReader onto Applications.], [Descarga el DMG y arrastra OptiReader a Aplicaciones.])),
    ..st("2", t([Open it. macOS says it cannot verify the app: click *Done*.], [Ábrela. macOS dice que no puede verificarla: pulsa *Aceptar*.])),
    ..st("3", t([In *System Settings ▸ Privacy & Security*, click *Open Anyway*. Only once.], [En *Ajustes del Sistema ▸ Privacidad y seguridad*, pulsa *Abrir igualmente*. Solo una vez.])))
  #v(34pt)
  #block(fill: cream, radius: 8pt, inset: 18pt, width: 100%)[#set text(size: 17pt)
    #t([*Good to know.* It needs macOS 26 and Apple silicon. It is not notarized by Apple, which is why step 3 exists. Scanned books have no reference previews. The preview can pick the wrong destination, so it offers candidates.],
       [*Conviene saber.* Necesita macOS 26 y Apple silicon. No está notarizada por Apple; de ahí el paso 3. Los libros escaneados no tienen vistas previas de referencias. La vista previa puede equivocarse de destino, por eso ofrece candidatos.])]
]

// 14
#page(fill: navy)[#set text(fill: cream)
  #v(1fr)
  #align(center)[
    #image("../icon.png", width: 110pt)
    #text(font: "New Computer Modern", size: 40pt, style: "italic")[Fiat lux.]
    #v(4pt)
    #t([Use it, change it, share it, teach with it.], [Úsala, cámbiala, compártela, enseña con ella.])
    #v(10pt)
    #link("https://github.com/amusingfran/OptiReader")[#text(size: 24pt, weight: "bold")[github.com/amusingfran/OptiReader]]
  ]
  #v(1fr)
]
