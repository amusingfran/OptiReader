import AppKit
import PDFKit
import ReaderPDF

extension Notification.Name {
    /// object = id del documento (NSString): otra ventana con el mismo PDF debe volver a pintar sus anotaciones.
    static let annotationsChanged = Notification.Name("ReaderAnnotationsChanged")
}

/// Menú contextual con cierres en lugar de selectores.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { handler() }
}

/// Anotaciones de una ventana: almacén JSON por documento, pintado en PDFKit, deshacer y exportación.
final class AnnotationController: NSObject, NSPopoverDelegate {
    private weak var pdfView: ReaderPDFView?
    /// Visores (de todos los paneles) que muestran este documento: se repintan tras cada cambio.
    var allViews: () -> [ReaderPDFView] = { [] }
    private weak var window: NSWindow?
    private let docID: String
    private let sourceURL: URL
    private var store: AnnotationStore
    private var touchedPages = Set<Int>()
    let settingsStore = AnnotationSettingsStore()
    var onChanged: (() -> Void)?
    var records: [AnnotationRecord] { store.records }

    /// Texto bajo una anotación (para el panel y el Markdown).
    func snippet(_ r: AnnotationRecord) -> String {
        guard r.kind != .note, let page = pdfView?.document?.page(at: r.page) else { return "" }
        let rect = r.boxes.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        // Páginas escaneadas: el texto reconocido se guardó en el registro al resaltar con OCR
        guard !rect.isNull, let s = page.selection(for: rect.insetBy(dx: 1, dy: 2))?.string, !s.isEmpty else { return r.text }
        let t = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return t.count > 160 ? String(t.prefix(160)) + "…" : t
    }

