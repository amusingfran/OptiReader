import AppKit
import ReaderKit

/// Indicador de progreso del OCR: cápsula de vidrio abajo en el centro del panel (como la píldora de zoom).
/// Estados: preparando Vision (barra indeterminada), reconociendo una página (indeterminada) y recorrido de búsqueda
/// (determinada, con botón para cancelar). Aparece tras 0,35 s (los trabajos rápidos no parpadean), se desvanece al terminar
/// y, oculta, no anima nada ni tiene temporizadores.
final class OCRProgressView: NSView {
    enum Mode: Equatable { case warming, page(Int), search(done: Int, total: Int) }
    var onCancel: (() -> Void)?
    private(set) var mode: Mode?
    private let bar = NSProgressIndicator()
    private let label = NSTextField(labelWithString: "")
    private let cancelButton = NSButton()
    private let stack = NSStackView()
    private var glass: NSView?
    private var showWork: DispatchWorkItem?
    private var barWidth: NSLayoutConstraint!
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true; alphaValue = 0
        autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
        if NSClassFromString("NSGlassEffectView") != nil {
            let g = NSGlassEffectView(); g.autoresizingMask = [.width, .height]; addSubview(g); glass = g
        } else {
            let v = NSVisualEffectView(); v.material = .hudWindow; v.blendingMode = .withinWindow; v.state = .active
            v.autoresizingMask = [.width, .height]; v.wantsLayer = true; addSubview(v); glass = v
        }
        bar.style = .bar; bar.controlSize = .small; bar.isIndeterminate = true; bar.minValue = 0; bar.maxValue = 1
        bar.translatesAutoresizingMaskIntoConstraints = false
        barWidth = bar.widthAnchor.constraint(equalToConstant: 110); barWidth.isActive = true
        label.font = Theme.font(12, .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        cancelButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: L("ocr.cancelSearch"))
        cancelButton.symbolConfiguration = .init(pointSize: 13, weight: .regular, scale: .medium)
        cancelButton.isBordered = false; cancelButton.contentTintColor = .secondaryLabelColor
        cancelButton.toolTip = L("ocr.cancelSearch"); cancelButton.refusesFirstResponder = true
        cancelButton.target = self; cancelButton.action = #selector(cancelTapped)
        [bar, label, cancelButton].forEach(stack.addArrangedSubview)
        stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        if let g = glass as? NSGlassEffectView { g.contentView = stack }
        else { stack.translatesAutoresizingMaskIntoConstraints = false; glass?.addSubview(stack)
               NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: glass!.leadingAnchor), stack.trailingAnchor.constraint(equalTo: glass!.trailingAnchor),
                                            stack.topAnchor.constraint(equalTo: glass!.topAnchor), stack.bottomAnchor.constraint(equalTo: glass!.bottomAnchor)]) }
        setAccessibilityRole(.progressIndicator); setAccessibilityLabel(L("ocr.progress"))
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { false }

    /// Texto de cada estado.
    static func text(for mode: Mode) -> String {
        switch mode {
        case .warming: return L("ocr.warming")
        case .page(let p): return L("ocr.page", p + 1)
        case .search(let d, let t): return L("ocr.search", d, t)
        }
    }

    /// Muestra (o actualiza) el estado en `host`. La primera aparición espera 0,35 s.
    func set(_ m: Mode, in host: NSView) {
        let changed = mode != m
        mode = m
        if changed { apply(m) }
        if superview !== host { removeFromSuperview(); host.addSubview(self) }
        else if host.subviews.last !== self { host.addSubview(self, positioned: .above, relativeTo: nil) }     // siempre encima
        layoutIn(host)
        guard isHidden || alphaValue < 1 else { return }
        if showWork != nil { return }
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.mode != nil else { return }
            self.showWork = nil
            self.isHidden = false
            if self.bar.isIndeterminate { self.bar.startAnimation(nil) }
            NSAnimationContext.runAnimationGroup { $0.duration = self.reduceMotion ? 0 : 0.2; self.animator().alphaValue = 1 }
        }
        showWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (isHidden ? 0.35 : 0), execute: w)
    }

    private func apply(_ m: Mode) {
        label.stringValue = Self.text(for: m)
        switch m {
        case .warming, .page:
            if !bar.isIndeterminate { bar.isIndeterminate = true }
            if !isHidden { bar.startAnimation(nil) }
            cancelButton.isHidden = true
        case .search(let d, let t):
            if bar.isIndeterminate { bar.stopAnimation(nil); bar.isIndeterminate = false }
            bar.doubleValue = t > 0 ? Double(d) / Double(t) : 0
            cancelButton.isHidden = false
        }
        setAccessibilityValueDescription(label.stringValue)
        if let host = superview { layoutIn(host) }
    }

    private func layoutIn(_ host: NSView) {
        stack.layoutSubtreeIfNeeded()
        let s = stack.fittingSize
        let w = min(s.width, max(host.bounds.width - 32, 160)), h = max(s.height, 32)
        frame = NSRect(x: ((host.bounds.width - w) / 2).rounded(), y: 72, width: w, height: h)
        if let g = glass as? NSGlassEffectView { g.frame = bounds; g.cornerRadius = h / 2 }
        else { glass?.frame = bounds; glass?.layer?.cornerRadius = h / 2; glass?.layer?.masksToBounds = true }
    }

    /// Se desvanece y se quita; la barra deja de animarse. Sin temporizadores si ya estaba oculta.
    func end() {
        showWork?.cancel(); showWork = nil
        mode = nil
        guard !isHidden else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = reduceMotion ? 0 : 0.3; self.animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in
            guard let self, self.mode == nil else { return }
            self.isHidden = true; self.bar.stopAnimation(nil); self.removeFromSuperview()
        })
        if reduceMotion { isHidden = true; bar.stopAnimation(nil); removeFromSuperview() }
    }

    @objc private func cancelTapped() { onCancel?() }
}
