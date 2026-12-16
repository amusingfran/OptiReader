import AppKit
import ReaderPDF

extension NSPasteboard.PasteboardType { static let readerTab = NSPasteboard.PasteboardType("local.optireader.tab") }

/// Lo que la barra de pestañas necesita saber de cada pestaña.
struct TabItemInfo: Equatable {
    var id: Int
    var title: String
    var tooltip: String
    /// Panel en el que se ve (0 izquierda, 1 derecha) cuando la vista está dividida.
    var slot: Int?
    var isActive: Bool
    /// Pestaña de la biblioteca (página de «pestaña nueva»): lleva un icono en vez del título de un documento.
    var isLibrary = false
}

/// ¿Reduce Motion activado? (sin animaciones)
private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
private var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

private final class TabDecorationView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Pestaña con título centrado, cierre al pasar el puntero y un icono de lado en la vista dividida.
final class TabItemView: NSView, NSDraggingSource {
    private static let capsuleRadius: CGFloat = 16
    private(set) var info: TabItemInfo
    private let titleLabel = NSTextField(labelWithString: "")
    private let sideIcon = NSImageView()
    private let splitHint = NSImageView()
    private let closeButton = CircleButton()
    private let glassHost = TabDecorationView()
    private let glass = NSGlassEffectView()
    private let decoration = TabDecorationView()
    private let chrome = CALayer()
    private let selectionMark = CALayer()
    private var hovering = false { didSet { if oldValue != hovering { updateChrome() } } }
    private var downPoint: NSPoint?
    private var dragging = false
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onTearOff: (() -> Void)?
    var menuProvider: (() -> NSMenu)?
    /// Resaltado mientras se suelta otra pestaña encima (dividir con ésta).
    var dropHighlight = false { didSet { if oldValue != dropHighlight { updateChrome() } } }

