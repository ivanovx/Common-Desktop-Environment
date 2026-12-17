// swift-tools-version: 5.9
import PackageDescription

#if !os(Linux)
fatalError("dtwm-swift supports Linux only")
#endif

let package = Package(
    name: "dtwm-swift",
    products: [
        .executable(name: "mwm", targets: ["Dtwm"]),
        .executable(name: "mwm-swift", targets: ["Dtwm"]),
        .executable(name: "dtwm", targets: ["Dtwm"]),
        .executable(name: "dtwm-swift", targets: ["Dtwm"]),
        .library(name: "DtwmCore", targets: ["DtwmCore"]),
        .library(name: "MotifTheme", targets: ["MotifTheme"]),
    ],
    dependencies: [
        .package(path: "../programs/dtpanel-swift"),
    ],
    targets: [
        .systemLibrary(
            name: "CX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"])]
        ),
        .systemLibrary(
            name: "CXT",
            pkgConfig: "xt",
            providers: [.apt(["libxt-dev"])]
        ),
        .systemLibrary(
            name: "CXm",
            providers: [.apt(["libmotif-dev"])]
        ),
        .systemLibrary(
            name: "CSM",
            pkgConfig: "sm",
            providers: [.apt(["libsm-dev"])]
        ),
        .target(name: "CSMBridge", dependencies: ["CSM"]),
        .target(name: "CEXrm", dependencies: ["CX11"]),
        .systemLibrary(
            name: "CICE",
            pkgConfig: "ice",
            providers: [.apt(["libice-dev"])]
        ),
        .systemLibrary(
            name: "CCairo",
            pkgConfig: "cairo",
            providers: [.apt(["libcairo2-dev"])]
        ),
        .systemLibrary(
            name: "CXpm",
            pkgConfig: "xpm",
            providers: [.apt(["libxpm-dev"])]
        ),
        .target(
            name: "DtwmCore",
            dependencies: ["MotifTheme", .product(name: "DtPanelCore", package: "dtpanel-swift")]
        ),
        .target(name: "MotifTheme"),
        .executableTarget(
            name: "Dtwm",
            dependencies: [
                "DtwmCore", "CX11", "CXT", "CXm", "CSM", "CSMBridge", "CICE", "CCairo", "CXpm",
                .product(name: "DtPanelCore", package: "dtpanel-swift"),
            ]
        ),
        .testTarget(name: "DtwmCoreTests", dependencies: ["DtwmCore", "CEXrm"], exclude: ["Fixtures"]),
    ]
)
