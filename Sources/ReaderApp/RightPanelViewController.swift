import AppKit
import PDFKit
import ReaderPDF

/// Caché acotada de recortes (miniaturas de pines y de resaltados en escaneados). Vive solo con el panel abierto.
final class CropCache {
    private let cache = NSCache<NSString, NSImage>()
    init() { cache.countLimit = 20; cache.totalCostLimit = 16 * 1024 * 1024 }

    /// Recorte vectorial si la página tiene capa de texto; si no, un bitmap pequeño (nunca la página entera a 3x).
    func image(document: PDFDocument, page: Int, rect: CGRect) -> NSImage? {
        guard let p = document.page(at: page) else { return nil }
        let cb = p.bounds(for: .cropBox)
        let r = rect.intersection(cb)
        guard !r.isNull, r.width > 1, r.height > 1 else { return nil }
        let key = "\(page):\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))" as NSString
        if let i = cache.object(forKey: key) { return i }
        let img: NSImage?
        if RegionRenderer.hasTextLayer(p) { img = RegionRenderer.crop(page: p, rect: r) }
        else if let cg = RegionRenderer.image(page: p, rect: r, maxPixelWidth: 640, maxScale: 2) {
            img = NSImage(cgImage: cg, size: PageGeometry.toDisplay(r, cb: cb, rotation: PageGeometry.rotation(p)).size)
        } else { img = nil }
        if let img { cache.setObject(img, forKey: key, cost: img.cacheCost) }
        return img
    }
    func removeAll() { cache.removeAllObjects() }
}

extension NSImage {
    /// Bytes aproximados que ocupa en memoria, para el coste de `NSCache.setObject(_:forKey:cost:)`: el bitmap real si lo hay;
    /// si no (recorte vectorial), el área en píxeles a 4 bytes, que es una cota superior.
    var cacheCost: Int {
        if let b = representations.compactMap({ $0 as? NSBitmapImageRep }).first { return max(1, b.bytesPerRow * b.pixelsHigh) }
        return max(4096, Int(size.width * size.height * 4))
    }
}

/// Panel derecho con las pestañas «Notas» y «Pines» del documento del panel activo.
/// Solo existe mientras está abierto: al cerrarlo se sueltan los controladores hijos y la caché de recortes.
final class RightPanelViewController: NSViewController {
    enum Tab: Int { case notes = 0, pins = 1 }
    private static let tabKey = "rightPanelTab"

    private(set) var context: DocumentContext?
    var onJump: ((Location) -> Void)?
    private(set) var tab: Tab
    private let seg = NSSegmentedControl(labels: [L("panel.notes"), L("panel.pins")], trackingMode: .selectOne, target: nil, action: nil)
    private let holder = NSView()
    private var notesVC: NotesViewController?
    private var pinsVC: PinsViewController?
    private var crops: CropCache? = CropCache()

    init(tab: Tab? = nil) {
        self.tab = tab ?? Tab(rawValue: UserDefaults.standard.integer(forKey: Self.tabKey)) ?? .notes
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        seg.target = self; seg.action = #selector(tabChanged)
        seg.selectedSegment = tab.rawValue
        seg.controlSize = .small
        seg.translatesAutoresizingMaskIntoConstraints = false
        holder.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(seg); root.addSubview(holder)
        let g = root.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            seg.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            seg.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            seg.widthAnchor.constraint(equalToConstant: 160),
            holder.topAnchor.constraint(equalTo: seg.bottomAnchor, constant: 8),
            holder.leadingAnchor.constraint(equalTo: root.leadingAnchor), holder.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            holder.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
        ])
        view = root
    }

    @objc private func tabChanged() { show(tab: Tab(rawValue: seg.selectedSegment) ?? .notes) }

    func show(tab t: Tab) {
        loadViewIfNeeded()
        guard t != tab else { return }
        saveEdits()
        tab = t
        seg.selectedSegment = t.rawValue
        UserDefaults.standard.set(t.rawValue, forKey: Self.tabKey)
        rebuild()
        Theme.revealPanel(holder)
    }

    /// Cambia el documento mostrado (sigue al panel activo). Mismo documento: no hace nada.
    func configure(context c: DocumentContext?) {
        loadViewIfNeeded()
        if c === context, notesVC != nil || pinsVC != nil || c == nil { return }
        saveEdits()
        context = c
        rebuild()
    }

    private func clearChildren() {
        for vc in [notesVC, pinsVC] as [NSViewController?] { vc?.view.removeFromSuperview(); vc?.removeFromParent() }
        notesVC = nil; pinsVC = nil
    }

    private func rebuild() {
        clearChildren()
        crops?.removeAll()
        guard let ctx = context, let crops else { return }
        let child: NSViewController
        switch tab {
        case .notes: let n = NotesViewController(context: ctx, crops: crops); n.onJump = { [weak self] in self?.onJump?($0) }; notesVC = n; child = n
        case .pins: let p = PinsViewController(context: ctx, crops: crops); p.onJump = { [weak self] in self?.onJump?($0) }; pinsVC = p; child = p
        }
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: holder.topAnchor), child.view.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            child.view.leadingAnchor.constraint(equalTo: holder.leadingAnchor), child.view.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
        ])
    }

    /// Guarda lo que se esté escribiendo (resumen o comentario).
    func saveEdits() { notesVC?.saveEdits() }

    /// Las anotaciones del documento cambiaron (la ventana avisa; no hay sondeo).
    func annotationsChanged(in ctx: DocumentContext) { if ctx === context { notesVC?.reloadEntries() } }

    /// Suelta todo: hijos, caché y referencia al documento.
    func teardown() {
        saveEdits()
        clearChildren()
        crops?.removeAll(); crops = nil
        context = nil
    }
}
