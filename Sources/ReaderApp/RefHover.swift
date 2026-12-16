import AppKit
import PDFKit
import ReaderPDF

/// Hover sobre referencias: popover con el recorte del destino, sin mover el scroll. Clic = salto.
final class RefHover {
    private weak var pdfView: PDFView?
    private let resolver: DestinationResolver
    private let popover = NSPopover()
    private let images = NSCache<NSString, NSImage>()
    private var shownKey: String?
    /// Cita cuya búsqueda (en segundo plano) está en curso; si el puntero se va, el resultado se descarta.
    private var pendingKey: String?
    private var work: DispatchWorkItem?
    var onJump: ((Destination) -> Void)?
    /// La referencia está reconocida pero no tiene destino en la capa de texto.
    var onUnresolved: ((Reference) -> Void)?
    /// Botón de pin del popover: destino del candidato mostrado y su rótulo («Ec. (2.5)»; nil en enlaces del PDF).
    var onPin: ((Destination, String?) -> Void)?
    /// Botón «Mostrar en el otro panel»: el otro panel va al candidato mostrado; el panel actual no se mueve.
    var onShowInOtherPane: ((Destination) -> Void)?
    private var lastUnresolved: String?
    // Candidatos de la referencia mostrada y el paso actual (flechas ‹ › y teclas ← →).
    private var cands: [DestinationResolver.Candidate] = []
    private var cur = 0
    private var curHit: Hit?
    private var scrollObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    private var hideWork: DispatchWorkItem?
    private var overPopover = false
    var tone: PageTone = .normal

