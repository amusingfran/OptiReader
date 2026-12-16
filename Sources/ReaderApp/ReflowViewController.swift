import AppKit
import PDFKit
import ReaderPDF

/// Texto de un PDF reajustado en un `NSTextView`: los párrafos y encabezados se maquetan a la anchura de la ventana
/// (columna de como mucho 680 pt, centrada, en tipografía con serifa), y las ecuaciones y figuras se muestran como recortes de la página original.
/// Carga perezosa: la página visible ±7; se añaden páginas por delante o por detrás al acercarse a los extremos y se
/// sueltan las que quedan lejos. Los recortes se cachean con un tope de 32 MB.
final class ReflowViewController: NSViewController {
    private let document: PDFDocument
    private let storage = NSTextStorage()
    private var layoutManager: NSLayoutManager!
    private var textContainer: NSTextContainer!
    private var textView: NSTextView!
    private var scrollView: NSScrollView!

    /// Páginas cargadas: `first...last` (índices de 0). `last < first` = nada cargado todavía.
    private var first = 0
    private var last = -1
    /// Páginas que se mantienen a cada lado de la visible; se rellena al quedar menos de `margin` y se suelta más allá de `keepFar`.
    private let reach = 7, margin = 4, keepFar = 10
    private var appending = false
    /// Rango de caracteres de cada página cargada, en orden.
    private var pageRanges: [(page: Int, range: NSRange)] = []
    /// Bloques de las páginas de la ventana (se descartan al salir de ella).
    private struct PageContent { var blocks: [ReflowBlock]; var hasText: Bool }
    private var pageContent: [Int: PageContent] = [:]
    /// Traducciones por página: textos de los bloques .heading y .paragraph, en orden.
    private var translations: [Int: [String]] = [:]
    /// Recortes ya renderizados (tope de 32 MB por coste); se vacían al cambiar de tono.
    private let cropCache = NSCache<NSString, NSImage>()
    private var lastColumnWidth: CGFloat = 0
    /// OCR bajo demanda de páginas escaneadas (nil o apagado: la página sigue saliendo como imagen). Solo se reconoce la
    /// página visible y la siguiente, una a una; el resultado se guarda en la caché de disco de `PageOCR`.
    var ocr: PageOCR?
    private var ocrToken: Cancellable?
    private var ocrQueue: [Int] = []
    private var ocrBusy = false
    private var ocrTried = Set<Int>()
    private var reportedPage = -1

    /// Tono de fondo y texto; al cambiarlo se vuelve a maquetar en la misma posición.
    var tone: PageTone = .normal {
        didSet {
            guard tone != oldValue else { return }
            cropCache.removeAllObjects()
            applyColors()
            rebuild()
        }
    }
    /// Tamaño del cuerpo de texto en puntos (14...32; usar `setFontSize`). Se recuerda entre sesiones.
    static let sizeRange: ClosedRange<CGFloat> = 14...32
    private static let sizeKey = "reflowFontSize"
    var fontSize: CGFloat = {
        let v = UserDefaults.standard.double(forKey: ReflowViewController.sizeKey)
        return v == 0 ? 17 : min(sizeRange.upperBound, max(sizeRange.lowerBound, CGFloat(v)))
    }() {
        didSet { guard fontSize != oldValue else { return }; rebuild() }
    }
    /// Aviso cuando cambia la página visible arriba.
    var onPageChanged: ((Int) -> Void)?
    /// Tecla R (sin modificadores) dentro del texto: vuelve a la vista de página.
    var onToggleReflow: (() -> Void)?

    init(document: PDFDocument) {
        self.document = document
        cropCache.totalCostLimit = 32 * 1024 * 1024
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func loadView() {
        layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        textContainer = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        textContainer.lineFragmentPadding = 0          // los recortes llenan la columna sin sangría oculta
        layoutManager.addTextContainer(textContainer)

        let tv = ReflowTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 600), textContainer: textContainer)
        tv.onToggle = { [weak self] in self?.onToggleReflow?() }
        tv.isEditable = false
        tv.isSelectable = true
        tv.isRichText = true
        tv.allowsUndo = false
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = NSSize(width: 24, height: 28)
        textView = tv

