import Foundation
import HelpGenKit

// helpgen: convierte docs/help/<idioma>/*.md en un libro de ayuda de Apple (OptiReader.help). Solo Foundation.
// Uso: helpgen --out build/OptiReader.help [--src docs/help] [--menu Sources/ReaderApp/MainMenu.swift]
//              [--catalog Sources/ReaderKit/Resources/Localizable.xcstrings] [--app OptiReader] [--id io.github.amusingfran.optireader.help]
// Marcadores en el Markdown: {{app}} (nombre de la app) y {{shortcuts}} (tablas de atajos leídas del propio MainMenu.swift).

var opts: [String: String] = ["--src": "docs/help", "--menu": "Sources/ReaderApp/MainMenu.swift",
                              "--catalog": "Sources/ReaderKit/Resources/Localizable.xcstrings", "--app": "OptiReader",
                              "--id": "io.github.amusingfran.optireader.help", "--out": "build/OptiReader.help"]
var args = Array(CommandLine.arguments.dropFirst())
while args.count >= 2 { opts[args[0]] = args[1]; args.removeFirst(2) }
let fm = FileManager.default
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("helpgen: \(m)\n".utf8)); exit(1) }
func read(_ p: String) -> String {
    guard let s = try? String(contentsOfFile: p, encoding: .utf8) else { fail("no se puede leer \(p)") }
    return s
}
func write(_ s: String, _ p: String) {
    try? fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    do { try s.write(toFile: p, atomically: true, encoding: .utf8) } catch { fail("no se puede escribir \(p)") }
}
let app = opts["--app"]!
guard let catalogData = fm.contents(atPath: opts["--catalog"]!), let catalog = try? StringCatalog(data: catalogData) else { fail("catálogo ilegible") }
let menus = parseMenu(read(opts["--menu"]!))
guard menus.contains(where: { !$0.items.isEmpty }) else { fail("no se encontraron atajos en \(opts["--menu"]!)") }

let out = opts["--out"]!, res = out + "/Contents/Resources"
try? fm.removeItem(atPath: out)
write(helpCSS, res + "/shrd/help.css")
let langs = ((try? fm.contentsOfDirectory(atPath: opts["--src"]!)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
guard !langs.isEmpty else { fail("no hay idiomas en \(opts["--src"]!)") }
let navLabel = ["en": "Help", "es": "Ayuda"]
for lang in langs {
    let dir = "\(res)/\(lang).lproj", srcDir = "\(opts["--src"]!)/\(lang)"
    let files = ((try? fm.contentsOfDirectory(atPath: srcDir)) ?? []).filter { $0.hasSuffix(".md") }.sorted()
    let bookTitle = "\(app) \(navLabel[lang] ?? "Help")"
    for f in files {
        var md = read("\(srcDir)/\(f)").replacingOccurrences(of: "{{app}}", with: app)
        md = md.replacingOccurrences(of: "{{shortcuts}}", with: shortcutsMarkdown(lang: lang, menus: menus, catalog: catalog, app: app))
        let (title, body) = markdownToHTML(md)
        write(htmlPage(lang: lang, title: title, bookTitle: bookTitle, body: body, isIndex: f == "index.md"), "\(dir)/\(f.dropLast(3)).html")
    }
    write("\"HPDBookTitle\" = \"\(bookTitle)\";\n\"CFBundleName\" = \"\(bookTitle)\";\n", "\(dir)/InfoPlist.strings")
}
let plist: [String: Any] = [
    "CFBundleDevelopmentRegion": "en", "CFBundleIdentifier": opts["--id"]!, "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "\(app) Help", "CFBundlePackageType": "BNDL", "CFBundleShortVersionString": "1.0", "CFBundleSignature": "hbwr",
    "CFBundleVersion": "1", "HPDBookAccessPath": "index.html", "HPDBookIndexPath": "\(app).helpindex", "HPDBookTitle": "\(app) Help", "HPDBookType": "3",
]
try! PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: URL(fileURLWithPath: out + "/Contents/Info.plist"))

// Índice de búsqueda de Help Viewer (hiutil viene con macOS). Sin él el libro funciona, pero sin buscador.
for lang in langs {
    let dir = "\(res)/\(lang).lproj"
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hiutil")
    p.arguments = ["-Caf", "\(dir)/\(app).helpindex", "-s", lang, dir]
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    do { try p.run(); p.waitUntilExit(); if p.terminationStatus != 0 { print("helpgen: hiutil falló en \(lang)") } }
    catch { print("helpgen: hiutil no disponible; libro sin índice de búsqueda") }
}
print("OK: \(out) (\(langs.joined(separator: ", ")))")
