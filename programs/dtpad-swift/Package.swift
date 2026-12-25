// swift-tools-version:5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif
// FreeBSD has no SwiftPM provider: pkg install libX11

let package = Package(
    name: "dtpad-swift",
    products: [
        .executable(name: "dtpad", targets: ["DtPad"]),
        .library(name: "DtPadCore", targets: ["DtPadCore"]),
    ],
    targets: [
        .systemLibrary(name: "CX11", pkgConfig: "x11",
                       providers: [.apt(["libx11-dev"]), .yum(["libX11-devel"])]),
        // Редакторски двигател, файлов вход/изход, опции, форматиране – без UI
        .target(name: "DtPadCore"),
        .executableTarget(name: "DtPad", dependencies: ["DtPadCore", "CX11"]),
        .testTarget(name: "DtPadCoreTests", dependencies: ["DtPadCore"]),
    ]
)
