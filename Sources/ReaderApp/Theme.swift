import AppKit

/// Sistema visual de la interfaz propia (pestañas, biblioteca, píldoras): tipografía del sistema, un acento índigo,
/// caléndula solo para progreso y formas siempre redondeadas. Los neutros siguen siendo los del sistema.
enum Theme {
    static func revealPanel(_ view: NSView) {
        guard view.window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        view.wantsLayer = true
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.45
        fade.toValue = 1
        fade.duration = 0.15
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        view.layer?.add(fade, forKey: "panelReveal")
    }

    // MARK: Color
    static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { ap in
            let d = ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return rgb(d ? dark : light)
        }
    }
    static func rgb(_ v: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: alpha)
    }
    /// Acento (selección en nuestro cromo) y color de progreso.
    static let indigo = dynamic(light: 0x4B3CFA, dark: 0x8C80FF)
    static let marigold = dynamic(light: 0xF5A700, dark: 0xFFC94D)
    /// Cromo neutro (el del sistema): barra de pestañas y página de la biblioteca se leen como un solo material; el color vive en las portadas.
    static let chromeTint: NSColor = .windowBackgroundColor
    static let libraryBackground: NSColor = .textBackgroundColor
    static let secondaryText: NSColor = .secondaryLabelColor
    /// Portadas tipográficas: tela de libro, colores hondos de luminosidad parecida (valen igual en claro y oscuro).
    static let coverPalette: [NSColor] = [0x7A2232, 0x1F4D3A, 0x1C2B4F, 0x78480C, 0x1F4E5E, 0x4B2A55, 0x303238, 0x33306E].map { rgb($0) }
    static let coverInk = rgb(0xF4F1EA)

    // MARK: Forma
    static let tabRadius: CGFloat = 9, coverRadius: CGFloat = 4

    // MARK: Tipografía (SF Pro, sin variante redondeada)
    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular, digits: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        var d = base.fontDescriptor   // SF Pro: sin diseño redondeado (decisión del usuario)
        if digits {
            d = d.addingAttributes([.featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                                                        NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector]]])
        }
        return NSFont(descriptor: d, size: size) ?? base
    }
}

/// Botón redondo pequeño (aspa de pestaña, «+»): un círculo tenue al pasar el ratón.
final class CircleButton: NSButton {
    private var hovering = false { didSet { updateFill() } }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; isBordered = false; imagePosition = .imageOnly; refusesFirstResponder = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); layer?.cornerRadius = min(bounds.width, bounds.height) / 2 }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateFill() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hovering = false }
    private func updateFill() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = hovering ? NSColor.labelColor.withAlphaComponent(0.1).cgColor : NSColor.clear.cgColor
        }
    }
}
