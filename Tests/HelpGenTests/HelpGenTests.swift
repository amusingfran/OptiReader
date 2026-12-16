import Testing
import Foundation
import HelpGenKit

@Suite struct HelpGenTests {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func markdownBlocks() {
        let md = """
        # Title *x*

        Some **bold**, *italic*, `code <b>` and [a link](02-reading.md) or [web](https://example.com).

        - one
        - two

        1. first
        2. second

        | Key | Action |
        | --- | --- |
        | ⌘O | Open |

        ## Sub
        """
        let (title, html) = markdownToHTML(md)
        #expect(title == "Title *x*")
        #expect(html.contains("<h1 id=\"title-x\">Title <em>x</em></h1>"))
        #expect(html.contains("<strong>bold</strong>") && html.contains("<em>italic</em>"))
        #expect(html.contains("<code>code &lt;b&gt;</code>"))
        #expect(html.contains("href=\"02-reading.html\"") && html.contains("href=\"https://example.com\""))
        #expect(html.contains("<ul>\n<li>one</li>\n<li>two</li>\n</ul>") && html.contains("<ol>\n<li>first</li>"))
        #expect(html.contains("<th>Key</th>") && html.contains("<td>⌘O</td><td>Open</td>"))
        #expect(html.contains("<h2 id=\"sub\">Sub</h2>"))
    }

    @Test func glyphOrderFollowsApple() {
        #expect(glyphs(key: "d", mods: "[.command, .shift]") == "⇧⌘D")
        #expect(glyphs(key: "8", mods: "[.command, .option]") == "⌥⌘8")
        #expect(glyphs(key: "\\t", mods: ".control") == "⌃⇥")
        #expect(glyphs(key: "q", mods: ".command") == "⌘Q")
    }

    /// Las tablas de atajos salen del MainMenu.swift real: si cambia una tecla, la ayuda cambia con ella.
    @Test func shortcutsComeFromTheRealMenu() throws {
        let src = try String(contentsOf: Self.root.appendingPathComponent("Sources/ReaderApp/MainMenu.swift"), encoding: .utf8)
        let cat = try StringCatalog(data: Data(contentsOf: Self.root.appendingPathComponent("Sources/ReaderKit/Resources/Localizable.xcstrings")))
        let menus = parseMenu(src)
        #expect(menus.count >= 7)
        let all = menus.flatMap(\.items)
        #expect(all.contains(MenuItemInfo(cmd: ["cmd.library"], key: "b", mods: "[.command, .shift]")))
        #expect(all.contains(MenuItemInfo(cmd: ["cmd.fitColumn"], key: "8", mods: "[.command, .option]")))
        let en = shortcutsMarkdown(lang: "en", menus: menus, catalog: cat, app: "OptiReader")
        let es = shortcutsMarkdown(lang: "es", menus: menus, catalog: cat, app: "OptiReader")
        #expect(en.contains("| ⇧⌘B | Library |") && en.contains("| ⌘Q | Quit OptiReader |") && en.contains("### View"))
        #expect(es.contains("| ⇧⌘B | Biblioteca |") && es.contains("| ⌘Q | Salir de OptiReader |") && es.contains("### Visualización"))
        #expect(es.contains("| ⌘9 | Última pestaña |"))
    }

    /// Cada idioma del catálogo tiene las mismas páginas de ayuda.
    @Test func helpPagesExistInEveryLanguage() throws {
        let fm = FileManager.default
        func pages(_ lang: String) throws -> [String] {
            try fm.contentsOfDirectory(atPath: Self.root.appendingPathComponent("docs/help/\(lang)").path).filter { $0.hasSuffix(".md") }.sorted()
        }
        let en = try pages("en"), es = try pages("es")
        #expect(en.count >= 6 && en == es)
        // Los enlaces entre páginas apuntan a páginas que existen.
        for lang in ["en", "es"] {
            for f in try pages(lang) {
                let t = try String(contentsOf: Self.root.appendingPathComponent("docs/help/\(lang)/\(f)"), encoding: .utf8)
                let re = try NSRegularExpression(pattern: #"\]\(([\w-]+\.md)\)"#)
                for m in re.matches(in: t, range: NSRange(location: 0, length: (t as NSString).length)) {
                    let target = (t as NSString).substring(with: m.range(at: 1))
                    #expect(en.contains(target) || target == "index.md", "\(lang)/\(f): enlace roto a \(target)")
                }
            }
        }
    }
}
