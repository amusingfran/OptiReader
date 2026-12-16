import AppKit

/// Capa transparente sobre el visor (no recibe clics): guía de lectura y rectángulo de selección de recortes.
final class OverlayView: NSView {
    var guideOn = false { didSet { needsDisplay = true } }
    /// Centro vertical de la franja, en coordenadas de la vista.
    var guideY: CGFloat = 0 { didSet { if guideOn { needsDisplay = true } } }
    var guideHeight: CGFloat = 30
    var marquee: NSRect? { didSet { needsDisplay = true } }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        if guideOn {
            let band = NSRect(x: 0, y: guideY - guideHeight / 2, width: bounds.width, height: guideHeight)
            NSColor.black.withAlphaComponent(0.32).setFill()
            NSRect(x: 0, y: band.maxY, width: bounds.width, height: max(0, bounds.maxY - band.maxY)).fill()
            NSRect(x: 0, y: 0, width: bounds.width, height: max(0, band.minY)).fill()
            NSColor.controlAccentColor.withAlphaComponent(0.55).setFill()
            NSRect(x: 0, y: band.minY - 1, width: bounds.width, height: 1).fill()
            NSRect(x: 0, y: band.maxY, width: bounds.width, height: 1).fill()
        }
        if let m = marquee {
            NSColor.controlAccentColor.withAlphaComponent(0.14).setFill(); m.fill()
            NSColor.controlAccentColor.setStroke()
            let p = NSBezierPath(rect: m); p.lineWidth = 1.5; p.setLineDash([5, 3], count: 2, phase: 0); p.stroke()
        }
    }
}
