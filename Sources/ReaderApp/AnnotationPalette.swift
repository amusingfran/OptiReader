import AppKit
import CoreImage
import ReaderPDF

/// Rueda de tono y saturación (el brillo y la opacidad van en deslizadores aparte).
final class ColorWheelView: NSView {
    var hue: CGFloat = 0.15 { didSet { needsDisplay = true } }
    var saturation: CGFloat = 1 { didSet { needsDisplay = true } }
    var brightness: CGFloat = 1 { didSet { needsDisplay = true } }
    var onPick: ((CGFloat, CGFloat) -> Void)?
    var onEnd: (() -> Void)?
    private var image: CGImage?

    override var isFlipped: Bool { false }
    private var radius: CGFloat { min(bounds.width, bounds.height) / 2 - 4 }
    private var center: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    private func wheelImage() -> CGImage? {
        if let i = image { return i }
        let r = radius * (window?.backingScaleFactor ?? 2)
        guard let f = CIFilter(name: "CIHueSaturationValueGradient", parameters: [
            "inputValue": 1.0, "inputRadius": r, "inputSoftness": 0.0, "inputDither": 0.0,
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!,
        ]), let out = f.outputImage else { return nil }
        image = CIContext().createCGImage(out, from: CGRect(x: 0, y: 0, width: r * 2, height: r * 2))
        return image
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let disk = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        ctx.saveGState(); ctx.addEllipse(in: disk); ctx.clip()
        if let img = wheelImage() { ctx.draw(img, in: disk) }
        ctx.setFillColor(NSColor.black.withAlphaComponent(1 - brightness).cgColor); ctx.fill(disk)   // el brillo oscurece la rueda
        ctx.restoreGState()
        ctx.setStrokeColor(NSColor.separatorColor.cgColor); ctx.strokeEllipse(in: disk)
        let a = hue * 2 * .pi, d = saturation * radius
        let m = CGRect(x: center.x + cos(a) * d - 6, y: center.y + sin(a) * d - 6, width: 12, height: 12)
        ctx.setLineWidth(2); ctx.setStrokeColor(NSColor.white.cgColor); ctx.strokeEllipse(in: m)
        ctx.setLineWidth(1); ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.6).cgColor); ctx.strokeEllipse(in: m.insetBy(dx: -1, dy: -1))
    }

    private func pick(_ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let dx = p.x - center.x, dy = p.y - center.y
        var a = atan2(dy, dx); if a < 0 { a += 2 * .pi }
        hue = a / (2 * .pi); saturation = min(hypot(dx, dy) / radius, 1)
        onPick?(hue, saturation)
    }
    override func mouseDown(with e: NSEvent) { pick(e) }
    override func mouseDragged(with e: NSEvent) { pick(e) }
    override func mouseUp(with e: NSEvent) { onEnd?() }
}

