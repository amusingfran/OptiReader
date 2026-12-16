import AppKit
import PDFKit
import ReaderPDF

/// Fila de miniatura: imagen con la proporción exacta de la página + número.
final class ThumbCell: NSTableCellView {
    let thumb = NSImageView()
    let number = NSTextField(labelWithString: "")
    var aspect: CGFloat = 11.0 / 8.5 { didSet { needsLayout = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        thumb.imageScaling = .scaleAxesIndependently      // el marco ya tiene la proporción de la página
        thumb.wantsLayer = true
        thumb.layer?.borderWidth = 0.5; thumb.layer?.borderColor = NSColor.separatorColor.cgColor
        thumb.layer?.magnificationFilter = .linear; thumb.layer?.minificationFilter = .trilinear
        number.font = .systemFont(ofSize: 11); number.textColor = .secondaryLabelColor; number.alignment = .center
        addSubview(thumb); addSubview(number)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Un cgColor no sigue al cambio claro/oscuro del sistema: se vuelve a resolver con la apariencia nueva.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { thumb.layer?.borderColor = NSColor.separatorColor.cgColor }
    }

    override func layout() {
        super.layout()
        let w = ThumbnailMath.thumbWidth(containerWidth: bounds.width), h = (w * aspect).rounded()
        thumb.frame = NSRect(x: ((bounds.width - w) / 2).rounded(), y: bounds.height - 6 - h, width: w, height: h)
        number.frame = NSRect(x: 0, y: 4, width: bounds.width, height: 16)
    }
}

/// Miniaturas que se reescalan en vivo al arrastrar el ancho de la barra lateral.
/// - Perezosas: solo existen las filas visibles (NSTableView) y solo se renderizan esas.
/// - Resolución a demanda: se renderiza al ancho necesario, en escalones; mientras arrastras se estira la imagen ya
///   cacheada y, al soltar (con una pausa), se renderiza nítida.
/// - RAM acotada: caché LRU con tope en bytes y un único hilo de renderizado.
final class ThumbnailListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private weak var pdfView: PDFView?
    private var url: URL?
    private var count = 0
    private var aspects: [CGFloat] = []
    private var cache = ThumbnailCache(byteLimit: 24 * 1024 * 1024)
    private let queue = DispatchQueue(label: "reader.thumbnails", qos: .utility)        // un solo hilo, un solo PDFDocument
    private var renderDoc: PDFDocument?                                                  // solo se toca desde `queue`
    private var rendersSinceReopen = 0
    private var pending = Set<Int>()
    private var lastWidth: CGFloat = 0
    private var resizing = false
    private var settleWork: DispatchWorkItem?
    private var programmatic = false
    var onWillSelect: (() -> Void)?
    var tone: PageTone = .normal { didSet { if oldValue != tone { applyTone() } } }
    private var scale: CGFloat { view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    override func loadView() {
        let col = NSTableColumn(identifier: .init("t")); col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil; table.style = .sourceList
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self; table.delegate = self
        scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        view = scroll
    }

    func configure(pdfView: PDFView, url: URL) {
        loadViewIfNeeded()
        if let old = self.pdfView { NotificationCenter.default.removeObserver(self, name: .PDFViewPageChanged, object: old) }
        // Otro documento: se descartan caché, pendientes y el documento de renderizado.
        cache = ThumbnailCache(byteLimit: 24 * 1024 * 1024); pending.removeAll(); lastWidth = 0
        queue.async { [weak self] in self?.renderDoc = nil; self?.rendersSinceReopen = 0 }
        self.pdfView = pdfView; self.url = url
        count = pdfView.document?.pageCount ?? 0
        aspects = Array(repeating: 11.0 / 8.5, count: count)
        table.reloadData()
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView)
        loadAspects()
        pageChanged()
    }

