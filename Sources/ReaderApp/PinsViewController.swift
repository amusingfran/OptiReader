import AppKit
import PDFKit
import ReaderPDF

/// Pestaña «Pines»: recortes permanentes del libro, con título opcional y orden por arrastre.
final class PinsViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSTextFieldDelegate {
    private static let dragType = NSPasteboard.PasteboardType("local.optireader.pin-row")
    private let context: DocumentContext
    private let crops: CropCache
    private let table = NSTableView()
    private let emptyLabel = NSTextField(wrappingLabelWithString: L("pins.empty"))
    private var pins: [Pin] = []
    var onJump: ((Location) -> Void)?

    init(context: DocumentContext, crops: CropCache) {
        self.context = context; self.crops = crops
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let col = NSTableColumn(identifier: .init("c")); col.resizingMask = .autoresizingMask
        table.addTableColumn(col); table.headerView = nil
        table.dataSource = self; table.delegate = self
        table.rowHeight = 92
        table.style = .plain
        table.backgroundColor = .clear
        table.target = self; table.action = #selector(clicked); table.doubleAction = #selector(doubleClicked)
        table.registerForDraggedTypes([Self.dragType])
        table.draggingDestinationFeedbackStyle = .gap
        let menu = NSMenu(); menu.delegate = self; table.menu = menu
        let scroll = NSScrollView(); scroll.documentView = table; scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.textColor = .secondaryLabelColor; emptyLabel.font = .systemFont(ofSize: 12); emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(scroll); root.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor), scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: root.centerYAnchor, constant: -30),
            emptyLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20), emptyLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
        ])
        view = root
        NotificationCenter.default.addObserver(self, selector: #selector(notesChanged(_:)), name: .documentNotesChanged, object: context)
        reload()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func notesChanged(_ n: Notification) { reload() }

    private func reload() {
        context.pinStore?.load()
        pins = context.pinStore?.pins ?? []
        emptyLabel.isHidden = !pins.isEmpty
        table.reloadData()
    }

    // MARK: Tabla
    func numberOfRows(in tableView: NSTableView) -> Int { pins.count }

    func tableView(_ tv: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let p = pins[row]
        let cell = NSTableCellView()
        let iv = NSImageView()
        iv.imageScaling = .scaleProportionallyUpOrDown; iv.imageAlignment = .alignTopLeft
        iv.wantsLayer = true; iv.layer?.cornerRadius = 4; iv.layer?.masksToBounds = true
        iv.layer?.borderWidth = 0.5; iv.layer?.borderColor = NSColor.separatorColor.cgColor
        iv.image = crops.image(document: context.document, page: p.page, rect: p.rect.rect)       // solo las filas visibles se piden
        let title = NSTextField(labelWithString: p.caption ?? L("pins.untitled"))
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.textColor = p.caption == nil ? .secondaryLabelColor : .labelColor
        title.lineBreakMode = .byTruncatingTail
        title.delegate = self; title.identifier = .init(p.id)
        let sub = NSTextField(labelWithString: L("md.page", p.page + 1))
        sub.font = .systemFont(ofSize: 11); sub.textColor = .secondaryLabelColor
        [iv, title, sub].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview($0) }
        cell.textField = title
        NSLayoutConstraint.activate([
            iv.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 10),
            iv.topAnchor.constraint(equalTo: cell.topAnchor, constant: 6), iv.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -6),
            iv.widthAnchor.constraint(equalToConstant: 120),
            title.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 10), title.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
            title.topAnchor.constraint(equalTo: cell.topAnchor, constant: 10),
            sub.leadingAnchor.constraint(equalTo: title.leadingAnchor), sub.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
        ])
        return cell
    }

    @objc private func clicked() {
        guard table.clickedRow >= 0, table.clickedRow < pins.count else { return }
        jump(to: pins[table.clickedRow])
    }
    private func jump(to p: Pin) { onJump?(Location(page: p.page, x: p.rect.x, y: p.rect.y + p.rect.h)) }

    // MARK: Renombrar (doble clic o menú)
    @objc private func doubleClicked() { if table.clickedRow >= 0 { beginRename(row: table.clickedRow) } }

    private func beginRename(row: Int) {
        guard let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView, let f = cell.textField else { return }
        f.isEditable = true
        if pins[row].caption == nil { f.stringValue = "" }
        view.window?.makeFirstResponder(f)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let f = obj.object as? NSTextField, let id = f.identifier?.rawValue else { return }
        f.isEditable = false
        context.pinStore?.rename(id: id, caption: f.stringValue)
        reload()
    }

    // MARK: Orden por arrastre
    func tableView(_ tv: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem(); item.setString(String(row), forType: Self.dragType); return item
    }
    func tableView(_ tv: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        op == .above ? .move : []
    }
    func tableView(_ tv: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation op: NSTableView.DropOperation) -> Bool {
        guard let s = info.draggingPasteboard.string(forType: Self.dragType), let from = Int(s), from != row else { return false }
        context.pinStore?.move(from: from, to: from < row ? row - 1 : row)
        reload()
        return true
    }

    // MARK: Menú contextual
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = table.clickedRow
        guard row >= 0, row < pins.count else { return }
        let p = pins[row]
        menu.addItem(ActionItem(L("pins.insert")) { [weak self] in self?.context.appendToNotes(NotesSyntax.pinLine(p.id)) })
        menu.addItem(ActionItem(L("pins.rename")) { [weak self] in self?.beginRename(row: row) })
        menu.addItem(.separator())
        menu.addItem(ActionItem(L("pins.delete")) { [weak self] in
            guard let self else { return }
            self.context.pinStore?.remove(id: p.id)
            NotificationCenter.default.post(name: .documentNotesChanged, object: self.context)
        })
    }
}
