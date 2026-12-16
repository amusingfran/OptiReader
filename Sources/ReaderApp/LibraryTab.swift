import AppKit
import ReaderPDF

/// Pestaña «Biblioteca»: la biblioteca dentro de la ventana de lectura (como la página de pestaña nueva de un navegador).
/// Pone la franja de controles de arriba (origen, orden, vista, carpeta, actualizar) sobre `LibraryPageController`, que es la
/// página (Seguir leyendo, búsqueda, filtros, cuadrícula). Mientras no se ve suelta datos y portadas (`release`); al verse los vuelve a leer.
final class LibraryTabController: NSObject {
    private let page = LibraryPageController()
    let view = NSView()
    /// Recuento de documentos (o «Cargando…»): la ventana lo muestra como subtítulo mientras se ve la biblioteca.
    private(set) var statusText = ""
    private(set) var isShown = false

    /// La ventana de lectura que contiene esta pestaña (si no, la que esté al frente).
    private var owner: ReaderWindowController? {
        view.window?.windowController as? ReaderWindowController ?? (NSApp.delegate as? AppDelegate)?.frontReader()
    }

    override init() {
        super.init()
        page.onOpen = { [weak self] url in
            if let o = self?.owner { o.openTab(url: url); o.window?.makeKeyAndOrderFront(nil) } else { (NSApp.delegate as? AppDelegate)?.open(url: url) }
        }
        page.onOpenBackground = { [weak self] url in
            if let o = self?.owner { o.openBackgroundTab(url: url) } else { (NSApp.delegate as? AppDelegate)?.open(url: url) }
        }
        page.onQueryChanged = { [weak self] _, _ in self?.owner?.syncLibraryToolbar() }
        page.onChooseOpenPanel = { (NSApp.delegate as? AppDelegate)?.openDocument(nil) }
        page.onStatus = { [weak self] s in self?.statusText = s; self?.owner?.syncLibraryToolbar() }
        // Desde una pestaña de biblioteca no hay «otro panel» donde abrir (la biblioteca no se divide): `hasOtherPane` queda en false.
        let content = page.content
        content.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: view.topAnchor), content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor), content.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
    }

    /// La pestaña pasa a verse: lee los datos (portadas solo de lo visible) y deja el foco en la lista.
    func show() {
        guard !isShown else { return }
        isShown = true
        page.show()
        DispatchQueue.main.async { [weak self] in
            self?.focusResults()
        }
    }

    func focusResults() {
        guard isShown, let window = view.window else { return }
        let results = page.focusView
        window.makeFirstResponder(results.isHiddenOrHasHiddenAncestor ? nil : results)
    }

    /// La pestaña deja de verse o se cierra: se suelta todo.
    func release() {
        guard isShown else { return }
        isShown = false
        page.release()
    }

    /// ⌘F con la biblioteca a la vista.
    func focusSearch() { owner?.focusLibrarySearch() }
    /// Búsqueda y filtro rápido: los pone y lee la barra de herramientas de la ventana.
    var searchText: String { page.searchText }
    var filterIndex: Int { page.filterIndex }
    func setSearch(_ s: String) { page.setSearch(s) }
    func setFilter(_ i: Int) { page.setFilter(i) }

    // Los controles viven en la barra de herramientas de la ventana, que los lee y los pone con estos métodos.
    var sourceIndex: Int { page.sourceIndex }
    var viewIndex: Int { page.viewIndex }
    func setSource(_ i: Int) { page.setSource(i) }
    func setView(_ i: Int) { page.setView(i); page.focusView.window?.makeFirstResponder(page.focusView) }
    func chooseFolder() { page.chooseFolder(); owner?.syncLibraryToolbar() }
    func refresh() { page.refresh() }
}
