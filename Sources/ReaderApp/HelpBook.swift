import AppKit
import ReaderPDF

/// Ayuda → «Ayuda de OptiReader» (⌘?). El libro `OptiReader.help` lo genera `helpgen` y lo copia scripts/bundle.sh a Contents/Resources;
/// el Info.plist lo registra con CFBundleHelpBookFolder/Name para Help Viewer.
enum HelpBook {
    static let folder = "\(Loc.appName).help"

    /// Página de inicio del libro en el idioma de la interfaz (inglés si no hay traducción).
    static var indexURL: URL? {
        guard let res = Bundle.main.resourceURL?.appendingPathComponent(folder).appendingPathComponent("Contents/Resources") else { return nil }
        for lang in [Loc.language, "en"] {
            let u = res.appendingPathComponent("\(lang).lproj/index.html")
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    /// Help Viewer solo conoce los libros de apps registradas en Launch Services (la copia instalada, no la de trabajo de
    /// scripts/bundle.sh, que se da de baja), y `showHelp` no avisa si falla. Por eso, si Help Viewer no aparece en 2 s,
    /// se abre la misma página HTML en el navegador predeterminado.
    static func show() {
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleHelpBookName") != nil { NSApp.showHelp(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard !NSWorkspace.shared.runningApplications.contains(where: { ($0.bundleIdentifier ?? "").lowercased().contains("helpviewer") }) else { return }
            if let u = indexURL { NSWorkspace.shared.open(u) } else { NSSound.beep() }
        }
    }
}
