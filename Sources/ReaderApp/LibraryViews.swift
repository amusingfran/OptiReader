import AppKit
import ReaderPDF
import ReaderKit

/// AppKit trae otro `LibraryItem`: se fija el nuestro.
typealias LibraryItem = ReaderKit.LibraryItem

// Vistas de la página de biblioteca: portada (imagen o tarjeta tipográfica), celda de cuadrícula, tarjeta de «Seguir leyendo»,
// celda de lista, barra de progreso, estado vacío y contenedor que acepta PDF arrastrados.

/// Barra fina de progreso (0…1); se oculta con `value == nil`. Dibuja con colores del sistema.
final class ProgressBarView: NSView {
    var value: Double? { didSet { isHidden = value == nil; needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let v = value else { return }
        let r = bounds.height / 2
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill()
        Theme.marigold.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: max(bounds.height, bounds.width * v), height: bounds.height), xRadius: r, yRadius: r).fill()
    }
}

enum LibraryFormat {
    static let date: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none; f.doesRelativeDateFormatting = true; return f
    }()
    static func percent(_ p: Double?) -> String { p.map { L("fmt.percent", Int(($0 * 100).rounded())) } ?? "—" }
    /// Texto bajo la portada: vacío si no se ha empezado.
    static func percentOrBlank(_ p: Double?) -> String { (p ?? 0) > 0 ? percent(p) : "" }
    static func pageOf(_ it: LibraryItem) -> String {
        guard let p = it.lastPage, let n = it.pageCount else { return "" }
        return L("status.pageOf", min(p + 1, n), n)
    }
}

/// Portada tipográfica de libro (plana, sin degradados ni ruido): tela de color según el título, lomo oscuro a la izquierda,
/// título en serif (New York) lo más grande que quepa en hasta 4 líneas, autor pequeño y una línea fina. Dos composiciones (por título).
/// Se dibuja una sola vez por tamaño en una imagen que se guarda en una caché con límite de coste.
enum CoverArt {
    private static let cache: NSCache<NSString, CGImage> = { let c = NSCache<NSString, CGImage>(); c.totalCostLimit = 6 << 20; return c }()

