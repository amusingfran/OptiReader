import AppKit
import PDFKit
import ReaderPDF

/// Markdown ligero para el panel: líneas (citas `>`, títulos `#`, listas, pines) y estilo en línea con `AttributedString(markdown:)`.
enum NotesRender {
    static func attributed(_ md: String, base: NSFont, color: NSColor = .labelColor, pin: (String) -> NSAttributedString?) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let lines = md.components(separatedBy: "\n")
        for (i, raw) in lines.enumerated() {
            let ps = NSMutableParagraphStyle(); ps.paragraphSpacing = 3
            var line = raw, font = base, col = color
            if let id = NotesSyntax.pinID(inLine: raw), let a = pin(id) {
                let m = NSMutableAttributedString(attributedString: a); m.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: m.length))
                out.append(m)
                if i < lines.count - 1 { out.append(NSAttributedString(string: "\n")) }
                continue
            }
            if line.hasPrefix("> ") || line == ">" {
                line = String(line.dropFirst(2)); ps.firstLineHeadIndent = 10; ps.headIndent = 10; col = .secondaryLabelColor
            } else if let h = line.firstIndex(where: { $0 != "#" }), h != line.startIndex, line[h] == " ", line.distance(from: line.startIndex, to: h) <= 6 {
                line = String(line[line.index(after: h)...]); font = .systemFont(ofSize: base.pointSize + 2, weight: .semibold)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = "•  " + line.dropFirst(2); ps.headIndent = 14
            }
            let a = (try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(line)
            let ns = NSMutableAttributedString(attributedString: (try? NSAttributedString(a, including: \.appKit)) ?? NSAttributedString(string: line))
            let full = NSRange(location: 0, length: ns.length)
            ns.addAttributes([.font: font, .foregroundColor: col, .paragraphStyle: ps], range: full)
            ns.enumerateAttribute(NSAttributedString.Key("NSInlinePresentationIntent"), in: full) { v, r, _ in
                guard let raw = v as? Int else { return }
                var traits: NSFontDescriptor.SymbolicTraits = []
                if raw & 1 != 0 { traits.insert(.italic) }
                if raw & 2 != 0 { traits.insert(.bold) }
                if raw & 4 != 0 { ns.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: font.pointSize - 1, weight: .regular), range: r) }
                else if !traits.isEmpty { ns.addAttribute(.font, value: NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font, range: r) }
            }
            out.append(ns)
            if i < lines.count - 1 { out.append(NSAttributedString(string: "\n")) }
        }
        return out
    }
}

