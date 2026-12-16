import Testing
import Foundation
import ImageIO

/// El icono se diseña en Resources/AppIcon.icon. `AppIcon.icns` y `Assets.car` son sus exportaciones, para compilar sin Xcode.
@Suite struct IconTests {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources")

    @Test func icnsCoversSmallAndLargeSizes() throws {
        let src = try #require(CGImageSourceCreateWithURL(Self.resources.appendingPathComponent("AppIcon.icns") as CFURL, nil))
        let widths = Set((0..<CGImageSourceGetCount(src)).compactMap {
            (CGImageSourceCopyPropertiesAtIndex(src, $0, nil) as? [CFString: Any])?[kCGImagePropertyPixelWidth] as? Int })
        #expect(widths.isSuperset(of: [16, 32, 128, 256]), "\(widths.sorted())")
    }

    @Test func layeredIconAndCompiledCatalogExist() {
        for f in ["AppIcon.icon/icon.json", "Assets.car"] {
            #expect(FileManager.default.fileExists(atPath: Self.resources.appendingPathComponent(f).path), "falta \(f)")
        }
    }
}