    init(info: TabItemInfo) {
        self.info = info
        super.init(frame: .zero)
        wantsLayer = true
        glassHost.addSubview(glass)
        decoration.wantsLayer = true
        decoration.layer?.addSublayer(chrome)
        decoration.layer?.addSublayer(selectionMark)
        chrome.cornerRadius = Self.capsuleRadius
        chrome.cornerCurve = .continuous
        selectionMark.cornerRadius = 1
        titleLabel.font = Theme.font(12.5, .medium)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.cell?.truncatesLastVisibleLine = true
        sideIcon.imageScaling = .scaleProportionallyDown
        sideIcon.contentTintColor = .secondaryLabelColor
        sideIcon.symbolConfiguration = .init(pointSize: 11, weight: .medium, scale: .small)
        splitHint.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: L("cmd.splitView"))
        splitHint.symbolConfiguration = .init(pointSize: 16, weight: .semibold)
        splitHint.contentTintColor = Theme.indigo
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: L("cmd.closeTab"))
        closeButton.symbolConfiguration = .init(pointSize: 9, weight: .semibold, scale: .small)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self; closeButton.action = #selector(closeTapped)
        closeButton.setAccessibilityLabel(L("cmd.closeTab")); closeButton.toolTip = L("cmd.closeTab")
        glass.cornerRadius = Self.capsuleRadius
        glass.isHidden = true
        [glassHost, decoration, sideIcon, titleLabel, closeButton, splitHint].forEach(addSubview)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityRole(.radioButton)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(transparencyChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        apply(info)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { NSWorkspace.shared.notificationCenter.removeObserver(self) }
    @objc private func transparencyChanged() { updateChrome(animated: false) }

    func apply(_ i: TabItemInfo) {
        info = i
        titleLabel.stringValue = i.isLibrary ? "" : i.title
        titleLabel.font = Theme.font(12.5, i.isActive ? .semibold : .medium)
        toolTip = i.tooltip
        sideIcon.symbolConfiguration = .init(pointSize: i.isLibrary ? 16 : 11, weight: .medium, scale: i.isLibrary ? .medium : .small)
        titleLabel.isHidden = i.isLibrary
        let side = i.isLibrary ? "books.vertical" : i.slot.map { $0 == 0 ? "rectangle.lefthalf.filled" : "rectangle.righthalf.filled" }
        sideIcon.image = side.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: i.isLibrary ? L("cmd.library") : (i.slot == 0 ? L("tab.onLeft") : L("tab.onRight"))) }
        sideIcon.isHidden = side == nil
        setAccessibilityLabel(i.title); setAccessibilityValue(i.isActive)
        updateChrome(); needsLayout = true
    }

    private func updateChrome(animated: Bool = true) {
        let active = info.isActive
        let pressed = downPoint != nil
        let solid = reduceTransparency
        let animate = animated && !reduceMotion && window != nil
        splitHint.isHidden = !dropHighlight
        closeButton.isHidden = dropHighlight || info.isLibrary || dragging || !(hovering || active)
        glass.isHidden = !active || solid || dragging
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fill: NSColor
            if dropHighlight {
                fill = solid ? .controlBackgroundColor : Theme.indigo.withAlphaComponent(0.14)
            } else if dragging {
                fill = solid ? .windowBackgroundColor : NSColor.labelColor.withAlphaComponent(0.035)
            } else if solid && (active || hovering || pressed) {
                fill = pressed || (!active && hovering) ? .underPageBackgroundColor : .controlBackgroundColor
            } else {
                fill = NSColor.labelColor.withAlphaComponent(pressed ? 0.14 : hovering ? 0.075 : 0)
            }

            let border: NSColor = dropHighlight ? Theme.indigo : active || hovering ? .separatorColor : .clear
            let mark: NSColor = active && !dragging ? Theme.indigo : Theme.indigo.withAlphaComponent(0)
            setChromeColor(fill.cgColor, on: chrome, at: \CALayer.backgroundColor, key: "backgroundColor", animated: animate)
            setChromeColor(border.cgColor, on: chrome, at: \CALayer.borderColor, key: "borderColor", animated: animate)
            setChromeColor(mark.cgColor, on: selectionMark, at: \CALayer.backgroundColor, key: "backgroundColor", animated: animate)
            chrome.borderWidth = dropHighlight ? 1.5 : 0.5
            let foreground: NSColor = dragging ? .tertiaryLabelColor : active || hovering || dropHighlight ? .labelColor : Theme.secondaryText
            titleLabel.textColor = foreground
            sideIcon.contentTintColor = foreground
        }
        CATransaction.commit()
    }

    private func setChromeColor(_ color: CGColor, on layer: CALayer, at property: ReferenceWritableKeyPath<CALayer, CGColor?>,
                                key: String, animated: Bool) {
        if !animated { layer.removeAnimation(forKey: key) }
        guard layer[keyPath: property] != color else { return }
        let previous = (layer.presentation() ?? layer)[keyPath: property]
        layer[keyPath: property] = color
        guard animated, let previous else { return }
        let transition = CABasicAnimation(keyPath: key)
        transition.fromValue = previous
        transition.toValue = color
        transition.duration = 0.14
        transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(transition, forKey: key)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateChrome(animated: false)
    }

    override func layout() {
        super.layout()
        let h = bounds.height, iconW: CGFloat = sideIcon.isHidden ? 0 : 18
        glassHost.frame = bounds
        glass.frame = glassHost.bounds
        decoration.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        chrome.frame = decoration.bounds
        selectionMark.frame = NSRect(x: (bounds.midX - 7).rounded(), y: 2, width: 14, height: 2)
        CATransaction.commit()
        if info.isLibrary { sideIcon.frame = NSRect(x: ((bounds.width - 18) / 2).rounded(), y: ((h - 18) / 2).rounded(), width: 18, height: 18); return }
        splitHint.frame = NSRect(x: 6, y: ((h - 20) / 2).rounded(), width: 20, height: 20)
        closeButton.frame = NSRect(x: 7, y: ((h - 18) / 2).rounded(), width: 18, height: 18)
        // Título centrado; el aspa (izquierda) y el margen simétrico de la derecha siempre quedan libres.
        let avail = max(0, bounds.width - 2 * 28 - iconW)
        let textW = min(avail, ceil(titleLabel.intrinsicContentSize.width) + 4)
        let startX = max(28, ((bounds.width - iconW - textW) / 2).rounded())
        sideIcon.frame = NSRect(x: startX, y: ((h - 14) / 2).rounded(), width: 14, height: 14)
        titleLabel.frame = NSRect(x: startX + iconW, y: ((h - 16) / 2).rounded(), width: textW, height: 16)
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) {
        downPoint = event.locationInWindow
        updateChrome()
    }
    override func mouseUp(with event: NSEvent) {
        guard downPoint != nil else { return }
        downPoint = nil
        onSelect?()
        updateChrome()
    }
    /// Botón central: cierra la pestaña, como en los navegadores.
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2, !info.isLibrary, bounds.contains(convert(event.locationInWindow, from: nil)) { onClose?() } else { super.otherMouseUp(with: event) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard !info.isLibrary, let d = downPoint, hypot(event.locationInWindow.x - d.x, event.locationInWindow.y - d.y) > 5 else { return }
        let title = titleLabel.attributedStringValue
        downPoint = nil
        dragging = true
        updateChrome()
        let item = NSPasteboardItem()
        item.setString(String(info.id), forType: .readerTab)
        let drag = NSDraggingItem(pasteboardWriter: item)
        let img = NSImage(size: bounds.size, flipped: false) { r in
            let radius = TabItemView.capsuleRadius - 1
            let p = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: radius, yRadius: radius)
            NSColor.controlBackgroundColor.setFill(); p.fill()
            Theme.indigo.setStroke(); p.lineWidth = 1.5; p.stroke()
            title.draw(in: NSRect(x: 28, y: (r.height - 16) / 2, width: r.width - 56, height: 16))
            return true
        }
        // Mantén la imagen bajo el puntero para dejar visible el indicador de destino.
        let pointer = convert(event.locationInWindow, from: nil)
        drag.setDraggingFrame(NSRect(x: pointer.x - bounds.midX, y: pointer.y - bounds.height - 12,
                                     width: bounds.width, height: bounds.height), contents: img)
        beginDraggingSession(with: [drag], event: event, source: self)
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let m = menuProvider?() else { return }
        NSMenu.popUpContextMenu(m, with: event, for: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .move }
    /// Soltada sin destino: más de 40 pt por encima de la barra o fuera de la ventana → ventana nueva (el contenido de la ventana son zonas de soltar).
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        updateChrome()
        guard operation.isEmpty, let w = window, let strip = sequence(first: superview, next: { $0?.superview }).compactMap({ $0 as? TabStripView }).first else { return }
        let bar = w.convertToScreen(strip.convert(strip.bounds, to: nil))
        if !w.frame.contains(screenPoint) || screenPoint.y > bar.maxY + 40 { onTearOff?() }
    }
    @objc private func closeTapped() { onClose?() }
}

