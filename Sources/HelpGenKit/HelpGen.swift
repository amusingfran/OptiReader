import Foundation

// Lógica de helpgen (sin E/S de terminal): catálogo de cadenas, atajos leídos de MainMenu.swift y Markdown → HTML. Solo Foundation.

/// Cadenas del catálogo `Localizable.xcstrings` (para nombres de menús y comandos en las tablas de atajos).
public struct StringCatalog {
    let table: [String: [String: String]]
    public init(data: Data) throws {
        guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any], let strings = j["strings"] as? [String: [String: Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var out: [String: [String: String]] = [:]
        for (k, v) in strings {
            for (lang, body) in (v["localizations"] as? [String: [String: Any]]) ?? [:] {
                if let u = body["stringUnit"] as? [String: Any], let s = u["value"] as? String { out[k, default: [:]][lang] = s }
            }
        }
        table = out
    }
    /// Texto en `lang` (o en inglés); cada argumento sustituye al siguiente especificador (%@, %lld, %1$@).
    public func tr(_ key: String, _ lang: String, _ args: [String] = []) -> String {
        var s = table[key]?[lang] ?? table[key]?["en"] ?? key
        for a in args { if let r = s.range(of: #"%(\d+\$)?(@|lld)"#, options: .regularExpression) { s.replaceSubrange(r, with: a) } }
        return s
    }
}

// MARK: Atajos: se leen de MainMenu.swift para que la tabla no se desfase del menú real

public struct MenuItemInfo: Equatable {
    public let cmd: [String]; public let key: String; public let mods: String
    public init(cmd: [String], key: String, mods: String) { self.cmd = cmd; self.key = key; self.mods = mods }
}
public struct MenuSection { public let menuKey: String; public var items: [MenuItemInfo] }

/// Busca `add(L("menu.x"), [...])` y, dentro, `mi(L("cmd.y"), #selector(...), "k", [.command, .shift])`. `cmd[1]` (si existe) indica que el título lleva el nombre de la app.
public func parseMenu(_ src: String) -> [MenuSection] {
    var menus: [MenuSection] = []
    let item = try! NSRegularExpression(pattern: #"mi\(L\("([\w.]+)"((?:, [^)]*?)?)\),\s*(?:#selector\([^)]*\)\)|Selector\(\("[\w:]+"\)\))(?:,\s*"((?:[^"\\]|\\.)*)")?(?:,\s*(\[[^\]]*\]|\.\w+))?\s*\)"#)
    let menuStart = try! NSRegularExpression(pattern: #"add\((?:L\("(menu\.\w+)"\)|(Loc\.appName))"#)
    for line in src.components(separatedBy: "\n") {
        let ns = line as NSString, full = NSRange(location: 0, length: ns.length)
        if let m = menuStart.firstMatch(in: line, range: full) {
            menus.append(MenuSection(menuKey: m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : "menu.app", items: []))
        }
        for m in item.matches(in: line, range: full) {
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            guard !menus.isEmpty, let key = g(3), !key.isEmpty else { continue }
            menus[menus.count - 1].items.append(MenuItemInfo(cmd: [g(1)!] + ((g(2) ?? "").isEmpty ? [] : ["app"]), key: key, mods: g(4) ?? ".command"))
        }
    }
    return menus
}

/// Símbolos en el orden de Apple: ⌃⌥⇧⌘ y la tecla.
public func glyphs(key: String, mods: String) -> String {
    var s = ""
    if mods.contains(".control") { s += "⌃" }
    if mods.contains(".option") { s += "⌥" }
    if mods.contains(".shift") { s += "⇧" }
    if mods.contains(".command") { s += "⌘" }
    switch key {
    case "\\t": return s + "⇥"
    case "\\u{19}": return "⌃⇧⇥"
    case "-": return s + "−"
    default: return s + key.uppercased()
    }
}

public func shortcutsMarkdown(lang: String, menus: [MenuSection], catalog: StringCatalog, app: String) -> String {
    let head = lang == "es" ? "| Atajo | Comando |\n| --- | --- |\n" : "| Shortcut | Command |\n| --- | --- |\n"
    var out = ""
    for m in menus where !m.items.isEmpty {
        out += "### " + (m.menuKey == "menu.app" ? app : catalog.tr(m.menuKey, lang)) + "\n\n" + head
        for it in m.items {
            out += "| \(glyphs(key: it.key, mods: it.mods)) | \(catalog.tr(it.cmd[0], lang, it.cmd.count > 1 ? [app] : [])) |\n"
        }
        if m.menuKey == "menu.tabs" {     // ⌘1…⌘9 se generan con un bucle en MainMenu.swift
            out += "| ⌘1–⌘8 | \(catalog.tr("menu.tabN", lang, ["1"]))–\(catalog.tr("menu.tabN", lang, ["8"])) |\n| ⌘9 | \(catalog.tr("cmd.lastTab", lang)) |\n"
        }
        out += "\n"
    }
    return out
}

// MARK: Markdown → HTML (subconjunto: títulos, párrafos, listas, tablas, negrita, cursiva, código, enlaces)

func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
public func htmlEscape(_ s: String) -> String { esc(s) }

public func inline(_ raw: String) -> String {
    var codes: [String] = []
    var s = esc(raw)
    // Código: se aparta para que no se interprete su contenido.
    let code = try! NSRegularExpression(pattern: "`([^`]+)`")
    while let m = code.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) {
        codes.append("<code>" + (s as NSString).substring(with: m.range(at: 1)) + "</code>")
        s = (s as NSString).replacingCharacters(in: m.range, with: "\u{1}\(codes.count - 1)\u{1}")
    }
    s = s.replacingOccurrences(of: #"\*\*(.+?)\*\*"#, with: "<strong>$1</strong>", options: .regularExpression)
    s = s.replacingOccurrences(of: #"(?<![\*\w])\*(?!\s)(.+?)(?<!\s)\*(?![\*\w])"#, with: "<em>$1</em>", options: .regularExpression)
    // Enlaces; los .md locales apuntan a su .html.
    let link = try! NSRegularExpression(pattern: #"\[([^\]]+)\]\(([^)]+)\)"#)
    var out = ""; var last = s.startIndex
    for m in link.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)) {
        let r = Range(m.range, in: s)!
        out += s[last..<r.lowerBound]
        var url = (s as NSString).substring(with: m.range(at: 2))
        if !url.contains("://") && url.hasSuffix(".md") { url = String(url.dropLast(3)) + ".html" }
        out += "<a href=\"\(url)\">\((s as NSString).substring(with: m.range(at: 1)))</a>"
        last = r.upperBound
    }
    out += s[last...]
    for (i, c) in codes.enumerated() { out = out.replacingOccurrences(of: "\u{1}\(i)\u{1}", with: c) }
    return out
}

func slug(_ s: String) -> String {
    let t = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    return t.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined().split(separator: "-").joined(separator: "-")
}

/// `title` es el primer `# título`; `body` el HTML del resto.
public func markdownToHTML(_ md: String) -> (title: String, body: String) {
    var title = "", html = ""
    var para: [String] = [], list: (tag: String, items: [String])? = nil, table: [[String]] = []
    func flushPara() { if !para.isEmpty { html += "<p>\(inline(para.joined(separator: " ")))</p>\n"; para = [] } }
    func flushList() { if let l = list { html += "<\(l.tag)>\n" + l.items.map { "<li>\(inline($0))</li>\n" }.joined() + "</\(l.tag)>\n"; list = nil } }
    func flushTable() {
        guard !table.isEmpty else { return }
        html += "<table>\n<thead><tr>" + table[0].map { "<th>\(inline($0))</th>" }.joined() + "</tr></thead>\n<tbody>\n"
        for row in table.dropFirst(2) { html += "<tr>" + row.map { "<td>\(inline($0))</td>" }.joined() + "</tr>\n" }
        html += "</tbody>\n</table>\n"; table = []
    }
    func flushAll() { flushPara(); flushList(); flushTable() }
    for line in md.components(separatedBy: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { flushAll(); continue }
        if t.hasPrefix("|") {
            flushPara(); flushList()
            table.append(t.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) })
            continue
        } else { flushTable() }
        if let m = t.range(of: #"^#{1,3} "#, options: .regularExpression) {
            flushAll()
            let level = t.distance(from: t.startIndex, to: m.upperBound) - 1, text = String(t[m.upperBound...])
            if level == 1 && title.isEmpty { title = text }
            html += "<h\(level) id=\"\(slug(text))\">\(inline(text))</h\(level)>\n"; continue
        }
        if t.hasPrefix("- ") { flushPara(); if list?.tag != "ul" { flushList(); list = ("ul", []) }; list!.items.append(String(t.dropFirst(2))); continue }
        if let m = t.range(of: #"^\d+\. "#, options: .regularExpression) { flushPara(); if list?.tag != "ol" { flushList(); list = ("ol", []) }; list!.items.append(String(t[m.upperBound...])); continue }
        flushList(); para.append(t)
    }
    flushAll()
    return (title, html)
}

/// Hoja de estilo común del libro (claro y oscuro).
public let helpCSS = """
:root { color-scheme: light dark; --fg: #1d1d1f; --bg: #ffffff; --muted: #6e6e73; --accent: #0a6cff; --line: #d2d2d7; --code: #f2f2f7; }
@media (prefers-color-scheme: dark) { :root { --fg: #f5f5f7; --bg: #1e1e1e; --muted: #a1a1a6; --accent: #4da3ff; --line: #3a3a3c; --code: #2c2c2e; } }
body { font: 14px/1.5 -apple-system, "SF Pro Text", Helvetica, sans-serif; color: var(--fg); background: var(--bg); margin: 0; }
main { max-width: 720px; margin: 0 auto; padding: 18px 24px 40px; }
nav.top { font-size: 12px; color: var(--muted); margin-bottom: 14px; }
h1 { font-size: 24px; margin: 0 0 12px; } h2 { font-size: 18px; margin: 26px 0 8px; } h3 { font-size: 15px; margin: 20px 0 6px; }
a { color: var(--accent); text-decoration: none; } a:hover { text-decoration: underline; }
code { font: 12.5px ui-monospace, Menlo, monospace; background: var(--code); padding: 1px 5px; border-radius: 4px; }
table { border-collapse: collapse; width: 100%; margin: 6px 0 12px; } th, td { text-align: left; padding: 5px 10px; border-bottom: 1px solid var(--line); }
th { color: var(--muted); font-weight: 600; font-size: 12px; } td:first-child { white-space: nowrap; font-variant-numeric: tabular-nums; }
li { margin: 3px 0; }
"""

/// Página HTML completa. `isIndex` añade la marca de anclas que Help Viewer espera en la portada.
public func htmlPage(lang: String, title: String, bookTitle: String, body: String, isIndex: Bool) -> String {
    let nav = isIndex ? "" : "<nav class=\"top\"><a href=\"index.html\">\(esc(bookTitle))</a></nav>\n"
    return """
    <!DOCTYPE html>
    <html lang="\(lang)">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="AppleTitle" content="\(esc(isIndex ? bookTitle : title + " – " + bookTitle))">
    \(isIndex ? "<meta name=\"robots\" content=\"anchors\">\n" : "")<link rel="stylesheet" href="../shrd/help.css">
    <title>\(esc(title))</title>
    </head>
    <body><main>
    \(nav)\(body)</main></body>
    </html>
    """
}
