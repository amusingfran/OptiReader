import AppKit
import ReaderPDF

/// Píldora flotante abajo a la derecha de cada panel: −, zoom, +, ajustar al ancho y «pág. / total».
/// Liquid Glass (`NSGlassEffectView`, cápsula) como los botones de la barra; sin esa API, una vista opaca con colores del sistema.
/// Solo se redibuja cuando cambia un valor.
final class ZoomPill: NSView {
    var onZoomOut: (() -> Void)?
    var onZoomIn: (() -> Void)?
    var onFit: (() -> Void)?
    var onPageTap: (() -> Void)?
    private let zoomLabel = NSTextField(labelWithString: "100 %")
    private let pageButton = NSButton(title: "", target: nil, action: nil)
    private var lastText = ("", "")
    private let stack = NSStackView()
    /// El vidrio solo existe en macOS 26 o posterior; si no, se dibuja la versión opaca.
    private var glass: NSView?
    private var usesGlass: Bool { glass != nil }

    override var wantsUpdateLayer: Bool { !usesGlass }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        if NSClassFromString("NSGlassEffectView") != nil {
            let g = NSGlassEffectView()
            g.autoresizingMask = [.width, .height]
            addSubview(g)
            glass = g
        } else {
            layer?.borderWidth = 0.5
            layer?.shadowOpacity = 0.18; layer?.shadowRadius = 5; layer?.shadowOffset = CGSize(width: 0, height: -1)
        }
        func button(_ symbol: String, _ tip: String, _ action: Selector) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
            b.symbolConfiguration = .init(pointSize: 12, weight: .medium, scale: .medium)
            b.isBordered = false; b.contentTintColor = .labelColor; b.toolTip = tip; b.refusesFirstResponder = true
            b.setAccessibilityLabel(tip)
            return b
        }
        zoomLabel.font = Theme.font(12, .medium, digits: true)
        zoomLabel.alignment = .center
        zoomLabel.textColor = .secondaryLabelColor
        pageButton.isBordered = false; pageButton.refusesFirstResponder = true
        pageButton.target = self; pageButton.action = #selector(pageTapped)
        pageButton.toolTip = L("cmd.goToPage")
        pageButton.font = Theme.font(12, .medium, digits: true)
        let sep = NSBox(); sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.widthAnchor.constraint(equalToConstant: 1).isActive = true; sep.heightAnchor.constraint(equalToConstant: 16).isActive = true
        zoomLabel.translatesAutoresizingMaskIntoConstraints = false
        zoomLabel.widthAnchor.constraint(equalToConstant: 46).isActive = true
        [button("minus", L("cmd.zoomOut"), #selector(outTapped)), zoomLabel, button("plus", L("cmd.zoomIn"), #selector(inTapped)),
         button("arrow.left.and.right", L("cmd.fitWidth"), #selector(fitTapped)), sep, pageButton].forEach(stack.addArrangedSubview)
        stack.orientation = .horizontal; stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        if let g = glass as? NSGlassEffectView {
            g.contentView = stack                           // el vidrio dimensiona el contenido; la píldora lo mide con `fittingSize`
        } else {
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                                         stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor)])
        }
        setAccessibilityRole(.group); setAccessibilityLabel(L("a11y.zoomPage"))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        guard !usesGlass else { return }
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.cornerRadius = bounds.height / 2
    }
    override func layout() {
        super.layout()
        if let g = glass as? NSGlassEffectView { g.frame = bounds; g.cornerRadius = bounds.height / 2 }     // cápsula
        else { layer?.cornerRadius = bounds.height / 2 }
    }

    /// Solo toca la vista si el texto cambió.
    func update(zoomPercent: Int, page: Int, pageCount: Int) {
        let t = (L("fmt.percent", zoomPercent), pageCount > 0 ? "\(page) / \(pageCount)" : "")
        guard t != lastText else { return }
        lastText = t
        zoomLabel.stringValue = t.0
        pageButton.title = t.1
        pageButton.isHidden = t.1.isEmpty
        needsLayout = true
    }

    /// Coloca la píldora en la esquina inferior derecha de `host` (sin voltear: y crece hacia arriba).
    func place(in host: NSView) {
        let s = stack.fittingSize
        frame = NSRect(x: host.bounds.width - s.width - 24, y: 16, width: s.width, height: s.height)
    }

    @objc private func outTapped() { onZoomOut?() }
    @objc private func inTapped() { onZoomIn?() }
    @objc private func fitTapped() { onFit?() }
    @objc private func pageTapped() { onPageTap?() }
}
