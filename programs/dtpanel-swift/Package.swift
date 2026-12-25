// swift-tools-version:5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// The standalone front panel. The panel model lives in dtpanel-core-swift;
// windows, drawing and widgets (Launch button, Launch menu, LCD clock) come
// from the Motif libraries, so it looks and behaves like dtwm's built-in panel.
let package = Package(
    name: "dtpanel-swift",
    products: [
        .executable(name: "dtpanel", targets: ["DtPanel"]),
    ],
    dependencies: [
        .package(path: "../../libs/dtpanel-core-swift"),
        .package(path: "../../libs/motif"),
    ],
    targets: [
        .executableTarget(name: "DtPanel", dependencies: [
            .product(name: "DtPanelCore", package: "dtpanel-core-swift"),
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifControls", package: "motif"),
            .product(name: "MotifDesktop", package: "motif"),
        ]),
    ]
)