    static func image(title: String, author: String, series: String, size: CGSize, scale: CGFloat) -> CGImage? {
        guard size.width > 8, size.height > 8 else { return nil }
        let key = "\(title)\u{1}\(author)\u{1}\(series)\u{1}\(Int(size.width))x\(Int(size.height))@\(Int(scale))" as NSString
        if let c = cache.object(forKey: key) { return c }
        let pw = Int((size.width * scale).rounded()), ph = Int((size.height * scale).rounded())
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale); ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        draw(title: title, author: author, series: series, size: size)
        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        cache.setObject(img, forKey: key, cost: pw * ph * 4)
        return img
    }

    private static func serif(_ size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    private static func draw(title: String, author: String, series: String, size: CGSize) {
        let w = size.width, h = size.height
        Theme.coverPalette[CoverPlaceholder.index(for: title, count: Theme.coverPalette.count)].setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor.black.withAlphaComponent(0.22).setFill(); NSRect(x: 0, y: 0, width: 4, height: h).fill()     // lomo
        let ink = Theme.coverInk, m = w * 0.1, x = 4 + m * 0.9, tw = w - x - m
        let para = NSMutableParagraphStyle(); para.alignment = .left; para.lineBreakMode = .byWordWrapping; para.lineHeightMultiple = 0.95
        let one = NSMutableParagraphStyle(); one.alignment = .left; one.lineBreakMode = .byTruncatingTail
        // Título: de 0,15·w a 0,09·w hasta que quepa en 4 líneas sin partir palabras.
        var fs = w * 0.15
        func measure(_ f: NSFont) -> (NSSize, Bool) {
            let r = (title as NSString).boundingRect(with: NSSize(width: tw, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
                                                     attributes: [.font: f, .paragraphStyle: para, .kern: -0.2])
            let longest = title.split(separator: " ").map { ($0 as NSString).size(withAttributes: [.font: f]).width }.max() ?? 0
            return (r.size, longest <= tw && r.height <= f.pointSize * 1.25 * 4 + 1)
        }
        while fs > w * 0.09, !measure(serif(fs)).1 { fs -= 0.5 }
        let tf = serif(fs)
        let tH = min(measure(tf).0.height, tf.pointSize * 1.25 * 4)
        let af = NSFont.systemFont(ofSize: max(7, w * 0.065), weight: .medium), aH = ceil(af.pointSize * 1.3)
        let sf = NSFont.systemFont(ofSize: max(6.5, w * 0.055), weight: .regular), sH = ceil(sf.pointSize * 1.3)
        let variantB = CoverPlaceholder.index(for: title + "·", count: 2) == 1
        let bottom = h - m - (series.isEmpty ? 0 : sH + 8)
        func text(_ s: String, _ f: NSFont, _ alpha: CGFloat, _ y: CGFloat, _ hgt: CGFloat, _ p: NSParagraphStyle, kern: CGFloat = 0) {
            (s as NSString).draw(with: NSRect(x: x, y: y, width: tw, height: hgt), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                 attributes: [.font: f, .foregroundColor: ink.withAlphaComponent(alpha), .paragraphStyle: p, .kern: kern])
        }
        func rule(_ y: CGFloat) { ink.withAlphaComponent(0.35).setFill(); NSRect(x: x, y: y.rounded(), width: tw, height: 1).fill() }
        if !author.isEmpty { text(author, af, 0.78, m, aH, one) }
        let top = author.isEmpty ? m : m + aH
        if variantB {
            let ty = max(top + 14, bottom - tH)
            rule(ty - 10)
            text(title, tf, 0.95, ty, tH, para, kern: -0.2)
        } else {
            rule(top + 8)
            text(title, tf, 0.95, top + 18, min(tH, bottom - top - 18), para, kern: -0.2)
        }
        if !series.isEmpty { text(series, sf, 0.55, h - m - sH, sH, one) }
    }
}

/// Vista de la portada tipográfica: pone la imagen cacheada del tamaño actual.
final class PlaceholderCardView: NSView {
    private var title = "", author = "", series = ""
    private var showText = true
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    func configure(title: String, author: String?, series: String?, showText: Bool) {
        self.title = title; self.author = author ?? ""; self.series = series ?? ""; self.showText = showText
        refresh()
    }
    override func layout() { super.layout(); refresh() }
    private var shownKey = ""
    private func refresh() {
        let scale = window?.backingScaleFactor ?? 2
        let key = "\(title)|\(author)|\(series)|\(showText)|\(Int(bounds.width))x\(Int(bounds.height))@\(scale)"
        guard key != shownKey else { return }
        shownKey = key
        if showText, let img = CoverArt.image(title: title, author: author, series: series, size: bounds.size, scale: scale) {
            layer?.contents = img; layer?.contentsScale = scale; layer?.backgroundColor = nil
        } else {
            layer?.contents = nil
            effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor }
        }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); shownKey = ""; refresh() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); shownKey = ""; refresh() }
}

/// Portada con esquinas redondeadas (10 pt): la imagen decodificada (cover.jpg de Calibre) encima de la tarjeta tipográfica.
/// La sombra, muy suave, solo aparece al pasar el ratón; el recorte lo hacen las capas internas para no cortarla.
final class CoverView: NSView {
    private let card = PlaceholderCardView()
    private let image = NSView()
    var selected = false { didSet { updateBorder() } }
    private var hovering = false { didSet { if oldValue != hovering { updateBorder() } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.cornerRadius = Theme.coverRadius; layer?.cornerCurve = .continuous
        for v in [card, image] { v.wantsLayer = true; v.layer?.cornerRadius = Theme.coverRadius; v.layer?.cornerCurve = .continuous; v.layer?.masksToBounds = true }
        image.layer?.contentsGravity = .resizeAspectFill; image.isHidden = true
        addSubview(card); addSubview(image)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        updateBorder()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); card.frame = bounds; image.frame = bounds }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateBorder() }
    private func updateBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderWidth = selected ? 3 : 0.5
            layer?.borderColor = (selected ? Theme.indigo : NSColor.black.withAlphaComponent(0.1)).cgColor
            layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = hovering ? 0.16 : 0
            layer?.shadowRadius = 9; layer?.shadowOffset = CGSize(width: 0, height: -3)
        }
    }
    /// `hasCover`: se espera una imagen (se ve un fondo neutro hasta que llegue); si no, la tarjeta tipográfica.
    func configure(title: String, author: String?, series: String? = nil, hasCover: Bool, keepImage: Bool = false) {
        card.configure(title: title, author: author, series: series, showText: !hasCover)
        if !keepImage { clearImage() }
    }
    func setImage(_ img: CGImage, scale: CGFloat) {
        image.layer?.contentsScale = scale; image.layer?.contents = img; image.isHidden = false
    }
    func clearImage() { image.layer?.contents = nil; image.isHidden = true }
}