    /// Mismo documento en otro panel: no se recarga nada, solo se cambia el visor al que siguen y en el que seleccionan.
    func retarget(pdfView newView: PDFView) {
        guard newView !== pdfView else { return }
        if let old = pdfView { NotificationCenter.default.removeObserver(self, name: .PDFViewPageChanged, object: old) }
        pdfView = newView
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: newView)
        pageChanged()
    }

    /// Proporciones reales de todas las páginas, en segundo plano; las filas se reajustan al llegar.
    private func loadAspects() {
        guard let url else { return }
        let n = count
        queue.async { [weak self] in
            // Con CoreGraphics y no con PDFKit: crear un PDFPage por cada página de un libro de mil páginas dejaba
            // decenas de MB retenidos en el montón solo para leer la caja y el giro.
            guard let doc = CGPDFDocument(url as CFURL) else { return }
            var out: [CGFloat] = []
            out.reserveCapacity(n)
            for i in 0..<n {
                autoreleasepool {
                    guard let pg = doc.page(at: i + 1) else { out.append(11.0 / 8.5); return }
                    let b = pg.getBoxRect(.cropBox)
                    guard b.width > 0, b.height > 0 else { out.append(11.0 / 8.5); return }
                    out.append(pg.rotationAngle % 180 != 0 ? b.width / b.height : b.height / b.width)
                }
            }
            DispatchQueue.main.async {
                guard let self, out.count == self.aspects.count, out != self.aspects else { return }
                self.aspects = out
                self.table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<n))
                self.refreshVisible()
            }
        }
    }

    // MARK: tabla
    func numberOfRows(in tableView: NSTableView) -> Int { count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        ThumbnailMath.rowHeight(aspect: aspects[row], thumbWidth: ThumbnailMath.thumbWidth(containerWidth: scroll.contentSize.width))
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? ThumbCell) ?? { let c = ThumbCell(frame: .zero); c.identifier = id; return c }()
        cell.aspect = aspects[row]
        cell.number.stringValue = "\(row + 1)"
        cell.thumb.layer?.filters = PageToneFilters.layerFilters(tone)
        show(row: row, in: cell)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !programmatic, table.selectedRow >= 0, let page = pdfView?.document?.page(at: table.selectedRow) else { return }
        onWillSelect?()                                  // registra el salto en el historial antes de moverse
        pdfView?.go(to: page)
    }

    // MARK: imagen: lo cacheado se estira al instante; la nitidez llega con una pausa
    private var neededBucket: Int { ThumbnailMath.bucket(points: ThumbnailMath.thumbWidth(containerWidth: scroll.contentSize.width), scale: scale) }

    private func show(row: Int, in cell: ThumbCell) {
        let bucket = neededBucket
        let e = cache.entry(for: row)
        cell.thumb.image = e.map { NSImage(cgImage: $0.image, size: .zero) }      // aunque sea de otro escalón: se estira
        if e?.bucket != bucket, !resizing { request(row: row, bucket: bucket) }
    }

    /// Sin miniaturas pendientes durante un rato: se suelta el documento de renderizado (PDFKit retiene cada página
    /// que dibuja) y se devuelve al sistema la memoria ya liberada. Se vuelve a abrir solo cuando haga falta.
    private var idleRelease: DispatchWorkItem?
    private func scheduleIdleRelease() {
        idleRelease?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.pending.isEmpty else { return }
            self.queue.async { [weak self] in
                self?.renderDoc = nil; self?.rendersSinceReopen = 0
                MemoryRelief.trim()
            }
        }
        idleRelease = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    private func request(row: Int, bucket: Int) {
        guard let url, pending.insert(row).inserted else { return }
        queue.async { [weak self] in
            if self?.renderDoc == nil || (self?.rendersSinceReopen ?? 0) >= 12 {     // soltar las páginas que PDFKit va reteniendo
                self?.renderDoc = PDFDocument(url: url); self?.rendersSinceReopen = 0
            }
            self?.rendersSinceReopen += 1
            let img = self?.renderDoc?.page(at: row).flatMap { ThumbnailRenderer.render(page: $0, pixelWidth: bucket) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.pending.remove(row)
                if self.pending.isEmpty { self.scheduleIdleRelease() }
                guard let img else { return }
                if bucket == self.neededBucket {                                      // si la barra cambió mientras tanto, se descarta
                    self.cache.set(img, bucket: bucket, for: row)
                    if let cell = self.table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ThumbCell {
                        cell.thumb.image = NSImage(cgImage: img, size: .zero)
                    }
                } else if self.cache.entry(for: row) == nil {
                    self.cache.set(img, bucket: bucket, for: row)                     // mejor una imagen vieja que un hueco
                    self.refreshVisible()
                }
            }
        }
    }

    // MARK: ancho en vivo
    override func viewDidLayout() {
        super.viewDidLayout()
        let w = ThumbnailMath.thumbWidth(containerWidth: scroll.contentSize.width)
        guard abs(w - lastWidth) > 0.5, count > 0 else { return }
        lastWidth = w
        resizing = true
        table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<count))    // las filas cambian de tamaño al instante
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.resizing = false; self?.refreshVisible() }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)         // nitidez cuando dejas de arrastrar
    }

    private func refreshVisible() {
        let rows = table.rows(in: table.visibleRect)
        guard rows.length > 0 else { return }
        for r in rows.location..<(rows.location + rows.length) {
            if let cell = table.view(atColumn: 0, row: r, makeIfNecessary: false) as? ThumbCell { cell.aspect = aspects[r]; show(row: r, in: cell) }
        }
    }

    private func applyTone() {
        let rows = table.rows(in: table.visibleRect)
        guard rows.length > 0 else { return }
        for r in rows.location..<(rows.location + rows.length) {
            (table.view(atColumn: 0, row: r, makeIfNecessary: false) as? ThumbCell)?.thumb.layer?.filters = PageToneFilters.layerFilters(tone)
        }
    }

    /// La fila de la página actual se marca sin disparar una navegación.
    @objc private func pageChanged() {
        guard let v = pdfView, let doc = v.document, let p = v.currentPage else { return }
        let row = doc.index(for: p)
        guard row != table.selectedRow, row < count else { return }
        programmatic = true
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
        programmatic = false
    }
}
