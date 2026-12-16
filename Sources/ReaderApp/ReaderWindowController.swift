import AppKit
import PDFKit
import ReaderPDF

/// Una pestaña de la ventana: un documento y el panel que lo muestra (visor, historial, zoom, marcas, modo lector)
/// o la biblioteca (página de «pestaña nueva»). El panel se conserva al cambiar de pestaña; mientras no se ve, suelta
/// el documento del visor (`suspend`) y la biblioteca suelta sus datos.
private final class WindowTab {
    let id: Int
    let context: DocumentContext?
    let pane: PaneController?
    let library: LibraryTabController?
    init(id: Int, context: DocumentContext, pane: PaneController) { self.id = id; self.context = context; self.pane = pane; library = nil }
    init(id: Int, library: LibraryTabController) { self.id = id; self.library = library; context = nil; pane = nil }
    var isLibrary: Bool { library != nil }
    var container: NSView { pane?.container ?? library!.view }
    func suspend() { pane?.suspend(); library?.release() }
    func resume() { pane?.resume(); library?.show() }
    func teardown() { pane?.teardown(); library?.release() }
}

/// Ventana de lectura: barra de herramientas, barra lateral, barra de pestañas y uno o dos paneles (`PaneController`).
/// Cada pestaña es un documento; el modelo `TabSet` decide cuáles se ven (una o dos, en vista dividida).
/// Cada acción de menú o de barra llega aquí y se reenvía al panel activo.
final class ReaderWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSSearchFieldDelegate, NSSplitViewDelegate, NSMenuDelegate {
    private let sidebarVC = SidebarViewController()
    private var split: NSSplitViewController!
    private let panesSplit = PanesSplitView()
    private lazy var content = TabContentView(panes: panesSplit)
    private var tabSet = TabSet()
    private var tabs: [Int: WindowTab] = [:]
    /// Pestañas que están ahora dentro de `panesSplit`, de izquierda a derecha.
    private var arranged: [Int] = []
    private weak var sidebarContext: DocumentContext?
    /// Estado de la barra lateral antes de plegarla para mostrar la biblioteca.
    private var sidebarWasCollapsed: Bool?
    private var annotateItem: NSToolbarItem?
    /// Botón del elemento «Anotar» (vista propia del elemento): el popover de la paleta se ancla a él.
    private var annotateButton: NSButton?
    private let palettePopover = NSPopover()
    private let prefs = PagePreferences()
    private let searchItem = NSSearchToolbarItem(itemIdentifier: .init("search"))
    /// Barra de la biblioteca: búsqueda y filtro rápido propios (la barra de documento no se ve con la biblioteca).
    private let libSearchItem = NSSearchToolbarItem(itemIdentifier: .init("libSearch"))
    private var toolbarIsLibrary: Bool?
    /// Documentos cerrados de esta ventana (⇧⌘T los reabre).
    private var closedTabs = ClosedTabStack()
    var onClose: (() -> Void)?
    // Panel derecho (Notas y Pines): solo existe mientras está abierto
    private var rightPanel: RightPanelViewController?
    private var rightItem: NSSplitViewItem?
    private static let rightWidthKey = "rightPanelWidth"

    /// Paneles que se ven, de izquierda a derecha (uno o dos; ninguno si se ve la biblioteca, que nunca se divide).
    var panes: [PaneController] { tabSet.shown.compactMap { tabs[$0]?.pane } }
    /// Documentos abiertos (uno por PDF distinto, aunque haya pestañas duplicadas).
    private var contexts: [DocumentContext] {
        var out: [DocumentContext] = []
        for id in tabSet.order { if let c = tabs[id]?.context, !out.contains(where: { $0 === c }) { out.append(c) } }
        return out
    }

    /// PDF del panel activo (nil si se ve la biblioteca).
    var activeURL: URL? { active?.context.url }
    /// Panel activo; nil mientras se ve la biblioteca.
    private var active: PaneController? { panes[safe: tabSet.active] }
    /// ¿La pestaña activa es la biblioteca?
    private var showsLibrary: Bool { tabSet.activeTab.flatMap { tabs[$0] }?.isLibrary == true }
    /// ¿Alguna pestaña (visible o de fondo) muestra este PDF?
    func showsFile(_ url: URL) -> Bool { tab(showing: url) != nil }
    private func tab(showing url: URL) -> WindowTab? {
        let std = url.standardizedFileURL
        // Primero la activa, luego las visibles y por último las de fondo.
        let ids = [tabSet.activeTab].compactMap { $0 } + tabSet.shown + tabSet.order
        return ids.compactMap { tabs[$0] }.first { $0.context?.url.standardizedFileURL == std }
    }

    convenience init(document: PDFDocument, url: URL) { self.init(initial: (document, url)) }
    /// Ventana nueva con la biblioteca como única pestaña (arranque sin documentos).
    convenience init(showingLibrary: Bool) { self.init(initial: nil) }

    private init(initial: (document: PDFDocument, url: URL)?) {
        let window = ReaderWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 1100),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = initial?.url.lastPathComponent ?? L("cmd.library")
        window.titleVisibility = .hidden        // los nombres están en la barra de pestañas, que siempre se ve
        window.center()
        super.init(window: window)
        window.delegate = self