/// Paleta de anotaciones: herramienta, rueda de color, brillo, opacidad, colores fijos y recientes. Todo se guarda.
final class AnnotationPaletteViewController: NSViewController {
    private let controller: AnnotationController
    private let wheel = ColorWheelView()
    private let brightness = NSSlider(value: 1, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let opacity = NSSlider(value: 1, minValue: 0.05, maxValue: 1, target: nil, action: nil)
    private let preview = NSView()
    private let swatches = NSStackView()
    private let favButton = NSButton()
    private var tools: NSSegmentedControl!
    private var settings: AnnotationSettings
    private static let presets: [RGBA] = [
        RGBA(1, 0.92, 0), RGBA(1, 0.6, 0.1), RGBA(1, 0.25, 0.25), RGBA(0.95, 0.4, 0.8),
        RGBA(0.3, 0.55, 1), RGBA(0.2, 0.8, 0.45),
    ]
    private static let toolKinds: [AnnotationKind?] = [nil, .highlight, .underline, .strikeOut, .note]

    init(controller: AnnotationController) {
        self.controller = controller; settings = controller.settingsStore.load()
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Herramienta cuyo color se edita (sin herramienta armada, el resaltador).
    private var target: AnnotationKind { controller.armed ?? .highlight }

    override func loadView() {
        let symbols = ["cursorarrow", "highlighter", "underline", "strikethrough", "note.text"]
        let names = [L("tool.readOnly"), L("cmd.highlight"), L("cmd.underline"), L("cmd.strike"), L("cmd.note")]
        tools = NSSegmentedControl(images: symbols.enumerated().map { NSImage(systemSymbolName: $1, accessibilityDescription: names[$0])! },
                                   trackingMode: .selectOne, target: self, action: #selector(toolChanged))
        for (i, n) in names.enumerated() { tools.setToolTip(n, forSegment: i) }
        tools.selectedSegment = Self.toolKinds.firstIndex { $0 == controller.armed } ?? 0

        wheel.translatesAutoresizingMaskIntoConstraints = false
        wheel.widthAnchor.constraint(equalToConstant: 170).isActive = true
        wheel.heightAnchor.constraint(equalToConstant: 170).isActive = true
        wheel.onPick = { [weak self] h, s in self?.colorChanged(hue: h, sat: s, commit: false) }
        wheel.onEnd = { [weak self] in self?.commitRecent() }
        for (s, a) in [(brightness, #selector(sliderChanged)), (opacity, #selector(sliderChanged))] { s.target = self; s.action = a }
        preview.wantsLayer = true; preview.layer?.cornerRadius = 8; preview.layer?.borderWidth = 1
        preview.layer?.borderColor = NSColor.separatorColor.cgColor
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.heightAnchor.constraint(equalToConstant: 22).isActive = true

        func row(_ title: String, _ s: NSSlider) -> NSStackView {
            let l = NSTextField(labelWithString: title); l.font = Theme.font(11, .medium); l.textColor = .secondaryLabelColor
            l.widthAnchor.constraint(equalToConstant: 58).isActive = true
            let r = NSStackView(views: [l, s]); r.spacing = 6; return r
        }
        swatches.spacing = 6
        swatches.orientation = .vertical; swatches.alignment = .leading; swatches.spacing = 8
        favButton.bezelStyle = .circular; favButton.isBordered = true; favButton.target = self; favButton.action = #selector(toggleFavorite)
        favButton.translatesAutoresizingMaskIntoConstraints = false
        favButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let previewRow = NSStackView(views: [preview, favButton]); previewRow.spacing = 8
        let stack = NSStackView(views: [tools, wheel, row(L("pal.brightness"), brightness), row(L("pal.opacity"), opacity), previewRow, swatches])
        stack.orientation = .vertical; stack.alignment = .centerX; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.setCustomSpacing(14, after: tools)
        preview.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true

        // Vidrio líquido: el panel entero es un NSGlassEffectView que contiene los controles.
        let glass = NSGlassEffectView()
        glass.contentView = stack
        glass.cornerRadius = 18
        refreshFromSettings()
        stack.layoutSubtreeIfNeeded()
        let size = NSSize(width: max(stack.fittingSize.width, 250), height: stack.fittingSize.height)
        glass.frame = NSRect(origin: .zero, size: size)
        preferredContentSize = size
        view = glass
    }

    private var current: RGBA { settings.color(for: target) }

    private func refreshFromSettings() {
        let c = current
        let ns = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        wheel.hue = h; wheel.saturation = s; wheel.brightness = b
        brightness.doubleValue = Double(b); opacity.doubleValue = c.a
        preview.layer?.backgroundColor = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a).cgColor
        favButton.image = NSImage(systemSymbolName: settings.isFavorite(c) ? "star.fill" : "star",
                                  accessibilityDescription: L("pal.favorite"))
        favButton.toolTip = settings.isFavorite(c) ? L("pal.removeFav") : L("pal.saveFav")
        swatches.arrangedSubviews.forEach { $0.removeFromSuperview() }
        addRow(title: nil, colors: Self.presets, favorite: false)
        addRow(title: L("pal.favorites"), colors: settings.favorites, favorite: true)
        addRow(title: L("lib.recents"), colors: settings.recent, favorite: false)
    }

    /// Una fila de muestras (con título pequeño). Clic = usar el color; clic derecho = añadir/quitar de favoritos.
    private func addRow(title: String?, colors: [RGBA], favorite: Bool) {
        guard !colors.isEmpty else { return }
        let col = NSStackView(); col.orientation = .vertical; col.alignment = .leading; col.spacing = 4
        if let t = title {
            let l = NSTextField(labelWithString: t); l.font = Theme.font(10, .semibold); l.textColor = .secondaryLabelColor
            col.addArrangedSubview(l)
        }
        var line: NSStackView?
        for (i, c) in colors.enumerated() {
            if i % 8 == 0 { line = NSStackView(); line!.spacing = 6; col.addArrangedSubview(line!) }
            line!.addArrangedSubview(swatch(c, favorite: favorite))
        }
        swatches.addArrangedSubview(col)
    }

    private func swatch(_ c: RGBA, favorite: Bool) -> NSButton {
        let b = NSButton(frame: .zero)
        b.bezelStyle = .circular; b.isBordered = false; b.wantsLayer = true; b.title = ""
        b.layer?.backgroundColor = NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1).cgColor
        b.layer?.cornerRadius = 9; b.layer?.borderWidth = favorite ? 2 : 1
        b.layer?.borderColor = (favorite ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
        b.widthAnchor.constraint(equalToConstant: 18).isActive = true
        b.heightAnchor.constraint(equalToConstant: 18).isActive = true
        b.target = self; b.action = #selector(swatchClicked(_:)); b.identifier = NSUserInterfaceItemIdentifier("\(c.r),\(c.g),\(c.b)")
        b.toolTip = favorite ? L("pal.tipFav") : L("pal.tipAdd")
        let m = NSMenu()
        if favorite || settings.isFavorite(c) {
            m.addItem(ActionItem(L("pal.removeMenu")) { [weak self] in self?.removeFavorite(c) })
        } else {
            m.addItem(ActionItem(L("pal.addMenu")) { [weak self] in self?.addFavorite(c) })
        }
        b.menu = m
        return b
    }

    private func addFavorite(_ c: RGBA) {
        if !settings.addFavorite(c) { NSSound.beep() }                   // ya estaba o se llegó al tope
        controller.settingsStore.save(settings); refreshFromSettings()
    }

    private func removeFavorite(_ c: RGBA) {
        settings.removeFavorite(c); controller.settingsStore.save(settings); refreshFromSettings()
    }

    /// La estrella: guarda el color actual como favorito o lo quita si ya lo era.
    @objc private func toggleFavorite() {
        let c = current
        if settings.isFavorite(c) { removeFavorite(c) } else { addFavorite(c) }
    }

    private func store(_ rgb: NSColor, alpha: Double) {
        let c = rgb.usingColorSpace(.sRGB) ?? rgb
        settings.setColor(RGBA(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent), alpha), for: target)
        controller.settingsStore.save(settings)
        let n = settings.color(for: target)
        preview.layer?.backgroundColor = NSColor(srgbRed: n.r, green: n.g, blue: n.b, alpha: n.a).cgColor
    }

    private func colorChanged(hue: CGFloat, sat: CGFloat, commit: Bool) {
        store(NSColor(hue: hue, saturation: sat, brightness: CGFloat(brightness.doubleValue), alpha: 1), alpha: opacity.doubleValue)
    }

    private func commitRecent() { settings.pushRecent(current); controller.settingsStore.save(settings); refreshFromSettings() }

    @objc private func sliderChanged() {
        wheel.brightness = CGFloat(brightness.doubleValue)
        colorChanged(hue: wheel.hue, sat: wheel.saturation, commit: false)
    }

    @objc private func swatchClicked(_ b: NSButton) {
        let p = (b.identifier?.rawValue ?? "").split(separator: ",").compactMap { Double($0) }
        guard p.count == 3 else { return }
        store(NSColor(srgbRed: p[0], green: p[1], blue: p[2], alpha: 1), alpha: opacity.doubleValue)
        settings.pushRecent(current); controller.settingsStore.save(settings)
        refreshFromSettings()
    }

    @objc private func toolChanged() {
        controller.armed = Self.toolKinds[tools.selectedSegment]
        settings = controller.settingsStore.load()
        refreshFromSettings()
    }
}