/// Celda de la cuadrícula (como Apple Books): solo la portada y una línea tranquila debajo, con la barra de progreso y el porcentaje
/// o, si no se ha empezado, el autor. El título completo va en la ayuda y en la etiqueta de accesibilidad.
final class LibraryGridItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("libraryGridItem")
    /// Alto bajo la portada (hueco + una línea).
    static let textHeight: CGFloat = 30
    private let cover = CoverView(), authorLabel = NSTextField(labelWithString: "")
    private let percentLabel = NSTextField(labelWithString: ""), bar = ProgressBarView()
    private let scannedBadge = NSImageView(), notesBadge = NSImageView(), notesCount = NSTextField(labelWithString: "")
    private lazy var notesStack = NSStackView(views: [notesBadge, notesCount])
    private(set) var path = ""
    private var documentID: String?
    var request: CoverRequest?

    override func loadView() {
        let v = NSView()
        authorLabel.font = Theme.font(11, .medium); authorLabel.textColor = Theme.secondaryText; authorLabel.lineBreakMode = .byTruncatingTail
        percentLabel.font = Theme.font(11, .medium, digits: true); percentLabel.textColor = Theme.secondaryText
        percentLabel.setContentHuggingPriority(.required, for: .horizontal)
        notesCount.font = Theme.font(11, .medium, digits: true); notesCount.textColor = Theme.secondaryText
        func symbol(_ v: NSImageView, _ name: String, _ tip: String) {
            v.image = NSImage(systemSymbolName: name, accessibilityDescription: tip)
            v.symbolConfiguration = .init(pointSize: 11, weight: .regular); v.contentTintColor = Theme.secondaryText; v.toolTip = tip
        }
        symbol(scannedBadge, "doc.viewfinder", L("lib.badge.scanned")); symbol(notesBadge, "note.text", L("lib.badge.notes"))
        notesStack.spacing = 2; notesStack.toolTip = L("lib.badge.notes")
        let slot = NSView()
        for s in [bar, authorLabel] { s.translatesAutoresizingMaskIntoConstraints = false; slot.addSubview(s) }
        slot.setContentHuggingPriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: slot.leadingAnchor), bar.trailingAnchor.constraint(equalTo: slot.trailingAnchor),
            bar.centerYAnchor.constraint(equalTo: slot.centerYAnchor), bar.heightAnchor.constraint(equalToConstant: 4),
            authorLabel.leadingAnchor.constraint(equalTo: slot.leadingAnchor), authorLabel.trailingAnchor.constraint(equalTo: slot.trailingAnchor),
            authorLabel.centerYAnchor.constraint(equalTo: slot.centerYAnchor), slot.heightAnchor.constraint(equalToConstant: 16)])
        let row = NSStackView(views: [slot, percentLabel, scannedBadge, notesStack]); row.spacing = 6
        for s in [cover, row] { s.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(s) }
        NSLayoutConstraint.activate([
            cover.topAnchor.constraint(equalTo: v.topAnchor), cover.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            cover.trailingAnchor.constraint(equalTo: v.trailingAnchor), cover.heightAnchor.constraint(equalTo: cover.widthAnchor, multiplier: LibraryGridMetrics.aspect),
            row.topAnchor.constraint(equalTo: cover.bottomAnchor, constant: 8),
            row.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 1), row.trailingAnchor.constraint(equalTo: v.trailingAnchor),
        ])
        view = v
    }

    override var isSelected: Bool { didSet { cover.selected = isSelected } }

    /// Si es el mismo libro (reconfigurado al llegar sus metadatos) se conserva la portada ya decodificada y su petición.
    func configure(_ it: LibraryItem) {
        let same = path == it.path && documentID == it.documentID
        path = it.path; documentID = it.documentID
        if !same { request?.cancel(); request = nil }
        let started = (it.progress ?? 0) > 0
        authorLabel.stringValue = it.author ?? ""; authorLabel.isHidden = started
        percentLabel.stringValue = LibraryFormat.percentOrBlank(it.progress)
        bar.value = started ? it.progress : nil
        view.setAccessibilityLabel(it.title)
        scannedBadge.isHidden = it.isScanned != true
        let n = it.notesCount ?? 0
        notesStack.isHidden = n == 0; notesCount.stringValue = "\(n)"
        notesStack.toolTip = L("lib.badge.notes")
        view.toolTip = [it.title, it.author].compactMap { $0 }.joined(separator: "\n")
        cover.configure(title: it.title, author: it.author, series: it.series ?? it.publisher, hasCover: it.hasCover && it.documentID != nil, keepImage: same)
    }
    func setCover(_ img: CGImage, scale: CGFloat) { cover.setImage(img, scale: scale) }

    override func prepareForReuse() {
        super.prepareForReuse()
        request?.cancel(); request = nil; cover.clearImage(); path = ""; documentID = nil
    }
}

