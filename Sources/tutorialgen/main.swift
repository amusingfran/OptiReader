import Foundation
import ReaderPDF

// Uso: tutorialgen <carpeta>  — genera <idioma>/Tutorial.pdf para cada idioma.
guard CommandLine.arguments.count > 1 else { print("uso: tutorialgen <carpeta>"); exit(1) }
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
do {
    for (lang, content) in TutorialContent.all {
        let url = folder.appendingPathComponent("\(lang)/Tutorial.pdf")      // la pestaña muestra el nombre del archivo
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try TutorialBuilder.write(content, to: url); print("OK \(url.path)")
    }
} catch { print("error: \(error)"); exit(1) }