/// Pestaña «Notas»: resumen libre del libro y una entrada por anotación, en orden de página.
final class NotesViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    private struct Entry { let rec: AnnotationRecord; let quote: String; let colorName: String }

    private let context: DocumentContext
    private let crops: CropCache
    var onJump: ((Location) -> Void)?

    // Resumen
    private let summaryText = NSTextView()
    private let summaryButton = NSButton(title: L("notes.edit"), target: nil, action: nil)
    private var editingSummary = false
    private var editBase = ""
    // Entradas
    private let table = NSTableView()
    private let search = NSSearchField()
    private let chips = NSStackView()
    private var entries: [Entry] = []
    private var shown: [Entry] = []
    private var colorFilter = Set<String>()
    private var query = ""
    private var comments: [String: String] = [:]
    private var editingID: String?
    private var commentDraft = ""
    private let emptyLabel = NSTextField(wrappingLabelWithString: L("notes.empty"))

    init(context: DocumentContext, crops: CropCache) {
        self.context = context; self.crops = crops
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: Vista
    override func loadView() {
        // Resumen (arriba)
        let head = NSTextField(labelWithString: L("notes.summary")); head.font = .systemFont(ofSize: 12, weight: .semibold)
        summaryButton.bezelStyle = .accessoryBarAction; summaryButton.controlSize = .small
        summaryButton.target = self; summaryButton.action = #selector(toggleSummaryEdit)
        summaryText.isRichText = false; summaryText.allowsUndo = true; summaryText.drawsBackground = false
        summaryText.textContainerInset = NSSize(width: 4, height: 4); summaryText.isEditable = false; summaryText.isSelectable = true
        summaryText.isAutomaticQuoteSubstitutionEnabled = false; summaryText.isAutomaticDashSubstitutionEnabled = false
        summaryText.delegate = self
        summaryText.isVerticallyResizable = true; summaryText.autoresizingMask = [.width]
        summaryText.textContainer?.widthTracksTextView = true
        let sScroll = NSScrollView(); sScroll.documentView = summaryText; sScroll.hasVerticalScroller = true; sScroll.drawsBackground = false
        sScroll.borderType = .noBorder
        let top = NSView()
        [head, summaryButton, sScroll].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; top.addSubview($0) }
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: top.topAnchor, constant: 2), head.leadingAnchor.constraint(equalTo: top.leadingAnchor, constant: 12),
            summaryButton.centerYAnchor.constraint(equalTo: head.centerYAnchor), summaryButton.trailingAnchor.constraint(equalTo: top.trailingAnchor, constant: -10),
            sScroll.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 4), sScroll.bottomAnchor.constraint(equalTo: top.bottomAnchor),
            sScroll.leadingAnchor.constraint(equalTo: top.leadingAnchor, constant: 8), sScroll.trailingAnchor.constraint(equalTo: top.trailingAnchor, constant: -8),
            top.heightAnchor.constraint(greaterThanOrEqualToConstant: 90),
        ])

        // Entradas (abajo): búsqueda + exportar, chips de color y tabla
        search.placeholderString = L("notes.search"); search.controlSize = .small
        search.target = self; search.action = #selector(searchChanged); search.sendsSearchStringImmediately = true
        let export = NSButton(title: L("notes.export"), target: self, action: #selector(exportMarkdown))
        export.bezelStyle = .accessoryBarAction; export.controlSize = .small
        chips.orientation = .horizontal; chips.spacing = 4
        let bar = NSStackView(views: [search, export]); bar.spacing = 6
        let col = NSTableColumn(identifier: .init("c")); col.resizingMask = .autoresizingMask
        table.addTableColumn(col); table.headerView = nil
        table.dataSource = self; table.delegate = self
        table.usesAutomaticRowHeights = true
        table.style = .plain; table.backgroundColor = .clear
        table.target = self; table.action = #selector(clicked)
        let eScroll = NSScrollView(); eScroll.documentView = table; eScroll.hasVerticalScroller = true; eScroll.drawsBackground = false
        emptyLabel.textColor = .secondaryLabelColor; emptyLabel.font = .systemFont(ofSize: 12); emptyLabel.alignment = .center
        let bottom = NSView()
        [bar, chips, eScroll, emptyLabel].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; bottom.addSubview($0) }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: bottom.topAnchor, constant: 6),
            bar.leadingAnchor.constraint(equalTo: bottom.leadingAnchor, constant: 10), bar.trailingAnchor.constraint(equalTo: bottom.trailingAnchor, constant: -10),
            chips.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 6), chips.leadingAnchor.constraint(equalTo: bottom.leadingAnchor, constant: 10),
            chips.heightAnchor.constraint(equalToConstant: 18),
            eScroll.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: 6), eScroll.bottomAnchor.constraint(equalTo: bottom.bottomAnchor),
            eScroll.leadingAnchor.constraint(equalTo: bottom.leadingAnchor), eScroll.trailingAnchor.constraint(equalTo: bottom.trailingAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: eScroll.centerXAnchor), emptyLabel.centerYAnchor.constraint(equalTo: eScroll.centerYAnchor),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualTo: eScroll.widthAnchor, constant: -30),
        ])

        let split = NSSplitView(); split.isVertical = false; split.dividerStyle = .thin
        split.addArrangedSubview(top); split.addArrangedSubview(bottom)
        split.setHoldingPriority(.init(260), forSubviewAt: 0)
        split.autosaveName = "reader.notesSplit"
        view = split
        NotificationCenter.default.addObserver(self, selector: #selector(notesChanged(_:)), name: .documentNotesChanged, object: context)
        context.notesStore?.load()
        reloadSummary()
        reloadEntries()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if let s = view as? NSSplitView, s.subviews.count == 2, s.subviews[0].frame.height < 90 { s.setPosition(160, ofDividerAt: 0) }
    }

    @objc private func notesChanged(_ n: Notification) {
        context.notesStore?.load()
        if editingSummary {
            // Alguien añadió texto (p. ej. «Citar en notas») mientras se editaba: se agrega al borrador sin perderlo.
            let new = context.notesStore?.notes.summary ?? ""
            let extra = new.dropFirst(new.commonPrefix(with: editBase).count)
            if !extra.isEmpty { summaryText.string += String(extra) }
            editBase = new
            return
        }
        reloadSummary()
        reloadEntries()
    }

    // MARK: Resumen
    private var pinWidth: CGFloat { max(120, min(320, summaryText.bounds.width - 24)) }

    private func pinAttachment(_ id: String) -> NSAttributedString? {
        context.pinStore?.load()
        guard let p = context.pinStore?.pin(id: id),
              let img = crops.image(document: context.document, page: p.page, rect: p.rect.rect), img.size.width > 0 else { return nil }
        let k = min(1, pinWidth / img.size.width)
        let att = NSTextAttachment(); att.image = img
        att.bounds = CGRect(x: 0, y: 0, width: img.size.width * k, height: img.size.height * k)
        let s = NSMutableAttributedString(attributedString: NSAttributedString(attachment: att))
        if let u = DeepLink.make(path: context.url.path, page: p.page, x: p.rect.x, y: p.rect.y + p.rect.h) {
            s.addAttribute(.link, value: u, range: NSRange(location: 0, length: s.length))
        }
        return s
    }

    private func reloadSummary() {
        let md = context.notesStore?.notes.summary ?? ""
        summaryButton.title = editingSummary ? L("notes.done") : L("notes.edit")
        if editingSummary {
            editBase = md
            summaryText.isEditable = true; summaryText.font = .systemFont(ofSize: 13); summaryText.textColor = .labelColor
            summaryText.string = md
        } else {
            summaryText.isEditable = false
            if md.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                summaryText.textStorage?.setAttributedString(NSAttributedString(string: L("notes.noSummary"),
                    attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]))
            } else {
                summaryText.textStorage?.setAttributedString(NotesRender.attributed(md, base: .systemFont(ofSize: 13)) { [weak self] in self?.pinAttachment($0) })
            }
        }
    }

    @objc private func toggleSummaryEdit() {
        if editingSummary { commitSummary() } else { editingSummary = true; reloadSummary(); view.window?.makeFirstResponder(summaryText) }
    }

    private func commitSummary() {
        guard editingSummary else { return }
        context.notesStore?.setSummary(summaryText.string)
        editingSummary = false
        reloadSummary()
    }

    /// Guarda lo que se esté escribiendo (resumen o comentario). Se llama al cerrar el panel o cambiar de documento.
    func saveEdits() {
        commitSummary()
        if let id = editingID { saveComment(id: id, text: commentDraft); editingID = nil }
    }

    func textDidChange(_ n: Notification) {
        if let tv = n.object as? NSTextView, tv.identifier?.rawValue == "comment" { commentDraft = tv.string }
    }

    func textView(_ tv: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool {
        let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
        guard let url, let d = DeepLink.parse(url) else { return false }
        if d.path == context.url.path { onJump?(d.location); return true }
        return false                                  // otro PDF: lo abre el sistema con el esquema optireader://
    }

    // MARK: Entradas
    /// Texto bajo una anotación, completo (el del panel lateral se corta a 160 caracteres).
    /// Citas ya extraídas, por anotación y geometría: al recargar (cada edición) solo se calculan las nuevas
    /// o las que cambiaron de sitio, no todas otra vez con PDFKit en el hilo principal.
    private var quoteCache: [String: String] = [:]
    private func quote(_ r: AnnotationRecord) -> String {
        if r.kind == .note { return r.text }
        let key = "\(r.id.uuidString)|\(r.page)|\(r.boxes.map { "\($0.x),\($0.y),\($0.w),\($0.h)" }.joined(separator: ";"))"
        if let q = quoteCache[key] { return q }
        var q = extractQuote(r)
        // Escaneados: texto guardado al resaltar con OCR o, si no, el OCR ya en caché (el panel nunca lanza OCR)
        if q.isEmpty, !r.text.isEmpty { q = Self.clip(r.text) }
        if q.isEmpty, let lines = context.ocr.cachedLines(for: r.page), let u = NotesSyntax.union(r) { q = Self.clip(OCRText.text(in: u, lines: lines)) }
        if !q.isEmpty { if quoteCache.count >= 400 { quoteCache.removeAll() }; quoteCache[key] = q }
        return q
    }
    private static func clip(_ t: String) -> String { t.count > 600 ? String(t.prefix(600)) + "…" : t }
    private func extractQuote(_ r: AnnotationRecord) -> String {
        guard let page = context.document.page(at: r.page), let u = NotesSyntax.union(r),
              let s = page.selection(for: u.insetBy(dx: 1, dy: 2))?.string else { return "" }
        let t = s.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return t.count > 600 ? String(t.prefix(600)) + "…" : t
    }

    func reloadEntries() {
        guard isViewLoaded else { return }
        let recs = (context.annotations?.records ?? []).sorted(by: NotesSyntax.readingOrder)
        entries = recs.map { Entry(rec: $0, quote: quote($0), colorName: AnnotationMarkdown.colorName($0.color)) }
        comments = context.notesStore?.notes.comments ?? [:]
        rebuildChips()
        applyFilter()
    }

    private func applyFilter() {
        let q = query.lowercased()
        shown = entries.filter { e in
            (colorFilter.isEmpty || colorFilter.contains(e.colorName))
                && (q.isEmpty || e.quote.lowercased().contains(q) || (comments[e.rec.id.uuidString] ?? "").lowercased().contains(q)
                    || e.rec.text.lowercased().contains(q))
        }
        emptyLabel.isHidden = !shown.isEmpty
        emptyLabel.stringValue = entries.isEmpty ? L("notes.empty") : L("notes.noMatch")
        table.reloadData()
    }

    @objc private func searchChanged() { query = search.stringValue; applyFilter() }

    private func rebuildChips() {
        chips.arrangedSubviews.forEach { chips.removeArrangedSubview($0); $0.removeFromSuperview() }
        var seen = Set<String>()
        for e in entries where seen.insert(e.colorName).inserted {
            let c = e.rec.color
            let on = colorFilter.contains(e.colorName)
            let color = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
            let img = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { r in
                color.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: on ? 2 : 3, dy: on ? 2 : 3)).fill()
                if on { NSColor.labelColor.setStroke(); let p = NSBezierPath(ovalIn: r.insetBy(dx: 0.75, dy: 0.75)); p.lineWidth = 1.5; p.stroke() }
                return true
            }
            let b = NSButton(image: img, target: self, action: #selector(chipTapped(_:)))
            b.isBordered = false; b.toolTip = e.colorName; b.identifier = .init(e.colorName)
            b.widthAnchor.constraint(equalToConstant: 18).isActive = true
            chips.addArrangedSubview(b)
        }
        chips.isHidden = chips.arrangedSubviews.isEmpty
    }

    @objc private func chipTapped(_ b: NSButton) {
        guard let n = b.identifier?.rawValue else { return }
        if !colorFilter.insert(n).inserted { colorFilter.remove(n) }
        rebuildChips(); applyFilter()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tv: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let e = shown[row], id = e.rec.id.uuidString
        let cell = NSTableCellView()
        let c = e.rec.color
        let bar = NSView(); bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1).cgColor; bar.layer?.cornerRadius = 2

        let head = NSTextField(labelWithString: e.rec.kind == .note ? L("notes.entryHeadNote", e.rec.page + 1, e.colorName) : L("notes.entryHead", e.rec.page + 1, e.colorName))
        head.font = .systemFont(ofSize: 11, weight: .medium); head.textColor = .secondaryLabelColor
        var views: [NSView] = [head]

        if e.rec.kind == .note || !e.quote.isEmpty {
            let q = NSTextField(wrappingLabelWithString: e.rec.kind == .note ? "✎ \(e.quote)" : e.quote)
            q.font = .systemFont(ofSize: 12); q.maximumNumberOfLines = 8; q.lineBreakMode = .byTruncatingTail
            views.append(q)
        } else if let u = NotesSyntax.union(e.rec), let img = crops.image(document: context.document, page: e.rec.page, rect: u.insetBy(dx: -4, dy: -4)) {
            let iv = NSImageView(); iv.image = img; iv.imageScaling = .scaleProportionallyUpOrDown; iv.imageAlignment = .alignLeft
            iv.wantsLayer = true; iv.layer?.borderWidth = 0.5; iv.layer?.borderColor = NSColor.separatorColor.cgColor
            iv.heightAnchor.constraint(equalTo: iv.widthAnchor, multiplier: img.size.height / max(img.size.width, 1)).with(priority: .init(740))
            iv.heightAnchor.constraint(lessThanOrEqualToConstant: 140).isActive = true
            iv.setContentCompressionResistancePriority(.init(250), for: .vertical)
            views.append(iv)
        }
        if e.rec.kind != .note, !e.rec.text.isEmpty {
            let n = NSTextField(wrappingLabelWithString: "✎ \(e.rec.text)"); n.font = .systemFont(ofSize: 12); n.textColor = .secondaryLabelColor
            views.append(n)
        }
        // Comentario: Markdown renderizado o editor
        if editingID == id {
            let tv = NSTextView(); tv.isRichText = false; tv.allowsUndo = true; tv.font = .systemFont(ofSize: 12)
            tv.string = commentDraft; tv.delegate = self; tv.identifier = .init("comment")
            tv.isAutomaticQuoteSubstitutionEnabled = false; tv.isAutomaticDashSubstitutionEnabled = false
            tv.isVerticallyResizable = true; tv.autoresizingMask = [.width]; tv.textContainer?.widthTracksTextView = true
            tv.textContainerInset = NSSize(width: 3, height: 3)
            let sc = NSScrollView(); sc.documentView = tv; sc.hasVerticalScroller = true; sc.borderType = .bezelBorder
            sc.heightAnchor.constraint(equalToConstant: 76).isActive = true
            views.append(sc)
            views.append(link(L("notes.done"), #selector(commentDone(_:)), id))
        } else {
            if let t = comments[id], !t.isEmpty {
                let l = NSTextField(wrappingLabelWithString: "")
                l.allowsEditingTextAttributes = true; l.isSelectable = true
                l.attributedStringValue = NotesRender.attributed(t, base: .systemFont(ofSize: 12)) { _ in nil }
                views.append(l)
            }
            views.append(link(comments[id] == nil ? L("notes.addComment") : L("notes.editComment"), #selector(commentEdit(_:)), id))
        }

        let stack = NSStackView(views: views); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 4
        [bar, stack].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; cell.addSubview($0) }
        var cs: [NSLayoutConstraint] = [
            bar.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 10), bar.widthAnchor.constraint(equalToConstant: 4),
            bar.topAnchor.constraint(equalTo: cell.topAnchor, constant: 8), bar.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 8), stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: cell.topAnchor, constant: 8), stack.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -8),
        ]
        for v in views where !(v is NSButton) { cs.append(v.widthAnchor.constraint(equalTo: stack.widthAnchor)) }
        NSLayoutConstraint.activate(cs)
        return cell
    }

    private func link(_ title: String, _ action: Selector, _ id: String) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false; b.font = .systemFont(ofSize: 11); b.contentTintColor = .controlAccentColor; b.identifier = .init(id)
        return b
    }

    @objc private func clicked() {
        guard table.clickedRow >= 0, table.clickedRow < shown.count, let b = shown[table.clickedRow].rec.boxes.first else { return }
        onJump?(Location(page: shown[table.clickedRow].rec.page, x: b.x, y: b.y + b.h))
    }

    // MARK: Comentarios
    @objc private func commentEdit(_ b: NSButton) {
        guard let id = b.identifier?.rawValue else { return }
        if let prev = editingID, prev != id { saveComment(id: prev, text: commentDraft) }
        editingID = id; commentDraft = comments[id] ?? ""
        table.reloadData()
        DispatchQueue.main.async { [weak self] in
            guard let self, let row = self.shown.firstIndex(where: { $0.rec.id.uuidString == id }),
                  let cell = self.table.view(atColumn: 0, row: row, makeIfNecessary: false) else { return }
            if let tv = Self.findTextView(in: cell) { self.view.window?.makeFirstResponder(tv) }
        }
    }

    private static func findTextView(in v: NSView) -> NSTextView? {
        if let t = v as? NSTextView { return t }
        for s in v.subviews { if let t = findTextView(in: s) { return t } }
        return nil
    }

    @objc private func commentDone(_ b: NSButton) {
        guard let id = b.identifier?.rawValue, editingID == id else { return }
        editingID = nil
        saveComment(id: id, text: commentDraft)
        table.reloadData()
    }

    private func saveComment(id: String, text: String) {
        context.notesStore?.setComment(id: id, text: text)
        comments = context.notesStore?.notes.comments ?? [:]
    }

    // MARK: Exportar
    @objc private func exportMarkdown() {
        saveEdits()
        context.notesStore?.load(); context.pinStore?.load()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        let base = context.url.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = L("notes.fileName", base)
        let recs = context.annotations?.records ?? []
        var merged = context.notesStore?.notes.comments ?? [:]
        for r in recs where !r.text.isEmpty && r.kind != .note {            // la nota propia de la anotación va antes del comentario
            let own = "✎ \(r.text)", id = r.id.uuidString
            merged[id] = merged[id].map { own + "\n\n" + $0 } ?? own
        }
        let md = NotesMarkdown.export(title: base, fileURL: context.url.path, summary: context.notesStore?.notes.summary ?? "",
                                      annotations: recs, comments: merged, pins: context.pinStore?.pins ?? []) { [weak self] in self?.quote($0) ?? "" }
        let write: (NSApplication.ModalResponse) -> Void = { r in
            guard r == .OK, let url = panel.url else { return }
            do { try md.write(to: url, atomically: true, encoding: .utf8) } catch { NSSound.beep() }
        }
        if let w = view.window { panel.beginSheetModal(for: w, completionHandler: write) } else { write(panel.runModal()) }
    }
}

private extension NSLayoutConstraint {
    @discardableResult func with(priority p: NSLayoutConstraint.Priority) -> NSLayoutConstraint { priority = p; isActive = true; return self }
}