    init(pdfView: PDFView, resolver: DestinationResolver) {
        self.pdfView = pdfView
        self.resolver = resolver
        images.countLimit = 12; images.totalCostLimit = 16 * 1024 * 1024       // un recorte vectorial de una página con imagen de fondo puede pesar ~0,5 MB
        popover.behavior = .applicationDefined
        popover.animates = false
        if let clip = pdfView.documentView?.enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip,
                                                   queue: .main) { [weak self] _ in self?.forceHide() }
        }
    }

    deinit {
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        forceHide()
    }

    /// Tras recortar márgenes las cajas de página cambian: se recalculan los rectángulos de referencias.
    func cropChanged() { images.removeAllObjects() }

    private var handShown = false
    /// Ocultado pedido desde fuera (salida del ratón del visor): no cierra si el puntero está sobre el popover.
    func hide() {
        if popover.isShown, let w = popover.contentViewController?.view.window, w.frame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) { return }
        forceHide()
    }
    private func forceHide() {
        work?.cancel(); hideWork?.cancel(); hideWork = nil
        popover.close(); shownKey = nil; pendingKey = nil; overPopover = false; cands = []; curHit = nil
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        if handShown { NSCursor.pop(); handShown = false }
    }

    /// Ocultado con una pequeña demora: da tiempo a pasar el ratón al popover (flechas, clic) sin que se cierre.
    func scheduleHide() {
        work?.cancel()
        guard popover.isShown, hideWork == nil else { if !popover.isShown { forceHide() }; return }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hideWork = nil
            if !self.overPopover { self.forceHide() }
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    /// Rectángulos (en coordenadas de página) de cada referencia, calculados una vez por página.
    /// No se usa characterIndex(at:): en algunos PDF no coincide con page.string y la referencia no se detectaba.
    private var rects: [Int: [(ref: Reference, rects: [NSRect])]] = [:]

    private func refRects(page: PDFPage, index pi: Int) -> [(ref: Reference, rects: [NSRect])] {
        if let r = rects[pi] { return r }
        let refs = RefParser.find(in: page.string ?? "")
        let out: [(ref: Reference, rects: [NSRect])] = refs.compactMap { ref in
            guard let sel = page.selection(for: ref.range) else { return nil }
            let r = sel.selectionsByLine().map { $0.bounds(for: page) }.filter { !$0.isEmpty }
            return r.isEmpty ? nil : (ref, r)
        }
        rects[pi] = out
        return out
    }

    /// Lo que hay bajo el cursor: un enlace interno del PDF (destino exacto) o una referencia escrita en el texto.
    private struct Hit {
        let key: String, viewRect: NSRect, page: Int
        let ref: Reference?          // nil = enlace del PDF
        let link: Destination?
    }

    private func hit(at p: NSPoint) -> Hit? {
        guard let v = pdfView, let doc = v.document, let page = v.page(for: p, nearest: false) else { return nil }
        let pp = v.convert(p, to: page)
        // 1) Enlace interno del propio PDF: es el destino que puso el autor, más fiable que buscar texto.
        if let ann = page.annotation(at: pp), ann.type == "Link",
           let d = ann.destination ?? (ann.action as? PDFActionGoTo)?.destination, let target = d.page {
            let vr = v.convert(ann.bounds, from: page)
            let ti = doc.index(for: target)
            // Un destino "sin coordenada" trae un valor enorme (no cabe en Int): se trata como 0.
            let dy = d.point.y.isFinite && abs(d.point.y) < 1e6 ? Int(d.point.y) : 0
            return Hit(key: "link:\(ti):\(dy)@\(Int(vr.minX)),\(Int(vr.minY))", viewRect: vr, page: doc.index(for: page), ref: nil,
                       link: Destination(page: ti, rect: RegionRenderer.linkRegion(d.point, page: target)))
        }
        // 2) Referencia en la capa de texto.
        for (ref, rs) in refRects(page: page, index: doc.index(for: page)) {
            guard let r = rs.first(where: { $0.insetBy(dx: -2, dy: -2).contains(pp) }) else { continue }
            let vr = v.convert(r, from: page)
            return Hit(key: ref.key + "@\(Int(vr.minX)),\(Int(vr.minY))", viewRect: vr, page: doc.index(for: page), ref: ref, link: nil)
        }
        return nil
    }


    func mouseMoved(to p: NSPoint) {
        work?.cancel()
        guard let h = hit(at: p) else { pendingKey = nil; scheduleHide(); return }
        if pendingKey != h.key { pendingKey = nil }
        hideWork?.cancel(); hideWork = nil
        if shownKey == h.key { return }
        let w = DispatchWorkItem { [weak self] in self?.show(h) }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
    }

    private func show(_ h: Hit) {
        if let r = h.ref, r.kind == .citation || (r.kind == .equation && !(resolver.equationIndex?.isReady ?? true)) {
            guard pendingKey != h.key else { return }
            pendingKey = h.key
            resolver.detailedAsync(r, from: h.page) { [weak self] cs in
                guard let self, self.pendingKey == h.key else { return }
                self.pendingKey = nil
                self.present(h, cs)
            }
            return
        }
        let cs: [DestinationResolver.Candidate]
        if let l = h.link { cs = [.init(destination: l, strict: true)] }
        else if let r = h.ref { cs = resolver.detailed(r, from: h.page) }
        else { cs = [] }
        present(h, cs)
    }

    private func present(_ h: Hit, _ cs: [DestinationResolver.Candidate]) {
        guard let v = pdfView else { return }
        guard !cs.isEmpty else {
            forceHide()
            if let r = h.ref, lastUnresolved != h.key { lastUnresolved = h.key; onUnresolved?(r) }
            return
        }
        cands = cs; cur = 0; curHit = h
        guard render(v) else { forceHide(); return }
        shownKey = h.key
        if !handShown { NSCursor.pointingHand.push(); handShown = true }
        popover.show(relativeTo: h.viewRect, of: v, preferredEdge: .maxY)
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self, self.popover.isShown, self.cands.count > 1,
                      e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return e }
                switch e.keyCode { case 123: self.step(-1); return nil; case 124: self.step(1); return nil; default: return e }
            }
        }
    }

    private func step(_ d: Int) {
        guard let v = pdfView, cands.count > 1 else { return }
        cur = (cur + d + cands.count) % cands.count
        _ = render(v)
    }
    @objc private func prevTapped() { step(-1) }
    @objc private func nextTapped() { step(1) }
    @objc private func pinTapped(_ b: NSButton) {
        guard cur < cands.count else { return }
        onPin?(cands[cur].destination, curHit?.ref.map(Self.title))
        b.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: L("tip.pinned")); b.toolTip = L("tip.pinned")
    }
    @objc private func otherPaneTapped() {
        guard cur < cands.count else { return }
        let d = cands[cur].destination
        forceHide(); onShowInOtherPane?(d)
    }
    @objc private func jumpTapped() {
        guard cur < cands.count else { return }
        let d = cands[cur].destination
        forceHide(); onJump?(d)
    }

    /// Dibuja el candidato actual en el popover (recorte, rótulo y, si hay varios, las flechas).
    private func render(_ v: PDFView) -> Bool {
        let c = cands[cur], dest = c.destination
        guard let page = v.document?.page(at: dest.page) else { return false }
        // Recorte vectorial (PDF de una página): nítido a cualquier tamaño. Las páginas oscuras se aplican como
        // filtro de la capa, igual que en el documento, así que la caché no depende del tema.
        let key = "\(dest.page):\(Int(dest.rect.minX)),\(Int(dest.rect.minY)),\(Int(dest.rect.width)),\(Int(dest.rect.height))" as NSString
        let image: NSImage
        if let c = images.object(forKey: key) { image = c }
        else if let img = RegionRenderer.crop(page: page, rect: dest.rect) { image = img; images.setObject(img, forKey: key, cost: img.cacheCost) }
        else { return false }

        // El recorte mide lo que la región en puntos de página: se muestra al zoom actual del documento (como
        // mínimo 1,25×) y nunca más ancho que 600 pt. Al ser vectorial, ampliar no lo emborrona.
        let maxW: CGFloat = 600, multi = cands.count > 1
        let scale = min(max(1.25, v.scaleFactor), maxW / image.size.width)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let pad: CGFloat = 10, capH: CGFloat = 20, btnH: CGFloat = 22, btnGap: CGFloat = 6
        let contentW = max(size.width, 290)
        let iv = NSImageView(frame: NSRect(x: pad + (contentW - size.width) / 2, y: pad + btnH + btnGap, width: size.width, height: size.height))
        iv.image = image; iv.imageScaling = .scaleProportionallyUpOrDown
        iv.wantsLayer = true
        iv.layer?.cornerRadius = 8; iv.layer?.masksToBounds = true
        iv.layer?.borderWidth = 0.5; iv.layer?.borderColor = NSColor.separatorColor.cgColor
        iv.layer?.filters = PageToneFilters.layerFilters(tone)
        iv.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(jumpTapped)))
        let name = curHit?.ref.map(Self.title) ?? L("ref.link")
        var text = multi ? L("ref.captionMulti", name, cur + 1, cands.count, dest.page + 1) : L("ref.captionPage", name, dest.page + 1)
        if !c.strict { text = L("ref.mention", text) }
        let caption = NSTextField(labelWithString: text)
        caption.font = .systemFont(ofSize: 11, weight: .medium); caption.textColor = .secondaryLabelColor
        caption.lineBreakMode = .byTruncatingTail
        let box = PopoverBox(frame: NSRect(x: 0, y: 0, width: contentW + 2 * pad, height: size.height + capH + btnH + btnGap + 3 * pad))
        box.onEnter = { [weak self] in self?.overPopover = true; self?.hideWork?.cancel(); self?.hideWork = nil }
        box.onExit = { [weak self] in self?.overPopover = false; self?.scheduleHide() }
        var capX = pad, capW = contentW
        if multi {
            func arrow(_ name: String, _ tip: String, _ sel: Selector, _ x: CGFloat) -> NSButton {
                let b = NSButton(frame: NSRect(x: x, y: pad * 2 + btnH + btnGap + size.height - 1, width: 22, height: capH))
                b.image = NSImage(systemSymbolName: name, accessibilityDescription: tip)
                b.bezelStyle = .inline; b.isBordered = false; b.contentTintColor = .labelColor
                b.toolTip = tip; b.target = self; b.action = sel
                return b
            }
            box.addSubview(arrow("chevron.left", L("tip.prevRef"), #selector(prevTapped), pad))
            box.addSubview(arrow("chevron.right", L("tip.nextRef"), #selector(nextTapped), pad + 24))
            capX = pad + 52; capW = contentW - 52
        }
        capW -= 24
        let pin = NSButton(frame: NSRect(x: pad + contentW - 22, y: pad * 2 + btnH + btnGap + size.height - 1, width: 22, height: capH))
        pin.image = NSImage(systemSymbolName: "pin", accessibilityDescription: L("cmd.pin"))
        pin.bezelStyle = .inline; pin.isBordered = false; pin.contentTintColor = .secondaryLabelColor
        pin.toolTip = L("tip.pinRight"); pin.target = self; pin.action = #selector(pinTapped(_:))
        caption.frame = NSRect(x: capX, y: pad * 2 + btnH + btnGap + size.height, width: capW, height: capH - 4)
        func action(_ title: String, _ sel: Selector, _ x: CGFloat, _ w: CGFloat) -> NSButton {
            let b = NSButton(title: title, target: self, action: sel)
            b.bezelStyle = .rounded; b.controlSize = .small; b.font = .systemFont(ofSize: 11)
            b.frame = NSRect(x: x, y: pad, width: w, height: btnH)
            return b
        }
        let bw = (contentW - 8) / 2
        box.addSubview(action(L("ref.goToPage"), #selector(jumpTapped), pad, bw))
        box.addSubview(action(L("ref.showOther"), #selector(otherPaneTapped), pad + bw + 8, bw))
        box.addSubview(iv); box.addSubview(caption); box.addSubview(pin)
        let vc = NSViewController(); vc.view = box
        popover.contentViewController = vc
        popover.contentSize = box.frame.size
        return true
    }

    static func title(_ r: Reference) -> String {
        switch r.kind {
        case .equation: return L("ref.eq", r.number)
        case .figure: return L("ref.fig", r.number)
        case .section: return L("ref.sec", r.number)
        case .chapter: return L("ref.chap", r.number)
        case .citation:
            if let k = CitationParser.parseKey(r.number) { return "\(k.surname) \(k.year)\(k.suffix)" }
            return "[\(r.number)]"
        }
    }

    /// true si el clic cayó en una referencia resoluble (y ya se saltó).
    func click(at p: NSPoint) -> Bool {
        guard let h = hit(at: p) else { return false }
        guard let r = h.ref else { forceHide(); return false }          // enlace del PDF: lo sigue PDFKit (y registra historial)
        // Si el popover de esta misma referencia está abierto, se salta al candidato que muestra.
        let dest: Destination
        if popover.isShown, shownKey == h.key, cur < cands.count { dest = cands[cur].destination }
        else if r.kind == .citation {
            // La búsqueda de citas va en segundo plano: se salta cuando llega (el clic se da por atendido).
            resolver.detailedAsync(r, from: h.page) { [weak self] cs in if let d = cs.first?.destination { self?.forceHide(); self?.onJump?(d) } }
            return true
        }
        else if let d = resolver.resolve(r) { dest = d }
        else { return false }
        forceHide(); onJump?(dest)
        return true
    }
}

/// Contenido del popover: avisa cuando el ratón entra o sale, para no cerrarlo mientras se usan las flechas.
private final class PopoverBox: NSView {
    var onEnter: (() -> Void)?, onExit: (() -> Void)?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
}
