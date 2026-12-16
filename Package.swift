// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OptiReader",
    defaultLocalization: "en",
    platforms: [.macOS("26.0")],
    targets: [
        // Catálogo único de cadenas: Resources/Localizable.xcstrings. scripts/compile_strings.py genera los .lproj (no hace falta Xcode);
        // ReaderPDF y ReaderApp lo leen con `L(...)`.
        .target(name: "ReaderKit", exclude: ["Resources/Localizable.xcstrings"], resources: [.process("Resources")]),
        .target(name: "ReaderPDF", dependencies: ["ReaderKit"]),
        .executableTarget(name: "ReaderApp", dependencies: ["ReaderPDF"]),
        .executableTarget(name: "tutorialgen", dependencies: ["ReaderPDF"]),
        .executableTarget(name: "readerocr", dependencies: ["ReaderPDF"]),
        .executableTarget(name: "refprobe", dependencies: ["ReaderPDF"]),
        // Libro de ayuda: HelpGenKit (Foundation) convierte docs/help/*.md y lee los atajos de MainMenu.swift; helpgen lo escribe en disco.
        .target(name: "HelpGenKit"),
        .executableTarget(name: "helpgen", dependencies: ["HelpGenKit"]),
        .testTarget(name: "ReaderKitTests", dependencies: ["ReaderKit"]),
        .testTarget(name: "ReaderPDFTests", dependencies: ["ReaderPDF"]),
        .testTarget(name: "HelpGenTests", dependencies: ["HelpGenKit"]),
    ]
)