/// NSScrollView de las pestañas: la rueda vertical también desplaza en horizontal.
private final class TabScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        guard event.scrollingDeltaX == 0, let doc = documentView, doc.frame.width > contentView.bounds.width else { return super.scrollWheel(with: event) }
        var o = contentView.bounds.origin
        o.x = min(max(0, o.x - event.scrollingDeltaY), doc.frame.width - contentView.bounds.width)
        contentView.scroll(to: o); reflectScrolledClipView(contentView)
    }
}

/// Fondo de las pestañas: un doble clic en el hueco libre abre una pestaña nueva.
private final class TabHostView: NSView {
    var onDoubleClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { if event.clickCount == 2 { onDoubleClick?() } else { super.mouseDown(with: event) } }
}

/// Barra de pestañas bajo la barra de herramientas: una pestaña por documento de la ventana y «+».
/// Material de la barra de título (se lee como un solo bloque con la barra de herramientas); las pestañas se reparten el ancho
/// (mínimo 120 pt) y, si no caben, se desplazan con degradados en los bordes.
final class TabStripView: NSView {
    private var tabViews: [TabItemView] = []
    /// La pestaña fija (biblioteca) va fuera del desplazamiento; el resto, en `host`.
    private var pinnedView: TabItemView? { tabViews.first { $0.info.isLibrary } }
    private var docViews: [TabItemView] { tabViews.filter { !$0.info.isLibrary } }
    private static let pinnedWidth: CGFloat = 38
    private let backdrop = NSView()
    private let bottomLine = NSBox()
    private let scroll = TabScrollView()
    private let host = TabHostView()
    private let plus = CircleButton()
    private let insertion = TabDecorationView()
    private let edgeFade = CAGradientLayer()
    private weak var highlightedTab: TabItemView? {
        didSet {
            guard oldValue !== highlightedTab else { return }
            oldValue?.dropHighlight = false
            highlightedTab?.dropHighlight = true
        }
    }
    private var items: [TabItemInfo] = []
    private var activeID: Int?
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onNew: (() -> Void)?
    /// Suelta una pestaña de esta barra en el hueco `index` (reordenar).
    var onMove: ((Int, Int) -> Void)?
    /// Suelta una pestaña encima de otra (dividir con ella): arrastrada, destino.
    var onSplitOnto: ((Int, Int) -> Void)?
    /// ¿Se puede dividir arrastrada con destino? (la biblioteca nunca se divide)
    var canSplit: ((Int, Int) -> Bool)?
    /// Arrastrada fuera de la barra y de la ventana.
    var onTearOff: ((Int) -> Void)?
    var menuProvider: ((Int) -> NSMenu)?
    static let height: CGFloat = 40
    private static let minTab: CGFloat = 120, maxTab: CGFloat = 240, gap: CGFloat = 4, edge: CGFloat = 6

