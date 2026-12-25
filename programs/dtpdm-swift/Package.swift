// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// Print setup. DtPdmCore knows no X11: the options of a printer and the
// lpoptions and lp commands that keep or use them.
let package = Package(
    name: "dtpdm-swift",
    products: [.executable(name: "dtpdm", targets: ["dtpdm"])],
    dependencies: [.package(path: "../../libs/motif"), .package(path: "../../libs/dtsvc-swift")],
    targets: [
        .target(name: "DtPdmCore"),
        .executableTarget(name: "dtpdm", dependencies: [
            "DtPdmCore",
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
        .testTarget(name: "DtPdmCoreTests", dependencies: ["DtPdmCore"]),
    ]
)