/// Tarjeta de «Seguir leyendo»: portada pequeña, título, «Página X de Y» y barra de progreso con porcentaje.
final class LibraryContinueCard: NSView {
    static let height: CGFloat = 108, coverWidth: CGFloat = 64
    private let cover = CoverView(), titleLabel = NSTextField(wrappingLabelWithString: ""), pageLabel = NSTextField(labelWithString: "")
    private let percentLabel = NSTextField(labelWithString: ""), bar = ProgressBarView()
    private(set) var item: LibraryItem?
    var request: CoverRequest?
    /// (modificadores del clic) → abrir; nil en el segundo argumento = clic principal.
    var onActivate: ((NSEvent.ModifierFlags) -> Void)?
    var onMenu: ((NSEvent) -> NSMenu?)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer?.cornerRadius = Theme.coverRadius; layer?.cornerCurve = .continuous
        titleLabel.font = Theme.font(13, .semibold); titleLabel.maximumNumberOfLines = 2
        titleLabel.lineBreakMode = .byWordWrapping; titleLabel.cell?.truncatesLastVisibleLine = true; titleLabel.isSelectable = false
        pageLabel.font = Theme.font(11, .medium); pageLabel.textColor = Theme.secondaryText; pageLabel.lineBreakMode = .byTruncatingTail
        percentLabel.font = Theme.font(11, .medium, digits: true); percentLabel.textColor = Theme.secondaryText
        percentLabel.setContentHuggingPriority(.required, for: .horizontal)
        for s in [cover, titleLabel, pageLabel, bar, percentLabel] { s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s) }
        NSLayoutConstraint.activate([
            cover.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6), cover.centerYAnchor.constraint(equalTo: centerYAnchor),
            cover.widthAnchor.constraint(equalToConstant: Self.coverWidth), cover.heightAnchor.constraint(equalToConstant: Self.coverWidth * LibraryGridMetrics.aspect),
            titleLabel.leadingAnchor.constraint(equalTo: cover.trailingAnchor, constant: 10), titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            pageLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor), pageLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            pageLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            bar.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor), bar.heightAnchor.constraint(equalToConstant: 4),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            percentLabel.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 8), percentLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            percentLabel.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        ])
        updateBackground()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateBackground() }
    private func updateBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderWidth = 0.5; layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    func configure(_ it: LibraryItem) {
        item = it
        titleLabel.stringValue = it.title
        pageLabel.stringValue = LibraryFormat.pageOf(it)
        percentLabel.stringValue = LibraryFormat.percent(it.progress)
        bar.value = it.progress
        toolTip = [it.title, it.author].compactMap { $0 }.joined(separator: "\n")
        cover.configure(title: it.title, author: it.author, series: it.series ?? it.publisher, hasCover: it.hasCover && it.documentID != nil)
    }
    func setCover(_ img: CGImage, scale: CGFloat) { cover.setImage(img, scale: scale) }
    func releaseCover() { request?.cancel(); request = nil; cover.clearImage() }

    override func mouseDown(with e: NSEvent) {
        if e.modifierFlags.contains(.control) { super.mouseDown(with: e); return }
        onActivate?(e.modifierFlags)
    }
    override func menu(for e: NSEvent) -> NSMenu? { onMenu?(e) }
    override var acceptsFirstResponder: Bool { false }
}

