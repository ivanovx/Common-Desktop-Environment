// swift-tools-version:5.9
import PackageDescription

// Platform-neutral front-panel model shared by the standalone dtpanel and
// dtwm's built-in front panel: .fp parsing/resolution, layout, the desktop
// application catalog, icon lookup and decoding. No X11 here, so both
// clients (and the motif libraries) can depend on it without a cycle.
let package = Package(
    name: "dtpanel-core-swift",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "DtPanelCore", targets: ["DtPanelCore"]),
    ],
    targets: [
        .systemLibrary(name: "DtPanelCairo", path: "Sources/CCairo", pkgConfig: "cairo",
                       providers: [.apt(["libcairo2-dev", "librsvg2-dev"]), .brew(["cairo", "librsvg"])]),
        .target(name: "DtPanelSvgBridge", dependencies: ["DtPanelCairo"],
                path: "Sources/SvgBridge", publicHeadersPath: "include",
                linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .target(name: "DtPanelCore", dependencies: ["DtPanelSvgBridge"]),
        .testTarget(name: "DtPanelCoreTests", dependencies: ["DtPanelCore"]),
    ]
)
