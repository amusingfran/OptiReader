import AppKit
import PDFKit
import ReaderPDF

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleDarkPages(_:)) { item.state = PagePreferences().darkPages ? .on : .off }
        if item.action == #selector(toggleOCR(_:)) { item.state = PageOCR.enabled ? .on : .off }
        if item.action == #selector(setPageTone(_:)) { item.state = PagePreferences().tone == PageTone.allCases[item.tag] ? .on : .off }
        return true
    }

    private var controllers: [ReaderWindowController] = []
    private var openRequested = false

    /// Archivo → Biblioteca (⇧⌘B): la biblioteca es una pestaña de la ventana de lectura; sin ventana, se abre una con ella.
    @objc func showLibrary(_ sender: Any?) {
        if let c = frontReader() { c.showLibraryTab(); c.window?.makeKeyAndOrderFront(nil) } else { openLibraryWindow() }
    }

    /// Ventana nueva cuya única pestaña es la biblioteca.
    private func openLibraryWindow() {
        let wc = ReaderWindowController(showingLibrary: true)
        register(wc)
        wc.showWindow(nil)
    }

    private func register(_ wc: ReaderWindowController) {
        wc.onClose = { [weak self, weak wc] in self?.controllers.removeAll { $0 === wc } }
        controllers.append(wc)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false      // la app tiene sus propias pestañas: macOS no añade «Mostrar barra de pestañas»
        NSApp.mainMenu = MainMenu.build()
        // La interfaz sigue la apariencia del sistema. Solo para pruebas: `-ForceAppearance dark|light` al lanzar.
        switch UserDefaults.standard.string(forKey: "ForceAppearance") {
        case "dark"?: NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light"?: NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        AppPaths.migrateFromReader()      // antes de leer preferencias, recientes o sesiones
        installDebugHooks()
        dumpMenusIfRequested()
        NSApp.activate(ignoringOtherApps: true)
        // Primera ejecución: se abre el tutorial incluido en la app (solo esa vez; luego, menú Ayuda).
        // Está solo en español, así que en otro idioma se empieza por la Biblioteca.
        if Loc.language == "es", Self.tutorialURL != nil, FirstRunGate().consume() { showTutorial(nil) }
        // Si la app se lanzó para abrir un archivo o un enlace, ese evento llega justo después: se espera un
        // instante (una sola vez) y la biblioteca solo aparece si no se abrió nada.
        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.controllers.isEmpty, !self.openRequested else { return }
            self.showLibrary(nil)
        } }
    }

    /// Solo para pruebas de rendimiento: con `READER_DEBUG=1` en el entorno, `notifyutil -p local.optireader.debug.{newtab,closetab,reopentab,palette,zoom4,zoom8,fit}`
    /// abre/cierra/reabre pestañas, abre la paleta de anotaciones o fija el zoom de la ventana al frente. Sin la variable no se registra nada.
    private func installDebugHooks() {
        guard ProcessInfo.processInfo.environment["READER_DEBUG"] == "1" else { return }
        if ProcessInfo.processInfo.environment["READER_DEBUG_DARK"] == "1" { NSApp.appearance = NSAppearance(named: .darkAqua) }   // solo para capturas de prueba
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let cb: CFNotificationCallback = { _, observer, name, _, _ in
            guard let observer, let name else { return }
            let me = Unmanaged<AppDelegate>.fromOpaque(observer).takeUnretainedValue()
            let n = name.rawValue as String
            DispatchQueue.main.async { me.debugCommand(String(n.dropFirst("local.optireader.debug.".count))) }
        }
        for n in ["dump", "open", "newtab", "closetab", "reopentab", "palette", "zoom4", "zoom8", "fit", "help"] {
            CFNotificationCenterAddObserver(center, Unmanaged.passUnretained(self).toOpaque(), cb, "local.optireader.debug.\(n)" as CFString, nil, .deliverImmediately)
        }
    }
    /// Solo para comprobar traducciones: con `READER_DUMP_MENU=1` imprime los títulos del menú principal, la ayuda y el idioma
    /// elegido (`-AppleLanguages "(en)"` o `"(es)"`) y sigue su curso. Sin la variable no hace nada.
    private func dumpMenusIfRequested() {
        guard ProcessInfo.processInfo.environment["READER_DUMP_MENU"] == "1", let menu = NSApp.mainMenu else { return }
        var lines = ["language=\(Loc.language)", "bundle=\(Loc.bundle.bundlePath)", "help=\(HelpBook.indexURL?.path ?? "-")"]
        for item in menu.items { lines.append("menu=\(item.submenu?.title ?? item.title): " + (item.submenu?.items.map(\.title).joined(separator: " | ") ?? "")) }
        print(lines.joined(separator: "\n")); fflush(stdout)
    }
    private func debugCommand(_ c: String) {
        if c == "help" { showHelp(nil); return }
        if c == "open" {        // abre los PDF listados (uno por línea) en el archivo que indica READER_DEBUG_OPEN_FILE
            guard let f = ProcessInfo.processInfo.environment["READER_DEBUG_OPEN_FILE"], let text = try? String(contentsOfFile: f, encoding: .utf8) else { return }
            for line in text.split(separator: "\n") { open(url: URL(fileURLWithPath: String(line))) }
            return
        }
        if c == "dump" {
            func walk(_ v: NSView, _ d: Int) {
                FileHandle.standardError.write(Data((String(repeating: " ", count: d) + "\(type(of: v)) \(v.frame) hidden=\(v.isHidden)\n").utf8))
                if d < 9 { v.subviews.forEach { walk($0, d + 1) } }
            }
            if let v = NSApp.keyWindow?.contentView { walk(v, 0) }
            return
        }
        guard let r = frontReader() else { return }
        switch c {
        case "newtab": r.newLibraryTab()
        case "closetab": r.closeTab(nil)
        case "reopentab": r.reopenClosedTab(nil)
        case "palette": r.showAnnotationPalette(nil)
        case "zoom4": r.debugSetZoom(4)
        case "zoom8": r.debugSetZoom(8)
        case "fit": r.debugSetZoom(nil)
        default: break
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Abre PDFs y enlaces profundos `optireader://open?path=…&page=N&x=…&y=…` (los del Markdown exportado).
    func application(_ application: NSApplication, open urls: [URL]) {
        openRequested = true
        for u in urls {
            if var link = DeepLink.parse(u) {
                // Sin `y` el enlace apunta a la página, no a su borde inferior (y=0): se sube a la parte superior de la página.
                if URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "y" }) != true { link.location.y = .infinity }
                let file = URL(fileURLWithPath: link.path)
                // `&split=1`: abre el archivo en el otro panel de la ventana activa (útil desde scripts).
                let wantsSplit = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "split" && $0.value == "1" } ?? false
                if wantsSplit, let c = frontReader(), !c.showsFile(file) {
                    c.openInOtherPane(url: file)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { c.go(to: link.location) }
                    continue
                }
                if let c = controllers.first(where: { $0.showsFile(file) }) { c.window?.makeKeyAndOrderFront(nil); c.focusPane(showing: file); c.jump { c.go(to: link.location) } }   // documento ya abierto: es un salto, Retroceso vuelve
                else {
                    let c = open(url: file)         // la restauración de sesión corre en el siguiente ciclo: se salta después
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { c?.go(to: link.location) }
                }
            } else if u.isFileURL { open(url: u) }
        }
    }

    /// El tutorial es un PDF de contenido, solo en español (no se traduce): con la interfaz en otro idioma no se ofrece.
    static var tutorialURL: URL? { Loc.language == "es" ? Bundle.main.url(forResource: "Tutorial", withExtension: "pdf") : nil }

    /// OptiReader → Acerca de OptiReader: panel estándar con el lema y la licencia.
    @objc func showAbout(_ sender: Any?) {
        let center = NSMutableParagraphStyle(); center.alignment = .center
        let credits = NSMutableAttributedString(string: L("app.slogan").replacingOccurrences(of: "Fiat lux: ", with: "Fiat lux:\n") + "\n\n", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor, .paragraphStyle: center])
        credits.append(NSAttributedString(string: L("about.credits"), attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: center]))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    /// Ayuda → Ayuda de OptiReader (⌘?): abre el libro de ayuda del paquete.
    @objc func showHelp(_ sender: Any?) { HelpBook.show() }

    /// Ayuda → Tutorial de OptiReader: si ya está abierto, lo trae al frente en vez de duplicarlo.
    @objc func showTutorial(_ sender: Any?) {
        guard let url = Self.tutorialURL else { NSSound.beep(); return }
        open(url: url)
    }

    /// ⌘⇧D: invierte las páginas en todas las ventanas y recuerda la preferencia.
    @objc func toggleDarkPages(_ sender: Any?) {
        PagePreferences().toggleDarkPages()
        NotificationCenter.default.post(name: .pageThemeChanged, object: nil)
    }

    /// Visualización → Reconocer texto en páginas escaneadas (OCR bajo demanda, apagado por defecto).
    @objc func toggleOCR(_ sender: Any?) {
        PageOCR.enabled.toggle()
        NotificationCenter.default.post(name: .ocrPreferenceChanged, object: nil)
    }

    /// Visualización → Tono de página: normal, sepia u oscuro (el tag del ítem es el índice en `PageTone.allCases`).
    @objc func setPageTone(_ sender: NSMenuItem) {
        guard PageTone.allCases.indices.contains(sender.tag) else { return }
        PagePreferences().tone = PageTone.allCases[sender.tag]
        NotificationCenter.default.post(name: .pageThemeChanged, object: nil)
    }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        panel.urls.forEach { open(url: $0) }
    }

    /// ⌘N: otra ventana con el mismo PDF (scroll, historial y búsqueda propios; marcas e índice compartidos en disco).
    @objc func newWindowForCurrentDocument(_ sender: Any?) {
        guard let wc = frontReader(), let url = wc.activeURL else { return }
        open(url: url, cascadingFrom: wc.window, newWindow: true)
    }

    /// ⌘T: pestaña nueva con la biblioteca; el libro que se elija sustituye a esa pestaña.
    @objc func newTab(_ sender: Any?) {
        if let c = frontReader() { c.newLibraryTab(); c.window?.makeKeyAndOrderFront(nil) } else { openLibraryWindow() }
    }

    /// ⌘W cuando la ventana activa no es de lectura (la biblioteca): cierra esa ventana.
    @objc func closeTab(_ sender: Any?) { NSApp.keyWindow?.performClose(nil) }

    /// La ventana de lectura que está más al frente.
    func frontReader() -> ReaderWindowController? {
        NSApp.orderedWindows.lazy.compactMap { $0.windowController as? ReaderWindowController }.first { controllers.contains($0) } ?? controllers.last
    }

    /// Abre un PDF como pestaña de la ventana de lectura que está al frente (o enfoca su pestaña si ya está abierto en alguna
    /// ventana). Sin ventana de lectura, o con `newWindow`, crea una.
    @discardableResult
    func open(url: URL, cascadingFrom origin: NSWindow? = nil, newWindow: Bool = false) -> ReaderWindowController? {
        if !newWindow {
            if let c = controllers.first(where: { $0.showsFile(url) }) {
                c.window?.makeKeyAndOrderFront(nil); c.focusPane(showing: url); return c
            }
            if let c = frontReader() {
                guard c.openTab(url: url) else { return nil }
                c.window?.makeKeyAndOrderFront(nil); return c
            }
        }
        guard let doc = PDFDocument(url: url) else { return nil }
        let wc = ReaderWindowController(document: doc, url: url)
        if let origin, let w = wc.window {
            w.setFrame(origin.frame, display: false)
            w.setFrameTopLeftPoint(w.cascadeTopLeft(from: NSPoint(x: origin.frame.minX, y: origin.frame.maxY)))
        }
        register(wc)
        wc.showWindow(nil)
        wc.animateDocumentOpening()
        return wc
    }
}
