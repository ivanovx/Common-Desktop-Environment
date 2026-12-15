// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "dtpanel-swift",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "dtpanel", targets: ["DtPanel"]),
        .library(name: "DtPanelCore", targets: ["DtPanelCore"]),
    ],
    targets: [
        // Системна обвивка около Xlib (уникално име в общия SwiftPM graph с motif).
        .systemLibrary(
            name: "DtPanelX11",
            path: "Sources/CX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"]), .brew(["libx11"])]
        ),
        // Платформено-независимо ядро: .fp парсер, модел, резолвер, колектори, икони
        .target(name: "DtPanelCore"),
        // X11 прозорец + рисуване + събития
        .executableTarget(name: "DtPanel", dependencies: ["DtPanelCore", "DtPanelX11"]),
        .testTarget(name: "DtPanelCoreTests", dependencies: ["DtPanelCore"]),
    ]
)