        let sv = NSScrollView()
        sv.documentView = tv
        sv.hasVerticalScroller = true
        sv.hasHorizontalScroller = false
        sv.autohidesScrollers = true
        sv.drawsBackground = true
        sv.contentView.postsBoundsChangedNotifications = true
        scrollView = sv
        NotificationCenter.default.addObserver(self, selector: #selector(clipBoundsChanged), name: NSView.boundsDidChangeNotification,
                                               object: sv.contentView)
        view = sv
        applyColors()
    }

    /// Margen superior que fija la ventana (barra de herramientas y de pestañas); sin él, la zona segura de la vista.
    var topInset: CGFloat? { didSet { if isViewLoaded { applyTopInset() } } }
    private func applyTopInset() {
        let t = topInset ?? view.safeAreaInsets.top
        guard scrollView.contentInsets.top != t else { return }
        scrollView.contentInsets = NSEdgeInsets(top: t, left: 0, bottom: 0, right: 0)
        scrollView.scrollerInsets = NSEdgeInsets(top: t, left: 0, bottom: 0, right: 0)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        guard isViewLoaded else { return }
        // La ventana lleva el contenido bajo la barra de herramientas: el texto empieza debajo de ella.
        scrollView.automaticallyAdjustsContentInsets = false
        applyTopInset()
        // Columna de como mucho 680 pt, centrada: el margen lateral crece con la ventana
        let side = max(24, (contentWidth - Self.maxColumn) / 2)
        textView.textContainerInset = NSSize(width: side, height: 28)
        // Los recortes se escalan a la columna: si esta cambia de anchura, se vuelve a maquetar
        if last >= first, abs(columnWidth - lastColumnWidth) > 1 { rebuild() }
    }

    // MARK: API

    func setFontSize(_ s: CGFloat) {
        fontSize = min(Self.sizeRange.upperBound, max(Self.sizeRange.lowerBound, s))
        UserDefaults.standard.set(Double(fontSize), forKey: Self.sizeKey)
    }

    /// Empieza en la página indicada (0-based) y carga esa ±7.
    func show(page p: Int) {
        loadViewIfNeeded()
        guard document.pageCount > 0 else { return }
        let s = min(max(p, 0), document.pageCount - 1)
        first = max(0, s - reach)
        last = min(s + reach, document.pageCount - 1)
        fill()
        scrollTo(page: s)
    }

    /// Página del texto visible arriba (0-based).
    var currentPage: Int {
        guard !pageRanges.isEmpty, isViewLoaded, let tc = textContainer else { return first }
        let o = textView.textContainerOrigin
        let visible = textView.visibleRect.offsetBy(dx: -o.x, dy: -o.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: tc)
        let c = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil).location
        return pageRanges.last(where: { $0.range.location <= c })?.page ?? pageRanges[0].page
    }

    /// Traducción de una página (una cadena por bloque .heading / .paragraph); nil vuelve al original.
    func setTranslation(_ paragraphs: [String]?, forPage p: Int) {
        if let t = paragraphs { translations[p] = t } else { translations.removeValue(forKey: p) }
        if p >= first, p <= last { rebuild() }
    }

    /// Textos de los bloques .paragraph y .heading de la página, en orden.
    func paragraphs(ofPage p: Int) -> [String] {
        content(for: p).blocks.compactMap { b in
            switch b {
            case .heading(let s), .paragraph(let s): return s
            case .crop: return nil
            }
        }
    }

    func isTranslated(page p: Int) -> Bool { translations[p] != nil }

    /// Devuelve el foco al texto (al entrar en el modo).
    func focus() { view.window?.makeFirstResponder(textView) }

    /// Libera el texto y los recortes; la vista ya no se muestra.
    func teardown() {
        NotificationCenter.default.removeObserver(self)
        onPageChanged = nil
        ocrToken?.cancel(); ocrToken = nil; ocrQueue = []
        storage.setAttributedString(NSAttributedString())
        pageRanges = []
        pageContent = [:]
        cropCache.removeAllObjects()
    }

    // MARK: Maquetación

    private var contentWidth: CGFloat { scrollView.contentView.bounds.width }
    /// Ancho de la columna de texto (y de los recortes): lo que deja el margen lateral.
    private static let maxColumn: CGFloat = 680
    private var columnWidth: CGFloat { min(Self.maxColumn, max(200, contentWidth - 48)) }

    /// Serifa del sistema (New York).
    private func serif(_ size: CGFloat, bold: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        if let d = base.fontDescriptor.withDesign(.serif), let f = NSFont(descriptor: d, size: size) { return f }
        return base
    }

    private var palette: (bg: NSColor, fg: NSColor) {
        switch tone {
        case .normal: return (.textBackgroundColor, .labelColor)
        case .sepia: return (NSColor(srgbRed: 0.96, green: 0.91, blue: 0.80, alpha: 1), NSColor(srgbRed: 0.24, green: 0.18, blue: 0.10, alpha: 1))
        case .dark: return (NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1), NSColor(srgbRed: 0.86, green: 0.86, blue: 0.86, alpha: 1))
        }
    }

    private func applyColors() {
        guard isViewLoaded, let tv = textView, let sv = scrollView else { return }
        let p = palette
        tv.backgroundColor = p.bg; tv.drawsBackground = true; tv.textColor = p.fg
        sv.backgroundColor = p.bg; sv.drawsBackground = true
    }

    /// Vuelve a maquetar las páginas cargadas conservando la página visible.
    private func rebuild() {
        guard isViewLoaded, last >= first else { return }
        let keep = currentPage
        fill()
        scrollTo(page: keep)
    }

    /// Sustituye todo el texto por las páginas `first...last`.
    private func fill() {
        guard last >= first else { return }
        lastColumnWidth = columnWidth
        pageContent = pageContent.filter { $0.key >= first && $0.key <= last }
        storage.setAttributedString(NSAttributedString())
        pageRanges = []
        for p in first...last { appendPage(p) }
    }

    /// Mantiene la ventana alrededor de la página visible: si queda cerca de un extremo, añade páginas (por detrás se
    /// añaden sin tocar lo anterior; por delante se maqueta de nuevo conservando la posición) y suelta las lejanas.
    private func extendWindow() {
        guard !appending, last >= first, isViewLoaded else { return }
        let p = currentPage
        let wantFirst = p - first < margin ? max(0, p - reach) : first
        let wantLast = last - p < margin ? min(document.pageCount - 1, p + reach) : last
        let dropFar = p - first > keepFar || last - p > keepFar
        guard wantFirst < first || wantLast > last || dropFar else { return }
        appending = true
        defer { appending = false }
        if wantFirst == first, !dropFar {
            // Solo se añade por detrás: no se mueve nada de lo ya maquetado
            for q in (last + 1)...wantLast { last = q; appendPage(q) }
            return
        }
        // Posición dentro de la página visible, para volver a ella tras volver a maquetar
        let anchor = scrollOffset(inPage: p)
        first = max(wantFirst, p - keepFar)
        last = min(wantLast, p + keepFar)
        fill()
        restore(anchor, page: p)
    }

    /// Distancia en puntos entre el inicio de la página `p` y lo que se ve arriba.
    private func scrollOffset(inPage p: Int) -> CGFloat {
        scrollView.contentView.bounds.minY - pageTop(p)
    }
    private func restore(_ offset: CGFloat, page p: Int) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: max(0, pageTop(p) + offset)))
        scrollView.reflectScrolledClipView(clip)
    }
    /// Coordenada Y (en la vista de texto) del inicio de la página `p`.
    private func pageTop(_ p: Int) -> CGFloat {
        guard let r = pageRanges.first(where: { $0.page == p })?.range ?? pageRanges.first?.range else { return 0 }
        let probe = NSRange(location: r.location, length: min(1, r.length))
        layoutManager.ensureLayout(forCharacterRange: probe)
        let glyphs = layoutManager.glyphRange(forCharacterRange: probe, actualCharacterRange: nil)
        return layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil).minY + textView.textContainerOrigin.y
    }

    private func appendPage(_ p: Int) {
        let fs = fontSize, fg = palette.fg
        let c = content(for: p)
        let out = NSMutableAttributedString()
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center

        // Cabecera de página
        let caption = NSMutableParagraphStyle()
        caption.alignment = .center
        caption.paragraphSpacingBefore = storage.length == 0 ? 0 : fs * 1.6
        caption.paragraphSpacing = fs * 0.6
        out.append(NSAttributedString(string: L("reflow.pageHeader", p + 1) + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: caption]))

        if !c.hasText, let page = document.page(at: p) {
            // Escaneado: la página entera como imagen, al ancho de la columna y a 2× de resolución
            out.append(cropString(page: page, index: p, rect: page.bounds(for: .cropBox), fs: fs, fitWidth: true))
        } else if c.blocks.isEmpty {
            out.append(NSAttributedString(string: L("reflow.noText") + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: centred]))
        }

        var i = 0                                    // índice de los bloques de texto (para las traducciones)
        for block in c.blocks {
            switch block {
            case .heading(let s):
                let t = translated(s, page: p, index: i); i += 1
                let ps = NSMutableParagraphStyle()
                ps.lineHeightMultiple = 1.15
                ps.paragraphSpacingBefore = fs * 0.9
                ps.paragraphSpacing = fs * 0.5
                out.append(NSAttributedString(string: t + "\n", attributes: [
                    .font: serif(fs * 1.25, bold: true), .foregroundColor: fg, .paragraphStyle: ps]))
            case .paragraph(let s):
                let t = translated(s, page: p, index: i); i += 1
                let ps = NSMutableParagraphStyle()
                ps.lineHeightMultiple = 1.35
                ps.paragraphSpacing = fs * 0.7
                out.append(NSAttributedString(string: t + "\n", attributes: [
                    .font: serif(fs), .foregroundColor: fg, .paragraphStyle: ps]))
            case .crop(let x, let y, let w, let h):
                guard let page = document.page(at: p) else { continue }
                out.append(cropString(page: page, index: p, rect: CGRect(x: x, y: y, width: w, height: h), fs: fs))
            }
        }

        let start = storage.length
        storage.append(out)
        pageRanges.append((page: p, range: NSRange(location: start, length: out.length)))
    }

    /// Recorte centrado en su propio párrafo, escalado para caber en la columna (nunca más de 1,6×).
    private func cropString(page: PDFPage, index p: Int, rect: CGRect, fs: CGFloat, fitWidth: Bool = false) -> NSAttributedString {
        let ps = NSMutableParagraphStyle()
        ps.alignment = .center
        ps.paragraphSpacingBefore = fs * 0.4
        ps.paragraphSpacing = fs * 0.7
        let s = NSMutableAttributedString()
        if let img = fitWidth ? scannedImage(page: page, index: p, rect: rect) : cropImage(page: page, index: p, rect: rect) {
            let k = fitWidth ? columnWidth / max(img.size.width, 1) : min(1.6, columnWidth / max(img.size.width, 1))
            let att = NSTextAttachment()
            att.image = img
            att.bounds = CGRect(x: 0, y: 0, width: img.size.width * k, height: img.size.height * k)
            s.append(NSAttributedString(attachment: att))
        }
        s.append(NSAttributedString(string: "\n"))
        s.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: s.length))
        return s
    }

    /// Recorte de la región en el tono actual. Vectorial en `.normal`; mapa de bits filtrado en sepia y oscuro.
    private func cropImage(page: PDFPage, index p: Int, rect: CGRect) -> NSImage? {
        let key = "\(p)|\(rect.minX),\(rect.minY),\(rect.width),\(rect.height)|\(tone.rawValue)" as NSString
        if let c = cropCache.object(forKey: key) { return c }
        let img: NSImage?
        if tone == .normal {
            img = RegionRenderer.crop(page: page, rect: rect)
        } else if let cg = RegionRenderer.image(page: page, rect: rect, maxPixelWidth: 1600, maxScale: 3) {
            let toned = PageToneFilters.apply(tone, to: cg) ?? cg
            let size = PageGeometry.toDisplay(rect, cb: page.bounds(for: .cropBox), rotation: PageGeometry.rotation(page)).size
            img = NSImage(cgImage: toned, size: size)
        } else {
            img = nil
        }
        if let img { cropCache.setObject(img, forKey: key, cost: max(1, Int(img.size.width * img.size.height * 4))) }
        return img
    }

    /// Página escaneada: gris de 8 bits (1/4 de memoria que en color) a 2× el ancho de la columna, en el tono actual.
    private func scannedImage(page: PDFPage, index p: Int, rect: CGRect) -> NSImage? {
        let w = Int(columnWidth.rounded())
        let key = "scan\(p)|\(w)|\(tone.rawValue)" as NSString
        if let c = cropCache.object(forKey: key) { return c }
        let cb = page.bounds(for: .cropBox)
        let d = PageGeometry.toDisplay(rect, cb: cb, rotation: PageGeometry.rotation(page))
        guard d.width > 0, d.height > 0 else { return nil }
        let s = CGFloat(w) * 2 / d.width
        let pw = Int(ceil(d.width * s)), ph = Int(ceil(d.height * s))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -d.minX, y: -d.minY)
        page.draw(with: .cropBox, to: ctx)
        guard let cg = ctx.makeImage() else { return nil }
        let toned = tone == .normal ? cg : (PageToneFilters.apply(tone, to: cg) ?? cg)
        let img = NSImage(cgImage: toned, size: NSSize(width: CGFloat(w), height: CGFloat(w) * d.height / d.width))
        cropCache.setObject(img, forKey: key, cost: pw * ph)
        return img
    }

    /// Texto traducido del bloque i-ésimo de la página, o el original si falta esa traducción.
    private func translated(_ original: String, page p: Int, index i: Int) -> String {
        if let t = translations[p], i < t.count, !t[i].isEmpty { return t[i] }
        return original
    }

    /// Bloques de una página (cacheados solo mientras la página está en la ventana).
    private func content(for p: Int) -> PageContent {
        if let c = pageContent[p] { return c }
        guard let page = document.page(at: p) else { return PageContent(blocks: [], hasText: false) }
        if !RegionRenderer.hasTextLayer(page) {
            // Escaneado: con OCR activado y la página ya reconocida, sus líneas hacen de texto; si no, se pide y mientras tanto sale la imagen
            guard PageOCR.enabled, let ocr else { return PageContent(blocks: [], hasText: false) }
            if let lines = ocr.cachedLines(for: p) {
                let blocks = OCRText.blocks(lines: lines, pageRect: page.bounds(for: .cropBox))
                let c = PageContent(blocks: blocks, hasText: !blocks.isEmpty)
                pageContent[p] = c
                return c
            }
            requestOCR(p)
            return PageContent(blocks: [], hasText: false)
        }
        let c = PageContent(blocks: ReflowExtractor.blocks(of: page), hasText: true)
        pageContent[p] = c
        return c
    }

    // MARK: OCR bajo demanda
    /// Pide el OCR de una página escaneada si está cerca de la que se lee (visible y la siguiente); de una en una.
    private func requestOCR(_ p: Int) {
        let here = reportedPage >= 0 ? reportedPage : (last >= first ? (first + last) / 2 : p)
        guard PageOCR.enabled, ocr != nil, p >= here, p <= here + 1, !ocrQueue.contains(p), ocrTried.insert(p).inserted else { return }
        ocrQueue.append(p)
        DispatchQueue.main.async { [weak self] in self?.pumpOCR() }
    }

    private func pumpOCR() {
        guard !ocrBusy, let p = ocrQueue.first, let ocr else { return }
        ocrQueue.removeFirst()
        ocrBusy = true
        ocrToken = ocr.textResult(for: p) { [weak self] r in
            guard let self else { return }
            self.ocrBusy = false; self.ocrToken = nil
            if r == nil { self.ocrTried.remove(p); self.pumpOCR(); return }     // falló: se reintenta la próxima vez que se pida (no en bucle)
            if p >= self.first, p <= self.last { self.pageContent[p] = nil; self.rebuild() }
            self.pumpOCR()
        }
    }

    /// Cambió la preferencia de OCR: se vuelve a maquetar (las páginas escaneadas pasan a texto o a imagen).
    func refreshOCR() {
        ocrToken?.cancel(); ocrToken = nil; ocrQueue = []; ocrBusy = false
        ocrTried = []; pageContent = [:]
        if last >= first { rebuild() }
    }

    /// Lleva el visor a la página indicada (inicio de su cabecera).
    private func scrollTo(page p: Int) {
        guard !pageRanges.isEmpty else { return }
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: max(0, pageTop(p) - 12)))
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: Desplazamiento

    @objc private func clipBoundsChanged() {
        let p = currentPage
        if p != reportedPage {
            reportedPage = p; onPageChanged?(p)
            // Escaneados: se pide el OCR de esta página y la siguiente si aún no están
            if PageOCR.enabled, ocr != nil { for q in p...min(p + 1, document.pageCount - 1) where pageContent[q] == nil { _ = content(for: q) } }
        }
        extendWindow()
    }
}

/// Vista de texto del reflow: la tecla R sin modificadores sale del modo (como en la vista de página).
final class ReflowTextView: NSTextView {
    var onToggle: (() -> Void)?
    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]).isEmpty,
           e.charactersIgnoringModifiers?.lowercased() == "r" { onToggle?(); return }
        super.keyDown(with: e)
    }
}
