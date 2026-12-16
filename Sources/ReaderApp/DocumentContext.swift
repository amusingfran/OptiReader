import AppKit
import PDFKit
import ReaderPDF

extension Notification.Name {
    /// object = DocumentContext. Los paneles que lo muestran guardan su posición antes de que cambien las cajas de página…
    static let documentCropWillChange = Notification.Name("ReaderDocumentCropWillChange")
    /// …y vuelven a maquetar después.
    static let documentCropDidChange = Notification.Name("ReaderDocumentCropDidChange")
    /// object = DocumentContext. Cambió el resumen, un comentario o la lista de pines (los escribe quien sea; el panel derecho relee).
    /// Se activó o desactivó «Reconocer texto en páginas escaneadas».
    static let ocrPreferenceChanged = Notification.Name("ReaderOCRPreferenceChanged")
    static let documentNotesChanged = Notification.Name("ReaderDocumentNotesChanged")
}

/// Un PDF abierto dentro de una ventana, compartido por todos los paneles que lo muestran:
/// un solo `PDFDocument`, sus marcas, sus anotaciones, el recorte de márgenes (cambia las cajas de página, así que es del
/// documento y no del panel) y la sesión guardada.
final class DocumentContext {
    let document: PDFDocument
    let url: URL
    let id: String?
    var marks: MarkStore?
    var annotations: AnnotationController?
    let sessionStore: SessionStore?
    // Recorte de márgenes
    var cropOn = false
    var originalCrops: [Int: CGRect] = [:]
    var cropToken = 0
    let resolver: DestinationResolver
    /// OCR bajo demanda de páginas escaneadas (no hace nada hasta que se pide; compartido por los paneles).
    lazy var ocr = PageOCR(url: url, documentID: id)
    // Notas y pines (JSON pequeños; se crean al primer uso)
    lazy var notesStore: NotesStore? = id.map { NotesStore(documentID: $0) }
    lazy var pinStore: PinStore? = id.map { PinStore(documentID: $0) }

    init(document: PDFDocument, url: URL) {
        self.document = document; self.url = url
        id = DocumentID.hash(of: url)
        marks = id.map { MarkStore(documentID: $0) }
        sessionStore = (url != AppDelegate.tutorialURL) ? id.map { SessionStore(documentID: $0) } : nil
        resolver = DestinationResolver(document: document, fileURL: url, documentID: id)
        if let id, url != AppDelegate.tutorialURL { RecentsStore().record(path: url.path, documentID: id) }     // biblioteca → Recientes
    }

    /// Crea el controlador de anotaciones (uno por documento) apuntando al primer visor.
    func makeAnnotations(view: ReaderPDFView, window: NSWindow, panesShowingThis: @escaping () -> [ReaderPDFView]) {
        guard annotations == nil, let id else { return }
        let a = AnnotationController(pdfView: view, window: window, docID: id, sourceURL: url)
        a.allViews = panesShowingThis
        annotations = a
    }

    /// Cambia la caja de recorte de cada página (solo en memoria: el archivo no se toca) y avisa a los paneles.
    func applyCrops(_ r: AutoCrop.Result?) {
        NotificationCenter.default.post(name: .documentCropWillChange, object: self)
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            if originalCrops[i] == nil { originalCrops[i] = page.bounds(for: .cropBox) }
            let orig = originalCrops[i]!
            if let r {
                let n = r.rect(forPage: i).intersection(orig)
                page.setBounds(n.isNull || n.width < 60 || n.height < 60 ? orig : n, for: .cropBox)
            } else { page.setBounds(orig, for: .cropBox) }
        }
        if r == nil { originalCrops.removeAll() }
        NotificationCenter.default.post(name: .documentCropDidChange, object: self)
    }

    /// Fija una región (espacio de página) como pin del libro. false si el documento no tiene identificador.
    @discardableResult
    func addPin(page: Int, rect: CGRect, caption: String?) -> Bool {
        guard pinStore != nil else { return false }
        pinStore?.add(Pin(page: page, rect: rect, caption: caption))
        NotificationCenter.default.post(name: .documentNotesChanged, object: self)
        return true
    }

    /// Añade texto al final del resumen del libro.
    func appendToNotes(_ text: String) {
        notesStore?.appendToSummary(text)
        NotificationCenter.default.post(name: .documentNotesChanged, object: self)
    }

    /// Ningún panel lo usa ya: se cancela cualquier cálculo de recorte en curso.
    func teardown() { cropToken += 1; annotations?.allViews = { [] } }
}
