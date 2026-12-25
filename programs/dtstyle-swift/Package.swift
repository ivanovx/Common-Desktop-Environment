// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// The Style Manager. DtStyleCore knows no X11: palettes, fonts and what the
// settings look like in resources and in the properties of the session manager.
let package = Package(
    name: "dtstyle-swift",
    products: [.executable(name: "dtstyle", targets: ["dtstyle"])],
    dependencies: [
        .package(path: "../../libs/motif"),
        .package(path: "../../libs/dtsvc-swift"),
        .package(path: "../../libs/dtpanel-core-swift"),
        .package(path: "../dtfile-swift"),
    ],
    targets: [
        .target(name: "DtStyleCore", dependencies: [.product(name: "DtSvcCore", package: "dtsvc-swift")]),
        .executableTarget(name: "dtstyle", dependencies: [
            "DtStyleCore",
            .product(name: "DtSvcCore", package: "dtsvc-swift"),
            .product(name: "DtSvc", package: "dtsvc-swift"),
            .product(name: "DtPanelCore", package: "dtpanel-core-swift"),
            // The settings of the desktop that `dtfile -desktop` paints.
            .product(name: "DtFileCore", package: "dtfile-swift"),
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifControls", package: "motif"),
            .product(name: "MotifDesktop", package: "motif"),
            .product(name: "MotifDtSvc", package: "motif"),
            .product(name: "DtwmCore", package: "motif"),
        ]),
        .testTarget(name: "DtStyleCoreTests", dependencies: ["DtStyleCore", .product(name: "DtSvcCore", package: "dtsvc-swift")]),
    ]
)
