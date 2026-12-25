// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// The screen savers. The algorithms know no X11: they draw on a Canvas.
let package = Package(
    name: "dtscreen-swift",
    products: [.executable(name: "dtscreen", targets: ["dtscreen"])],
    dependencies: [.package(path: "../../libs/motif")],
    targets: [
        .target(name: "DtScreenCore"),
        .executableTarget(name: "dtscreen", dependencies: [
            "DtScreenCore",
            .product(name: "CX11", package: "motif"),
            .product(name: "DtwmCore", package: "motif"),
        ]),
        .testTarget(name: "DtScreenCoreTests", dependencies: ["DtScreenCore"]),
    ]
)
