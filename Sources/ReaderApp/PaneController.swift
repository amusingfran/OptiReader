import AppKit
import PDFKit
import ReaderPDF

/// Borde del panel activo: se dibuja en una capa que no intercepta el ratón.
final class PaneBorderView: NSView {
    var visible = false { didSet { if oldValue != visible { needsDisplay = true } } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard visible else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.6).setStroke()
        let p = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1)); p.lineWidth = 2; p.stroke()
    }
}

/// Contenedor de un panel: el visor y, encima, el borde de panel activo.
final class PaneContainerView: NSView {
    let border = PaneBorderView()
    init(content: NSView) {
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        content.frame = bounds; content.autoresizingMask = [.width, .height]
        border.frame = bounds; border.autoresizingMask = [.width, .height]
        addSubview(content); addSubview(border)
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Todo lo que es propio de un panel: visor, historial de saltos, zoom, búsqueda, guía de lectura, hover de referencias.
/// El documento (marcas, anotaciones, recorte, sesión) vive en el `DocumentContext`, compartido entre paneles.
final class PaneController: NSObject, PDFDocumentDelegate {
    let context: DocumentContext
    let view = ReaderPDFView()
    let container: PaneContainerView
    private(set) var refHover: RefHover!
    private(set) var hud: HUD!
    weak var window: NSWindow?
    /// Margen superior del contenido (barra de herramientas y de pestañas flotando sobre el visor).
    var topInset: CGFloat = 0 { didSet { view.topInset = topInset; reflow?.topInset = topInset } }
    private let prefs = PagePreferences()
    // Historial
    private var history = JumpHistory()
    private var detector = ScrollJumpDetector(threshold: 3)
    private var settleWork: DispatchWorkItem?
    private var skipNextSettle = false
    // Zoom
    private var zoom = ZoomModel()
    // Búsqueda
    private var results: [PDFSelection] = []
    private var searchDebounce: DispatchWorkItem?
    private var queuedQuery: String?
    private var searching = false
    private var searchOrigin: Location?
    private var sessionRecorded = false
    private var lastQuery = ""
    private var cursor = SearchCursor(count: 0)
    // OCR bajo demanda (solo con la preferencia activada y en libros escaneados)
    private var scannedMemo: [Int: Bool] = [:]
    private var ocrToken: Cancellable?
    private var ocrSearchToken: Cancellable?
    private var ocrHits: [(page: Int, rect: CGRect)] = []
    private var ocrHitAnnotations: [(page: PDFPage, ann: PDFAnnotation)] = []
    private var ocrWalking = false
    private let ocrProgress = OCRProgressView()
    private var ocrPhase = OCRPhase.idle
    private var ocrPhaseToken: Cancellable?
    private var ocrWalkProgress = (done: 0, total: 0)
    /// Lo que muestra el campo de búsqueda cuando este panel está activo.
    private(set) var fieldText = ""
    // Recortes flotantes y sesión
    var snapshots: [SnapshotPanel] = []
    private var sessionWork: DispatchWorkItem?
    /// Con dos paneles del mismo documento solo el activo guarda la sesión mientras se lee.
    var isActive = true
    // Recorte de márgenes
    private var forcedCropLocation: Location?
    private var cropKeep: Location?
    // Ajustar a columna y modo lector
    private var columnCache: [Int: [CGRect]] = [:]
    private var fittedColumn: (page: Int, index: Int, scale: CGFloat)?
    private struct ReaderModeState { var autoScales: Bool; var scale: CGFloat; var cropWasOn: Bool; var toneBefore: PageTone? }
    private var readerMode: ReaderModeState?
    var readerModeOn: Bool { readerMode != nil }
    // Texto reajustable (nivel 2 del modo lector): la vista de texto tapa el visor mientras está activa
    private(set) var reflow: ReflowViewController?
    var isReflowOn: Bool { reflow != nil }
    private var pdfHUD: HUD!
    private var reflowHUD: HUD?
    // Avisos a la ventana
    var onBecameActive: ((PaneController) -> Void)?
    var onStatusChanged: ((PaneController) -> Void)?
    var onSearchCleared: ((PaneController) -> Void)?
    /// Clic en el número de página de la píldora.
    var onGoToPage: ((PaneController) -> Void)?
    /// Abre el panel derecho en «Notas» (tras citar una selección).
    var onShowNotes: (() -> Void)?
    /// «Mostrar en el otro panel» del popover de referencias.
    var onShowInOtherPane: ((PaneController, Destination) -> Void)?
    let pill = ZoomPill()

    private static let matchColor = NSColor.systemYellow.withAlphaComponent(0.5)
    private static let currentColor = NSColor.systemOrange.withAlphaComponent(0.8)

    init(context: DocumentContext) {
        self.context = context
        container = PaneContainerView(content: view)
        super.init()
        // PDFKit renderiza solo las páginas visibles: carga perezosa nativa.
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.displaysPageBreaks = true
        view.document = context.document
        view.armedTool = context.annotations?.armed

        let hover = RefHover(pdfView: view, resolver: context.resolver)
        hover.onJump = { [weak self] d in
            guard let self else { return }
            self.jump { self.go(to: Location(page: d.page, x: Double(d.rect.minX), y: Double(d.rect.maxY))) }
        }
        hover.onUnresolved = { [weak self] r in
            self?.hud.show(L("hud.unresolved", RefHover.title(r)), duration: 2.5)
        }
        hover.onShowInOtherPane = { [weak self] d in if let self { self.onShowInOtherPane?(self, d) } }
        hover.onPin = { [weak self] d, caption in self?.pinRegion(page: d.page, rect: d.rect, caption: caption) }
        refHover = hover
        hud = HUD(host: view)
        pdfHUD = hud
        view.onMouseMoved = { [weak hover] p in hover?.mouseMoved(to: p) }
        view.onMouseExited = { [weak hover] in hover?.hide() }
        view.onClickRef = { [weak hover] p in hover?.click(at: p) ?? false }
        view.onPending = { [weak self] text in if let t = text { self?.hud.show(t, duration: 6) } else { self?.hud.hide() } }
        view.onSetMark = { [weak self] k in self?.setMark(k) }
        view.onGotoMark = { [weak self] k in self?.gotoMark(k) }
        view.onEscape = { [weak self] in self?.clearSearch() }
        view.onBack = { [weak self] in self?.goBack(nil) }
        view.onForward = { [weak self] in self?.goForward(nil) }
        view.onWillFollowLink = { [weak self] in self?.recordJumpFromCurrent() }
        view.onToggleGuide = { [weak self] in self?.toggleGuide() }
        view.onToggleReflow = { [weak self] in self?.toggleReflow() }
        view.onFitColumn = { [weak self] in self?.fitColumn() }
        view.onSnapshot = { [weak self] r in self?.makeSnapshot(viewRect: r) }
        view.onQuoteSelection = { [weak self] in self?.quoteSelection() }
        view.onBecameFirstResponder = { [weak self] in if let s = self { s.onBecameActive?(s) } }
        wireAnnotations()
        view.isOCRPage = { [weak self] page in
            // Empezar a arrastrar en una página escaneada arranca el ayudante ya: su preparación se solapa con el gesto
            guard let self, self.isOCRPage(page) else { return false }
            self.context.ocr.prewarm(); return true
        }
        ocrProgress.onCancel = { [weak self] in self?.cancelOCRSearch() }
        ocrPhaseToken = context.ocr.observePhase { [weak self] p in self?.ocrPhase = p; self?.updateOCRProgress() }
        view.onOCRAction = { [weak self] a, page, rect in self?.ocrAction(a, page: page, rect: rect) }
        NotificationCenter.default.addObserver(self, selector: #selector(ocrPreferenceChanged), name: .ocrPreferenceChanged, object: nil)
        setupPill()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: view)
        nc.addObserver(self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: view)
        nc.addObserver(self, selector: #selector(cropWillChange), name: .documentCropWillChange, object: context)
        nc.addObserver(self, selector: #selector(cropDidChange), name: .documentCropDidChange, object: context)
        if let a = context.annotations {
            nc.addObserver(self, selector: #selector(toolChanged), name: .annotationToolChanged, object: a)
        }
        applyPageTheme()
        detector.reset(to: currentLocation())
    }

    // MARK: Píldora de zoom y página (solo se actualiza con avisos de página o escala)
    private func setupPill() {
        pill.autoresizingMask = [.minXMargin, .maxYMargin]
        container.addSubview(pill)
        // Cada botón activa antes este panel: la píldora actúa sobre su propio panel.
        pill.onZoomOut = { [weak self] in self?.activateThen { $0.zoomOut() } }
        pill.onZoomIn = { [weak self] in self?.activateThen { $0.zoomIn() } }
        pill.onFit = { [weak self] in self?.activateThen { $0.zoomFit() } }
        pill.onPageTap = { [weak self] in self?.activateThen { $0.onGoToPage?($0) } }
        updatePill()
    }

    private func activateThen(_ f: (PaneController) -> Void) { onBecameActive?(self); f(self) }

    func updatePill() {
        guard reflow == nil else { pill.isHidden = true; return }
        pill.isHidden = false
        let doc = view.document
        let page = view.currentPage.flatMap { doc?.index(for: $0) }.map { $0 + 1 } ?? 0
        pill.update(zoomPercent: Int((view.scaleFactor * 100).rounded()), page: page, pageCount: doc?.pageCount ?? 0)
        pill.place(in: container)
    }

    @objc private func scaleChanged() { if !isSuspended { updatePill() } }

    // MARK: Pestaña de fondo
    /// Una pestaña que no se ve suelta el documento del visor (se queda en el `DocumentContext`) y guarda dónde estaba.
    private(set) var isSuspended = false
    private var suspendedState: (loc: Location?, autoScales: Bool, scale: CGFloat)?

    func suspend() {
        guard !isSuspended else { return }
        clearSearch()
        saveSessionNow()
        refHover?.hide()
        settleWork?.cancel(); sessionWork?.cancel(); trimWork?.cancel(); searchDebounce?.cancel()
        suspendedState = (currentLocation(), view.autoScales, view.scaleFactor)
        isSuspended = true
        scannedMemo.removeAll(); columnCache.removeAll()
        view.document = nil
    }

    private var restoreOnResume = false
    /// Pestaña abierta en segundo plano: sin documento en el visor hasta que se muestre, y entonces retoma la sesión guardada.
    func startSuspended() {
        guard !isSuspended else { return }
        restoreOnResume = true; suspendedState = nil; isSuspended = true
        view.document = nil
    }

    /// Vuelve a mostrar el documento donde estaba (en el siguiente ciclo, cuando el visor ya tiene su tamaño).
    func resume() {
        guard isSuspended else { return }
        view.document = context.document
        let st = suspendedState; suspendedState = nil
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isSuspended else { return }
            self.isSuspended = false
            if self.restoreOnResume { self.restoreOnResume = false; self.restoreSession() }
            else if let st {
                if st.autoScales { self.view.autoScales = true } else { self.view.autoScales = false; self.view.scaleFactor = st.scale }
                if let loc = st.loc { self.place(at: loc) }
            }
            self.applyPageTheme()
            self.updatePill()
            self.updateSubtitle()
        }
    }

    /// Cada evento de anotación apunta antes el controlador (uno por documento) a este visor.
    private func wireAnnotations() {
        guard let ann = context.annotations else { return }
        let v = view
        view.onSelectionFinished = { [weak ann, weak v] kind in if let ann, let v { ann.attach(to: v); ann.annotateSelection(kind) } }
        view.onNoteAt = { [weak ann, weak v] page, pt in if let ann, let v { ann.attach(to: v); ann.addNote(on: page, at: pt) } }
        view.onEditNoteAt = { [weak ann, weak v] p in
            guard let ann, let v else { return false }
            ann.attach(to: v)
            guard let r = ann.record(at: p), r.kind == .note else { return false }
            ann.editNote(id: r.id); return true
        }
        view.contextMenuProvider = { [weak ann, weak v] p in if let ann, let v { ann.attach(to: v); return ann.contextMenu(at: p) }; return nil }
    }

    /// Llamar cuando el documento ya tiene su controlador de anotaciones (el del primer panel se crea tras el panel).
    func annotationsReady() {
        wireAnnotations()
        if let a = context.annotations {
            NotificationCenter.default.addObserver(self, selector: #selector(toolChanged), name: .annotationToolChanged, object: a)
        }
    }

    @objc private func toolChanged() { view.armedTool = context.annotations?.armed }

    func teardown() {
        saveSessionNow()
        cancelSearchForTeardown()
        snapshots.forEach { $0.onClosed = nil; $0.close() }; snapshots.removeAll()
        settleWork?.cancel(); sessionWork?.cancel()
        reflow?.teardown(); reflow?.view.removeFromSuperview(); reflow = nil
        reflowHUD?.hide(); reflowHUD = nil; hud = pdfHUD
        refHover?.hide()
        NotificationCenter.default.removeObserver(self)
        view.onBecameFirstResponder = nil
        view.document = nil
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: Búsqueda (asíncrona, todas las coincidencias resaltadas; la actual en naranja)
    /// Al teclear se busca solo (con una pausa).
    func searchTyped(_ text: String) {
        fieldText = text
        searchDebounce?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.startSearch(text) }
        searchDebounce = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    /// Intro en el campo: busca si la consulta es nueva; si no, siguiente resultado.
    func searchCommitted(_ q: String) {
        fieldText = q
        searchDebounce?.cancel()
        if q != lastQuery { startSearch(q) } else { findNext(nil) }
    }

    /// Esc (desde el visor o el campo): quita resaltados y contador.
    func clearSearch(cancelFind: Bool = true, keepingText text: String = "") {
        searchDebounce?.cancel()
        queuedQuery = nil
        if cancelFind, view.document?.isFinding == true, view.document?.delegate === self { view.document?.cancelFindString() }
        cancelOCRSearch(); clearOCRHits()
        results = []; cursor = SearchCursor(count: 0); lastQuery = ""; searching = false
        searchOrigin = nil; sessionRecorded = false
        view.highlightedSelections = nil
        fieldText = text
        if text.isEmpty { onSearchCleared?(self) }
        updateSubtitle()
    }

    private func cancelSearchForTeardown() {
        searchDebounce?.cancel(); queuedQuery = nil
        cancelOCRSearch(); ocrToken?.cancel(); ocrToken = nil; clearOCRHits(); view.clearOCRSelection()
        if let d = view.document, d.delegate === self { if d.isFinding { d.cancelFindString() }; d.delegate = nil }
    }

    private func startSearch(_ q: String) {
        guard let doc = view.document else { return }
        guard q.count >= 2 else { clearSearch(keepingText: q); return }
        if searchOrigin == nil { searchOrigin = currentLocation() }      // origen de la "sesión" de búsqueda
        queuedQuery = q
        // PDFDocument.delegate es único: si otro panel está buscando en este mismo documento, se le cancela la búsqueda
        // y se le deja limpio (sin «Buscando…» colgado) antes de quedarnos con el delegado.
        if doc.isFinding, let other = doc.delegate as? PaneController, other !== self { other.clearSearch(cancelFind: false) }
        if doc.isFinding { doc.delegate = self; doc.cancelFindString() }  // el fin llega por documentDidEndDocumentFind
        if !doc.isFinding { runQueuedSearch() }
    }

    private func runQueuedSearch() {
        guard let q = queuedQuery, let doc = view.document else { return }
        queuedQuery = nil
        lastQuery = q; results = []; cursor = SearchCursor(count: 0); searching = true
        view.highlightedSelections = nil
        cancelOCRSearch(); clearOCRHits()
        doc.delegate = self
        doc.beginFindString(q, withOptions: [.caseInsensitive, .diacriticInsensitive])
        startOCRSearch(q, in: doc)
        updateSubtitle()
    }

    func didMatchString(_ instance: PDFSelection) {
        guard searching else { return }
        instance.color = Self.matchColor
        results.append(instance)
        if results.count % 25 == 0 { view.highlightedSelections = results; updateSubtitle() }
    }

    func documentDidEndDocumentFind(_ notification: Notification) {
        if queuedQuery != nil { runQueuedSearch(); return }              // llegó otra consulta mientras buscaba
        searching = false
        guard !results.isEmpty, let doc = view.document else { view.highlightedSelections = nil; updateSubtitle(); return }
        let pages = results.map { sel in sel.pages.first.map { doc.index(for: $0) } ?? 0 }
        let here = currentLocation()?.page ?? 0
        cursor = SearchCursor(count: results.count + ocrHits.count, startingAt: SearchCursor.firstIndex(onOrAfterPage: here, resultPages: pages) ?? 0)
        if let i = cursor.index { goToResult(i, recordSessionJump: true) }
    }

    private func goToResult(_ i: Int, recordSessionJump: Bool = false) {
        guard i >= 0, i < results.count + ocrHits.count else { return }
        for (n, r) in results.enumerated() { r.color = (n == i) ? Self.currentColor : Self.matchColor }
        recolorOCRHits(current: i - results.count)
        view.highlightedSelections = nil                                 // PDFView no repinta si el array es el mismo
        view.highlightedSelections = results
        view.documentView?.needsDisplay = true
        settleWork?.cancel()
        if recordSessionJump, !sessionRecorded, let o = searchOrigin { history.recordJump(from: o); sessionRecorded = true }
        if i < results.count { view.go(to: results[i]) }
        else if let h = ocrHits[safe: i - results.count], let pg = view.document?.page(at: h.page) { view.go(to: h.rect.insetBy(dx: -40, dy: -60), on: pg) }
        detector.reset(to: currentLocation())                           // moverse entre resultados no cuenta como scroll grande
        updateSubtitle()
    }

    func findNext(_ s: Any?) { if let i = cursor.next() { goToResult(i, recordSessionJump: true) } }
    func findPrevious(_ s: Any?) { if let i = cursor.previous() { goToResult(i, recordSessionJump: true) } }

    /// Estado de la búsqueda de este panel y, si no hay, la página actual.
    var statusText: String {
        if let r = reflow { return L("status.reflowPage", r.currentPage + 1) }
        let s = searchStatusText
        if !s.isEmpty { return s }
        if let d = view.document, let p = view.currentPage { return L("status.pageOf", d.index(for: p) + 1, d.pageCount) }
        return ""
    }
    /// Solo la búsqueda («3 de 27»); vacío si no hay ninguna.
    var searchStatusText: String {
        SearchStatus.text(query: lastQuery, searching: searching || ocrWalking, index: cursor.index, count: results.count + ocrHits.count)
    }
    func updateSubtitle() { onStatusChanged?(self) }

    // MARK: OCR bajo demanda (D6): una página cada vez, solo con la preferencia activada y en páginas sin texto
    private func isScanned(_ page: PDFPage) -> Bool {
        guard let d = view.document else { return false }
        let i = d.index(for: page)
        if let m = scannedMemo[i] { return m }
        let r = !RegionRenderer.hasTextLayer(page)
        if scannedMemo.count >= 1024 { scannedMemo.removeAll() }
        scannedMemo[i] = r
        return r
    }
    private func isOCRPage(_ page: PDFPage) -> Bool { PageOCR.enabled && isScanned(page) }

    /// ¿El libro parece escaneado? Se mira la página actual, la primera y la central (no se recorre el libro).
    private func looksScanned(_ doc: PDFDocument) -> Bool {
        let here = currentLocation()?.page ?? 0
        return Set([here, 0, doc.pageCount / 2]).contains { i in doc.page(at: i).map(isScanned) ?? false }
    }

    @objc private func ocrPreferenceChanged() {
        if !PageOCR.enabled {
            cancelOCRSearch(); ocrToken?.cancel(); ocrToken = nil; clearOCRHits(); view.clearOCRSelection()
            updateOCRProgress()
        }
        scannedMemo.removeAll()
        if reflow != nil { reflow?.refreshOCR() }
        updateSubtitle()
    }

    /// Muestra el indicador según la fase del ayudante y el recorrido de búsqueda; sin trabajo, lo oculta.
    private func updateOCRProgress() {
        guard PageOCR.enabled else { ocrProgress.end(); return }
        if ocrPhase == .warming { ocrProgress.set(.warming, in: container) }
        else if ocrWalking { ocrProgress.set(.search(done: ocrWalkProgress.done, total: ocrWalkProgress.total), in: container) }
        else if case .recognizing(let p) = ocrPhase { ocrProgress.set(.page(p), in: container) }
        else { ocrProgress.end() }
    }

    /// Menú de la selección por OCR: reconoce la página (o la lee de la caché) y actúa sobre las líneas del rectángulo.
    private func ocrAction(_ a: OCRSelectionAction, page: PDFPage, rect: CGRect) {
        guard PageOCR.enabled, let doc = view.document else { return }
        let i = doc.index(for: page)
        ocrToken?.cancel()
        ocrToken = context.ocr.textResult(for: i) { [weak self] result in
            guard let self else { return }
            guard let lines = result else { self.hud.show(L("hud.ocrFailed"), duration: 3); return }
            let hit = OCRText.lines(intersecting: rect, in: lines)
            let text = ReflowBuilder.joinLines(hit.map(\.text))
            guard !text.isEmpty, let box = OCRText.union(hit) else { self.hud.show(L("hud.ocrNoText"), duration: 2.5); return }
            switch a {
            case .copy:
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                self.hud.show(L("hud.textCopied"))
            case .quote:
                let link = DeepLink.make(path: self.context.url.path, page: i, x: Double(box.minX), y: Double(box.maxY))?.absoluteString ?? ""
                self.context.appendToNotes(NotesSyntax.quote(text: text, page: i, link: link))
                self.onShowNotes?()
                self.hud.show(L("hud.quoted", i + 1))
            case .highlight:
                if let ann = self.context.annotations {
                    ann.attach(to: self.view)
                    ann.highlightOCR(page: i, boxes: hit.map(\.rect), text: text)
                    self.hud.show(L("hud.highlighted", i + 1))
                }
            }
            self.view.clearOCRSelection()
        }
    }

    /// Búsqueda en un libro escaneado: además de la de PDFKit, recorre las páginas escaneadas desde la actual (con vuelta),
    /// reconociendo las que no están en la caché. Cancelable; los resultados salen a medida que se encuentran.
    private func startOCRSearch(_ q: String, in doc: PDFDocument) {
        guard PageOCR.enabled, looksScanned(doc) else { return }
        ocrWalking = true
        ocrWalkProgress = (0, doc.pageCount)
        let start = currentLocation()?.page ?? 0
        ocrSearchToken = context.ocr.search(query: q, from: start, count: doc.pageCount,
            progress: { [weak self] _, done, total in self?.ocrWalkProgress = (done, total); self?.updateOCRProgress() },
            hits: { [weak self] page, rects in self?.addOCRHits(page: page, rects: rects) },
            done: { [weak self] in
                guard let self else { return }
                self.ocrWalking = false; self.ocrSearchToken = nil; self.updateOCRProgress(); self.updateSubtitle()
            })
    }

    private func addOCRHits(page: Int, rects: [CGRect]) {
        guard let doc = view.document, let pg = doc.page(at: page) else { return }
        let wasEmpty = results.isEmpty && ocrHits.isEmpty
        for r in rects {
            ocrHits.append((page, r))
            let a = PDFAnnotation(bounds: r, forType: .square, withProperties: nil)
            a.userName = "reader-ocr-hit"
            a.color = .clear
            let b = PDFBorder(); b.lineWidth = 0; a.border = b
            a.interiorColor = Self.matchColor
            pg.addAnnotation(a)
            ocrHitAnnotations.append((pg, a))
        }
        view.annotationsChanged(on: pg)
        let idx = cursor.index
        cursor = SearchCursor(count: results.count + ocrHits.count, startingAt: idx ?? 0)
        if wasEmpty { goToResult(results.count, recordSessionJump: true) } else { updateSubtitle() }
    }

    private func recolorOCRHits(current: Int) {
        for (n, h) in ocrHitAnnotations.enumerated() { h.ann.interiorColor = (n == current) ? Self.currentColor : Self.matchColor }
        var seen = Set<ObjectIdentifier>()
        for h in ocrHitAnnotations where seen.insert(ObjectIdentifier(h.page)).inserted { view.annotationsChanged(on: h.page) }
    }

    private func cancelOCRSearch() {
        ocrSearchToken?.cancel(); ocrSearchToken = nil
        if ocrWalking { ocrWalking = false; updateOCRProgress(); updateSubtitle() }
    }

    private func clearOCRHits() {
        guard !ocrHitAnnotations.isEmpty || !ocrHits.isEmpty else { return }
        var pages: [PDFPage] = []
        for h in ocrHitAnnotations { h.page.removeAnnotation(h.ann); if !pages.contains(where: { $0 === h.page }) { pages.append(h.page) } }
        pages.forEach { view.annotationsChanged(on: $0) }
        ocrHitAnnotations = []; ocrHits = []
    }

    // MARK: Zoom
    private func applyZoom() { view.autoScales = false; view.scaleFactor = CGFloat(zoom.scale); scheduleSessionSave() }
    // Con el texto reajustable activo, ⌘+ / ⌘− / ⌘0 cambian el tamaño de letra en vez de la escala del PDF.
    func zoomIn() {
        if let r = reflow { r.setFontSize(r.fontSize + 1.5); return }
        zoom.set(Double(view.scaleFactor)); zoom.zoomIn(); applyZoom()
    }
    func zoomOut() {
        if let r = reflow { r.setFontSize(r.fontSize - 1.5); return }
        zoom.set(Double(view.scaleFactor)); zoom.zoomOut(); applyZoom()
    }
    func zoomActual() {
        if let r = reflow { r.setFontSize(17); return }
        zoom.set(1); applyZoom()
    }
    func zoomFit() { view.autoScales = true; scheduleSessionSave() }
    /// Copia el zoom de otro panel (al dividir la vista).
    func copyZoom(from other: PaneController) {
        guard !other.view.autoScales else { return }
        zoom.set(Double(other.view.scaleFactor)); applyZoom()
    }

    // MARK: Ajustar a columna
    /// Columnas de la página (rectángulos en espacio de página), calculadas bajo demanda y guardadas por índice.
    private func columns(ofPageAt i: Int, _ page: PDFPage) -> [CGRect] {
        if let c = columnCache[i] { return c }
        let c = ColumnScan.columns(of: page)
        if columnCache.count > 40 { columnCache.removeAll() }
        columnCache[i] = c
        return c
    }

    /// Ajusta el zoom para que la columna bajo el centro del visor (más 8 pt a cada lado) ocupe el ancho del panel y la deja
    /// pegada al borde izquierdo, conservando la posición vertical. En páginas de dos columnas, repetirlo alterna de columna.
    func fitColumn(hudPrefix: String? = nil) {
        guard let doc = view.document else { return }
        let centre = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        guard let page = view.page(for: centre, nearest: true) else { return }
        let pageIndex = doc.index(for: page)
        let cols = columns(ofPageAt: pageIndex, page)
        guard !cols.isEmpty else { NSSound.beep(); hud.show(L("hud.pageEmpty")); return }
        let cb = page.bounds(for: .cropBox), rot = PageGeometry.rotation(page)
        // Orden y posición en pantalla: espacio de dibujo (ya girado).
        let shown = cols.map { PageGeometry.toDisplay($0, cb: cb, rotation: rot) }
        let order = cols.indices.sorted { shown[$0].minX < shown[$1].minX }
        let ds = PageGeometry.displaySize(cb, rotation: rot)
        var pos: Int                                    // posición (0 = izquierda) dentro de `order`
        if let f = fittedColumn, f.page == pageIndex, !view.autoScales, abs(view.scaleFactor - f.scale) < 0.002, order.count > 1 {
            pos = (f.index + 1) % order.count
        } else {
            let px = view.convert(centre, to: page)
            let dx = PageGeometry.toDisplay(CGRect(origin: px, size: .zero), cb: cb, rotation: rot).minX
            let frac = Double(dx / max(ds.width, 1))
            let fr = order.map { Double(shown[$0].minX / ds.width)...Double(shown[$0].maxX / ds.width) }
            pos = ColumnLayout.index(of: frac, in: fr)
        }
        let col = cols[order[pos]], disp = shown[order[pos]]
        let before = currentLocation()
        let margin: CGFloat = 8
        let scale = ZoomModel.clamp(Double(view.bounds.width / (disp.width + 2 * margin)))
        zoom.set(scale); applyZoom()
        fittedColumn = (pageIndex, pos, CGFloat(zoom.scale))
        // Borde izquierdo (en pantalla) de la columna, menos el margen, como punto de la página; la y se conserva.
        var pt = CGPoint(x: before?.x ?? col.minX, y: before?.y ?? col.maxY)
        switch rot {
        case 90: pt.y = col.minY - margin
        case 180: pt.x = col.maxX + margin
        case 270: pt.y = col.maxY + margin
        default: pt.x = col.minX - margin
        }
        if let p = doc.page(at: before?.page ?? pageIndex) {
            skipNextSettle = true
            view.go(to: PDFDestination(page: p, at: pt))
        }
        detector.reset(to: currentLocation())
        let label = order.count > 1 ? L("hud.column", pos + 1, order.count) : L("hud.contentWidth")
        hud.show(hudPrefix.map { L("hud.prefixed", $0, label) } ?? label)
    }

    // MARK: Modo lector
    /// Activar: recorta márgenes (si no lo estaban), ajusta a columna y pone sepia si el tono era normal.
    /// Desactivar: devuelve el zoom, el recorte y el tono que cambió. No se guarda entre sesiones.
    func toggleReaderMode() {
        if let st = readerMode {
            readerMode = nil
            if st.autoScales { zoomFit() } else { zoom.set(Double(st.scale)); applyZoom() }
            fittedColumn = nil
            if !st.cropWasOn, context.cropOn { setAutoCrop(false) }
            if let t = st.toneBefore, prefs.tone == .sepia {
                prefs.tone = t
                NotificationCenter.default.post(name: .pageThemeChanged, object: nil)
            }
            hud.show(L("hud.readerOff"))
            return
        }
        readerMode = ReaderModeState(autoScales: view.autoScales, scale: view.scaleFactor, cropWasOn: context.cropOn,
                                     toneBefore: prefs.tone == .normal ? .normal : nil)
        if prefs.tone == .normal {
            prefs.tone = .sepia
            NotificationCenter.default.post(name: .pageThemeChanged, object: nil)
        }
        if context.cropOn { fitColumn(hudPrefix: L("cmd.readerMode")) }
        else {
            setAutoCrop(true) { [weak self] in
                // El recorte ya está aplicado: se ajusta cuando el visor haya vuelto a maquetar.
                // (un ciclo no basta: con autoescala el visor reajusta el zoom después y deshacía el ajuste)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { guard self?.readerMode != nil else { return }; self?.fitColumn(hudPrefix: L("cmd.readerMode")) }
            }
        }
    }

    // MARK: Texto reajustable
    /// Entra o sale del texto reajustable. Solo con PDF de capa de texto: sin OCR no hay nada que reajustar.
    func toggleReflow() {
        if let r = reflow {
            let p = r.currentPage
            r.onPageChanged = nil
            r.view.removeFromSuperview()
            r.teardown()
            reflow = nil
            reflowHUD?.hide(); reflowHUD = nil
            hud = pdfHUD
            view.isHidden = false
            if let doc = view.document, let page = doc.page(at: p) {
                let box = page.bounds(for: .cropBox)
                jump { go(to: Location(page: p, x: Double(box.minX), y: Double(box.maxY))) }
            }
            window?.makeFirstResponder(view)
            hud.show(L("hud.pageView"))
            updateSubtitle()
            updatePill()
            return
        }
        guard let doc = view.document else { return }
        let p = currentLocation()?.page ?? 0
        guard let page = doc.page(at: p), RegionRenderer.hasTextLayer(page) || PageOCR.enabled else {
            hud.show(L("hud.noTextLayer"), duration: 4)
            return
        }
        let r = ReflowViewController(document: doc)
        r.ocr = context.ocr
        r.tone = prefs.tone
        r.onPageChanged = { [weak self] _ in self?.updateSubtitle() }
        r.onToggleReflow = { [weak self] in self?.toggleReflow() }
        // Encima del visor y debajo del borde de panel activo (el borde es el último hijo del contenedor)
        r.topInset = topInset
        let rv = r.view
        rv.frame = view.frame
        rv.autoresizingMask = [.width, .height]
        container.addSubview(rv, positioned: .above, relativeTo: view)
        view.isHidden = true
        reflow = r
        r.show(page: p)
        // El HUD del visor queda tapado: cada aviso mientras el texto está activo sale de un HUD propio
        let h = HUD(host: container)          // el contenedor no está volteado: el aviso sale abajo, como en la vista de página
        reflowHUD = h; hud = h
        r.focus()
        updatePill()
        h.show(L("hud.reflowHint"), duration: 3)
        updateSubtitle()
    }

    // MARK: Historial de saltos
    func currentLocation() -> Location? {
        guard let d = view.currentDestination, let p = d.page, let doc = view.document else { return nil }
        let pt = d.point
        let ok = { (v: CGFloat) in v.isFinite && abs(v) < 1e6 }
        return Location(page: doc.index(for: p), x: ok(pt.x) ? pt.x : 0, y: ok(pt.y) ? pt.y : 0)
    }

    func go(to loc: Location) {
        guard let page = view.document?.page(at: loc.page) else { return }
        var y = loc.y
        if !y.isFinite { y = page.bounds(for: view.displayBox).maxY }     // «parte superior de la página»
        view.go(to: PDFDestination(page: page, at: CGPoint(x: loc.x, y: y)))
    }

    /// Ir a una posición sin que cuente como salto ni como scroll grande (restaurar sesión, dividir la vista).
    func place(at loc: Location) { skipNextSettle = true; go(to: loc); detector.reset(to: currentLocation()) }

    /// Registra la posición actual antes de un salto externo (miniatura, enlace interno).
    func recordJumpFromCurrent() {
        guard let cur = currentLocation() else { return }
        history.recordJump(from: cur); skipNextSettle = true
    }

    /// Ejecuta un salto explícito registrando antes la posición actual.
    func jump(_ action: () -> Void) {
        settleWork?.cancel()
        if let cur = currentLocation() { history.recordJump(from: cur) }
        action()
        detector.reset(to: currentLocation())
    }

    var canGoBack: Bool { history.canGoBack }
    var canGoForward: Bool { history.canGoForward }

    func goBack(_ s: Any?) {
        guard let cur = currentLocation(), let t = history.goBack(from: cur) else { NSSound.beep(); hud.show(L("hud.noBack")); return }
        settleWork?.cancel(); go(to: t); detector.reset(to: t)
        hud.show(L("hud.back", t.page + 1))
    }

    func goForward(_ s: Any?) {
        guard let cur = currentLocation(), let t = history.goForward(from: cur) else { NSSound.beep(); hud.show(L("hud.noForward")); return }
        settleWork?.cancel(); go(to: t); detector.reset(to: t)
        hud.show(L("hud.forward", t.page + 1))
    }

    /// Scroll grande: cuando la vista se detiene a > N páginas del último punto estable.
    private var trimWork: DispatchWorkItem?
    @objc private func pageChanged(_ n: Notification) {
        guard !isSuspended else { return }
        updateSubtitle()
        updatePill()
        scheduleSessionSave()
        // Al dejar de pasar páginas, devuelve al sistema la memoria ya liberada (las páginas escaneadas
        // decodifican imágenes grandes y dejan mucha memoria libre retenida). Un solo aviso diferido.
        trimWork?.cancel()
        let t = DispatchWorkItem { MemoryRelief.trim() }
        trimWork = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: t)
        settleWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, let loc = self.currentLocation() else { return }
            if self.skipNextSettle { self.skipNextSettle = false; self.detector.reset(to: loc); return }
            if let origin = self.detector.settled(at: loc) { self.history.recordJump(from: origin) }
        }
        settleWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }

    // MARK: Marcas (el almacén es del documento; la posición, de este panel)
    func setMark(_ key: String) {
        guard let loc = currentLocation(), context.marks?.set(key, loc) == true else { NSSound.beep(); hud.show(L("hud.markFail")); return }
        hud.show(L("hud.markSaved", key, loc.page + 1))
    }

    func gotoMark(_ key: String) {
        context.marks?.refresh()
        guard let loc = context.marks?[key] else { NSSound.beep(); hud.show(L("hud.markMissing", key)); return }
        jump { go(to: loc) }
        hud.show(L("hud.markGoto", key, loc.page + 1))
    }

    // MARK: Tono de página (normal / sepia / oscuro)
    /// Filtro de Core Image sobre la capa del documento: GPU, sin re-renderizar ni gastar RAM.
    func applyPageTheme() {
        let tone = prefs.tone
        if let dv = view.documentView {
            dv.wantsLayer = true
            dv.layer?.filters = PageToneFilters.layerFilters(tone)
        }
        refHover?.tone = tone
        refHover?.hide()
        reflow?.tone = tone
    }

    // MARK: Recorte de márgenes (el estado es del documento; cada panel se vuelve a maquetar)
    func setAutoCrop(_ on: Bool, thenGoTo target: Location? = nil, completion: (() -> Void)? = nil) {
        context.cropToken += 1
        let token = context.cropToken
        let loc = target ?? currentLocation()
        if !on {
            applyCrops(nil, keeping: loc); context.cropOn = false; scheduleSessionSave()
            hud.show(L("hud.marginsOriginal")); completion?(); return
        }
        hud.show(L("hud.marginsComputing"), duration: 6)
        let url = context.url
        let ctx = context
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let doc = PDFDocument(url: url) else { return }
            let r = AutoCrop.compute(doc) { ctx.cropToken != token }
            DispatchQueue.main.async {
                guard let self, token == ctx.cropToken else { return }
                guard let r else { self.hud.show(L("hud.cropFailed")); completion?(); return }
                self.applyCrops(r, keeping: loc); ctx.cropOn = true; self.scheduleSessionSave()
                self.hud.show(L("hud.marginsCropped"))
                completion?()
            }
        }
    }

    private func applyCrops(_ r: AutoCrop.Result?, keeping loc: Location?) {
        forcedCropLocation = loc
        context.applyCrops(r)
    }

    @objc private func cropWillChange() { columnCache.removeAll(); fittedColumn = nil; cropKeep = forcedCropLocation ?? currentLocation(); forcedCropLocation = nil }

    @objc private func cropDidChange() {
        view.layoutDocumentView()
        refHover?.hide()
        refHover?.cropChanged()
        if let loc = cropKeep { place(at: loc) }
        cropKeep = nil
    }

    // MARK: Guía de lectura y recortes flotantes
    func toggleGuide() {
        let o = view.overlay
        o.guideOn.toggle()
        if o.guideOn, let w = window {
            o.guideY = view.convert(w.mouseLocationOutsideOfEventStream, from: nil).y
            o.guideHeight = 22 * view.scaleFactor + 10
            hud.show(L("hud.guide"))
        }
    }
    var guideOn: Bool { view.overlay.guideOn }

    func startSnapshot() {
        view.snapshotArmed = true
        hud.show(L("hud.snapshotArm"), duration: 8)
    }

    func makeSnapshot(viewRect r: NSRect) {
        guard let page = view.page(for: NSPoint(x: r.midX, y: r.midY), nearest: true), let doc = view.document else { return }
        let pr = view.convert(r, to: page).intersection(page.bounds(for: .cropBox))
        guard !pr.isNull, pr.width > 4, pr.height > 4,
              let img = RegionRenderer.crop(page: page, rect: pr) else { return }
        guard let w = window else { return }
        let panel = SnapshotPanel(image: img, title: L("snapshot.title", doc.index(for: page) + 1),
                                  near: NSPoint(x: w.frame.maxX + 12 + CGFloat(snapshots.count) * 24, y: w.frame.maxY - 200 - CGFloat(snapshots.count) * 24),
                                  screen: w.screen, filters: PageToneFilters.layerFilters(prefs.tone))
        panel.onClosed = { [weak self] p in self?.snapshots.removeAll { $0 === p } }
        let pageIndex = doc.index(for: page)
        panel.enablePin { [weak self] in self?.pinRegion(page: pageIndex, rect: pr, caption: nil) }
        snapshots.append(panel)
        panel.orderFront(nil)
        hud.show(L("hud.snapshotCreated"))
    }

    // MARK: Notas y pines
    /// Fija una región de página como pin del libro (aparece en la pestaña «Pines»).
    func pinRegion(page: Int, rect: CGRect, caption: String?) {
        if context.addPin(page: page, rect: rect, caption: caption) { hud.show(L("hud.pinCreated")) }
        else { NSSound.beep(); hud.show(L("hud.pinFailed")) }
    }

    /// «Citar en notas»: añade la selección y su enlace de página al resumen del libro y abre el panel en «Notas».
    func quoteSelection() {
        guard let sel = view.currentSelection, let raw = sel.string, let page = sel.pages.first, let doc = view.document else { return }
        let text = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard !text.isEmpty else { return }
        let i = doc.index(for: page), b = sel.bounds(for: page)
        let link = DeepLink.make(path: context.url.path, page: i, x: Double(b.minX), y: Double(b.maxY))?.absoluteString ?? ""
        context.appendToNotes(NotesSyntax.quote(text: text, page: i, link: link))
        onShowNotes?()
        hud.show(L("hud.quoted", i + 1))
    }

    // MARK: Sesión
    func scheduleSessionSave() {
        guard context.sessionStore != nil, isActive else { return }
        sessionWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveSessionNow() }
        sessionWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: w)
    }

    func saveSessionNow() {
        guard let store = context.sessionStore, let loc = currentLocation() else { return }
        store.save(SessionState(page: loc.page, x: loc.x, y: loc.y,
                                scale: view.autoScales ? nil : Double(view.scaleFactor), autoCrop: context.cropOn,
                                pageCount: context.document.pageCount, lastOpened: Date()))
    }

    /// Restaura la sesión guardada del documento en este panel (en el siguiente ciclo, cuando el visor ya tiene tamaño).
    func restoreSession() {
        guard let st = context.sessionStore?.load() else { return }
        DispatchQueue.main.async { [weak self] in self?.restore(st) }
    }

    private func restore(_ st: SessionState) {
        if let sc = st.scale { zoom.set(sc); applyZoom() }
        let loc = Location(page: st.page, x: st.x, y: st.y)
        if st.autoCrop, !context.cropOn { setAutoCrop(true, thenGoTo: loc) }
        else { place(at: loc) }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
