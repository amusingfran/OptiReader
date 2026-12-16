import AppKit
import ReaderPDF
import ReaderKit

/// Página de la biblioteca (la «pestaña nueva» de la ventana de lectura): «Seguir leyendo», búsqueda, filtros rápidos y
/// cuadrícula (o lista) de libros. Sin ventana propia: `LibraryTabController` pone la franja de controles y esta clase el contenido.
/// Sin temporizadores ni vigilancia de archivos: los datos se leen al mostrarla o con «Actualizar»; las portadas, solo de lo
/// visible y al tamaño de la celda, y todo se suelta al dejar de verse (`release`).
final class LibraryPageController: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate,
                                   NSTableViewDataSource, NSTableViewDelegate {
    var onOpen: (URL) -> Void = { _ in }
    var onOpenBackground: (URL) -> Void = { _ in }
    var onOpenInOtherPane: (URL) -> Void = { _ in }
    var hasOtherPane: () -> Bool = { false }
    var onChooseOpenPanel: () -> Void = {}
    var onStatus: ((String) -> Void)?
    /// El texto de búsqueda o el filtro cambiaron por dentro (Esc, página nueva): la barra de herramientas se pone al día.
    var onQueryChanged: ((String, Int) -> Void)?

    private let prefs = LibraryPreferences()
    private let covers = CoverRenderer()
    private let work = DispatchQueue(label: "reader.library", qos: .utility)
    private final class Token { var cancelled = false }
    private var token = Token()

    private var all: [LibraryItem] = []
    private var shown: [LibraryItem] = []
    /// Lo que la cuadrícula muestra ahora (para calcular las diferencias); nil = hay que recargarla entera.
    private var gridShown: [LibraryItem]?
    private var continueItems: [LibraryItem] = []
    private var query = LibraryQuery()
    private var loading = false
    private var contextItem: LibraryItem?
    private var laying = false
    private var gridCoverWidth = LibraryGridMetrics.minCover

    let content = LibraryContentView()
    private let pageScroll = NSScrollView(), header = LibraryPageView()
    private let countLabel: NSTextField = { let t = NSTextField(labelWithString: ""); t.font = Theme.font(12, .medium, digits: true); t.textColor = Theme.secondaryText; return t }()
    private let band = LibraryBandView()
    private let libraryHeading = libraryHeaderLabel(L("cmd.library"))
    private let chips = ChipControl(titles: LibraryFilter.allCases.map(\.title))
    private let continueHeader = libraryHeaderLabel(L("lib.continue")), continueRow = NSView()
    private var cards: [LibraryContinueCard] = []
    private let noMatches = NSTextField(labelWithString: L("lib.noMatches"))
    private let flow = NSCollectionViewFlowLayout()
    private let collection = LibraryCollectionView()
    private let listScroll = NSScrollView()
    private let table = LibraryTableView()
    private let empty = LibraryEmptyView()
    private var scale: CGFloat { content.window?.backingScaleFactor ?? 2 }
    private var isGrid: Bool { prefs.viewMode == .grid }

    private let columns: [(id: String, title: String, width: CGFloat, align: NSTextAlignment)] = [
        ("title", L("sort.title"), 320, .left), ("author", L("sort.author"), 180, .left), ("pages", L("lib.pages"), 70, .right),
        ("progress", L("sort.progress"), 70, .right), ("last", L("sort.recent"), 130, .left)]

    override init() {
        super.init()
        build()
    }

    // MARK: Contenido
    private func build() {
        content.onDropURLs = { [weak self] urls in urls.first.map { self?.onOpen($0) } }
        content.onLayout = { [weak self] in self?.layoutAll() }

        // Cuadrícula
        flow.minimumInteritemSpacing = LibraryGridMetrics.spacing; flow.minimumLineSpacing = 32
        flow.itemSize = NSSize(width: LibraryGridMetrics.minCover, height: LibraryGridMetrics.minCover * LibraryGridMetrics.aspect + LibraryGridItem.textHeight)
        collection.collectionViewLayout = flow
        collection.register(LibraryGridItem.self, forItemWithIdentifier: LibraryGridItem.identifier)
        collection.dataSource = self; collection.delegate = self
        collection.isSelectable = true; collection.allowsMultipleSelection = false
        collection.backgroundColors = [.clear]
        collection.onOpenIndex = { [weak self] i, mods in
            if let self, i < self.shown.count { self.open(self.shown[i], background: mods.contains(.command)) }
        }
        collection.onActivate = { [weak self] in self?.activateSelection() }
        collection.onEscape = { [weak self] in self?.escape() }
        collection.onMenu = { [weak self] e in self?.menuForGrid(e) }

        chips.target = self; chips.action = #selector(chipChanged); chips.toolTip = L("lib.filterTip")
        noMatches.font = Theme.font(13, .medium); noMatches.textColor = .secondaryLabelColor; noMatches.isHidden = true
        // La cabecera (Seguir leyendo, búsqueda, filtros) son subvistas de la propia cuadrícula, que es el documento del scroll:
        // así NSCollectionView sabe qué celdas se ven y solo crea esas (anidada en otra vista desplazable creaba todas).
        for v in [band, countLabel, libraryHeading, chips, continueHeader, continueRow, noMatches] as [NSView] { header.addSubview(v) }
        collection.addSubview(header)
        collection.autoresizingMask = [.width]; collection.onWidthChange = { [weak self] in self?.layoutPage() }
        pageScroll.documentView = collection
        pageScroll.hasVerticalScroller = true; pageScroll.drawsBackground = false; pageScroll.autohidesScrollers = true
        pageScroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(requestVisibleCovers), name: NSView.boundsDidChangeNotification, object: pageScroll.contentView)

        // Lista (alternativa)
        for c in columns {
            let col = NSTableColumn(identifier: .init(c.id)); col.title = c.title; col.width = c.width
            col.minWidth = c.id == "title" ? 160 : 50
            col.headerCell.alignment = c.align
            table.addTableColumn(col)
        }
        table.rowHeight = 60; table.dataSource = self; table.delegate = self
        table.style = .inset; table.usesAlternatingRowBackgroundColors = true; table.allowsMultipleSelection = false
        table.backgroundColor = .clear
        table.target = self; table.action = #selector(rowClicked)
        table.onActivate = { [weak self] in self?.activateSelection() }
        table.onEscape = { [weak self] in self?.escape() }
        table.onMenu = { [weak self] e in self?.menuForTable(e) }
        listScroll.documentView = table; listScroll.hasVerticalScroller = true; listScroll.drawsBackground = false

        empty.onChooseFolder = { [weak self] in self?.chooseFolder() }
        empty.onOpen = { [weak self] in self?.onChooseOpenPanel() }
        for s in [pageScroll, listScroll, empty] as [NSView] { content.addSubview(s) }
    }

    // MARK: Para la pestaña
    var focusView: NSView { isGrid ? collection : table }
    var sourceIndex: Int { prefs.source == .recents ? 0 : 1 }
    var viewIndex: Int { isGrid ? 0 : 1 }
    func setSource(_ i: Int) { prefs.source = i == 0 ? .recents : .folder; all = []; reload() }
    func setView(_ i: Int) { prefs.viewMode = i == 0 ? .grid : .list; gridShown = nil; refreshView() }
    func refresh() { reload() }

    /// Búsqueda y filtro los pone la barra de herramientas de la ventana.
    func setSearch(_ text: String) { guard query.text != text else { return }; query.text = text; refreshView() }
    func setFilter(_ i: Int) {
        guard LibraryFilter.allCases.indices.contains(i), query.filter != LibraryFilter.allCases[i] else { return }
        query.filter = LibraryFilter.allCases[i]; refreshView()
    }
    var searchText: String { query.text }
    var filterIndex: Int { LibraryFilter.allCases.firstIndex(of: query.filter) ?? 0 }
    @objc private func chipChanged() { setFilter(chips.selectedIndex); queryChanged() }
    private func queryChanged() { onQueryChanged?(query.text, filterIndex) }

    /// La pestaña pasa a verse: lee los datos (las portadas se piden solo de lo visible).
    func show() {
        query = LibraryQuery(sort: .title)
        debugPreset()
        gridShown = nil
        reload()
        queryChanged()
    }

    /// Solo para pruebas con `READER_DEBUG=1`: `READER_DEBUG_LIB_SEARCH`, `READER_DEBUG_LIB_FILTER` (0…3) y `READER_DEBUG_LIB_SCROLL` (puntos).
    private var debugScroll: CGFloat?
    private func debugPreset() {
        let env = ProcessInfo.processInfo.environment
        guard env["READER_DEBUG"] == "1" else { return }
        if let s = env["READER_DEBUG_LIB_SEARCH"] { query.text = s }
        if let f = env["READER_DEBUG_LIB_FILTER"].flatMap(Int.init), LibraryFilter.allCases.indices.contains(f) {
            query.filter = LibraryFilter.allCases[f]
        }
        debugScroll = env["READER_DEBUG_LIB_SCROLL"].flatMap { Double($0) }.map { CGFloat($0) }
    }

    /// La pestaña deja de verse o se cierra: se suelta todo (datos, portadas, cachés).
    func release() {
        token.cancelled = true; loading = false
        all = []; shown = []; gridShown = nil; continueItems = []; contextItem = nil
        for c in cards { c.releaseCover(); c.removeFromSuperview() }
        cards = []
        collection.reloadData(); table.reloadData()
        covers.purge()
        query = LibraryQuery(sort: .title)
        work.async { MetadataCache.releaseShared() }
        SessionProgressCache.clear()
        MemoryRelief.trim()
    }

    // MARK: Cargar
    private func reload() {
        token.cancelled = true
        let tok = Token(); token = tok
        let source = prefs.source, folder = prefs.folder
        guard source == .recents || folder != nil else { all = []; loading = false; refreshView(); return }
        loading = true
        if all.isEmpty { refreshView() }
        work.async { [weak self] in
            if source == .recents { Self.loadRecents(tok) { items in DispatchQueue.main.async { self?.finish(items, tok) } } }
            else if let folder {
                Self.loadFolder(URL(fileURLWithPath: folder), tok,
                                first: { items in DispatchQueue.main.async { self?.apply(items, replace: true, tok) } },
                                update: { items in DispatchQueue.main.async { self?.apply(items, replace: false, tok) } },
                                done: { DispatchQueue.main.async { guard let self, !tok.cancelled else { return }; self.loading = false; self.refreshView(); self.debugScrollNow(); self.trimSoon() } })
            }
        }
    }

    /// Tras terminar una carga, devuelve al sistema el montón que dejó el recorrido (una sola vez, con la página ya asentada).
    private func trimSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MemoryRelief.trim() }
    }

    private func finish(_ items: [LibraryItem], _ tok: Token) {
        guard !tok.cancelled else { return }
        loading = false; all = items; refreshView(); debugScrollNow(); trimSoon()
    }

    private func debugScrollNow() {
        guard let y = debugScroll else { return }
        debugScroll = nil
        pageScroll.contentView.scroll(to: NSPoint(x: 0, y: y)); pageScroll.reflectScrolledClipView(pageScroll.contentView)
    }

    /// `replace`: lista completa (nombres primero); si no, actualiza por ruta los elementos que ya tienen metadatos.
    private func apply(_ items: [LibraryItem], replace: Bool, _ tok: Token) {
        guard !tok.cancelled else { return }
        if replace { all = items }
        else {
            var index: [String: Int] = [:]
            for (i, it) in all.enumerated() { index[it.path] = i }
            for it in items { if let i = index[it.path] { all[i] = it } }
        }
        refreshView()
    }

    // Segundo plano
    private static func loadRecents(_ tok: Token, _ done: ([LibraryItem]) -> Void) {
        defer { if tok.cancelled { MetadataCache.releaseShared() } }
        let store = RecentsStore()
        store.prune(keepingIf: { FileManager.default.fileExists(atPath: $0) })
        var out: [LibraryItem] = []
        let recents = store.load()
        let pre = MetadataCache.withShared { cache in LibraryBuilder.prereadMisses(recents.compactMap { LibraryBuilder.scannedFile(path: $0.path) }, cache: &cache) }
        for r in recents {
            if tok.cancelled { return }
            guard let f = LibraryBuilder.scannedFile(path: r.path) else { continue }
            let e = MetadataCache.withShared { LibraryBuilder.resolve(f, cache: &$0, preread: pre) }
            out.append(LibraryBuilder.item(file: f, entry: e, session: SessionProgressCache.lookup(documentID: r.documentID), lastOpened: r.lastOpened))
        }
        MetadataCache.withShared { $0.save() }
        done(out)
    }

    private static func loadFolder(_ root: URL, _ tok: Token, first: ([LibraryItem]) -> Void, update: ([LibraryItem]) -> Void, done: () -> Void) {
        defer { if tok.cancelled { MetadataCache.releaseShared() } }
        let files = FolderScanner.scan(root, isCancelled: { tok.cancelled })
        if tok.cancelled { return }
        var items: [LibraryItem] = [], misses: [ScannedFile] = []
        MetadataCache.withShared { cache in
            for f in files {
                let e = LibraryBuilder.cachedEntry(f, cache: &cache)
                items.append(LibraryBuilder.item(file: f, entry: e, session: e?.documentID.flatMap { SessionProgressCache.lookup(documentID: $0) }))
                if e == nil { misses.append(f) }
            }
        }
        first(items)
        // Lotes grandes y espaciados: cada lote cuesta una pasada de filtrado y orden en el hilo principal.
        var batch: [LibraryItem] = [], last = Date()
        var read = 0
        var pre: [String: PDFInfoReader.Info?] = [:]
        for f in misses {
            if tok.cancelled { return }
            // Los PDF se leen en un proceso ayudante (de 16 en 16): su memoria desaparece con él y el montón de la app no se fragmenta.
            if read % 16 == 0 { pre = PDFInfoReader.readBatch(misses[read..<min(read + 16, misses.count)].map(\.url)) }
            read += 1
            // Un pool por libro: CGPDFDocument y las cadenas de Info/OPF se sueltan al instante, no al final de toda la pasada.
            autoreleasepool {
                let e = MetadataCache.withShared { LibraryBuilder.resolve(f, cache: &$0, preread: pre) }
                batch.append(LibraryBuilder.item(file: f, entry: e, session: e.documentID.flatMap { SessionProgressCache.lookup(documentID: $0) }))
            }
            if batch.count >= 100 || Date().timeIntervalSince(last) > 0.4 { update(batch); batch = []; last = Date() }
        }
        if !batch.isEmpty { update(batch) }
        if !misses.isEmpty { MetadataCache.withShared { $0.save() } }
        // Pasada terminada: la caché (decodificada) y los restos del escaneo no hacen falta hasta la próxima recarga.
        MetadataCache.releaseShared()
        done()
    }

    // MARK: Vista
    private func refreshView() {
        let grid = isGrid
        let isEmpty = all.isEmpty && !loading
        empty.isHidden = !isEmpty
        pageScroll.isHidden = isEmpty || !grid
        listScroll.isHidden = isEmpty || grid
        if isEmpty {
            empty.setMessage(prefs.source == .recents ? L("lib.empty.recents") : prefs.folder == nil ? L("lib.empty.noFolder") : L("lib.empty.noPDFs"))
        }
        chips.selectedIndex = filterIndex
        shown = query.apply(all)
        continueItems = LibraryQuery.continueReading(all)
        let status = loading ? L("lib.loading") : L("lib.docCount", shown.count)
        countLabel.stringValue = status; onStatus?(status)
        if grid { updateGrid() } else { gridShown = nil; table.reloadData() }
        noMatches.isHidden = !(shown.isEmpty && !all.isEmpty)
        updateContinueCards()
        layoutAll()
        DispatchQueue.main.async { [weak self] in self?.requestVisibleCovers() }
        if !isEmpty, let w = content.window, w.firstResponder === w || w.firstResponder == nil { w.makeFirstResponder(focusView) }
    }

    /// Cambios incrementales por ruta: las celdas que siguen ahí se conservan (y sus portadas en curso); solo se crean,
    /// borran o mueven las que cambian. Con muchos cambios de golpe se recarga entera.
    private func updateGrid() {
        defer { gridShown = shown }
        // AppKit difiere reloadData mientras la cuadrícula está separada de la ventana. Al volver a
        // mostrarla, su recuento interno aún puede corresponder a la visita anterior.
        guard let old = gridShown, !old.isEmpty, !shown.isEmpty else { collection.reloadData(); return }
        let d = LibraryDiff.compute(old: old, new: shown)
        if d.structuralCount > max(100, old.count / 2) { collection.reloadData(); return }
        let ip = { (i: Int) in IndexPath(item: i, section: 0) }
        if d.structuralCount > 0 {
            collection.performBatchUpdates({
                collection.deleteItems(at: Set(d.deletes.map(ip)))
                collection.insertItems(at: Set(d.inserts.map(ip)))
                for m in d.moves { collection.moveItem(at: ip(m.from), to: ip(m.to)) }
            }, completionHandler: nil)
        }
        let now = shown
        for j in d.changed where j < now.count { (collection.item(at: ip(j)) as? LibraryGridItem)?.configure(now[j]) }
    }

    private func updateContinueCards() {
        let want = isGrid ? continueItems : []
        guard want != cards.compactMap(\.item) else { return }
        for c in cards { c.releaseCover(); c.removeFromSuperview() }
        cards = want.map { it in
            let c = LibraryContinueCard(frame: .zero)
            c.configure(it)
            c.onActivate = { [weak self] mods in self?.open(it, background: mods.contains(.command)) }
            c.onMenu = { [weak self] _ in self?.makeMenu(it) }
            continueRow.addSubview(c)
            return c
        }
    }

    // MARK: Maquetación (manual: la página es un solo desplazamiento con tres secciones)
    private static let margin: CGFloat = 24, sectionGap: CGFloat = 36

    private func layoutAll() {
        let b = content.bounds
        empty.frame = b
        if isGrid {
            pageScroll.frame = b
            layoutPage()
        } else {
            listScroll.frame = NSRect(x: 0, y: 8, width: b.width, height: max(0, b.height - 8))
        }
    }

    private func layoutPage() {
        guard !pageScroll.isHidden, !laying else { return }
        laying = true; defer { laying = false }
        let m = Self.margin, gap = Self.sectionGap
        let w = pageScroll.contentView.bounds.width, inner = max(100, w - 2 * m)
        if collection.frame.width != w { collection.setFrameSize(NSSize(width: w, height: collection.frame.height)) }
        var y: CGFloat = 24
        // «Seguir leyendo»: una balda de una fila sobre una banda neutra, solo con la página sin filtrar. Después, la biblioteca.
        let showContinue = !cards.isEmpty && query.text.isEmpty && query.filter == .all
        band.isHidden = !showContinue; continueHeader.isHidden = !showContinue; continueRow.isHidden = !showContinue
        if showContinue {
            y = 22
            continueHeader.frame = NSRect(x: m, y: y, width: inner, height: 26); y += 26 + 12
            continueRow.frame = NSRect(x: m, y: y, width: inner, height: LibraryContinueCard.height)
            layoutCards(width: inner)
            y += LibraryContinueCard.height + 26
            band.frame = NSRect(x: 0, y: 0, width: w, height: y)
            y += 44
        } else { for c in cards { c.releaseCover() } }
        // Si no caben al lado del título y el recuento, los filtros bajan y se reparten en filas.
        let hw = min(inner, ceil(libraryHeading.intrinsicContentSize.width))
        countLabel.sizeToFit()
        let countWidth = countLabel.frame.width
        let fitOnOneRow = hw + 10 + countWidth + 12 + chips.intrinsicContentSize.width <= inner
        let chipSize = chips.fit(width: inner)
        libraryHeading.frame = NSRect(x: m, y: y, width: hw, height: 26)
        countLabel.frame = NSRect(x: m + hw + 10, y: y + 5, width: min(countWidth, max(0, inner - hw - 10)), height: 16)
        if !fitOnOneRow { y += 26 + 8 }
        chips.frame = NSRect(x: fitOnOneRow ? w - m - chipSize.width : m, y: y, width: chipSize.width, height: chipSize.height)
        y += chipSize.height + 18
        let showNone = !noMatches.isHidden
        noMatches.frame = NSRect(x: m, y: y, width: inner, height: 20)
        if showNone { y += 28 }
        header.frame = NSRect(x: 0, y: 0, width: w, height: y)

        let cw = LibraryGridMetrics.coverWidth(width: inner)
        let size = NSSize(width: cw, height: LibraryGridMetrics.coverHeight(width: inner) + LibraryGridItem.textHeight)
        let inset = NSEdgeInsets(top: y, left: m, bottom: gap, right: m)
        gridCoverWidth = cw
        if flow.itemSize != size || flow.sectionInset.top != inset.top || flow.sectionInset.left != inset.left {
            flow.itemSize = size; flow.sectionInset = inset; flow.invalidateLayout()
        }
    }

    /// Hasta 5 tarjetas del mismo ancho en una fila; si la ventana es estrecha se ven solo las que caben.
    private func layoutCards(width: CGFloat) {
        let gap: CGFloat = 16, minW: CGFloat = 200
        let fit = max(1, Int(((width + gap) / (minW + gap)).rounded(.down)))
        let n = min(cards.count, fit)
        let cw = min(340, ((width - CGFloat(n - 1) * gap) / CGFloat(n)).rounded(.down))
        for (i, c) in cards.enumerated() {
            c.isHidden = i >= n
            if i >= n { c.releaseCover(); continue }
            c.frame = NSRect(x: CGFloat(i) * (cw + gap), y: 0, width: cw, height: LibraryContinueCard.height)
        }
    }

    // MARK: Portadas
    private func requestCover(for it: LibraryItem, points: CGFloat, deliver: @escaping @MainActor (CGImage) -> Void) -> CoverRequest? {
        guard it.hasCover, let id = it.documentID else { return nil }
        let px = LibraryGridMetrics.pixelBucket(Int((points * scale).rounded(.up)))
        return covers.cover(for: URL(fileURLWithPath: it.path), documentID: id, pixelWidth: px) { if let i = $0 { deliver(i) } }
    }

    /// Al desplazar o recargar: pide las portadas de las celdas y tarjetas visibles que aún no la tienen.
    @objc func requestVisibleCovers() {
        guard !pageScroll.isHidden else { return }
        for ip in collection.indexPathsForVisibleItems() { if let it = collection.item(at: ip) { requestGridCover(it, ip) } }
        let s = scale
        for c in cards where !c.isHidden && c.request == nil && !continueRow.isHidden {
            guard let it = c.item else { continue }
            c.request = requestCover(for: it, points: LibraryContinueCard.coverWidth) { [weak c] img in c?.setCover(img, scale: s) }
        }
    }

    // MARK: Cuadrícula (datos)
    func collectionView(_ cv: NSCollectionView, numberOfItemsInSection section: Int) -> Int { shown.count }
    func collectionView(_ cv: NSCollectionView, itemForRepresentedObjectAt ip: IndexPath) -> NSCollectionViewItem {
        let item = cv.makeItem(withIdentifier: LibraryGridItem.identifier, for: ip) as! LibraryGridItem
        item.configure(shown[ip.item]); return item
    }
    func collectionView(_ cv: NSCollectionView, willDisplay item: NSCollectionViewItem, forRepresentedObjectAt ip: IndexPath) { requestGridCover(item, ip) }
    /// Solo para celdas que de verdad se ven (más un margen): NSCollectionView también "muestra" celdas fuera de la
    /// vista al recargar, y eso disparaba portadas de toda la carpeta.
    private func requestGridCover(_ item: NSCollectionViewItem, _ ip: IndexPath) {
        guard let g = item as? LibraryGridItem, ip.item < shown.count, g.request == nil, !pageScroll.isHidden,
              collection.visibleRect.insetBy(dx: 0, dy: -300).intersects(g.view.frame) else { return }
        let s = scale
        g.request = requestCover(for: shown[ip.item], points: gridCoverWidth) { [weak g] img in g?.setCover(img, scale: s) }
    }
    func collectionView(_ cv: NSCollectionView, didEndDisplaying item: NSCollectionViewItem, forRepresentedObjectAt ip: IndexPath) {
        (item as? LibraryGridItem)?.request?.cancel(); (item as? LibraryGridItem)?.request = nil
    }

    // MARK: Lista
    func numberOfRows(in tv: NSTableView) -> Int { shown.count }
    func tableView(_ tv: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
        guard let col, row < shown.count, let spec = columns.first(where: { $0.id == col.identifier.rawValue }) else { return nil }
        let it = shown[row]
        let cell = (tv.makeView(withIdentifier: col.identifier, owner: nil) as? LibraryListCell)
            ?? LibraryListCell.make(id: col.identifier, withCover: spec.id == "title", alignment: spec.align)
        switch spec.id {
        case "title":
            cell.textField?.stringValue = it.title; cell.textField?.font = Theme.font(13, .semibold)
            cell.path = it.path
            cell.cover.configure(title: it.title, author: it.author, series: it.series ?? it.publisher, hasCover: it.hasCover && it.documentID != nil)
            let s = scale
            cell.request?.cancel()
            cell.request = listScroll.isHidden ? nil : requestCover(for: it, points: 32) { [weak cell] img in if cell?.path == it.path { cell?.cover.setImage(img, scale: s) } }
        case "author": cell.textField?.stringValue = it.author ?? ""; cell.textField?.textColor = .secondaryLabelColor
        case "pages": cell.textField?.stringValue = it.pageCount.map(String.init) ?? "—"; cell.textField?.textColor = .secondaryLabelColor
        case "progress": cell.textField?.stringValue = LibraryFormat.percent(it.progress); cell.textField?.textColor = .secondaryLabelColor
        default: cell.textField?.stringValue = it.lastOpened.map(LibraryFormat.date.string(from:)) ?? ""; cell.textField?.textColor = .secondaryLabelColor
        }
        return cell
    }
    func tableView(_ tv: NSTableView, didRemove rowView: NSTableRowView, forRow row: Int) {
        for i in 0..<rowView.numberOfColumns { (rowView.view(atColumn: i) as? LibraryListCell)?.request?.cancel() }
    }
    @objc private func rowClicked() {
        let r = table.clickedRow
        guard r >= 0, r < shown.count else { return }
        open(shown[r], background: NSApp.currentEvent?.modifierFlags.contains(.command) == true)
    }

    // MARK: Acciones
    private var selectedItem: LibraryItem? {
        if isGrid { return collection.selectionIndexPaths.first.flatMap { $0.item < shown.count ? shown[$0.item] : nil } }
        return table.selectedRow >= 0 && table.selectedRow < shown.count ? shown[table.selectedRow] : nil
    }
    private func activateSelection() { if let it = selectedItem { open(it, background: false) } }

    /// Como en un navegador: se abre en esta pestaña; con ⌘ en una pestaña nueva de fondo. Se difiere un ciclo porque
    /// abrir en esta pestaña la sustituye (y suelta esta página) mientras aún se está atendiendo el clic.
    private func open(_ it: LibraryItem, background: Bool) {
        let url = URL(fileURLWithPath: it.path)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if background { self.onOpenBackground(url) } else { self.onOpen(url) }
        }
    }

    /// Esc: limpia la búsqueda (y el filtro); si no hay nada que limpiar, no hace nada.
    private func escape() {
        guard !query.text.isEmpty || query.filter != .all else { return }
        query.text = ""; query.filter = .all; refreshView(); queryChanged()
    }

    private func menuForGrid(_ e: NSEvent) -> NSMenu? {
        guard let ip = collection.indexPathForItem(at: collection.convert(e.locationInWindow, from: nil)), ip.item < shown.count else { return nil }
        collection.selectionIndexPaths = [ip]
        return makeMenu(shown[ip.item])
    }
    private func menuForTable(_ e: NSEvent) -> NSMenu? {
        let row = table.row(at: table.convert(e.locationInWindow, from: nil))
        guard row >= 0, row < shown.count else { return nil }
        table.selectRowIndexes([row], byExtendingSelection: false)
        return makeMenu(shown[row])
    }
    private func makeMenu(_ it: LibraryItem) -> NSMenu {
        contextItem = it
        let m = NSMenu()
        func add(_ t: String, _ a: Selector) { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; m.addItem(i) }
        add(L("lib.open"), #selector(menuOpen))
        add(L("lib.openNewTab"), #selector(menuOpenNewTab))
        if hasOtherPane() { add(L("lib.openOther"), #selector(menuOpenOther)) }
        m.addItem(.separator())
        add(L("lib.reveal"), #selector(menuReveal))
        if prefs.source == .recents { add(L("lib.removeRecent"), #selector(menuRemove)) }
        return m
    }
    @objc private func menuOpen() { contextItem.map { open($0, background: false) } }
    @objc private func menuOpenNewTab() { contextItem.map { open($0, background: true) } }
    @objc private func menuOpenOther() { contextItem.map { onOpenInOtherPane(URL(fileURLWithPath: $0.path)) } }
    @objc private func menuReveal() { contextItem.map { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: $0.path)]) } }
    @objc private func menuRemove() {
        guard let it = contextItem else { return }
        if let id = it.documentID { RecentsStore().remove(documentID: id) }
        all.removeAll { $0.path == it.path }
        refreshView()
    }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false
        p.prompt = L("lib.choose"); p.message = L("lib.folderMessage")
        if let f = prefs.folder { p.directoryURL = URL(fileURLWithPath: f) }
        guard p.runModal() == .OK, let url = p.url else { return }
        prefs.folder = url.path; prefs.source = .folder
        all = []; reload()
    }
}
