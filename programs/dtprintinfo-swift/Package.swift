// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// Print Manager. DtPrintCore knows no X11: the queues and jobs that lpstat
// and lpq report, the settings and the actions of the printers.
let package = Package(
    name: "dtprintinfo-swift",
    products: [.executable(name: "dtprintinfo", targets: ["dtprintinfo"])],
    dependencies: [.package(path: "../../libs/motif"), .package(path: "../../libs/dtsvc-swift")],
    targets: [
        .target(name: "DtPrintCore"),
        .executableTarget(name: "dtprintinfo", dependencies: [
            "DtPrintCore",
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifControls", package: "motif"),
            .product(name: "MotifDesktop", package: "motif"),
            .product(name: "MotifDtSvc", package: "motif"),
            .product(name: "DtwmCore", package: "motif"),
            .product(name: "DtSvcCore", package: "dtsvc-swift"),
        ]),
        .testTarget(name: "DtPrintCoreTests", dependencies: ["DtPrintCore"]),
    ]
)
