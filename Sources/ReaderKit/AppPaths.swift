import Foundation

/// Carpetas de datos de la app y traspaso desde «Reader», el nombre que tuvo antes de publicarse.
public enum AppPaths {
    static let folder = "OptiReader"

    public static func support(_ sub: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(folder)/\(sub)", isDirectory: true)
    }
    public static func caches(_ sub: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(folder)/\(sub)", isDirectory: true)
    }

    /// Almacenes que tenía Reader. Solo se copian estos: «Reader» es un nombre común y la carpeta podría ser de otra app.
    static let stores = ["marks", "annotations", "session", "library", "notes", "pins"]
    static let oldDomain = "local.reader.app"

    /// Una sola vez: copia datos y preferencias de Reader. No borra ni cambia los originales. Devuelve si copió algo.
    @discardableResult
    public static func migrateFromReader() -> Bool {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let prefs = UserDefaults.standard.persistentDomain(forName: oldDomain)
        guard migrate(from: base.appendingPathComponent("Reader"), to: base.appendingPathComponent(folder), hasOldApp: prefs != nil) else { return false }
        for (k, v) in prefs ?? [:] where UserDefaults.standard.object(forKey: k) == nil { UserDefaults.standard.set(v, forKey: k) }
        return true
    }

    /// Solo si hubo un Reader en este Mac (`hasOldApp`) y OptiReader todavía no tiene datos.
    static func migrate(from old: URL, to new: URL, hasOldApp: Bool) -> Bool {
        let fm = FileManager.default
        guard hasOldApp, !fm.fileExists(atPath: new.path) else { return false }
        let found = stores.filter { fm.fileExists(atPath: old.appendingPathComponent($0).path) }
        guard !found.isEmpty else { return false }
        // Se copia a una carpeta provisional: si algo falla a medias, el siguiente arranque lo vuelve a intentar.
        let tmp = new.deletingLastPathComponent().appendingPathComponent(".\(new.lastPathComponent)-migration")
        do {
            try? fm.removeItem(at: tmp)
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            for s in found { try fm.copyItem(at: old.appendingPathComponent(s), to: tmp.appendingPathComponent(s)) }
            try fm.moveItem(at: tmp, to: new)
            return true
        } catch { try? fm.removeItem(at: tmp); return false }
    }
}