/// Celda de la lista: texto, o texto con portada pequeña de 32 × 48 pt (columna del título).
final class LibraryListCell: NSTableCellView {
    var request: CoverRequest?
    var path = ""
    let cover = CoverView()
    override func prepareForReuse() {
        super.prepareForReuse()
        request?.cancel(); request = nil; cover.clearImage(); path = ""
    }
    static func make(id: NSUserInterfaceItemIdentifier, withCover: Bool, alignment: NSTextAlignment) -> LibraryListCell {
        let c = LibraryListCell(); c.identifier = id
        let t = NSTextField(labelWithString: ""); t.lineBreakMode = .byTruncatingTail; t.alignment = alignment
        t.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(t); c.textField = t
        if withCover {
            let i = c.cover
            i.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(i)
            NSLayoutConstraint.activate([
                i.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4), i.centerYAnchor.constraint(equalTo: c.centerYAnchor),
                i.widthAnchor.constraint(equalToConstant: 32), i.heightAnchor.constraint(equalToConstant: 48),
                t.leadingAnchor.constraint(equalTo: i.trailingAnchor, constant: 8),
            ])
        } else { t.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 4).isActive = true }
        NSLayoutConstraint.activate([t.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -4), t.centerYAnchor.constraint(equalTo: c.centerYAnchor)])
        return c
    }
}

/// Cuadrícula: un clic abre (⌘-clic en pestaña nueva), Return abre, Esc limpia la búsqueda, menú contextual.
/// Las flechas las resuelve NSCollectionView.
final class LibraryCollectionView: NSCollectionView {
    var onOpenIndex: ((Int, NSEvent.ModifierFlags) -> Void)?
    var onActivate: (() -> Void)?
    var onEscape: (() -> Void)?
    var onMenu: ((NSEvent) -> NSMenu?)?
    var onWidthChange: (() -> Void)?
    override func setFrameSize(_ s: NSSize) {
        let w = frame.width
        super.setFrameSize(s)
        if s.width != w { onWidthChange?() }
    }
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 36, 76: onActivate?()
        case 53: onEscape?()
        default: super.keyDown(with: e)
        }
    }
    override func mouseDown(with e: NSEvent) {
        let ip = indexPathForItem(at: convert(e.locationInWindow, from: nil))
        guard let ip, !e.modifierFlags.contains(.control) else { super.mouseDown(with: e); return }
        selectionIndexPaths = [ip]
        onOpenIndex?(ip.item, e.modifierFlags)
    }
    override func menu(for e: NSEvent) -> NSMenu? { onMenu?(e) }
}

final class LibraryTableView: NSTableView {
    var onActivate: (() -> Void)?
    var onEscape: (() -> Void)?
    var onMenu: ((NSEvent) -> NSMenu?)?
    override func keyDown(with e: NSEvent) {
        switch e.keyCode {
        case 36, 76: onActivate?()
        case 53: onEscape?()
        default: super.keyDown(with: e)
        }
    }
    override func menu(for e: NSEvent) -> NSMenu? { onMenu?(e) }
}

/// Vista con coordenadas desde arriba (la cabecera de la página).
final class LibraryPageView: NSView {
    override var isFlipped: Bool { true }
}

/// Banda neutra a todo el ancho tras «Seguir leyendo».
final class LibraryBandView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) { NSColor.quaternarySystemFill.setFill(); bounds.fill() }
}

/// Título de sección (20 pt, negrita redondeada).
func libraryHeaderLabel(_ s: String) -> NSTextField {
    let t = NSTextField(labelWithString: s); t.font = Theme.font(20, .bold); t.textColor = .labelColor; return t
}
/// Título grande de la página (34 pt, pesado, algo apretado).
func libraryTitleLabel(_ s: String) -> NSTextField {
    let t = NSTextField(labelWithString: ""); t.textColor = .labelColor
    t.attributedStringValue = NSAttributedString(string: s, attributes: [.font: Theme.font(34, .heavy), .kern: -0.5, .foregroundColor: NSColor.labelColor])
    return t
}

