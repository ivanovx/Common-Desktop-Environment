// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "dtpad-swift",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "dtpad", targets: ["DtPad"]),
        .library(name: "DtPadCore", targets: ["DtPadCore"]),
    ],
    targets: [
        .systemLibrary(name: "CX11", pkgConfig: "x11",
                       providers: [.apt(["libx11-dev"]), .brew(["libx11"])]),
        // Редакторски двигател, файлов вход/изход, опции, форматиране – без UI
        .target(name: "DtPadCore"),
        .executableTarget(name: "DtPad", dependencies: ["DtPadCore", "CX11"]),
        .testTarget(name: "DtPadCoreTests", dependencies: ["DtPadCore"]),
    ]
)
