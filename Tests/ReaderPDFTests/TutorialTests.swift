import Testing
import Foundation
import AppKit
import PDFKit
import ReaderPDF

@Suite struct TutorialTests {
    func document(_ lang: String) throws -> PDFDocument {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tut-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try TutorialBuilder.write(try #require(TutorialContent.all[lang]), to: url)
        return try #require(PDFDocument(data: Data(contentsOf: url)))
    }
    func keys(_ c: TutorialContent) -> [(String, String)] { keys(c.sections.flatMap(\.blocks)) }
    func keys(_ blocks: [Block]) -> [(String, String)] {
        blocks.compactMap { if case .key(let k, let d) = $0 { (k, d) } else { nil } }
    }

    @Test func everyInterfaceLanguageHasATutorial() { #expect(Set(TutorialContent.all.keys) == Set(Loc.languages)) }

    @Test(arguments: Loc.languages) func generatedTutorialHasContentAndOutline(lang: String) throws {
        let content = try #require(TutorialContent.all[lang])
        let doc = try document(lang)
        #expect(doc.pageCount >= content.sections.count + 1)
        let outline = try #require(doc.outlineRoot)
        #expect(outline.numberOfChildren == content.sections.count)
        // Cada entrada del índice apunta a una página que de verdad contiene ese título.
        for i in 0..<outline.numberOfChildren {
            let item = try #require(outline.child(at: i))
            let page = try #require(item.destination?.page)
            #expect((page.string ?? "").contains(try #require(item.label)), "\(item.label ?? "?")")
        }
        let all = (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined()
        let needles = lang == "es" ? ["Retroceso", "⇧⌘H", "capa de texto", "annotations/", "favoritos", "No existe la marca", "Consejo: "]
                                   : ["Backspace", "⇧⌘H", "text layer", "annotations/", "favorites", "There is no mark", "Tip: "]
        for needle in needles { #expect(all.contains(needle), "falta \(needle)") }
        #expect((doc.page(at: 0)?.string ?? "").contains(content.subtitle))
        // Ninguna página queda casi vacía.
        for i in 0..<doc.pageCount { #expect((doc.page(at: i)?.string ?? "").count > 250, "página \(i + 1) casi vacía") }
    }

    /// Los dos idiomas cuentan lo mismo: mismos temas, mismos bloques y mismos atajos, en el mismo orden.
    @Test func bothLanguagesMatch() throws {
        let es = try #require(TutorialContent.all["es"]), en = try #require(TutorialContent.all["en"])
        #expect(es.sections.count == en.sections.count)
        let words = ["Mayús": "Shift", "Retroceso": "Backspace", "Intro": "Return", "y una letra": "then a letter", "letra": "letter"]
        func norm(_ k: String) -> String { words.sorted { $0.key.count > $1.key.count }.reduce(k) { $0.replacingOccurrences(of: $1.key, with: $1.value) } }
        for (a, b) in zip(es.sections, en.sections) {
            let ka = keys(a.blocks).map { norm($0.0) }, kb = keys(b.blocks).map(\.0)
            #expect(ka == kb, "\(a.title) / \(b.title)")
        }
    }

    @Test func letterKeysDocumentedForGuideAndReflow() throws {
        let es = Dictionary(keys(try #require(TutorialContent.all["es"])), uniquingKeysWith: { $1 })
        #expect(es["g"] == "Guía de lectura")
        #expect(es["r"] == "Texto reajustable")
        let en = Dictionary(keys(try #require(TutorialContent.all["en"])), uniquingKeysWith: { $1 })
        #expect(en["g"] == "Reading guide")
        #expect(en["r"] == "Reflowable text")
        #expect(es["⇧⌘L"] == nil)     // el modo limpio ya no existe
    }
}
