import AppKit
import PDFKit
import ReaderPDF

/// Barra lateral: miniaturas, índice de temas (solo si el PDF lo trae) y anotaciones.
final class SidebarViewController: NSViewController {
    let outlineVC = OutlineViewController()
    let thumbs = ThumbnailListViewController()
    let annotationsVC = AnnotationListViewController()
    private let prefs = SidebarPreferences()
    private(set) var mode: SidebarMode = .thumbnails

    override func loadView() {
        let root = NSView()
        addChild(outlineVC); addChild(thumbs); addChild(annotationsVC)
        thumbs.view.translatesAutoresizingMaskIntoConstraints = false
        outlineVC.view.translatesAutoresizingMaskIntoConstraints = false
        annotationsVC.view.translatesAutoresizingMaskIntoConstraints = false
        [thumbs.view, outlineVC.view, annotationsVC.view].forEach(root.addSubview)
        NSLayoutConstraint.activate([
            thumbs.view.topAnchor.constraint(equalTo: root.topAnchor),
            outlineVC.view.topAnchor.constraint(equalTo: root.topAnchor),
            annotationsVC.view.topAnchor.constraint(equalTo: root.topAnchor),
        ])
        for v in [thumbs.view, outlineVC.view, annotationsVC.view] {
            v.leadingAnchor.constraint(equalTo: root.leadingAnchor).isActive = true
            v.trailingAnchor.constraint(equalTo: root.trailingAnchor).isActive = true
            v.bottomAnchor.constraint(equalTo: root.bottomAnchor).isActive = true
        }
        view = root
    }

    /// Llamar con el PDF ya cargado.
    func configure(pdfView: PDFView, url: URL, outline: PDFOutline?) {
        loadViewIfNeeded()
        thumbs.configure(pdfView: pdfView, url: url)
        outlineVC.set(outline: outline)
        if configured {                     // otro documento: se conserva la pestaña si sigue disponible
            show(SidebarPreferences.availableModes(hasOutline: hasOutline).contains(mode) ? mode : .thumbnails, remember: false)
        } else {
            show(SidebarPreferences.initialMode(stored: prefs.stored, hasOutline: outlineVC.hasOutline), remember: false)
        }
        configured = true
    }
    private var configured = false

    /// Mismo documento en otro panel: solo cambia el visor que siguen las miniaturas.
    func retarget(pdfView: PDFView) { thumbs.retarget(pdfView: pdfView) }

    var hasOutline: Bool { outlineVC.hasOutline }

    func show(_ m: SidebarMode, remember: Bool = true) {
        guard SidebarPreferences.availableModes(hasOutline: hasOutline).contains(m) else { return }
        let changed = configured && mode != m
        mode = m
        thumbs.view.isHidden = (m != .thumbnails)
        outlineVC.view.isHidden = (m != .outline)
        annotationsVC.view.isHidden = (m != .annotations)
        if changed { Theme.revealPanel(view) }
        if remember { prefs.stored = m }
    }

}
