import Foundation
import AppKit
import CoreText
import PDFKit

/// Maqueta el tutorial como PDF con CoreText: portada, una hoja nueva por tema, índice de temas (outline).
public enum TutorialBuilder {
    static let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    static let margin: CGFloat = 64
    static let accent = NSColor(srgbRed: 0.16, green: 0.30, blue: 0.80, alpha: 1)
    static let ink = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.14, alpha: 1)
    static let muted = NSColor(srgbRed: 0.40, green: 0.42, blue: 0.48, alpha: 1)

    public enum Failure: Error { case cannotCreate }

    // MARK: estilos
    private static func style(_ size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = ink, before: CGFloat = 0,
                              after: CGFloat = 6, line: CGFloat = 3, indent: CGFloat = 0, head: CGFloat = 0,
                              tab: CGFloat? = nil, italic: Bool = false, mono: Bool = false) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacingBefore = before; p.paragraphSpacing = after; p.lineSpacing = line
        p.firstLineHeadIndent = indent; p.headIndent = head
        if let t = tab { p.tabStops = [NSTextTab(textAlignment: .left, location: t)]; p.headIndent = t }
        var font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        if italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        return [.font: font, .foregroundColor: color, .paragraphStyle: p]
    }

    private static func attributed(_ section: TutorialSection, tipPrefix: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        func add(_ s: String, _ a: [NSAttributedString.Key: Any]) { out.append(NSAttributedString(string: s + "\n", attributes: a)) }
        add(section.title, style(28, weight: .bold, color: accent, after: 14))
        for b in section.blocks {
            switch b {
            case .p(let t): add(t, style(12.5, after: 8, line: 3.5))
            case .h2(let t): add(t, style(15, weight: .semibold, before: 10, after: 4))
            case .bullet(let t): add("•\t" + t, style(12.5, after: 4, line: 3, indent: 6, tab: 22))
            case .tip(let t): add(tipPrefix + t, style(11.5, color: muted, before: 6, after: 6, italic: true))
            case .key(let k, let d):
                let line = NSMutableAttributedString(string: k, attributes: style(12, weight: .semibold, color: accent, after: 4, tab: 150, mono: true))
                line.append(NSAttributedString(string: "\t" + d + "\n", attributes: style(12.5, after: 4, tab: 150)))
                out.append(line)
            }
        }
        return out
    }

    // MARK: dibujo
    private static func footer(_ ctx: CGContext, _ n: Int) {
        let s = NSAttributedString(string: "OptiReader · Tutorial · \(n)", attributes: style(9.5, color: muted))
        let line = CTLineCreateWithAttributedString(s)
        ctx.textPosition = CGPoint(x: margin, y: 34); CTLineDraw(line, ctx)
    }

    static let area = CGRect(x: margin, y: 64, width: page.width - 2 * margin, height: page.height - 64 - 72)

    private static func pageCount(_ text: NSAttributedString) -> Int {
        let fs = CTFramesetterCreateWithAttributedString(text)
        var loc = 0, n = 0
        while loc < text.length {
            let vis = CTFrameGetVisibleStringRange(CTFramesetterCreateFrame(fs, CFRange(location: loc, length: 0), CGPath(rect: area, transform: nil), nil))
            n += 1
            if vis.length == 0 { break }
            loc += vis.length
        }
        return n
    }

    /// El mismo texto con letra y espacios multiplicados por `k`.
    private static func scaled(_ text: NSAttributedString, _ k: CGFloat) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: text), all = NSRange(location: 0, length: text.length)
        text.enumerateAttribute(.font, in: all) { v, r, _ in
            if let f = v as? NSFont { out.addAttribute(.font, value: NSFont(descriptor: f.fontDescriptor, size: f.pointSize * k) ?? f, range: r) }
        }
        text.enumerateAttribute(.paragraphStyle, in: all) { v, r, _ in
            guard let p = (v as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { return }
            p.paragraphSpacing *= k; p.paragraphSpacingBefore *= k; p.lineSpacing *= k
            out.addAttribute(.paragraphStyle, value: p, range: r)
        }
        return out
    }

    /// Si un tema se pasa de página por unas líneas, lo encoge lo justo (hasta un 14 %) para ahorrar esa hoja casi vacía.
    private static func fitted(_ text: NSAttributedString) -> NSAttributedString {
        let full = pageCount(text)
        guard full > 1 else { return text }
        for k in stride(from: 0.98, through: 0.86, by: -0.02) {
            let t = scaled(text, k)
            if pageCount(t) < full { return t }
        }
        return text
    }

    /// Dibuja `text` en tantas páginas como haga falta; devuelve la página (0-based) donde empezó.
    private static func draw(_ text: NSAttributedString, ctx: CGContext, pageNo: inout Int) -> Int {
        let start = pageNo
        let fs = CTFramesetterCreateWithAttributedString(text)
        var loc = 0
        while loc < text.length {
            ctx.beginPDFPage(nil)
            let frame = CTFramesetterCreateFrame(fs, CFRange(location: loc, length: 0), CGPath(rect: area, transform: nil), nil)
            CTFrameDraw(frame, ctx)
            footer(ctx, pageNo + 1)
            ctx.endPDFPage(); pageNo += 1
            let vis = CTFrameGetVisibleStringRange(frame)
            if vis.length == 0 { break }                      // nada cabe: evita bucle infinito
            loc += vis.length
        }
        return start
    }

    public static func write(_ content: TutorialContent, to url: URL) throws {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".tutorial-\(UUID().uuidString).pdf")
        var box = page
        let info: [CFString: Any] = [kCGPDFContextTitle: "OptiReader — Tutorial", kCGPDFContextCreator: "OptiReader"]
        guard let ctx = CGContext(tmp as CFURL, mediaBox: &box, info as CFDictionary) else { throw Failure.cannotCreate }

        var pageNo = 0
        // Portada: título, subtítulo, introducción y contenido.
        let cover = NSMutableAttributedString()
        cover.append(NSAttributedString(string: content.title + "\n", attributes: style(54, weight: .bold, color: accent, before: 90, after: 2)))
        cover.append(NSAttributedString(string: content.subtitle + "\n", attributes: style(22, color: muted, after: 26)))
        cover.append(NSAttributedString(string: content.intro + "\n", attributes: style(13, after: 22, line: 4)))
        cover.append(NSAttributedString(string: content.contentsHeading + "\n", attributes: style(15, weight: .semibold, after: 6)))
        for (i, s) in content.sections.enumerated() {
            cover.append(NSAttributedString(string: "\(i + 1).\t\(s.title)\n", attributes: style(12.5, after: 2, tab: 26)))
        }
        _ = draw(fitted(cover), ctx: ctx, pageNo: &pageNo)

        var starts: [(String, Int)] = []
        for s in content.sections { starts.append((s.title, draw(fitted(attributed(s, tipPrefix: content.tipPrefix)), ctx: ctx, pageNo: &pageNo))) }

        // Índice de temas (outline) escrito por CoreGraphics: PDFDocument.write no conserva uno creado a mano.
        let children: [[CFString: Any]] = starts.map { (title, p) in
            [kCGPDFOutlineTitle: title, kCGPDFOutlineDestination: p + 1]
        }
        CGPDFContextSetOutline(ctx, [kCGPDFOutlineChildren: children] as CFDictionary)
        ctx.closePDF()

        try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: tmp, to: url)
    }
}
