// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif
// FreeBSD has no SwiftPM provider: pkg install libX11 cairo librsvg2

let package = Package(
    name: "dticon-swift",
    products: [.executable(name: "dticon-swift", targets: ["DTIcon"])],
    targets: [
        .systemLibrary(
            name: "CX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"]), .yum(["libX11-devel"])]
        ),
        .systemLibrary(
            name: "CCairo",
            pkgConfig: "cairo",
            providers: [.apt(["libcairo2-dev", "librsvg2-dev"]), .yum(["cairo-devel", "librsvg2-devel"])]
        ),
        .executableTarget(
            name: "DTIcon",
            dependencies: ["CX11", "CCairo"],
            path: "Sources/DTIcon",
            linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]
        ),
    ]
)
