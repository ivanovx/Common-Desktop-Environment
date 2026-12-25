// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// The message that covers the screen while the desktop starts.
let package = Package(
    name: "dthello-swift",
    products: [.executable(name: "dthello", targets: ["dthello"])],
    dependencies: [.package(path: "../../libs/motif")],
    targets: [
        .target(name: "DtHelloCore"),
        .executableTarget(name: "dthello", dependencies: [
            "DtHelloCore",
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifControls", package: "motif"),
            .product(name: "DtwmCore", package: "motif"),
        ]),
        .testTarget(name: "DtHelloCoreTests", dependencies: ["DtHelloCore"]),
    ]
)