    init() {
        super.init(frame: .zero)
        backdrop.wantsLayer = true
        bottomLine.boxType = .separator
        plus.image = NSImage(systemSymbolName: "plus", accessibilityDescription: L("tab.new"))
        plus.symbolConfiguration = .init(pointSize: 12, weight: .medium, scale: .medium)
        plus.contentTintColor = .secondaryLabelColor
        plus.toolTip = L("tip.newTab"); plus.target = self; plus.action = #selector(newTapped)
        plus.setAccessibilityLabel(L("tab.new"))
        insertion.wantsLayer = true; insertion.layer?.cornerRadius = 2; insertion.isHidden = true
        edgeFade.startPoint = CGPoint(x: 0, y: 0.5)
        edgeFade.endPoint = CGPoint(x: 1, y: 0.5)
        scroll.documentView = host
        scroll.hasHorizontalScroller = false; scroll.hasVerticalScroller = false
        scroll.drawsBackground = false; scroll.borderType = .noBorder; scroll.horizontalScrollElasticity = .allowed
        scroll.verticalScrollElasticity = .none
        scroll.wantsLayer = true
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipMoved), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(clipMoved), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        host.addSubview(insertion)
        host.onDoubleClick = { [weak self] in self?.onNew?() }
        [backdrop, bottomLine, scroll, status, plus].forEach(addSubview)
        registerForDraggedTypes([.readerTab])
        setAccessibilityRole(.tabGroup); setAccessibilityLabel(L("menu.tabs"))
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit {
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    /// Estado de la búsqueda («3 de 27», «Sin coincidencias»), a la derecha de las pestañas. Vacío: no ocupa sitio.
    var statusText: String = "" {
        didSet { if statusText != oldValue { status.stringValue = statusText; needsLayout = true } }
    }
    private let status: NSTextField = {
        let l = NSTextField(labelWithString: "")
        l.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium); l.textColor = .secondaryLabelColor; l.alignment = .right
        return l
    }()

