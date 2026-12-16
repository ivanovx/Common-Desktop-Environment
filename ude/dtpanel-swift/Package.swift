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
        .systemLibrary(name: "DtPanelCairo", path: "Sources/CCairo", pkgConfig: "cairo",
                       providers: [.apt(["libcairo2-dev"]), .brew(["cairo"])]),
        .systemLibrary(name: "DtPanelRsvg", path: "Sources/CRsvg", pkgConfig: "librsvg-2.0",
                       providers: [.apt(["librsvg2-dev"]), .brew(["librsvg"])]),
        .target(name: "DtPanelSvgBridge", dependencies: ["DtPanelCairo", "DtPanelRsvg"],
                path: "Sources/SvgBridge", publicHeadersPath: "include"),
        // Платформено-независимо ядро: .fp парсер, модел, резолвер, колектори, икони
        .target(name: "DtPanelCore", dependencies: ["DtPanelSvgBridge"]),
        // X11 прозорец + рисуване + събития
        .executableTarget(name: "DtPanel", dependencies: ["DtPanelCore", "DtPanelX11"]),
        .testTarget(name: "DtPanelCoreTests", dependencies: ["DtPanelCore"]),
    ]
)
