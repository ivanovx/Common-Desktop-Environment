// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// Create Action. DtCreateCore knows no X11: the action and its datatypes,
// the definition file in ~/.dt/types and the icons in ~/.dt/icons.
let package = Package(
    name: "dtcreate-swift",
    products: [.executable(name: "dtcreate", targets: ["dtcreate"])],
    dependencies: [.package(path: "../../libs/motif"), .package(path: "../../libs/dtsvc-swift")],
    targets: [
        .target(name: "DtCreateCore"),
        .executableTarget(name: "dtcreate", dependencies: [
            "DtCreateCore",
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
        .testTarget(name: "DtCreateCoreTests", dependencies: ["DtCreateCore"]),
    ]
)