        panesSplit.isVertical = true
        panesSplit.dividerStyle = .thin       // el grosor real (6 pt) lo da PanesSplitView
        panesSplit.delegate = self
        let pdfVC = NSViewController(); pdfVC.view = content
        split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: sidebarVC)
        side.minimumThickness = 190; side.maximumThickness = 480
        split.addSplitViewItem(side)
        split.splitView.autosaveName = "reader.split"          // recuerda ancho y si está plegada
        split.addSplitViewItem(NSSplitViewItem(viewController: pdfVC))
        window.contentViewController = split
        let vis = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        window.setContentSize(NSSize(width: min(1240, vis.width * 0.88), height: min(1100, vis.height * 0.92))); window.center()

        // La biblioteca es la pestaña fija (primera, sin cierre); los documentos van detrás y se ven en cuanto se abren.
        let libID = tabSet.addPinned()
        tabs[libID] = WindowTab(id: libID, library: LibraryTabController())
        var firstPane: PaneController?
        if let (document, url) = initial {
            let first = makeTab(DocumentContext(document: document, url: url), id: tabSet.open())
            firstPane = first.pane
        }
        reconcile()
        wireTabStrip()

        sidebarVC.thumbs.onWillSelect = { [weak self] in self?.active?.recordJumpFromCurrent() }
        sidebarVC.outlineVC.onSelect = { [weak self] d in guard let p = self?.active else { return }; p.jump { p.view.go(to: d) } }
        sidebarVC.annotationsVC.onSelect = { [weak self] r in
            guard let p = self?.active, let b = r.boxes.first else { return }
            p.jump { p.go(to: Location(page: r.page, x: b.x, y: b.y + b.h)) }
        }
        window.commandShortcuts = ["l": { [weak self] in self?.goToPage(nil) },
                                   "[": { [weak self] in self?.goBack(nil) },
                                   "]": { [weak self] in self?.goForward(nil) }]
        NotificationCenter.default.addObserver(self, selector: #selector(applyPageTheme), name: .pageThemeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(annotationToolChanged), name: .annotationToolChanged, object: nil)
        if let p = firstPane { window.makeFirstResponder(p.view) }
        applyActive()
        if let p = firstPane, p.context.sessionStore != nil { p.restoreSession() }

        let tb = NSToolbar(identifier: "reader")
        tb.delegate = self
        tb.displayMode = .iconOnly
        window.toolbarStyle = .unified          // en macOS 26+ los elementos se dibujan como Liquid Glass
        window.toolbar = tb
        toolbarIsLibrary = showsLibrary
    }
    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        palettePopover.close()
        if let was = sidebarWasCollapsed { split.splitViewItems[0].isCollapsed = was; sidebarWasCollapsed = nil }   // que la biblioteca no deje la barra plegada en el autoguardado
        closeRightPanel()
        // El panel activo guarda el último: su posición es la que queda en la sesión.
        let act = tabSet.activeTab
        for t in tabSet.order.compactMap({ tabs[$0] }).sorted(by: { $0.id != act && $1.id == act }) { t.teardown() }
        contexts.forEach { $0.teardown() }
        tabs.removeAll(); arranged.removeAll(); tabSet = TabSet()
        onClose?()
    }

    // MARK: Paneles y pestañas
    private func makePane(_ ctx: DocumentContext) -> PaneController {
        let p = PaneController(context: ctx)
        p.window = window
        p.onBecameActive = { [weak self] p in
            guard let self, let i = self.panes.firstIndex(where: { $0 === p }) else { return }
            self.activate(i, focus: false)
        }
        p.onStatusChanged = { [weak self] p in
            guard let self, p === self.active else { return }
            self.window?.subtitle = p.statusText; self.content.strip.statusText = p.searchStatusText
        }
        p.onSearchCleared = { [weak self] p in if let self, p === self.active { self.searchItem.searchField.stringValue = "" } }
        p.view.onTab = { [weak self] in self?.tabPressed() ?? false }
        p.onGoToPage = { [weak self] _ in self?.goToPage(nil) }
        p.onShowInOtherPane = { [weak self] pane, d in self?.showInOtherPane(from: pane, destination: d) }
        p.onShowNotes = { [weak self] in self?.showRightPanel(tab: .notes) }
        if ctx.annotations == nil, let w = window {
            ctx.makeAnnotations(view: p.view, window: w) { [weak self, weak ctx] in
                self?.panes.filter { $0.context === ctx }.map(\.view) ?? []
            }
            ctx.annotations?.onChanged = { [weak self, weak ctx] in
                if let self, let ctx, self.sidebarContext === ctx { self.refreshAnnotationList() }
                if let self, let ctx { self.rightPanel?.annotationsChanged(in: ctx) }
            }
            p.annotationsReady()
        }
        return p
    }

    private func makeTab(_ ctx: DocumentContext, id: Int) -> WindowTab {
        let t = WindowTab(id: id, context: ctx, pane: makePane(ctx))
        tabs[id] = t
        return t
    }

    private func wireTabStrip() {
        let strip = content.strip
        strip.onSelect = { [weak self] id in self?.selectTab(id) }
        strip.onClose = { [weak self] id in self?.closeTab(id: id) }
        strip.onNew = { [weak self] in self?.newLibraryTab() }
        strip.canSplit = { [weak self] id, target in self?.canSplit(id, target) ?? false }
        strip.onSplitOnto = { [weak self] id, target in self?.splitOnto(id, target: target) }
        strip.onTearOff = { [weak self] id in self?.moveToNewWindow(id) }
        strip.onMove = { [weak self] id, index in self?.tabSet.move(id, toIndex: index); self?.refreshStrip() }
        strip.menuProvider = { [weak self] id in self?.tabMenu(for: id) ?? NSMenu() }
        content.canDrop = { [weak self] id, side in self?.canDropTab(id, on: side) ?? false }
        content.onDrop = { [weak self] id, side in self?.dropTab(id, on: side) }
        content.onOpenFiles = { [weak self] urls in urls.forEach { self?.openTab(url: $0) } }
    }

    /// Pone en `panesSplit` los paneles de las pestañas que el modelo muestra; las que dejan de verse se suspenden
    /// (siguen abiertas, sin el documento en el visor) y se devuelve al sistema la memoria que liberan.
    private func reconcile() {
        let want = tabSet.shown
        guard want != arranged || panesSplit.arrangedSubviews.count != want.count else { return }
        var released = false
        for id in arranged where !want.contains(id) {
            guard let t = tabs[id] else { continue }      // pestaña cerrada: ya se quitó su vista
            panesSplit.removeArrangedSubview(t.container); t.container.removeFromSuperview()
            t.suspend(); released = true
        }
        for (i, id) in want.enumerated() {
            guard let t = tabs[id] else { continue }
            let c = t.container
            if panesSplit.arrangedSubviews.indices.contains(i), panesSplit.arrangedSubviews[i] === c { continue }
            if c.superview != nil { panesSplit.removeArrangedSubview(c); c.removeFromSuperview() }
            t.resume()
            panesSplit.insertArrangedSubview(c, at: i)
        }
        arranged = want
        panesSplit.adjustSubviews()
        if want.count == 2 { equalizePanes() }
        if released { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MemoryRelief.trim() } }
    }

    /// Tras cambiar el modelo: vistas, borde, barra lateral, título y foco.
    private func modelChanged(focus: Bool = true) {
        reconcile()
        applyActive()
        if focus, let a = active { window?.makeFirstResponder(a.view) }
    }

    /// Hace activo un panel: borde, barra lateral, título, subtítulo, campo de búsqueda e icono de anotar siguen a ese panel.
    private func activate(_ i: Int, focus: Bool) {
        let changed = tabSet.activateSlot(i)
        if changed { applyActive() }
        if focus, let a = active, window?.firstResponder !== a.view { window?.makeFirstResponder(a.view) }
    }

    private func applyActive() {
        updateToolbarMode()
        for (n, p) in panes.enumerated() {
            p.isActive = (n == tabSet.active)
            p.container.border.visible = tabSet.isSplit && n == tabSet.active
        }
        palettePopover.close()
        guard let a = active else { applyLibraryActive(); refreshStrip(); annotationToolChanged(); return }
        if let was = sidebarWasCollapsed { split.splitViewItems[0].isCollapsed = was; sidebarWasCollapsed = nil }
        a.context.annotations?.attach(to: a.view)
        if sidebarContext === a.context { sidebarVC.retarget(pdfView: a.view) }       // mismo PDF: no se recargan miniaturas
        else {
            sidebarVC.configure(pdfView: a.view, url: a.context.url, outline: a.context.document.outlineRoot)
            sidebarContext = a.context
            refreshAnnotationList()
        }
        sidebarVC.thumbs.tone = prefs.tone
        window?.title = a.context.url.lastPathComponent
        window?.subtitle = a.statusText
        content.strip.statusText = a.searchStatusText
        searchItem.searchField.stringValue = a.fieldText
        searchItem.searchField.isEnabled = true
        rightPanel?.configure(context: a.context)             // el panel derecho sigue al documento del panel activo
        refreshStrip()
        annotationToolChanged()
    }

    /// Se ve la biblioteca: no hay documento, así que la barra lateral se pliega (se recupera al volver a un documento) y el panel derecho se cierra.
    private func applyLibraryActive() {
        closeRightPanel()
        if sidebarWasCollapsed == nil { sidebarWasCollapsed = split.splitViewItems[0].isCollapsed }
        split.splitViewItems[0].isCollapsed = true
        sidebarContext = nil
        window?.title = L("cmd.library")
        content.strip.statusText = ""
        searchItem.searchField.stringValue = ""; searchItem.searchField.isEnabled = false
        syncLibraryToolbar()
    }

    private func refreshStrip() {
        let activeID = tabSet.activeTab
        content.strip.setItems(tabSet.order.compactMap { id in
            guard let t = tabs[id] else { return nil }
            guard let ctx = t.context else {
                return TabItemInfo(id: id, title: L("cmd.library"), tooltip: L("tip.library"), slot: nil, isActive: id == activeID, isLibrary: true)
            }
            return TabItemInfo(id: id, title: ctx.url.deletingPathExtension().lastPathComponent, tooltip: ctx.url.path,
                               slot: tabSet.isSplit ? tabSet.slot(of: id) : nil, isActive: id == activeID)
        })
    }

    private func equalizePanes() {
        panesSplit.layoutSubtreeIfNeeded()
        panesSplit.setPosition(((panesSplit.bounds.width - panesSplit.dividerThickness) / 2).rounded(), ofDividerAt: 0)
    }

    private func tabPressed() -> Bool {
        guard tabSet.isSplit else { return false }
        switchPane(nil); return true
    }

    // MARK: Acciones sobre pestañas
    /// Abre `url`: si ya hay una pestaña con ese PDF, la selecciona; si la pestaña activa es la biblioteca, pasa a mostrar
    /// el documento (como al abrir un enlace desde la página de pestaña nueva de un navegador); si no, pestaña nueva.
    /// false si no se pudo abrir.
    @discardableResult
    func openTab(url: URL, document: PDFDocument? = nil) -> Bool {
        if focusPane(showing: url) { return true }
        guard let doc = document ?? PDFDocument(url: url) else { NSSound.beep(); return false }
        let ctx = DocumentContext(document: doc, url: url)
        // Desde la biblioteca el documento va al final de las pestañas; en otro caso, junto a la activa.
        let id: Int
        if showsLibrary { id = tabSet.add(after: tabSet.order.last); tabSet.show(id) } else { id = tabSet.open() }
        let t = makeTab(ctx, id: id)
        modelChanged()
        animateDocumentOpening()
        t.pane?.restoreSession()
        return true
    }

    /// Transición breve al abrir un documento: de opacidad 0 y escala 0,97 (desde el centro) a 1 en 180 ms con salida suave; con Reduce Motion,
    /// solo un fundido de 120 ms. Solo Core Animation sobre la capa (sin temporizadores ni instantáneas); al acabar no queda nada en marcha.
    func animateDocumentOpening() {
        guard let view = active?.container else { return }
        view.wantsLayer = true
        panesSplit.layoutSubtreeIfNeeded()
        guard let layer = view.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0; fade.toValue = 1
        var anims = [fade]
        var duration = 0.12
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, layer.bounds.width > 0 {
            duration = 0.18
            let k: CGFloat = 0.97, a = CGPoint(x: layer.anchorPoint.x * layer.bounds.width, y: layer.anchorPoint.y * layer.bounds.height)
            let c = CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
            let from = CATransform3DConcat(CATransform3DMakeScale(k, k, 1), CATransform3DMakeTranslation((1 - k) * (c.x - a.x), (1 - k) * (c.y - a.y), 0))
            let zoom = CABasicAnimation(keyPath: "transform"); zoom.fromValue = from; zoom.toValue = CATransform3DIdentity
            anims.append(zoom)
        }
        let g = CAAnimationGroup()
        g.animations = anims; g.duration = duration
        g.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
        for a in anims { a.duration = duration; a.timingFunction = g.timingFunction }
        layer.add(g, forKey: "readerOpen")
    }

    /// ⌘-clic en la biblioteca: abre el PDF en una pestaña nueva a la derecha de la activa, sin cambiar de pestaña.
    /// Su panel nace suspendido (sin el documento en el visor) y recupera la sesión guardada al mostrarse.
    @discardableResult
    func openBackgroundTab(url: URL) -> Bool {
        if tab(showing: url) != nil { return true }
        guard let doc = PDFDocument(url: url) else { NSSound.beep(); return false }
        let t = makeTab(DocumentContext(document: doc, url: url), id: tabSet.add(after: tabSet.order.last))
        t.pane?.startSuspended()
        refreshStrip()
        return true
    }

    /// ⌘T o «+»: selecciona la pestaña fija de la biblioteca.
    @objc func newLibraryTab(_ s: Any? = nil) { showLibraryTab() }

    /// Archivo → Biblioteca (⇧⌘B): selecciona la pestaña fija de la biblioteca.
    func showLibraryTab() { if let id = tabSet.pinned { selectTab(id) } }

    /// ⇧⌘T: reabre el último documento cerrado en esta ventana.
    @objc func reopenClosedTab(_ s: Any?) {
        guard let path = closedTabs.pop(where: { FileManager.default.fileExists(atPath: $0) }) else { NSSound.beep(); return }
        openTab(url: URL(fileURLWithPath: path))
    }

    /// Selecciona (y enfoca) la pestaña que muestra `url`. false si ninguna lo muestra.
    @discardableResult
    func focusPane(showing url: URL) -> Bool {
        guard let t = tab(showing: url) else { return false }
        selectTab(t.id); return true
    }

    private func selectTab(_ id: Int) {
        guard tabSet.contains(id) else { return }
        tabSet.show(id); modelChanged()
    }

    /// La biblioteca nunca comparte ventana con un documento: ni como origen ni como destino de una división.
    private func canDropTab(_ id: Int, on side: TabSide) -> Bool {
        tabs[id]?.isLibrary == false && !showsLibrary && tabSet.canDrop(id, on: side)
    }
    private func canSplit(_ id: Int, _ target: Int) -> Bool { tabs[id]?.isLibrary == false && tabs[target]?.isLibrary == false }

    private func dropTab(_ id: Int, on side: TabSide) {
        if canDropTab(id, on: side), tabSet.drop(id, on: side) { modelChanged() } else { selectTab(id) }
    }

    /// Arrastrar una pestaña sobre otra: vista dividida con ellas dos (la arrastrada a la derecha).
    private func splitOnto(_ id: Int, target: Int) {
        guard canSplit(id, target), id != target else { return }
        if showsLibrary { tabSet.show(target) } else { _ = tabSet.drop(target, on: .left) }
        _ = tabSet.drop(id, on: .right)
        modelChanged()
    }

    /// Saca la pestaña (de documento) a una ventana nueva (si hay más de una).
    private func moveToNewWindow(_ id: Int) {
        guard tabSet.count > 1, let url = tabs[id]?.context?.url else { return }
        guard (NSApp.delegate as? AppDelegate)?.open(url: url, cascadingFrom: window, newWindow: true) != nil else { return }
        closeTab(id: id)
    }

    /// Cierra una pestaña de documento. Si era la última, se ve la biblioteca (⇧⌘W cierra la ventana).
    /// Con la vista dividida, el otro lado se queda solo.
    func closeTab(id: Int) {
        guard let t = tabs[id] else { return }
        if t.isLibrary { return }        // la biblioteca es fija
        removeTab(t)
        tabSet.close(id)
        modelChanged(focus: true)
    }

    private func removeTab(_ t: WindowTab) {
        if arranged.contains(t.id) { panesSplit.removeArrangedSubview(t.container); t.container.removeFromSuperview() }
        t.teardown()
        tabs[t.id] = nil
        if let ctx = t.context, !tabs.values.contains(where: { $0.context === ctx }) { closedTabs.push(ctx.url.path) }
        if let ctx = t.context { dropContextIfUnused(ctx) }
    }

    private func closeOthers(keeping id: Int) {
        guard tabs[id] != nil else { return }
        for t in tabSet.documents.filter({ $0 != id }).compactMap({ tabs[$0] }) { removeTab(t) }
        tabSet.closeOthers(keeping: id)
        modelChanged()
        MemoryRelief.trim()
    }

    @objc func closeTab(_ s: Any?) { if let id = tabSet.activeTab { closeTab(id: id) } }
    @objc func closeOtherTabs(_ s: Any?) { if let id = tabSet.activeTab { closeOthers(keeping: id) } }
    @objc func selectNextTab(_ s: Any?) { tabSet.select(offset: 1); modelChanged() }
    @objc func selectPreviousTab(_ s: Any?) { tabSet.select(offset: -1); modelChanged() }
    /// ⌘1…⌘9 (el tag del ítem es el número de pestaña).
    @objc func selectTabNumber(_ s: NSMenuItem) { if tabSet.select(number: s.tag) { modelChanged() } }

    /// Menú contextual de una pestaña (agrupado como en PDF Expert).
    private func tabMenu(for id: Int) -> NSMenu {
        let m = NSMenu()
        func add(_ title: String, _ action: Selector, enabled: Bool = true, to menu: NSMenu) {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
            i.target = self; i.representedObject = id; i.isEnabled = enabled; menu.addItem(i)
        }
        let sub = NSMenu(title: L("cmd.splitView"))
        sub.autoenablesItems = false; m.autoenablesItems = false      // se activan según el modelo, no por validación del responsor
        // Sin división, la pestaña que se ve ya ocupa el único panel: «abrir a un lado» la duplica allí.
        let isDoc = tabs[id]?.isLibrary == false
        let single = !tabSet.isSplit && tabSet.slot(of: id) != nil && isDoc
        add(L("tab.openLeft"), #selector(tabMenuLeft(_:)), enabled: canDropTab(id, on: .left) || single, to: sub)
        add(L("tab.openRight"), #selector(tabMenuRight(_:)), enabled: canDropTab(id, on: .right) || single, to: sub)
        add(L("tab.duplicate"), #selector(tabMenuDuplicate(_:)), enabled: tabSet.slot(of: id) != nil && isDoc, to: sub)
        add(L("tab.swap"), #selector(tabMenuSwap(_:)), enabled: tabSet.isSplit, to: sub)
        add(L("cmd.unsplit"), #selector(tabMenuUnsplit(_:)), enabled: tabSet.isSplit, to: sub)
        let parent = NSMenuItem(title: L("cmd.splitView"), action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil)
        parent.submenu = sub; m.addItem(parent)
        m.addItem(.separator())
        add(L("tab.moveNewWindow"), #selector(tabMenuNewWindow(_:)), enabled: tabSet.count > 1 && isDoc, to: m)
        m.addItem(.separator())
        add(L("cmd.closeTab"), #selector(tabMenuClose(_:)), enabled: isDoc, to: m)
        add(L("cmd.closeOtherTabs"), #selector(tabMenuCloseOthers(_:)), enabled: isDoc && tabSet.documents.count > 1, to: m)
        return m
    }
    @objc private func tabMenuSwap(_ m: NSMenuItem) {
        guard tabSet.isSplit, let keep = tabSet.activeTab else { return }
        _ = tabSet.drop(tabSet.shown[1], on: .left); tabSet.show(keep); modelChanged()
    }
    @objc private func tabMenuUnsplit(_ m: NSMenuItem) { unsplit(nil) }
    @objc private func tabMenuNewWindow(_ m: NSMenuItem) { tabID(m).map { moveToNewWindow($0) } }
    private func tabID(_ m: NSMenuItem) -> Int? { m.representedObject as? Int }
    private func openBeside(_ id: Int, _ side: TabSide) {
        if canDropTab(id, on: side) { dropTab(id, on: side) } else if !tabSet.isSplit, tabs[id]?.isLibrary == false { duplicate(id, to: side) }
    }
    @objc private func tabMenuLeft(_ m: NSMenuItem) { tabID(m).map { openBeside($0, .left) } }
    @objc private func tabMenuRight(_ m: NSMenuItem) { tabID(m).map { openBeside($0, .right) } }
    @objc private func tabMenuDuplicate(_ m: NSMenuItem) {
        guard let id = tabID(m), let s = tabSet.slot(of: id) else { return }
        duplicate(id, to: TabSide(rawValue: 1 - s) ?? .right)
    }
    @objc private func tabMenuClose(_ m: NSMenuItem) { tabID(m).map { closeTab(id: $0) } }
    @objc private func tabMenuCloseOthers(_ m: NSMenuItem) { tabID(m).map { closeOthers(keeping: $0) } }

    /// El PDF del panel activo (para `optireader://` y «Nueva ventana»).
    func go(to loc: Location) { active?.go(to: loc) }
    func jump(_ action: () -> Void) { active?.jump(action) }

    // MARK: Vista dividida
    @objc func toggleSplit(_ s: Any?) {
        if tabSet.isSplit { unsplit(nil) } else if let id = tabSet.activeTab, tabs[id]?.isLibrary == false { duplicate(id, to: .right) }
    }

    /// Quita la división: el panel activo se queda y el otro sigue abierto como pestaña.
    @objc func unsplit(_ s: Any?) { if tabSet.unsplit() { modelChanged() } }

    /// Cierra el panel activo de la división: su documento sigue abierto como pestaña.
    @objc func closePane(_ s: Any?) { if tabSet.closeSide(tabSet.active) { modelChanged() } }

    /// Pestaña nueva con el mismo documento (otro visor, misma posición y zoom) en el lado pedido. `id` debe verse.
    private func duplicate(_ id: Int, to side: TabSide) {
        guard let src = tabs[id], let srcPane = src.pane, let srcCtx = src.context, arranged.contains(id) else { return }
        let loc = srcPane.currentLocation()
        let t = makeTab(srcCtx, id: tabSet.add(after: id))
        guard let tPane = t.pane, tabSet.drop(t.id, on: side) else { tabs[t.id] = nil; tabSet.close(t.id); t.pane?.teardown(); return }
        modelChanged()
        tPane.copyZoom(from: srcPane)
        // El visor aún no tiene su tamaño definitivo: se coloca en el siguiente ciclo.
        if let loc { DispatchQueue.main.async { srcPane.place(at: loc); tPane.place(at: loc) } }
    }

    /// Lleva el OTRO panel al destino (abriendo la división con el mismo documento si hace falta); el panel de origen no se mueve.
    private func showInOtherPane(from src: PaneController, destination d: Destination) {
        guard let st = tabs.values.first(where: { $0.pane === src }), let si = tabSet.slot(of: st.id) else { return }
        activate(si, focus: false)
        if !tabSet.isSplit || panes[1 - si].context !== src.context { duplicate(st.id, to: TabSide(rawValue: 1 - si) ?? .right) }
        guard let sj = panes.firstIndex(where: { $0 === src }), panes.count == 2 else { return }
        let other = panes[1 - sj]
        activate(sj, focus: true)
        // Después de que la división nueva coloque sus visores (siguiente ciclo).
        DispatchQueue.main.async { other.jump { other.go(to: Location(page: d.page, x: Double(d.rect.minX), y: Double(d.rect.maxY))) } }
    }

    @objc func openInOtherPane(_ s: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openInOtherPane(url: url)
    }

    /// Muestra `url` en el lado contrario al activo (lo que se veía allí sigue abierto como pestaña).
    func openInOtherPane(url: URL) {
        if showsLibrary { openTab(url: url); return }       // la biblioteca no se divide: el documento ocupa su lugar
        let side = TabSide(rawValue: 1 - tabSet.active) ?? .right
        if let t = tab(showing: url) {
            if t.id == tabSet.activeTab { duplicate(t.id, to: side) } else { dropTab(t.id, on: side) }
            return
        }
        guard let doc = PDFDocument(url: url) else { NSSound.beep(); return }
        let t = makeTab(DocumentContext(document: doc, url: url), id: tabSet.add())
        guard tabSet.drop(t.id, on: side) else { return }
        modelChanged()
        t.pane?.restoreSession()
    }

    private func dropContextIfUnused(_ ctx: DocumentContext) {
        guard !tabs.values.contains(where: { $0.context === ctx }) else { return }
        ctx.teardown()
    }

    @objc func switchPane(_ s: Any?) {
        guard tabSet.isSplit else { return }
        tabSet.focusNextSlot()
        applyActive()
        if let a = active { window?.makeFirstResponder(a.view) }
    }

    // Anchura mínima de cada panel al arrastrar el divisor.
    func splitView(_ sv: NSSplitView, constrainMinCoordinate p: CGFloat, ofSubviewAt i: Int) -> CGFloat { p + 220 }
    func splitView(_ sv: NSSplitView, constrainMaxCoordinate p: CGFloat, ofSubviewAt i: Int) -> CGFloat { p - 220 }
    /// Zona de agarre del divisor de paneles: 22 pt aunque se dibuje de 6.
    func splitView(_ sv: NSSplitView, effectiveRect proposed: NSRect, forDrawnRect drawn: NSRect, ofDividerAt i: Int) -> NSRect {
        sv === panesSplit ? drawn.insetBy(dx: -8, dy: 0) : proposed
    }

    // MARK: Toolbar (Liquid Glass: los NSToolbarItem estándar toman el vidrio del sistema)
    // Orden: barra lateral (junto a los semáforos), biblioteca, atrás/adelante, espacio, búsqueda, «Aa», anotar, panel derecho.
    private enum TB {
        static let library = NSToolbarItem.Identifier("library"), sidebar = NSToolbarItem.Identifier("sidebar"), nav = NSToolbarItem.Identifier("nav")
        static let search = NSToolbarItem.Identifier("search"), annotate = NSToolbarItem.Identifier("annotate")
        static let aa = NSToolbarItem.Identifier("aa")
        static let right = NSToolbarItem.Identifier("rightPanel")
        static let libOptions = NSToolbarItem.Identifier("libOptions")
        static let libSearch = NSToolbarItem.Identifier("libSearch")
    }

    private static let documentToolbar = [TB.sidebar, TB.nav, .flexibleSpace, TB.search, TB.aa, TB.annotate, TB.right]
    private static let libraryToolbar: [NSToolbarItem.Identifier] = [.flexibleSpace, TB.libOptions, TB.libSearch]
    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { showsLibrary ? Self.libraryToolbar : Self.documentToolbar }
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { Self.documentToolbar + [TB.libOptions, TB.libSearch] }

    /// Cambia el juego de elementos según la pestaña activa (documento o biblioteca). Los semáforos no se mueven: solo cambian los elementos.
    private func updateToolbarMode() {
        guard let tb = window?.toolbar, toolbarIsLibrary != showsLibrary else { return }
        toolbarIsLibrary = showsLibrary
        while !tb.items.isEmpty { tb.removeItem(at: tb.items.count - 1) }
        for (i, id) in (showsLibrary ? Self.libraryToolbar : Self.documentToolbar).enumerated() { tb.insertItem(withItemIdentifier: id, at: i) }
    }

    /// Pone el campo y los chips de la barra al día con la búsqueda y el filtro de la biblioteca visible.
    func syncLibraryToolbar() {
        guard let lib = tabSet.activeTab.flatMap({ tabs[$0] })?.library else { return }
        if libSearchItem.searchField.stringValue != lib.searchText { libSearchItem.searchField.stringValue = lib.searchText }
        window?.subtitle = lib.statusText
    }
    @objc private func libSourcePicked(_ s: NSMenuItem) { libraryTab()?.setSource(s.tag) }
    @objc private func libViewPicked(_ s: NSMenuItem) { libraryTab()?.setView(s.tag) }
    @objc private func libChooseFolder(_ s: Any?) { libraryTab()?.chooseFolder() }
    @objc private func libReload(_ s: Any?) { libraryTab()?.refresh() }
    /// Menú de opciones de la biblioteca (orden, vista, carpeta, actualizar): se rehace al abrirlo para marcar lo elegido.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let lib = libraryTab() else { return }
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, tag: Int = 0, on: Bool = false) {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: ""); mi.target = self; mi.tag = tag; mi.state = on ? .on : .off; menu.addItem(mi)
        }
        menu.addItem(.sectionHeader(title: L("lib.source")))
        add(L("lib.recents"), #selector(libSourcePicked(_:)), tag: 0, on: lib.sourceIndex == 0)
        add(L("lib.folder"), #selector(libSourcePicked(_:)), tag: 1, on: lib.sourceIndex == 1)
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: L("lib.view")))
        add(L("lib.grid"), #selector(libViewPicked(_:)), tag: 0, on: lib.viewIndex == 0)
        add(L("lib.list"), #selector(libViewPicked(_:)), tag: 1, on: lib.viewIndex == 1)
        menu.addItem(.separator())
        add(L("lib.chooseFolder"), #selector(libChooseFolder(_:)))
        add(L("lib.refresh"), #selector(libReload(_:)))
    }
    func focusLibrarySearch() { libSearchItem.beginSearchInteraction() }

    func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        func menuItem(_ title: String, _ action: Selector, target: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
            let mi = NSMenuItem(title: title, action: action, keyEquivalent: ""); mi.target = target; mi.tag = tag; return mi
        }
        switch id {
        case TB.sidebar:
            // Como Vista Previa: botón de barra lateral con menú (miniaturas / índice / ocultar).
            let i = NSMenuToolbarItem(itemIdentifier: id)
            i.label = L("toolbar.sidebar"); i.toolTip = L("toolbar.sidebar")
            i.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: L("toolbar.sidebar"))
            i.showsIndicator = true
            let m = NSMenu()
            for (t, a) in [(L("toolbar.thumbnails"), #selector(showThumbnails(_:))), (L("toolbar.outline"), #selector(showOutline(_:))),
                           (L("toolbar.annotations"), #selector(showAnnotationsList(_:))),
                           (L("cmd.sidebarToggle"), #selector(toggleOutline(_:)))] { m.addItem(menuItem(t, a, target: self)) }
            i.menu = m
            i.target = self; i.action = #selector(toggleOutline(_:))
            return i
        case TB.nav:
            let g = NSToolbarItemGroup(itemIdentifier: id, images: [
                NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: L("toolbar.back"))!,
                NSImage(systemSymbolName: "chevron.forward", accessibilityDescription: L("toolbar.forward"))!],
                selectionMode: .momentary, labels: [L("toolbar.back"), L("toolbar.forward")], target: self, action: #selector(navPressed(_:)))
            g.controlRepresentation = .expanded
            g.label = L("toolbar.history")
            g.subitems.first?.toolTip = L("tip.back"); g.subitems.last?.toolTip = L("tip.forward")
            return g
        case TB.aa:
            // Tono de página (la selección la marca AppDelegate.validateMenuItem), modo lector y texto reajustable (los marca este controlador).
            let i = NSMenuToolbarItem(itemIdentifier: id)
            i.label = "Aa"; i.toolTip = L("toolbar.appearance")
            i.image = NSImage(systemSymbolName: "textformat.size", accessibilityDescription: L("toolbar.appearance"))
            i.showsIndicator = false
            let m = NSMenu()
            for (n, name) in [L("tone.normal"), L("tone.sepia"), L("tone.dark")].enumerated() { m.addItem(menuItem(name, #selector(AppDelegate.setPageTone(_:)), tag: n)) }
            m.addItem(.separator())
            m.addItem(menuItem(L("cmd.readerMode"), #selector(toggleReaderMode(_:)), target: self))
            m.addItem(menuItem(L("cmd.cropMargins"), #selector(toggleAutoCrop(_:)), target: self))
            m.addItem(menuItem(L("cmd.fitColumn"), #selector(fitColumn(_:)), target: self))
            m.addItem(menuItem(L("cmd.readingGuide"), #selector(toggleGuide(_:)), target: self))
            m.addItem(menuItem(L("cmd.reflow"), #selector(toggleReflow(_:)), target: self))
            i.menu = m
            return i
        case TB.annotate:
            let i = NSToolbarItem(itemIdentifier: id)
            i.label = L("menu.annotate"); i.toolTip = L("tip.annotate")
            i.image = NSImage(systemSymbolName: "pencil.tip.crop.circle", accessibilityDescription: L("menu.annotate"))
            let b = NSButton(image: i.image!, target: self, action: #selector(showAnnotationPalette(_:)))
            b.bezelStyle = .texturedRounded; b.isBordered = true; b.toolTip = L("tip.annotate"); b.refusesFirstResponder = true
            b.setAccessibilityLabel(L("menu.annotate"))
            i.view = b; i.isBordered = true
            annotateItem = i; annotateButton = b; return i
        case TB.right:
            let i = NSToolbarItem(itemIdentifier: id)
            i.label = L("cmd.rightPanel"); i.toolTip = L("tip.rightPanel")
            i.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: L("cmd.rightPanel"))
            i.target = self; i.action = #selector(toggleRightPanel(_:)); i.isBordered = true
            return i
        case TB.libSearch:
            libSearchItem.searchField.delegate = self
            libSearchItem.searchField.placeholderString = L("lib.searchPlaceholder"); libSearchItem.toolTip = L("lib.searchTip")
            return libSearchItem
        case TB.libOptions:
            let i = NSMenuToolbarItem(itemIdentifier: id)
            i.label = L("lib.sortBy"); i.toolTip = L("lib.sortBy")
            i.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: L("lib.sortBy"))
            i.showsIndicator = false
            let m = NSMenu(); m.delegate = self; i.menu = m
            return i
        case TB.search:
            searchItem.searchField.delegate = self
            searchItem.searchField.placeholderString = L("toolbar.search"); searchItem.toolTip = L("tip.search")
            return searchItem
        default: return nil
        }
    }

    // MARK: Búsqueda: el único campo de la barra maneja al panel activo
    @objc func focusSearch(_ s: Any?) {
        if showsLibrary { focusLibrarySearch(); return }      // ⌘F en la biblioteca: su campo de búsqueda
        searchItem.beginSearchInteraction()
    }

    private func libraryTab() -> LibraryTabController? { tabSet.activeTab.flatMap { tabs[$0] }?.library }
    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSSearchField) === libSearchItem.searchField { libraryTab()?.setSearch(libSearchItem.searchField.stringValue); return }
        active?.searchTyped(searchItem.searchField.stringValue)
    }
    /// Esc en el campo de la biblioteca: limpia y, si ya estaba vacío, devuelve el foco a la lista.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        guard control === libSearchItem.searchField, sel == #selector(NSResponder.cancelOperation(_:)) else { return false }
        if libSearchItem.searchField.stringValue.isEmpty { libraryTab()?.focusResults() }
        else { libSearchItem.searchField.stringValue = ""; libraryTab()?.setSearch("") }
        return true
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSSearchField) !== libSearchItem.searchField else { return }
        let movement = (obj.userInfo?["NSTextMovement"] as? Int) ?? 0
        guard movement == NSReturnTextMovement else { return }
        active?.searchCommitted(searchItem.searchField.stringValue)
    }

    func searchFieldDidEndSearching(_ sender: NSSearchField) { if sender === libSearchItem.searchField { libraryTab()?.setSearch("") } else { active?.clearSearch() } }

    @objc func findNext(_ s: Any?) { active?.findNext(s) }
    @objc func findPrevious(_ s: Any?) { active?.findPrevious(s) }

    // MARK: Zoom, historial, ir a página
    @objc func zoomIn(_ s: Any?) { active?.zoomIn() }
    @objc func zoomOut(_ s: Any?) { active?.zoomOut() }
    @objc func zoomActual(_ s: Any?) { active?.zoomActual() }
    @objc func zoomFit(_ s: Any?) { active?.zoomFit() }
    @objc func fitColumn(_ s: Any?) { active?.fitColumn() }
    @objc func toggleReaderMode(_ s: Any?) { active?.toggleReaderMode() }
    @objc func toggleReflow(_ s: Any?) { active?.toggleReflow() }
    @objc func goBack(_ s: Any?) { active?.goBack(s) }
    @objc func goForward(_ s: Any?) { active?.goForward(s) }

    @objc func navPressed(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { goBack(nil) } else { goForward(nil) }
    }

    @objc func goToPage(_ s: Any?) {
        guard let pane = active, let doc = pane.view.document, let win = window else { return }
        let alert = NSAlert()
        alert.messageText = L("alert.goToPage", doc.pageCount)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: L("button.go")); alert.addButton(withTitle: L("button.cancel"))
        alert.beginSheetModal(for: win) { [weak pane] r in
            guard r == .alertFirstButtonReturn, let n = Int(field.stringValue),
                  (1...doc.pageCount).contains(n), let p = doc.page(at: n - 1), let pane else { return }
            pane.jump { pane.view.go(to: p) }
            pane.hud.show(L("hud.page", n))
        }
        alert.window.makeFirstResponder(field)
    }

    func debugSetZoom(_ z: Double?) { guard let a = active else { return }; if let z { a.view.autoScales = false; a.view.scaleFactor = CGFloat(z) } else { a.zoomFit() } }

    // MARK: Barra lateral
    @objc func toggleOutline(_ s: Any?) {
        guard !showsLibrary else { return }        // la biblioteca no tiene barra lateral
        setSidebarCollapsed(!split.splitViewItems[0].isCollapsed)
    }

    private func setSidebarCollapsed(_ collapsed: Bool) {
        let item = split.splitViewItems[0]
        guard item.isCollapsed != collapsed else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            item.isCollapsed = collapsed
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                item.animator().isCollapsed = collapsed
            }
        }
    }

    /// ⌘⌥1 / ⌘⌥2 / ⌘⌥3: muestra la barra (si estaba plegada) en la pestaña pedida.
    @objc func showThumbnails(_ s: Any?) { showSidebar(.thumbnails) }
    @objc func showOutline(_ s: Any?) { showSidebar(.outline) }
    @objc func showAnnotationsList(_ s: Any?) { showSidebar(.annotations) }
    private func showSidebar(_ m: SidebarMode) {
        sidebarVC.show(m)
        setSidebarCollapsed(false)
    }

    func refreshAnnotationList() {
        guard let a = sidebarContext?.annotations else { sidebarVC.annotationsVC.set(records: []) { _ in "" }; return }
        sidebarVC.annotationsVC.set(records: a.records) { [weak a] in a?.snippet($0) ?? "" }
    }

    // MARK: Panel derecho (⌥⌘0): notas y pines del documento del panel activo
    @objc func toggleRightPanel(_ s: Any?) { if rightPanel == nil { showRightPanel(tab: nil) } else { closeRightPanel() } }

    /// Abre el panel (si estaba cerrado) y, si se pide, cambia de pestaña.
    func showRightPanel(tab: RightPanelViewController.Tab?) {
        guard active != nil else { return }
        if let p = rightPanel { if let tab { p.show(tab: tab) }; return }
        let p = RightPanelViewController(tab: tab)
        p.onJump = { [weak self] loc in guard let pane = self?.active else { return }; pane.jump { pane.go(to: loc) } }
        let item = NSSplitViewItem(viewController: p)
        item.canCollapse = false; item.minimumThickness = 260; item.maximumThickness = 560; item.holdingPriority = .init(255)
        split.addSplitViewItem(item)
        rightPanel = p; rightItem = item
        if let a = active { p.configure(context: a.context) }
        let saved = UserDefaults.standard.double(forKey: Self.rightWidthKey)
        let w = saved > 0 ? CGFloat(saved) : 340
        split.splitView.layoutSubtreeIfNeeded()
        split.splitView.setPosition(max(split.splitView.bounds.width - w - split.splitView.dividerThickness, 300), ofDividerAt: split.splitViewItems.count - 2)
        NotificationCenter.default.addObserver(self, selector: #selector(rightPanelResized), name: NSSplitView.didResizeSubviewsNotification, object: split.splitView)
    }

    @objc private func rightPanelResized(_ n: Notification) {
        guard let w = rightItem?.viewController.view.frame.width, w > 200 else { return }
        UserDefaults.standard.set(Double(w), forKey: Self.rightWidthKey)
    }

    /// Cierra el panel: guarda lo que se esté escribiendo, quita la vista y suelta caché y controladores.
    private func closeRightPanel() {
        guard let p = rightPanel, let item = rightItem else { return }
        NotificationCenter.default.removeObserver(self, name: NSSplitView.didResizeSubviewsNotification, object: split.splitView)
        p.teardown()
        split.removeSplitViewItem(item)
        rightPanel = nil; rightItem = nil
        MemoryRelief.trim()
    }

    // MARK: Páginas oscuras
    @objc func applyPageTheme() {
        panes.forEach { $0.applyPageTheme() }
        sidebarVC.thumbs.tone = prefs.tone
    }

    // MARK: Anotaciones (menú, paleta, exportar): el controlador es del documento; se apunta al visor activo antes de usarlo
    private var annotations: AnnotationController? {
        guard let pane = active else { return nil }
        let a = pane.context.annotations
        a?.attach(to: pane.view)
        return a
    }

    @objc func annotateHighlight(_ s: Any?) { annotateOrArm(.highlight) }
    @objc func annotateUnderline(_ s: Any?) { annotateOrArm(.underline) }
    @objc func annotateStrike(_ s: Any?) { annotateOrArm(.strikeOut) }
    @objc func annotateNote(_ s: Any?) { let a = annotations; a?.armed = (a?.armed == .note) ? nil : .note }

    /// Con texto seleccionado anota ya; sin selección arma la herramienta para la siguiente.
    private func annotateOrArm(_ kind: AnnotationKind) {
        guard let a = annotations else { return }
        if !a.annotateSelection(kind) { a.armed = (a.armed == kind) ? nil : kind }
    }

    /// Paleta de anotaciones: el popover cuelga del botón «Anotar» de la barra de herramientas. Si el botón no se ve
    /// (elemento en el menú de desbordamiento, barra personalizada), se ancla a la esquina superior derecha del contenido, justo bajo la barra.
    @objc func showAnnotationPalette(_ s: Any?) {
        guard let a = annotations else { return }
        if palettePopover.isShown { palettePopover.close(); return }
        let vc = AnnotationPaletteViewController(controller: a)
        vc.loadViewIfNeeded()                                   // calcula el tamaño antes de mostrar
        palettePopover.contentViewController = vc
        palettePopover.contentSize = vc.preferredContentSize
        palettePopover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        palettePopover.behavior = .semitransient
        if let b = annotateButton, b.window === window, !b.isHiddenOrHasHiddenAncestor, b.bounds.width > 0 {
            palettePopover.show(relativeTo: b.bounds, of: b, preferredEdge: b.isFlipped ? .maxY : .minY)
        } else {
            let r = NSRect(x: content.bounds.maxX - 60, y: content.bounds.maxY - 1, width: 24, height: 1)
            palettePopover.show(relativeTo: r, of: content, preferredEdge: content.isFlipped ? .maxY : .minY)
        }
    }

    @objc func exportAnnotated(_ s: Any?) { annotations?.exportCopy() }
    @objc func exportMarkdown(_ s: Any?) { annotations?.exportMarkdown() }

    @objc func annotationToolChanged() {
        let armed = active?.context.annotations?.armed != nil
        let img = NSImage(systemSymbolName: armed ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle", accessibilityDescription: L("menu.annotate"))
        annotateItem?.image = img; annotateButton?.image = img
        annotateItem?.label = armed ? L("toolbar.annotating") : L("menu.annotate")
    }

    // MARK: Recorte de márgenes, guía de lectura y recortes flotantes
    @objc func toggleAutoCrop(_ s: Any?) { if let a = active { a.setAutoCrop(!a.context.cropOn) } }
    @objc func toggleGuide(_ s: Any?) { active?.toggleGuide() }
    @objc func startSnapshot(_ s: Any?) { active?.startSnapshot() }
}

extension ReaderWindowController: NSToolbarItemValidation {
    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        switch item.itemIdentifier.rawValue {
        case "nav": (item as? NSToolbarItemGroup)?.subitems.enumerated().forEach { $1.isEnabled = $0 == 0 ? (active?.canGoBack ?? false) : (active?.canGoForward ?? false) }; return true
        default: return true
        }
    }
}

extension Notification.Name { static let pageThemeChanged = Notification.Name("ReaderPageThemeChanged") }

extension ReaderWindowController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if active == nil {
            if item.action == #selector(focusSearch(_:)) { return showsLibrary }
            let docOnly: [Selector] = [#selector(toggleAutoCrop(_:)), #selector(toggleReaderMode(_:)), #selector(toggleReflow(_:)), #selector(toggleGuide(_:)),
                #selector(toggleSplit(_:)), #selector(toggleRightPanel(_:)), #selector(zoomIn(_:)), #selector(zoomOut(_:)), #selector(zoomActual(_:)),
                #selector(zoomFit(_:)), #selector(fitColumn(_:)), #selector(goBack(_:)), #selector(goForward(_:)), #selector(goToPage(_:)),
                #selector(focusSearch(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)), #selector(startSnapshot(_:)),
                #selector(annotateHighlight(_:)), #selector(annotateUnderline(_:)), #selector(annotateStrike(_:)), #selector(annotateNote(_:)),
                #selector(showAnnotationPalette(_:)), #selector(exportAnnotated(_:)), #selector(exportMarkdown(_:)), #selector(toggleOutline(_:)),
                #selector(showThumbnails(_:)), #selector(showOutline(_:)), #selector(showAnnotationsList(_:))]
            if let sel = item.action, docOnly.contains(sel) { return false }
        }
        if item.action == #selector(reopenClosedTab(_:)) { return !closedTabs.isEmpty }
        if item.action == #selector(toggleAutoCrop(_:)) { item.state = active?.context.cropOn == true ? .on : .off }
        if item.action == #selector(toggleReaderMode(_:)) { item.state = active?.readerModeOn == true ? .on : .off }
        if item.action == #selector(toggleReflow(_:)) { item.state = active?.isReflowOn == true ? .on : .off }
        if item.action == #selector(toggleGuide(_:)) { item.state = active?.guideOn == true ? .on : .off }
        if item.action == #selector(toggleSplit(_:)) { item.state = tabSet.isSplit ? .on : .off }
        if item.action == #selector(toggleRightPanel(_:)) { item.state = rightPanel != nil ? .on : .off }
        if item.action == #selector(closePane(_:)) || item.action == #selector(switchPane(_:)) || item.action == #selector(unsplit(_:)) { return tabSet.isSplit }
        if item.action == #selector(closeOtherTabs(_:)) || item.action == #selector(selectNextTab(_:)) || item.action == #selector(selectPreviousTab(_:)) { return tabSet.count > 1 }
        if item.action == #selector(selectTabNumber(_:)) { return item.tag == 9 ? !tabSet.documents.isEmpty : item.tag <= tabSet.documents.count }
        // PDF sin índice: la opción desaparece. Se decide al validar "Miniaturas" (siempre visible), porque
        // AppKit no vuelve a validar un ítem que ya está oculto y se quedaría así al cambiar de ventana.
        if item.action == #selector(showThumbnails(_:)) {
            item.menu?.items.first { $0.action == #selector(showOutline(_:)) }?.isHidden = !sidebarVC.hasOutline
        }
        if item.action == #selector(showOutline(_:)), !sidebarVC.hasOutline { return false }
        let modes: [(Selector, SidebarMode)] = [(#selector(showThumbnails(_:)), .thumbnails), (#selector(showOutline(_:)), .outline),
                                                (#selector(showAnnotationsList(_:)), .annotations)]
        if let m = modes.first(where: { $0.0 == item.action })?.1 { item.state = sidebarVC.mode == m ? .on : .off }
        return true
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}


/// Divisor de los paneles: 6 pt con una línea tenue; zona de agarre de 22 pt (delegado), cursor de redimensionar y doble clic → 50/50.
/// Al pasar el ratón la línea se engrosa con el color de acento y aparece un agarre en cápsula (animado; sin animación con «Reducir movimiento»).
/// Solo reacciona a eventos del ratón: sin temporizadores.
final class PanesSplitView: NSSplitView {
    override var dividerThickness: CGFloat { 6 }
    override var dividerColor: NSColor { .separatorColor }
    private static let grab: CGFloat = 8
    private let handle = NSView()
    private let line = CALayer(), grip = CALayer()
    private var tracking: NSTrackingArea?
    private var hovering = false
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override init(frame: NSRect) { super.init(frame: frame); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }
    private func setup() {
        handle.wantsLayer = true; handle.isHidden = true
        handle.layer?.addSublayer(line); handle.layer?.addSublayer(grip)
        line.opacity = 0; grip.opacity = 0
        addSubview(handle)
        removeArrangedSubview(handle)     // addSubview lo convertía en un panel más (hueco de 12 pt y «divisor» visible con un solo documento)
    }
    /// Un hueco de 6 pt entre los dos paneles (sin él no hay divisor).
    private func gap() -> NSRect? {
        guard arrangedSubviews.count == 2 else { return nil }
        return NSRect(x: arrangedSubviews[0].frame.maxX, y: 0, width: dividerThickness, height: bounds.height)
    }
    private func grabRect() -> NSRect? { gap()?.insetBy(dx: -Self.grab, dy: 0) }

    override func drawDivider(in rect: NSRect) {
        dividerColor.setFill()
        NSRect(x: rect.midX - 0.5, y: rect.minY, width: 1, height: rect.height).fill()
    }
    override func layout() {
        super.layout()
        guard let g = gap() else { handle.isHidden = true; hovering = false; return }
        handle.isHidden = false
        handle.frame = g
        let w: CGFloat = hovering ? 3 : 1
        withoutAnimation {
            line.frame = NSRect(x: (g.width - w) / 2, y: 0, width: w, height: g.height)
            grip.frame = NSRect(x: (g.width - 4) / 2, y: (g.height - 40) / 2, width: 4, height: 40)
            grip.cornerRadius = 2
        }
        restyle()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); restyle() }
    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            line.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor
            grip.backgroundColor = NSColor.secondaryLabelColor.cgColor
        }
    }
    private func withoutAnimation(_ body: () -> Void) {
        CATransaction.begin(); CATransaction.setDisableActions(true); body(); CATransaction.commit()
    }
    private func setHover(_ on: Bool) {
        guard on != hovering else { return }
        hovering = on
        guard let g = gap() else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(reduceMotion ? 0 : 0.15)
        let w: CGFloat = on ? 3 : 1
        line.frame = NSRect(x: (g.width - w) / 2, y: 0, width: w, height: g.height)
        line.opacity = on ? 1 : 0
        grip.opacity = on ? 0.85 : 0
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t); tracking = nil }
        guard let r = grabRect() else { return }
        let t = NSTrackingArea(rect: r, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(t); tracking = t
    }
    override func mouseEntered(with event: NSEvent) { setHover(true) }
    override func mouseExited(with event: NSEvent) { setHover(false) }
    override func resetCursorRects() {
        super.resetCursorRects()
        if let r = grabRect() { addCursorRect(r, cursor: .resizeLeftRight) }
        updateTrackingAreas()      // el divisor se mueve: el área de seguimiento lo sigue
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2, let r = grabRect(), r.contains(p) {
            setPosition(((bounds.width - dividerThickness) / 2).rounded(), ofDividerAt: 0)
            return
        }
        let onDivider = grabRect()?.contains(p) ?? false
        if onDivider { setHover(true) }
        super.mouseDown(with: event)       // el arrastre se resuelve aquí dentro
        if onDivider {
            let q = convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
            setHover(grabRect()?.contains(q) ?? false)
        }
    }
}
