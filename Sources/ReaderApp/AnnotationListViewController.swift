import AppKit
import PDFKit
import ReaderPDF

/// Panel lateral con el resumen de anotaciones, agrupadas por color (la categoría semántica) y ordenadas por página.
final class AnnotationListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private enum Row { case header(String, RGBA, Int); case item(AnnotationRecord, String) }
    private let table = NSTableView()
    private var rows: [Row] = []
    var onSelect: ((AnnotationRecord) -> Void)?

    override func loadView() {
        let col = NSTableColumn(identifier: .init("c")); col.resizingMask = .autoresizingMask
        table.addTableColumn(col); table.headerView = nil
        table.dataSource = self; table.delegate = self
        table.usesAutomaticRowHeights = true
        table.style = .sourceList
        table.target = self; table.action = #selector(clicked)
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true
        view = scroll
    }

    /// `snippet` entrega el texto bajo la anotación (se calcula aquí, una vez por recarga).
    func set(records: [AnnotationRecord], snippet: (AnnotationRecord) -> String) {
        loadViewIfNeeded()
        let groups = Dictionary(grouping: records) { AnnotationMarkdown.colorName($0.color) }
        rows = []
        for name in groups.keys.sorted() {
            let rs = groups[name]!.sorted { ($0.page, -($0.boxes.first?.y ?? 0)) < ($1.page, -($1.boxes.first?.y ?? 0)) }
            rows.append(.header(name, rs[0].color, rs.count))
            rows += rs.map { .item($0, snippet($0)) }
        }
        table.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { if case .header = rows[row] { return true }; return false }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { if case .item = rows[row] { return true }; return false }

    func tableView(_ tv: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let label = NSTextField(wrappingLabelWithString: "")
        label.translatesAutoresizingMaskIntoConstraints = false
        label.maximumNumberOfLines = 4
        cell.addSubview(label); cell.textField = label
        switch rows[row] {
        case .header(let name, let c, let n):
            label.stringValue = "● \(name) (\(n))"
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
        case .item(let r, let snip):
            let note = (r.text.isEmpty || r.kind != .note) ? "" : "\n✎ \(r.text)"
            label.stringValue = "\(L("md.pageShort", r.page + 1)) — \(snip.isEmpty ? L(["highlight": "cmd.highlight", "underline": "cmd.underline", "strikeOut": "cmd.strike", "note": "cmd.note"][r.kind.rawValue] ?? "cmd.note") : snip)\(note)"
            label.font = .systemFont(ofSize: 12)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: cell.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -4),
        ])
        return cell
    }

    @objc private func clicked() {
        guard table.clickedRow >= 0, case .item(let r, _) = rows[table.clickedRow] else { return }
        onSelect?(r)
    }
}
