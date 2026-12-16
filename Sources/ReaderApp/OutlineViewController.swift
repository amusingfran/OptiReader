import AppKit
import PDFKit

/// Índice (outline) del PDF en una barra lateral.
final class OutlineViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let outlineView = NSOutlineView()
    private var root: PDFOutline?
    var onSelect: ((PDFDestination) -> Void)?

    override func loadView() {
        let col = NSTableColumn(identifier: .init("c"))
        outlineView.addTableColumn(col)
        outlineView.outlineTableColumn = col
        outlineView.headerView = nil
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.target = self
        outlineView.action = #selector(clicked)
        let scroll = NSScrollView()
        scroll.documentView = outlineView
        scroll.hasVerticalScroller = true
        view = scroll
    }

    func set(outline: PDFOutline?) { root = outline; outlineView.reloadData() }
    var hasOutline: Bool { (root?.numberOfChildren ?? 0) > 0 }

    @objc private func clicked() {
        if let o = outlineView.item(atRow: outlineView.clickedRow) as? PDFOutline, let d = o.destination { onSelect?(d) }
    }

    func outlineView(_ ov: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        ((item as? PDFOutline) ?? root)?.numberOfChildren ?? 0
    }
    func outlineView(_ ov: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        ((item as? PDFOutline) ?? root)!.child(at: index)!
    }
    func outlineView(_ ov: NSOutlineView, isItemExpandable item: Any) -> Bool { ((item as? PDFOutline)?.numberOfChildren ?? 0) > 0 }
    func outlineView(_ ov: NSOutlineView, viewFor col: NSTableColumn?, item: Any) -> NSView? {
        // Celda con el texto centrado en vertical (alineado con el triángulo de despliegue); el margen izquierdo no cambia.
        let cell = NSTableCellView()
        let f = NSTextField(labelWithString: (item as? PDFOutline)?.label ?? "")
        f.lineBreakMode = .byTruncatingTail
        f.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(f); cell.textField = f
        NSLayoutConstraint.activate([
            f.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            f.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            f.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
