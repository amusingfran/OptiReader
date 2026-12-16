import AppKit
import PDFKit
import ReaderPDF

/// PDFView con teclas de historial y aviso previo al clic en enlaces internos.
final class ReaderPDFView: PDFView {
    // Archivos soltados desde el Finder: PDFView se registra para ellos y se los quedaría; se reenvían a la ventana (abre pestañas).
    private var dropHost: TabContentView? { sequence(first: superview, next: { $0?.superview }).compactMap { $0 as? TabContentView }.first }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dropHost?.draggingEntered(sender) ?? super.draggingEntered(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { dropHost?.draggingUpdated(sender) ?? super.draggingUpdated(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { if let h = dropHost { h.draggingExited(sender) } else { super.draggingExited(sender) } }
    override func draggingEnded(_ sender: NSDraggingInfo) { if let h = dropHost { h.draggingEnded(sender) } else { super.draggingEnded(sender) } }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { dropHost != nil ? true : super.prepareForDragOperation(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { dropHost?.performDragOperation(sender) ?? super.performDragOperation(sender) }
    /// Margen superior: el visor ocupa toda la ventana (bajo la barra de herramientas) y el contenido empieza debajo de ella.
    /// Se aplica al NSScrollView interno de PDFView; cambiarlo no cambia el marco del visor, así que PDFKit no vuelve a pintar teselas.
    var topInset: CGFloat = 0 { didSet { if oldValue != topInset { applyTopInset() } } }
    private(set) var insetScroll: NSScrollView?
    private func applyTopInset() {
        if insetScroll == nil {
            var q: [NSView] = subviews
            while !q.isEmpty { let v = q.removeFirst(); if let sv = v as? NSScrollView { insetScroll = sv; break }; q += v.subviews }
        }
        guard let sv = insetScroll else { return }
        sv.automaticallyAdjustsContentInsets = false
        guard sv.contentInsets.top != topInset else { return }
        let clip = sv.contentView, old = sv.contentInsets.top
        let atTop = clip.bounds.origin.y <= -old + 1          // al principio del documento: la primera página debe quedar entera bajo la barra
        sv.contentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        sv.scrollerInsets = NSEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        if atTop { clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: -topInset)); sv.reflectScrolledClipView(clip) }
    }
    override func layout() { super.layout(); if topInset != 0 || insetScroll != nil { applyTopInset() } }

    // MARK: Navegación respetando el margen superior
    // PDFKit coloca el destino en el borde superior del clip (bajo la barra de herramientas). Todo salto pasa por aquí:
    // el destino queda `topInset` más abajo, y `currentDestination` devuelve el punto de ese mismo lugar (la sesión guardada
    // significa «parte superior del área visible bajo la barra» y ida y vuelta no deriva).
    private var alignWork: DispatchWorkItem?
    private func clipOriginY(forDocY y: CGFloat, clip: NSClipView) -> CGFloat { documentView?.isFlipped == false ? y + topInset - clip.bounds.height : y - topInset }
    /// Pone el punto de página en `topInset` bajo el borde superior (idempotente).
    private func align(page: PDFPage, point: CGPoint) {
        guard topInset != 0, let sv = insetScroll ?? { applyTopInset(); return insetScroll }(), let dv = sv.documentView else { return }
        guard point.x.isFinite, point.y.isFinite, abs(point.y) < 1e6 else { return }
        layoutSubtreeIfNeeded()
        let docPt = dv.convert(convert(point, from: page), from: self)
        let clip = sv.contentView
        let y = clipOriginY(forDocY: docPt.y, clip: clip)
        if ProcessInfo.processInfo.environment["READER_DEBUG"] == "1" { FileHandle.standardError.write(Data("align page=\(document?.index(for: page) ?? -1) docY=\(docPt.y) clipY=\(clip.bounds.origin.y) -> \(y) inset=\(topInset) flipped=\(dv.isFlipped)\n".utf8)) }
        guard abs(clip.bounds.origin.y - y) > 0.5 else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y)); sv.reflectScrolledClipView(clip)
    }
    /// Alinea ahora y de nuevo en el siguiente ciclo (PDFKit puede terminar de maquetar o aplicar el destino pendiente después).
    private func alignSoon(page: PDFPage, point: CGPoint) {
        align(page: page, point: point)
        alignWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.align(page: page, point: point) }
        alignWork = w
        DispatchQueue.main.async(execute: w)
    }
    override func go(to destination: PDFDestination) {
        super.go(to: destination)
        if let p = destination.page { alignSoon(page: p, point: destination.point) }
    }
    override func go(to page: PDFPage) {
        super.go(to: page)
        alignSoon(page: page, point: CGPoint(x: page.bounds(for: displayBox).minX, y: page.bounds(for: displayBox).maxY))
    }
    override func go(to rect: CGRect, on page: PDFPage) {
        super.go(to: rect, on: page)
        keepBelowToolbar(page: page, rect: rect)
        DispatchQueue.main.async { [weak self] in self?.keepBelowToolbar(page: page, rect: rect) }
    }
    override func go(to selection: PDFSelection) {
        super.go(to: selection)
        guard let p = selection.pages.first else { return }
        let r = selection.bounds(for: p)
        keepBelowToolbar(page: p, rect: r)
        DispatchQueue.main.async { [weak self] in self?.keepBelowToolbar(page: p, rect: r) }
    }
    /// Si el rectángulo quedó bajo la barra, baja el contenido lo justo.
    private func keepBelowToolbar(page: PDFPage, rect: CGRect) {
        guard topInset != 0, let sv = insetScroll, let dv = sv.documentView, dv.isFlipped else { return }
        let clip = sv.contentView
        let top = dv.convert(convert(CGPoint(x: rect.midX, y: rect.maxY), from: page), from: self).y
        let want = top - topInset - 24
        if top < clip.bounds.origin.y + topInset { clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: want)); sv.reflectScrolledClipView(clip) }
    }
    override var currentDestination: PDFDestination? {
        guard topInset != 0, let sv = insetScroll, let dv = sv.documentView, dv.isFlipped, let d = super.currentDestination else { return super.currentDestination }
        // super devuelve el punto del borde superior del clip; el visible empieza topInset más abajo
        let clip = sv.contentView
        let pv = convert(NSPoint(x: clip.bounds.origin.x, y: clip.bounds.origin.y + topInset), from: dv)
        guard let page = page(for: pv, nearest: true) else { return d }
        let pt = convert(pv, to: page)
        guard pt.x.isFinite, pt.y.isFinite else { return d }
        return PDFDestination(page: page, at: CGPoint(x: d.point.x, y: pt.y))
    }
    var onBack: (() -> Void)?
    var onEscape: (() -> Void)?
    /// Texto de ayuda mientras se espera la letra de una marca; nil al terminar.
    var onPending: ((String?) -> Void)?
    // Anotaciones
    var armedTool: AnnotationKind?
    var onSelectionFinished: ((AnnotationKind) -> Void)?
    var onNoteAt: ((PDFPage, CGPoint) -> Void)?
    var onEditNoteAt: ((NSPoint) -> Bool)?
    var contextMenuProvider: ((NSPoint) -> NSMenu?)?
    var onForward: (() -> Void)?
    var onWillFollowLink: (() -> Void)?
    /// `m` + letra guarda; `'` + letra salta.
    var onSetMark: ((String) -> Void)?
    var onGotoMark: ((String) -> Void)?
    var onMouseMoved: ((NSPoint) -> Void)?
    var onMouseExited: (() -> Void)?
    var onClickRef: ((NSPoint) -> Bool)?
    // Guía de lectura y recortes flotantes
    let overlay = OverlayView()
    var onToggleGuide: (() -> Void)?
    var onFitColumn: (() -> Void)?
    var onToggleReflow: (() -> Void)?
    var onSnapshot: ((NSRect) -> Void)?
    /// «Citar en notas» del menú contextual (solo con texto seleccionado).
    var onQuoteSelection: (() -> Void)?
    // OCR bajo demanda en páginas escaneadas: arrastrar dibuja un rectángulo; su menú contextual copia, cita o resalta.
    /// ¿La página no tiene capa de texto y el OCR está activado? (lo decide el panel; con la preferencia apagada, siempre false)
    var isOCRPage: ((PDFPage) -> Bool)?
    var onOCRAction: ((OCRSelectionAction, PDFPage, CGRect) -> Void)?
    private(set) var ocrSelection: (page: PDFPage, rect: CGRect)?
    private var ocrSelectionAnnotation: PDFAnnotation?
    var snapshotArmed = false { didSet { if snapshotArmed { NSCursor.crosshair.push() } else if oldValue { NSCursor.pop() } } }
    private enum Pending { case set, goto }
    private var pending: Pending?

    /// Foco por panel: la ventana se entera de qué visor recibe el teclado.
    var onBecameFirstResponder: (() -> Void)?
    /// Tab sin modificadores: cambia de panel; devuelve false si no hay otro (entonces sigue el comportamiento normal).
    var onTab: (() -> Bool)?

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onBecameFirstResponder?() }
        return ok
    }

    override func keyDown(with event: NSEvent) {
        if let mode = pending {
            pending = nil
            onPending?(nil)
            if let ch = event.characters, ReaderMarkKey.isValid(ch) {
                if mode == .set { onSetMark?(ch) } else { onGotoMark?(ch) }
            } else { NSSound.beep() }
            return
        }
        let noMods = event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        if noMods, let ch = event.characters {
            if ch == "g" { onToggleGuide?(); return }
            if ch == "c" { onFitColumn?(); return }
            if ch == "r" { onToggleReflow?(); return }
            if ch == "m" { pending = .set; onPending?(L("hud.markPrompt")); return }
            if ch == "'" { pending = .goto; onPending?(L("hud.gotoMarkPrompt")); return }
        }
        if event.keyCode == 48, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty, onTab?() == true { return }   // Tab
        if event.keyCode == 53 { snapshotArmed = false; if ocrSelection != nil { clearOCRSelection(); return }; onEscape?(); return }          // Esc
        // keyCode 51 = Backspace (delete), 117 = Supr
        if event.keyCode == 51 {
            if event.modifierFlags.contains(.shift) { onForward?() } else { onBack?() }
            return
        }
        super.keyDown(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if overlay.superview == nil {
            overlay.frame = bounds; overlay.autoresizingMask = [.width, .height]
            addSubview(overlay)
        }
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let p = convert(event.locationInWindow, from: nil)
        if overlay.guideOn { overlay.guideY = p.y; overlay.guideHeight = 22 * scaleFactor + 10 }
        onMouseMoved?(p)
    }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); onMouseExited?() }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = contextMenuProvider?(convert(event.locationInWindow, from: nil)) ?? super.menu(for: event)
        if let sel = ocrSelection, onOCRAction != nil {
            let menu = m ?? NSMenu()
            let items: [(String, OCRSelectionAction)] = [(L("ctx.copyText"), .copy), (L("ctx.quote"), .quote), (L("cmd.highlight"), .highlight)]
            for (i, it) in items.enumerated() {
                menu.insertItem(ActionItem(it.0) { [weak self] in self?.onOCRAction?(it.1, sel.page, sel.rect) }, at: i)
            }
            if menu.items.count > items.count { menu.insertItem(.separator(), at: items.count) }
            return menu
        }
        guard onQuoteSelection != nil, currentSelection?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else { return m }
        let menu = m ?? NSMenu()
        let item = NSMenuItem(title: L("ctx.quote"), action: #selector(quoteSelectionAction), keyEquivalent: "")
        item.target = self
        menu.insertItem(item, at: 0)
        if menu.items.count > 1 { menu.insertItem(.separator(), at: 1) }
        return menu
    }
    // MARK: Selección por OCR
    /// Quita el rectángulo de selección (y su anotación temporal).
    func clearOCRSelection() {
        if let a = ocrSelectionAnnotation, let p = ocrSelection?.page { p.removeAnnotation(a); annotationsChanged(on: p) }
        ocrSelectionAnnotation = nil; ocrSelection = nil
    }

    private func setOCRSelection(page: PDFPage, rect: CGRect) {
        ocrSelection = (page, rect)
        if let a = ocrSelectionAnnotation { a.bounds = rect }
        else {
            let a = PDFAnnotation(bounds: rect, forType: .square, withProperties: nil)
            a.userName = Self.ocrMarker
            a.color = NSColor.controlAccentColor.withAlphaComponent(0.7)
            a.interiorColor = NSColor.controlAccentColor.withAlphaComponent(0.12)
            let b = PDFBorder(); b.lineWidth = 0.75; a.border = b
            page.addAnnotation(a)
            ocrSelectionAnnotation = a
        }
        annotationsChanged(on: page)
    }

    /// Las anotaciones temporales del OCR (selección y coincidencias) llevan este prefijo en `userName`.
    static let ocrMarker = "reader-ocr-selection"
    static func isOCRMarker(_ a: PDFAnnotation) -> Bool { (a.userName ?? "").hasPrefix("reader-ocr") }

    /// Arrastre sobre una página escaneada: rectángulo de selección. Un clic sin arrastre solo limpia y sigue como clic simple.
    private func trackOCRSelection(from p: NSPoint, page: PDFPage, event: NSEvent) {
        clearOCRSelection()
        let cb = page.bounds(for: .cropBox)
        let a = convert(p, to: page)
        var moved = false
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let q = convert(e.locationInWindow, from: nil)
            if hypot(q.x - p.x, q.y - p.y) > 4 { moved = true }
            if moved {
                let b = convert(q, to: page)
                let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(cb)
                if !r.isNull { setOCRSelection(page: page, rect: r) }
            }
            if e.type == .leftMouseUp { break }
        }
    }

    @objc private func quoteSelectionAction() { onQuoteSelection?() }

    override func mouseDown(with event: NSEvent) {
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }               // el clic activa este panel
        let p = convert(event.locationInWindow, from: nil)
        if snapshotArmed {
            snapshotArmed = false
            while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                let q = convert(e.locationInWindow, from: nil)
                overlay.marquee = NSRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
                if e.type == .leftMouseUp { break }
            }
            let r = overlay.marquee; overlay.marquee = nil
            if let r, r.width > 8, r.height > 8 { onSnapshot?(r) }
            return
        }
        if event.clickCount == 1, onEditNoteAt?(p) == true { return }                       // clic sobre una nota: editarla
        if armedTool == .note, event.clickCount == 1, let page = page(for: p, nearest: true) {
            onNoteAt?(page, convert(p, to: page)); return
        }
        if event.clickCount == 1, onClickRef?(p) == true { return }
        var onAnnotation = false
        if let page = page(for: p, nearest: false),
           let ann = page.annotation(at: convert(p, to: page)), !Self.isOCRMarker(ann) {
            onAnnotation = true
            if ann.type == "Link" { onWillFollowLink?() }
        }
        if ocrSelection != nil { clearOCRSelection() }
        if armedTool == nil, !onAnnotation, let page = page(for: p, nearest: false), isOCRPage?(page) == true {
            trackOCRSelection(from: p, page: page, event: event); return
        }
        super.mouseDown(with: event)
        // PDFView sigue el arrastre dentro de super: al volver, la selección ya está hecha.
        if let t = armedTool, t != .note { onSelectionFinished?(t); return }
    }
}

/// Acciones del menú de una selección por OCR.
enum OCRSelectionAction { case copy, quote, highlight }

enum ReaderMarkKey {
    static func isValid(_ s: String) -> Bool {
        s.count == 1 && s.unicodeScalars.allSatisfy { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
    }
}
