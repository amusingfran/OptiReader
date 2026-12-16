import Foundation
import Testing
@testable import ReaderKit

struct AppPathsTests {
    private func sandbox() throws -> (old: URL, new: URL) {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("optireader-\(UUID().uuidString)")
        let old = d.appendingPathComponent("Reader")
        for (dir, f) in [("marks", "a.json"), ("notes", "b.json"), ("ajeno", "c.txt")] {
            let u = old.appendingPathComponent(dir)
            try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
            try Data(dir.utf8).write(to: u.appendingPathComponent(f))
        }
        return (old, d.appendingPathComponent("OptiReader"))
    }

    @Test func copiaSoloLosAlmacenesYConservaElOriginal() throws {
        let (old, new) = try sandbox(); let fm = FileManager.default
        #expect(AppPaths.migrate(from: old, to: new, hasOldApp: true))
        #expect(try String(contentsOf: new.appendingPathComponent("marks/a.json"), encoding: .utf8) == "marks")
        #expect(fm.fileExists(atPath: new.appendingPathComponent("notes/b.json").path))
        #expect(!fm.fileExists(atPath: new.appendingPathComponent("ajeno").path))
        #expect(fm.fileExists(atPath: old.appendingPathComponent("marks/a.json").path))
        #expect(!AppPaths.migrate(from: old, to: new, hasOldApp: true))     // solo una vez
    }

    @Test func noTocaLaCarpetaReaderDeOtraApp() throws {
        let (old, new) = try sandbox()
        #expect(!AppPaths.migrate(from: old, to: new, hasOldApp: false))
        #expect(!FileManager.default.fileExists(atPath: new.path))
    }
}
