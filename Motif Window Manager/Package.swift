// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dtwm-swift",
    products: [
        .executable(name: "mwm", targets: ["Dtwm"]),
        .executable(name: "dtwm", targets: ["Dtwm"]),
        .library(name: "DtwmCore", targets: ["DtwmCore"]),
    ],
    targets: [
        .systemLibrary(
            name: "CX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"]), .brew(["libx11"])]
        ),
        .systemLibrary(
            name: "CCairo",
            pkgConfig: "cairo",
            providers: [.apt(["libcairo2-dev"]), .brew(["cairo"])]
        ),
        .systemLibrary(
            name: "CXpm",
            pkgConfig: "xpm",
            providers: [.apt(["libxpm-dev"]), .brew(["libxpm"])]
        ),
        .target(name: "DtwmCore"),
        .executableTarget(name: "Dtwm", dependencies: ["DtwmCore", "CX11", "CCairo", "CXpm"]),
        .testTarget(name: "DtwmCoreTests", dependencies: ["DtwmCore"]),
    ]
)
