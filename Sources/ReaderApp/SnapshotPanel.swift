import AppKit
import ReaderPDF

/// Recorte flotante: ventana ligera siempre visible con la imagen de una región (tabla de constantes, matriz…).
final class SnapshotPanel: NSPanel {
    var onClosed: ((SnapshotPanel) -> Void)?
    private var onPin: (() -> Void)?

    /// `image` suele ser vectorial (PDF): al agrandar la ventana el recorte sigue nítido.
    init(image: NSImage, title: String, near: NSPoint, screen: NSScreen?, filters: [CIFilter]? = nil) {
        let pts = image.size
        let maxW: CGFloat = 640
        let maxH = max(40, (screen?.visibleFrame.height ?? 900) - 64)
        let k = min(1, maxW / pts.width, maxH / pts.height)
        let size = NSSize(width: max(120, pts.width * k), height: max(40, pts.height * k))
        super.init(contentRect: NSRect(origin: near, size: size),
                   styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        self.title = title
        isFloatingPanel = true; level = .floating; hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenAuxiliary]
        let iv = NSImageView(frame: NSRect(origin: .zero, size: size))
        iv.image = image; iv.imageScaling = .scaleProportionallyUpOrDown
        if let filters { iv.wantsLayer = true; iv.layer?.filters = filters }
        iv.autoresizingMask = [.width, .height]
        contentView = iv
        contentAspectRatio = size
        if let visible = screen?.visibleFrame {
            let x = max(visible.minX, min(near.x, visible.maxX - frame.width))
            let y = max(visible.minY, min(near.y, visible.maxY - frame.height))
            setFrameOrigin(NSPoint(x: x, y: y))
        }
    }

    /// Botón «Fijar» en la barra de título: convierte este recorte en un pin permanente del libro.
    func enablePin(_ action: @escaping () -> Void) {
        onPin = action
        let b = NSButton(title: L("cmd.pin"), target: self, action: #selector(pinTapped))
        b.image = NSImage(systemSymbolName: "pin", accessibilityDescription: L("cmd.pin"))
        b.imagePosition = .imageLeading; b.bezelStyle = .accessoryBarAction; b.controlSize = .small
        b.toolTip = L("tip.savePin")
        let vc = NSTitlebarAccessoryViewController(); vc.view = b; vc.layoutAttribute = .trailing
        addTitlebarAccessoryViewController(vc)
    }
    @objc private func pinTapped() { onPin?() }

    override func close() { super.close(); onClosed?(self) }
}
