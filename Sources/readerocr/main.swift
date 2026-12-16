import Foundation
import PDFKit
import ReaderPDF

// Ayudante de OCR de OptiReader. Protocolo (una línea por mensaje):
//   al arrancar: «warming» → reconocimiento de prueba (Vision prepara su modelo; con un binario nuevo tarda ~1 min) → «ready»
//   stdin:  «ruta⇥página⇥salida.json» (página en base 0)
//   stdout: «start N», luego «done N» (JSON de caché escrito, OCRPage v1) o «fail N»
// Una petición que la app ya no espera se termina igualmente (el resultado queda en la caché). Termina al cerrarse stdin.
// Modo `--info`: lee título, autor y páginas de las rutas de stdin (una por línea) y termina (lo usa la biblioteca).
if CommandLine.arguments.contains("--info") {
    PDFInfoReader.serve(readLine: { readLine() }, write: { print($0); fflush(stdout) })
    exit(0)
}
func say(_ m: OCRHelperMessage) { print(m.line); fflush(stdout) }

say(.warming)
OCREngine.warmUp()
say(.ready)

var docs: [String: PDFDocument] = [:]
while let line = readLine() {
    let f = line.components(separatedBy: "\t")
    guard f.count == 3, let n = Int(f[1]) else { continue }
    say(.start(n))
    var ok = false
    // Con Vision recién preparado el primer reconocimiento a veces falla: se reintenta una vez antes de responder «fail».
    for _ in 0..<2 where !ok {
        autoreleasepool {
            if docs.count > 1 { docs.removeAll() }
            let doc = docs[f[0]] ?? PDFDocument(url: URL(fileURLWithPath: f[0]))
            docs[f[0]] = doc
            if let page = doc?.page(at: n), let lines = OCREngine.recognize(page: page),
               let d = try? JSONEncoder().encode(OCRPage(page: n, lines: OCRText.readingOrder(lines))) {
                ok = (try? d.write(to: URL(fileURLWithPath: f[2]), options: .atomic)) != nil
            }
        }
    }
    say(ok ? .done(n) : .fail(n))
}
