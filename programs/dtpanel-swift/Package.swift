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
                       providers: [.apt(["libcairo2-dev", "librsvg2-dev"]), .brew(["cairo", "librsvg"])]),
        .target(name: "DtPanelSvgBridge", dependencies: ["DtPanelCairo"],
                path: "Sources/SvgBridge", publicHeadersPath: "include",
                linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        // Платформено-независимо ядро: .fp парсер, модел, резолвер, колектори, икони
        .target(name: "DtPanelCore", dependencies: ["DtPanelSvgBridge"]),
        // X11 прозорец + рисуване + събития
        .executableTarget(name: "DtPanel", dependencies: ["DtPanelCore", "DtPanelX11"]),
        .testTarget(name: "DtPanelCoreTests", dependencies: ["DtPanelCore"]),
    ]
)