    /// Cada vista sigue a su pestaña al reordenar y conserva su estado de interacción.
    func setItems(_ new: [TabItemInfo]) {
        guard new != items else { return }
        let orderChanged = new.map(\.id) != items.map(\.id)
        let hadPin = pinnedView != nil
        let animate = window != nil && !reduceMotion
        var previous = Dictionary(uniqueKeysWithValues: tabViews.map { ($0.info.id, $0) })
        items = new
        tabViews = new.map { info in
            let existing = previous.removeValue(forKey: info.id)
            let v = existing ?? TabItemView(info: info)
            if v.info != info { v.apply(info) }
            if info.isLibrary, v.superview !== self { addSubview(v) }
            if !info.isLibrary, v.superview !== host { host.addSubview(v, positioned: .below, relativeTo: insertion) }
            guard existing == nil else { return v }
            let id = info.id
            v.onSelect = { [weak self] in self?.onSelect?(id) }
            v.onClose = { [weak self] in self?.onClose?(id) }
            v.onTearOff = { [weak self] in self?.onTearOff?(id) }
            v.menuProvider = { [weak self] in self?.menuProvider?(id) ?? NSMenu() }
            if animate {
                v.alphaValue = 0
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.18
                    v.animator().alphaValue = 1
                }
            }
            return v
        }
        previous.values.forEach { $0.removeFromSuperview() }
        if hadPin != (pinnedView != nil) { needsLayout = true }
        if orderChanged { layoutTabs(animated: animate) }
        let now = new.first(where: \.isActive)?.id
        if now != activeID, let v = docViews.first(where: { $0.info.isActive }) { host.scrollToVisible(v.frame) }
        activeID = now
        updateFades()
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        backdrop.frame = bounds
        bottomLine.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 1)
        plus.frame = NSRect(x: bounds.width - Self.edge - 26, y: ((h - 26) / 2).rounded(), width: 26, height: 26)
        var size = status.intrinsicContentSize; size.width = size.width.rounded(.up) + 4      // la celda recorta la última letra si va justa
        status.isHidden = statusText.isEmpty
        status.frame = NSRect(x: plus.frame.minX - 6 - size.width, y: ((h - size.height) / 2).rounded(), width: size.width, height: size.height)
        let right = status.isHidden ? plus.frame.minX : status.frame.minX - 4
        let px = pinnedView != nil ? Self.pinnedWidth + Self.gap : 0
        pinnedView?.frame = NSRect(x: Self.edge, y: 4, width: Self.pinnedWidth, height: h - 8)
        scroll.frame = NSRect(x: Self.edge + px, y: 0, width: max(0, right - 4 - Self.edge - px), height: h)
        layoutTabs(animated: false)
        updateFades()
    }

    /// Reparte el ancho a partes iguales (entre 120 y 240 pt, como un navegador); si no caben, el documento es más ancho que la vista y se desplaza.
    private func layoutTabs(animated: Bool) {
        let docs = docViews, W = scroll.bounds.width, h = scroll.bounds.height, n = docs.count
        guard W > 0, n > 0 else {
            host.setFrameSize(NSSize(width: W, height: h))
            return
        }
        let g = Self.gap
        let w = min(Self.maxTab, max(Self.minTab, ((W + g) / CGFloat(n) - g).rounded(.down)))
        host.setFrameSize(NSSize(width: max(W, (w + g) * CGFloat(n) - g), height: h))
        let apply = { (animated: Bool) in
            for (i, v) in docs.enumerated() {
                let f = NSRect(x: CGFloat(i) * (w + g), y: 4, width: w, height: h - 8)
                if animated && v.frame.width > 0 { v.animator().frame = f } else { v.frame = f }
            }
        }
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                apply(true)
            }
        } else {
            apply(false)
        }
    }

    @objc private func clipMoved() { updateFades() }
    /// Degradados en los bordes cuando hay pestañas ocultas a un lado.
    private func updateFades() {
        let W = scroll.bounds.width, docW = host.frame.width, x = scroll.contentView.bounds.origin.x
        guard !reduceTransparency, W > 0, docW > W + 0.5 else { scroll.layer?.mask = nil; return }
        let f = min(20 / W, 0.5)
        let left = x > 1, right = x < docW - W - 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edgeFade.frame = scroll.bounds
        edgeFade.colors = [left ? NSColor.clear.cgColor : NSColor.black.cgColor, NSColor.black.cgColor, NSColor.black.cgColor,
                           right ? NSColor.clear.cgColor : NSColor.black.cgColor]
        edgeFade.locations = [0, NSNumber(value: left ? f : 0), NSNumber(value: right ? 1 - f : 1), 1]
        scroll.layer?.mask = edgeFade
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { backdrop.layer?.backgroundColor = Theme.chromeTint.cgColor; insertion.layer?.backgroundColor = Theme.indigo.cgColor }
    }

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); viewDidChangeEffectiveAppearance() }

    @objc private func newTapped() { onNew?() }
    override func mouseDown(with event: NSEvent) { if event.clickCount == 2 { onNew?() } else { super.mouseDown(with: event) } }

    // MARK: Reordenar o dividir arrastrando dentro de la barra
    private func hostPoint(_ info: NSDraggingInfo) -> NSPoint { host.convert(info.draggingLocation, from: nil) }
    private func dropIndex(_ info: NSDraggingInfo) -> Int {
        let x = hostPoint(info).x
        return docViews.filter { $0.frame.midX < x }.count + (pinnedView != nil ? 1 : 0)
    }
    /// Pestaña sobre cuya zona central (la mitad del medio) está el puntero: soltar ahí divide con ella.
    private func splitTarget(_ info: NSDraggingInfo) -> TabItemView? {
        let p = hostPoint(info)
        guard let v = docViews.first(where: { $0.frame.contains(p) }), abs(p.x - v.frame.midX) < v.frame.width / 4,
              let s = info.draggingPasteboard.string(forType: .readerTab), let dragged = Int(s), dragged != v.info.id,
              canSplit?(dragged, v.info.id) != false else { return nil }
        return v
    }
    private func accepts(_ info: NSDraggingInfo) -> Bool {
        (info.draggingSource as? TabItemView)?.window === window && info.draggingPasteboard.string(forType: .readerTab) != nil
    }
    private func clearDrop() {
        insertion.isHidden = true
        highlightedTab = nil
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { clearDrop(); return [] }
        highlightedTab = splitTarget(sender)
        if highlightedTab != nil { insertion.isHidden = true; return .move }
        let i = dropIndex(sender)
        let docs = docViews, di = i - (pinnedView != nil ? 1 : 0)
        let x = di < docs.count ? docs[di].frame.minX - Self.gap / 2 : (docs.last?.frame.maxX ?? 0) + Self.gap / 2
        let markerX = max(0, min(x - 2, host.bounds.width - 4))
        insertion.frame = NSRect(x: markerX, y: 7, width: 4, height: max(0, host.bounds.height - 14))
        insertion.isHidden = false
        return .move
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { clearDrop() }
    override func draggingEnded(_ sender: NSDraggingInfo) { clearDrop() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let target = splitTarget(sender)?.info.id
        clearDrop()
        guard accepts(sender), let s = sender.draggingPasteboard.string(forType: .readerTab), let id = Int(s) else { return false }
        if let target { onSplitOnto?(id, target) } else { onMove?(id, dropIndex(sender)) }
        return true
    }
}