    func exportMarkdown() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        let base = sourceURL.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = L("ann.fileName", base)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.reload()
        let md = AnnotationMarkdown.render(title: base, path: sourceURL.path, records: store.records) { [weak self] in self?.snippet($0) ?? "" }
        do { try md.write(to: url, atomically: true, encoding: .utf8) } catch { NSSound.beep() }
    }

    /// Herramienta armada: cada selección de texto (o clic, con la nota) crea una anotación. nil = solo leer.
    var armed: AnnotationKind? { didSet { pdfView?.armedTool = armed; allViews().forEach { $0.armedTool = armed }; NotificationCenter.default.post(name: .annotationToolChanged, object: self) } }
    var undoManager: UndoManager? { window?.undoManager }

    init(pdfView: ReaderPDFView, window: NSWindow, docID: String, sourceURL: URL) {
        self.pdfView = pdfView; self.window = window; self.docID = docID; self.sourceURL = sourceURL
        store = AnnotationStore(documentID: docID)
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(externalChange(_:)), name: .annotationsChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(scaleChanged(_:)), name: .PDFViewScaleChanged, object: nil)
        reload()
    }

    /// Apunta el controlador al visor del panel que va a manejar el siguiente evento (selección, nota, menú).
    func attach(to view: ReaderPDFView) { pdfView = view }

    @objc private func externalChange(_ n: Notification) {
        if (n.object as? String) == docID { reload() }
    }

    /// Zoom con el que se dimensionan los iconos de nota (el del último visor que cambió de escala).
    private var noteScale: CGFloat = 1

    /// El icono de la nota mide 20 pt en pantalla con cualquier zoom: al cambiar la escala se reajusta su caja.
    @objc private func scaleChanged(_ n: Notification) {
        guard let v = n.object as? ReaderPDFView, v === pdfView || allViews().contains(where: { $0 === v }),
              let doc = v.document, v.scaleFactor > 0, abs(v.scaleFactor - noteScale) > 0.001,
              store.records.contains(where: { $0.kind == .note }) else { return }
        noteScale = v.scaleFactor
        let pages = AnnotationRenderer.resizeNoteIcons(store.records, in: doc, scale: noteScale)
        let views = allViews().isEmpty ? [v] : allViews()
        for i in pages { if let p = doc.page(at: i) { views.forEach { $0.annotationsChanged(on: p) } } }
    }

    func reload() {
        guard let doc = pdfView?.document else { return }
        store.reload()
        let pages = Set(store.records.map(\.page)).union(touchedPages)
        if let s = pdfView?.scaleFactor, s > 0 { noteScale = s }
        AnnotationRenderer.sync(store.records, into: doc, noteScale: noteScale)
        touchedPages = Set(store.records.map(\.page))
        let views = allViews()
        for i in pages { if let p = doc.page(at: i) { (views.isEmpty ? [pdfView].compactMap { $0 } : views).forEach { $0.annotationsChanged(on: p) } } }
        onChanged?()
    }

    private func commit() {
        reload()
        NotificationCenter.default.post(name: .annotationsChanged, object: docID)
    }

    // MARK: operaciones con deshacer
    private func add(_ rs: [AnnotationRecord], _ name: String) {
        rs.forEach { store.add($0) }; commit()
        undoManager?.registerUndo(withTarget: self) { $0.remove(rs, name) }
        undoManager?.setActionName(name)
    }

    private func remove(_ rs: [AnnotationRecord], _ name: String) {
        rs.forEach { store.remove(id: $0.id) }; commit()
        undoManager?.registerUndo(withTarget: self) { $0.add(rs, name) }
        undoManager?.setActionName(name)
    }

    private func change(_ id: UUID, _ name: String, _ mutate: @escaping (inout AnnotationRecord) -> Void) {
        guard let old = store.record(id: id) else { return }
        store.update(id: id, mutate); commit()
        undoManager?.registerUndo(withTarget: self) { me in me.change(id, name) { $0 = old } }
        undoManager?.setActionName(name)
    }

    // MARK: acciones
    func color(for kind: AnnotationKind) -> RGBA { settingsStore.load().color(for: kind) }

    /// Anota la selección actual; true si había algo que anotar.
    @discardableResult
    func annotateSelection(_ kind: AnnotationKind) -> Bool {
        guard kind != .note, let v = pdfView, let doc = v.document, let sel = v.currentSelection,
              !(sel.string ?? "").isEmpty else { return false }
        let recs = AnnotationBuilder.records(from: sel, in: doc, kind: kind, color: color(for: kind))
        guard !recs.isEmpty else { return false }
        add(recs, kind == .highlight ? L("cmd.highlight") : (kind == .underline ? L("cmd.underline") : L("cmd.strike")))
        v.clearSelection()
        return true
    }

    /// Resaltado creado desde una selección por OCR: un rectángulo por línea reconocida y el texto en el registro.
    func highlightOCR(page: Int, boxes: [CGRect], text: String) {
        guard !boxes.isEmpty else { return }
        var rec = AnnotationRecord(kind: .highlight, page: page, boxes: boxes, color: color(for: .highlight))
        rec.text = text
        add([rec], L("cmd.highlight"))
    }

    /// Crea una nota en el punto indicado y abre su editor.
    func addNote(on page: PDFPage, at point: CGPoint) {
        guard let doc = pdfView?.document else { return }
        let rec = AnnotationBuilder.noteRecord(page: doc.index(for: page), at: point, color: color(for: .note))
        add([rec], L("cmd.note"))
        editNote(id: rec.id, isNew: true)
    }

    func deleteAnnotation(id: UUID) {
        if let r = store.record(id: id) { remove([r], L("ann.delete")) }
    }

    func applyCurrentColor(to id: UUID) {
        guard let r = store.record(id: id) else { return }
        let c = color(for: r.kind)
        change(id, L("ann.changeColor")) { $0.color = c }
    }

    // MARK: editor de notas
    private let notePopover = NSPopover()
    private var editingID: UUID?, editingIsNew = false, noteView: NSTextView?

    func editNote(id: UUID, isNew: Bool = false) {
        guard let v = pdfView, let rec = store.record(id: id), let page = v.document?.page(at: rec.page),
              let box = rec.boxes.first else { return }
        editingID = id; editingIsNew = isNew
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 110))
        tv.string = rec.text; tv.font = .systemFont(ofSize: 13); tv.isRichText = false
        tv.textContainerInset = NSSize(width: 6, height: 6); tv.drawsBackground = false
        noteView = tv
        let scroll = NSScrollView(frame: tv.frame); scroll.documentView = tv; scroll.drawsBackground = false
        let vc = NSViewController(); vc.view = scroll
        notePopover.contentViewController = vc; notePopover.contentSize = scroll.frame.size
        notePopover.behavior = .transient; notePopover.delegate = self
        notePopover.show(relativeTo: v.convert(box.rect, from: page), of: v, preferredEdge: .maxX)
        notePopover.contentViewController?.view.window?.makeFirstResponder(tv)
    }

    func popoverDidClose(_ notification: Notification) {
        guard let id = editingID, let text = noteView?.string else { return }
        editingID = nil; noteView = nil
        if text.isEmpty && editingIsNew, let r = store.record(id: id) { store.remove(id: r.id); commit(); return }   // nota vacía recién creada: se descarta
        if store.record(id: id)?.text != text { change(id, L("ann.editNote")) { $0.text = text } }
    }

    // MARK: ratón
    /// Anotación propia bajo un punto de la vista (coordenadas de la vista).
    func record(at viewPoint: NSPoint) -> AnnotationRecord? {
        guard let v = pdfView, let page = v.page(for: viewPoint, nearest: false) else { return nil }
        let p = v.convert(viewPoint, to: page)
        for a in page.annotations.reversed() where a.bounds.insetBy(dx: -2, dy: -2).contains(p) {
            guard let id = AnnotationRenderer.isOurs(a), let r = store.record(id: id) else { continue }
            if r.kind == .note || r.boxes.contains(where: { $0.rect.insetBy(dx: -1, dy: -1).contains(p) }) { return r }
        }
        return nil
    }

    func contextMenu(at viewPoint: NSPoint) -> NSMenu? {
        guard let r = record(at: viewPoint) else { return nil }
        let m = NSMenu()
        if r.kind == .note { m.addItem(ActionItem(L("ann.editNoteMenu")) { [weak self] in self?.editNote(id: r.id) }) }
        m.addItem(ActionItem(L("ann.applyColor")) { [weak self] in self?.applyCurrentColor(to: r.id) })
        m.addItem(ActionItem(L("ann.delete")) { [weak self] in self?.deleteAnnotation(id: r.id) })
        return m
    }

    // MARK: exportar
    func exportCopy() {
        guard let w = window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = L("ann.pdfName", sourceURL.deletingPathExtension().lastPathComponent)
        panel.beginSheetModal(for: w) { [weak self] r in
            guard r == .OK, let url = panel.url, let self else { return }
            store.reload()
            do { try AnnotationExporter.export(source: sourceURL, records: store.records, to: url) }
            catch {
                let a = NSAlert(); a.messageText = L("ann.exportFailed"); a.informativeText = "\(error)"
                a.beginSheetModal(for: w)
            }
        }
    }
}

extension Notification.Name { static let annotationToolChanged = Notification.Name("ReaderAnnotationToolChanged") }
