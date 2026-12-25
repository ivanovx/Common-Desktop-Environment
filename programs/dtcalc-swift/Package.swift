// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// The calculator. DtCalcCore knows no X11: numbers of high precision, the
// keys and what they do, the user's constants and functions.
let package = Package(
    name: "dtcalc-swift",
    products: [.executable(name: "dtcalc", targets: ["dtcalc"])],
    dependencies: [.package(path: "../../libs/motif"), .package(path: "../../libs/dtsvc-swift")],
    targets: [
        .target(name: "DtCalcCore"),
        .executableTarget(name: "dtcalc", dependencies: [
            "DtCalcCore",
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifControls", package: "motif"),
            .product(name: "MotifDtSvc", package: "motif"),
            .product(name: "DtwmCore", package: "motif"),
        ]),
        .testTarget(name: "DtCalcCoreTests", dependencies: ["DtCalcCore"]),
    ]
)