/// Chips del filtro rápido (cápsulas): la seleccionada, rellena de índigo con texto blanco. Se dibuja a mano (una sola vista, sin botones).
final class ChipControl: NSControl {
    private let titles: [String]
    private let widths: [CGFloat]
    private var rects: [NSRect] = []
    private var hover: Int?
    var selectedIndex = 0 { didSet { if oldValue != selectedIndex { needsDisplay = true } } }
    private static let font = Theme.font(12, .semibold), padX: CGFloat = 11, height: CGFloat = 26, gap: CGFloat = 4

    init(titles: [String]) {
        self.titles = titles
        widths = titles.map { title in
            ceil((title as NSString).size(withAttributes: [.font: Self.font]).width) + 2 * Self.padX
        }
        super.init(frame: .zero)
        setFrameSize(fit(width: intrinsicContentSize.width))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityRole(.radioGroup)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize {
        NSSize(width: widths.reduce(0, +) + CGFloat(max(0, widths.count - 1)) * Self.gap, height: Self.height)
    }
    func fit(width: CGFloat) -> NSSize {
        let frames = LibraryGridMetrics.filterFrames(widths: widths, width: width, height: Self.height, gap: Self.gap)
        if frames != rects {
            rects = frames
            hover = nil
            needsDisplay = true
        }
        return NSSize(width: frames.map(\.maxX).max() ?? 0, height: frames.last?.maxY ?? 0)
    }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        for (i, r) in rects.enumerated() {
            let sel = i == selectedIndex
            let p = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
            if sel { Theme.indigo.setFill(); p.fill() }
            else if hover == i { NSColor.labelColor.withAlphaComponent(0.08).setFill(); p.fill() }
            let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: sel ? NSColor.white : Theme.secondaryText]
            let sz = (titles[i] as NSString).size(withAttributes: attrs)
            (titles[i] as NSString).draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
        }
    }
    private func index(at e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return rects.firstIndex { $0.contains(p) } }
    override func mouseMoved(with event: NSEvent) { let h = index(at: event); if h != hover { hover = h; needsDisplay = true } }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        guard let i = index(at: event) else { return }
        selectedIndex = i; sendAction(action, to: target)
    }
    override var acceptsFirstResponder: Bool { false }
}

/// Contenedor de la página: fondo sólido de ventana, maquetación manual y PDF arrastrados desde el Finder.
final class LibraryContentView: NSView {
    var onDropURLs: (([URL]) -> Void)?
    var onLayout: (() -> Void)?
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.libraryBackground.cgColor }
    override func layout() { super.layout(); onLayout?() }
    private func pdfs(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { $0.pathExtension.lowercased() == "pdf" }
    }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { pdfs(s).isEmpty ? [] : .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let u = pdfs(s); guard !u.isEmpty else { return false }
        onDropURLs?(u); return true
    }
}

/// Estado vacío: mensaje y dos botones.
final class LibraryEmptyView: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    var onChooseFolder: (() -> Void)?, onOpen: (() -> Void)?
    init() {
        super.init(frame: .zero)
        let icon = NSImageView(image: NSImage(systemSymbolName: "books.vertical", accessibilityDescription: nil)!)
        icon.symbolConfiguration = .init(pointSize: 44, weight: .light); icon.contentTintColor = .tertiaryLabelColor
        label.alignment = .center; label.textColor = Theme.secondaryText; label.font = Theme.font(14, .medium)
        let choose = NSButton(title: L("lib.chooseFolder"), target: self, action: #selector(chooseTapped))
        let open = NSButton(title: L("cmd.open"), target: self, action: #selector(openTapped))
        let buttons = NSStackView(views: [choose, open]); buttons.spacing = 10
        let stack = NSStackView(views: [icon, label, buttons]); stack.orientation = .vertical; stack.spacing = 14; stack.alignment = .centerX
        stack.translatesAutoresizingMaskIntoConstraints = false; addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: centerXAnchor), stack.centerYAnchor.constraint(equalTo: centerYAnchor),
                                     label.widthAnchor.constraint(lessThanOrEqualToConstant: 380)])
    }
    required init?(coder: NSCoder) { fatalError() }
    func setMessage(_ s: String) { label.stringValue = s }
    @objc private func chooseTapped() { onChooseFolder?() }
    @objc private func openTapped() { onOpen?() }
}