/// Vista de contenido de la ventana: barra de pestañas, paneles y, al arrastrar una pestaña sobre el contenido,
/// una mitad translúcida que indica dónde quedará (izquierda o derecha).
final class TabContentView: NSView {
    let strip = TabStripView()
    let panes: NSSplitView
    private let overlay = NSView()
    /// ¿Se puede soltar esta pestaña en ese lado? / suelta.
    var canDrop: ((Int, TabSide) -> Bool)?
    var onDrop: ((Int, TabSide) -> Void)?
    /// PDF soltados desde el Finder: se abren como pestañas.
    var onOpenFiles: (([URL]) -> Void)?

    /// La barra de pestañas va siempre bajo la barra de herramientas (como en un navegador) y los paneles bajo ella:
    /// ni la barra de pestañas ni la de herramientas tapan contenido.
    init(panes: NSSplitView) {
        self.panes = panes
        super.init(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
        strip.translatesAutoresizingMaskIntoConstraints = false
        panes.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panes); addSubview(strip); addSubview(overlay)
        overlay.wantsLayer = true; overlay.isHidden = true
        overlay.layer?.cornerRadius = 10; overlay.layer?.borderWidth = 2
        NSLayoutConstraint.activate([
            strip.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            strip.leadingAnchor.constraint(equalTo: leadingAnchor), strip.trailingAnchor.constraint(equalTo: trailingAnchor),
            strip.heightAnchor.constraint(equalToConstant: TabStripView.height),
            panes.topAnchor.constraint(equalTo: strip.bottomAnchor),
            panes.leadingAnchor.constraint(equalTo: leadingAnchor), panes.trailingAnchor.constraint(equalTo: trailingAnchor),
            panes.bottomAnchor.constraint(equalTo: bottomAnchor)])
        registerForDraggedTypes([.readerTab, .fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); styleOverlay() }
    private func styleOverlay() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            overlay.layer?.backgroundColor = Theme.indigo.withAlphaComponent(0.14).cgColor
            overlay.layer?.borderColor = Theme.indigo.withAlphaComponent(0.7).cgColor
        }
    }

    private func dragged(_ info: NSDraggingInfo) -> Int? {
        guard (info.draggingSource as? TabItemView)?.window === window, let s = info.draggingPasteboard.string(forType: .readerTab) else { return nil }
        return Int(s)
    }
    private func side(_ info: NSDraggingInfo) -> TabSide { convert(info.draggingLocation, from: nil).x < panes.frame.midX ? .left : .right }

    /// PDF (archivos) en el portapapeles de arrastre, no una pestaña propia.
    private func droppedPDFs(_ info: NSDraggingInfo) -> [URL] {
        guard info.draggingPasteboard.string(forType: .readerTab) == nil else { return [] }
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { $0.pathExtension.lowercased() == "pdf" }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if !droppedPDFs(sender).isEmpty {          // archivos del Finder: toda la zona de paneles se resalta (se abren como pestañas)
            styleOverlay(); overlay.frame = panes.frame.insetBy(dx: 6, dy: 6); overlay.isHidden = false
            return .copy
        }
        guard let id = dragged(sender), canDrop?(id, side(sender)) == true else { overlay.isHidden = true; return [] }
        styleOverlay()
        let r = panes.frame, half = (r.width / 2).rounded()
        overlay.frame = (side(sender) == .left ? NSRect(x: r.minX, y: r.minY, width: half, height: r.height)
                                              : NSRect(x: r.minX + half, y: r.minY, width: r.width - half, height: r.height)).insetBy(dx: 6, dy: 6)
        overlay.isHidden = false
        return .move
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { overlay.isHidden = true }
    override func draggingEnded(_ sender: NSDraggingInfo) { overlay.isHidden = true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        overlay.isHidden = true
        let files = droppedPDFs(sender)
        if !files.isEmpty { onOpenFiles?(files); return true }
        guard let id = dragged(sender), canDrop?(id, side(sender)) == true else { return false }
        onDrop?(id, side(sender))
        return true
    }
}
