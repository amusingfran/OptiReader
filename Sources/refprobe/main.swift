import Foundation
import PDFKit
import ReaderPDF

// Uso: refprobe <pdf>  — diagnóstico: capa de texto, referencias halladas y destinos resueltos.
if CommandLine.arguments.count > 3, CommandLine.arguments[2] == "--page", let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])),
   let page = doc.page(at: Int(CommandLine.arguments[3])! - 1) {
    let str = page.string ?? ""
    let ns = str as NSString
    for r in RefParser.find(in: str) { let sel = page.selection(for: r.range); print(r.key, r.range, ns.substring(with: r.range).debugDescription, "sel=", (sel?.string ?? "nil").debugDescription, sel.map { "\($0.bounds(for: page))" } ?? "") }
    if CommandLine.arguments.count > 4, let c = Int(CommandLine.arguments[4]) { print("alrededor:", ns.substring(with: NSRange(location: max(0, c - 30), length: 60)).debugDescription) }
    exit(0)
}
// refprobe <pdf> --reflow <pagina>: bloques del texto reajustable de esa página (1-based).
if CommandLine.arguments.count > 3, CommandLine.arguments[2] == "--reflow", let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])),
   let page = doc.page(at: (Int(CommandLine.arguments[3]) ?? 1) - 1) {
    for b in ReflowExtractor.blocks(of: page) {
        switch b {
        case .heading(let t): print("H: \(t)")
        case .paragraph(let t): print("P: \(t.prefix(110))\(t.count > 110 ? "…" : "")")
        case .crop(let x, let y, let w, let h): print("CROP: \(Int(x)),\(Int(y)),\(Int(w)),\(Int(h))")
        }
    }
    exit(0)
}
// refprobe <pdf> --ocr <pagina> [más páginas…]: reconoce esas páginas (1-based) sin usar la caché de disco y muestra líneas y ms.
if CommandLine.arguments.count > 3, CommandLine.arguments[2] == "--ocr" {
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("refprobe-ocr-\(getpid())")
    let ocr = PageOCR(url: url, documentID: "probe", cacheRoot: tmp)
    for a in CommandLine.arguments.dropFirst(3) {
        guard let n = Int(a), n >= 1 else { continue }
        let t0 = Date()
        let lines = ocr.recognizeForced(page: n - 1)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        for l in lines { print(String(format: "[%.2f] (%.0f,%.0f %.0fx%.0f) ", l.confidence, l.x, l.y, l.w, l.h) + l.text) }
        print("-- página \(n): \(lines.count) líneas, \(ms) ms")
    }
    // HOLD=<s>: espera antes de salir para observar desde fuera cuándo se cierra el ayudante por reposo (30 s).
    if let h = ProcessInfo.processInfo.environment["HOLD"].flatMap(Double.init) { Thread.sleep(forTimeInterval: h) }
    try? FileManager.default.removeItem(at: tmp)
    exit(0)
}
// refprobe <pdf> --ocr-cancel <p1> <p2> <p3>: cancela la petición p1 a los 2 s (CANCEL_AFTER=s) (en plena preparación de Vision) y comprueba que el
// ayudante sigue vivo: p1 queda en la caché, p2 y p3 se reconocen sin volver a calentar. Usa caché de disco temporal.
if CommandLine.arguments.count > 5, CommandLine.arguments[2] == "--ocr-cancel" {
    let url = URL(fileURLWithPath: CommandLine.arguments[1])
    let pages = CommandLine.arguments.dropFirst(3).compactMap { Int($0) }.map { $0 - 1 }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("refprobe-ocrc-\(getpid())")
    let ocr = PageOCR(url: url, documentID: "probe", cacheRoot: tmp)
    let t0 = Date()
    func at() -> String { String(format: "%.1f s", Date().timeIntervalSince(t0)) }
    var phases: [String] = []
    _ = ocr.observePhase { phases.append("\($0)@\(at())") }
    let tok = ocr.text(for: pages[0]) { _ in print("ERROR: la petición cancelada llamó a su completion") }
    Thread.sleep(forTimeInterval: Double(ProcessInfo.processInfo.environment["CANCEL_AFTER"] ?? "") ?? 2); tok.cancel(); print("cancelada p\(pages[0] + 1) a los \(at())")
    let t1 = Date()
    let l2 = ocr.textBlocking(page: pages[1])
    print("p\(pages[1] + 1): \(l2.count) líneas, \(Int(Date().timeIntervalSince(t1) * 1000)) ms (total \(at()))")
    let f0 = tmp.appendingPathComponent("probe/\(pages[0]).json")
    print("caché de la página cancelada escrita: \(FileManager.default.fileExists(atPath: f0.path))")
    let t2 = Date()
    let l3 = ocr.textBlocking(page: pages[2])
    print("p\(pages[2] + 1): \(l3.count) líneas, \(Int(Date().timeIntervalSince(t2) * 1000)) ms")
    print("fases: \(phases)")
    ocr.shutdown(); try? FileManager.default.removeItem(at: tmp)
    exit(l2.isEmpty || l3.isEmpty ? 1 : 0)
}
// refprobe <pdf> --linkclip <pagina> <salida.pdf>: recorte vectorial del destino del primer enlace interno de la página.
if CommandLine.arguments.count > 4, CommandLine.arguments[2] == "--linkclip", let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])),
   let page = doc.page(at: Int(CommandLine.arguments[3])! - 1) {
    for a in page.annotations where a.type == "Link" {
        guard let d = a.destination ?? (a.action as? PDFActionGoTo)?.destination, let tp = d.page,
              let data = RegionRenderer.pdfData(page: tp, rect: RegionRenderer.linkRegion(d.point, page: tp)) else { continue }
        try? data.write(to: URL(fileURLWithPath: CommandLine.arguments[4]))
        print("enlace '\(page.selection(for: a.bounds)?.string ?? "")' -> p\(doc.index(for: tp) + 1), \(data.count) bytes"); exit(0)
    }
    print("sin enlaces internos en esa página"); exit(1)
}
guard CommandLine.arguments.count > 1, let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1])) else {
    print("no se pudo abrir"); exit(1)
}
let n = doc.pageCount
var withText = 0
for i in 0..<n where (doc.page(at: i)?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count > 20 { withText += 1 }
print("páginas: \(n), con texto: \(withText)")
let pdfURL = URL(fileURLWithPath: CommandLine.arguments[1])
let resolver = DestinationResolver(document: doc, fileURL: pdfURL, documentID: DocumentID.hash(of: pdfURL))
/// Arranca el índice de ecuaciones y espera a que esté listo; imprime lo que tardó (0 ms = caché de disco).
func waitIndex() {
    guard let ix = resolver.equationIndex else { return }
    let t0 = Date()
    ix.waitUntilReady()
    print("índice de ecuaciones: \(ix.loadedFromDisk ? "cargado de disco" : "construido en \(ix.buildMillis) ms") (espera \(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
}
// refprobe <pdf> --candidates equation:1.10: cada candidato (página, rect, estricto/laxo).
if CommandLine.arguments.count > 3, CommandLine.arguments[2] == "--candidates" {
    let parts = CommandLine.arguments[3].split(separator: ":").map(String.init)
    guard parts.count == 2, let kind = RefKind(rawValue: parts[0]) else { print("uso: --candidates equation:1.10"); exit(1) }
    let ref = Reference(kind: kind, number: parts[1], range: NSRange(location: 0, length: 0))
    if kind == .equation { waitIndex() }
    let t0 = Date()
    // Opcional: --from <página 1-based> ordena como lo haría el popover desde esa página.
    let from = CommandLine.arguments.count > 5 && CommandLine.arguments[4] == "--from" ? Int(CommandLine.arguments[5]).map { $0 - 1 } : nil
    let cs = resolver.detailed(ref, from: from)
    print("\(cs.count) candidatos (\(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
    for (i, c) in cs.enumerated() {
        let r = c.destination.rect
        print("\(i + 1). p\(c.destination.page + 1) rect=\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height)) \(c.strict ? "estricto" : "laxo")")
    }
    exit(0)
}
waitIndex()
var seen = Set<String>(), counts: [RefKind: Int] = [:], resolved = 0, total = 0, citTotal = 0, citResolved = 0, citStrict = 0
var sample: [String] = []
for i in 0..<n {
    guard let s = doc.page(at: i)?.string else { continue }
    for r in RefParser.find(in: s) {
        counts[r.kind, default: 0] += 1
        guard seen.insert(r.key).inserted else { continue }
        total += 1
        let t0 = Date()
        let d = resolver.resolve(r)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        if d != nil { resolved += 1 }
        if r.kind == .citation { citTotal += 1; if d != nil { citResolved += 1 }; if resolver.detailed(r).first?.strict == true { citStrict += 1 } }
        if d == nil, sample.count < 60 { sample.append("p\(i + 1) \(r.key) -> \(d.map { "p\($0.page + 1)" } ?? "nil") (\(ms)ms)") }
    }
}
print("refs por tipo: \(counts.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: " "))")
print("únicas: \(total), resueltas: \(resolved)")
if citTotal > 0 { print("citas únicas: \(citTotal), resueltas: \(citResolved), con entrada estricta: \(citStrict)") }
sample.forEach { print($0) }

// refprobe <pdf> --dump <texto>: muestra cada coincidencia con su página, posición y línea.
if CommandLine.arguments.count > 3, CommandLine.arguments[2] == "--dump" {
    for sel in doc.findString(CommandLine.arguments[3], withOptions: [.caseInsensitive]).prefix(12) {
        guard let p = sel.pages.first else { continue }
        let b = sel.bounds(for: p), cb = p.bounds(for: .cropBox)
        let band = CGRect(x: cb.minX, y: b.midY - 1, width: cb.width, height: 2)
        let line = p.selection(for: band)?.string?.replacingOccurrences(of: "\n", with: "⏎") ?? "?"
        let tag = DestinationResolver.isEquationTag(p, b, labelLength: (sel.string ?? "").count)
        print("tag=\(tag) p\(doc.index(for: p) + 1) x=\(Int((b.maxX - cb.minX) / cb.width * 100))% y=\(Int(b.midY)) '\(sel.string ?? "")' | \(line.prefix(80))")
    }
}

// refprobe <pdf> --render <equation:2.7> <salida.png>: guarda el recorte que vería el popover.
import AppKit
if CommandLine.arguments.count > 4, CommandLine.arguments[2] == "--render" {
    let parts = CommandLine.arguments[3].split(separator: ":").map(String.init)
    let kind = RefKind(rawValue: parts[0])!
    let ref = Reference(kind: kind, number: parts[1], range: NSRange(location: 0, length: 0))
    // Salida .pdf: el recorte vectorial tal cual lo usa el popover.
    if CommandLine.arguments[4].hasSuffix(".pdf"), let d = resolver.resolve(ref), let page = doc.page(at: d.page),
       let data = RegionRenderer.pdfData(page: page, rect: d.rect) {
        try? data.write(to: URL(fileURLWithPath: CommandLine.arguments[4]))
        print("destino p\(d.page + 1), \(data.count) bytes -> \(CommandLine.arguments[4])")
    } else
    if let d = resolver.resolve(ref), let page = doc.page(at: d.page), let img = RegionRenderer.image(page: page, rect: d.rect) {
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[4]))
        print("destino p\(d.page + 1) -> \(CommandLine.arguments[4])")
    } else { print("sin destino") }
}
