// swift-tools-version:5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif
// FreeBSD has no SwiftPM provider: pkg install cairo librsvg2

// Platform-neutral front-panel model shared by the standalone dtpanel and
// dtwm's built-in front panel: .fp parsing/resolution, layout, the desktop
// application catalog, icon lookup and decoding. No X11 here, so both
// clients (and the motif libraries) can depend on it without a cycle.
let package = Package(
    name: "dtpanel-core-swift",
    products: [
        .library(name: "DtPanelCore", targets: ["DtPanelCore"]),
    ],
    targets: [
        .systemLibrary(name: "DtPanelCairo", path: "Sources/CCairo", pkgConfig: "cairo",
                       providers: [.apt(["libcairo2-dev", "librsvg2-dev"]), .yum(["cairo-devel", "librsvg2-devel"])]),
        .target(name: "DtPanelCore", dependencies: ["DtPanelCairo"],
                linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "DtPanelCoreTests", dependencies: ["DtPanelCore"]),
    ]
)
