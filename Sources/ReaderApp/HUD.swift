import AppKit

/// Aviso breve sobre el visor (vidrio): confirma marcas, saltos y errores que antes eran silenciosos.
final class HUD {
    private let glass = NSGlassEffectView()
    private let label = NSTextField(labelWithString: "")
    /// Contenedor con el texto centrado por restricciones (el vidrio ajusta el contenido a su tamaño; un `frame` manual se ignoraba y el texto quedaba arriba).
    private let box = NSView()
    private weak var host: NSView?
    private var hideWork: DispatchWorkItem?

    init(host: NSView) {
        self.host = host
        label.font = Theme.font(13, .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.maximumNumberOfLines = 1; label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: box.centerXAnchor), label.centerYAnchor.constraint(equalTo: box.centerYAnchor),
                                     label.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor, constant: 20),
                                     label.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -20)])
        glass.contentView = box
        glass.autoresizingMask = [.minXMargin, .maxXMargin]
        glass.alphaValue = 0
        glass.isHidden = true
    }

    func show(_ text: String, duration: TimeInterval = 1.8) {
        guard let host else { return }
        if glass.superview !== host { host.addSubview(glass) }
        label.stringValue = text
        label.sizeToFit()
        let w = min(label.frame.width + 40, max(host.bounds.width - 32, 120)), h = label.frame.height + 16
        glass.frame = NSRect(x: ((host.bounds.width - w) / 2).rounded(), y: 32, width: w, height: h)
        glass.cornerRadius = h / 2                      // cápsula, como la píldora de zoom
        box.frame = glass.bounds
        glass.isHidden = false
        hideWork?.cancel()
        NSAnimationContext.runAnimationGroup { $0.duration = reduceMotion ? 0 : 0.2; glass.animator().alphaValue = 1 }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = self.reduceMotion ? 0 : 0.35; self.glass.animator().alphaValue = 0 },
                                                 completionHandler: { if self.glass.alphaValue == 0 { self.glass.isHidden = true } })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func hide() { hideWork?.cancel(); glass.alphaValue = 0; glass.isHidden = true }
}
