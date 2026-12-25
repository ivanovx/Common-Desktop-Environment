// swift-tools-version: 6.0
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif
// FreeBSD has no SwiftPM provider: pkg install libX11 libXt open-motif libSM libICE cairo libXpm libXext

// muster
// Version: 0.0.139
// Authors: Ivan Ivanov and Starken team
// Platform: Linux only
//
// SwiftPM has no version or author fields: it takes the version of a package
// from its git tag, so keep the number above in step with the release tag.

//#if !os(Linux)
//fatalError("muster supports Linux only")
//#endif

let package = Package(
    name: "muster",
    products: [
        .executable(name: "mwm", targets: ["Dtwm"]),
        .executable(name: "mwm-swift", targets: ["Dtwm"]),
        .executable(name: "dtwm", targets: ["Dtwm"]),
        .executable(name: "dtwm-swift", targets: ["Dtwm"]),
        // Motif toolkit layers, usable by any Swift CDE client.
        // Xlib and Cairo module maps, so clients share one definition of the C types.
        .library(name: "CX11", targets: ["CX11"]),
        .library(name: "CCairo", targets: ["CCairo"]),
        .library(name: "MotifX11", targets: ["MotifX11"]),
        .library(name: "MotifGraphics", targets: ["MotifGraphics"]),
        .library(name: "MotifControls", targets: ["MotifControls"]),
        .library(name: "MotifDesktop", targets: ["MotifDesktop"]),
        .library(name: "MotifTheme", targets: ["MotifTheme"]),
        // What DtSvc shows on the screen: the windows of actions, and the
        // workspaces as other programs see them.
        .library(name: "MotifDtSvc", targets: ["MotifDtSvc"]),
        // Window-manager model (no X11): policies, resources, .mwmrc, WSM.
        .library(name: "DtwmCore", targets: ["DtwmCore"]),
        // Programs that test a running window manager (tools/, see ARCHITECTURE.md).
        .executable(name: "ewmhcheck", targets: ["ewmhcheck"]),
        .executable(name: "wmstress", targets: ["wmstress"]),
        .executable(name: "wmclose", targets: ["wmclose"]),
        .executable(name: "xshot", targets: ["xshot"]),
    ],
    dependencies: [
        .package(path: "../dtpanel-core-swift"),
        .package(path: "../dtsvc-swift"),
    ],
    // System packages: .apt for Debian/Ubuntu, .yum for Fedora/RHEL. SwiftPM has
    // no .dnf case; dnf installs the packages listed under .yum.
    targets: [
        .systemLibrary(
            name: "CX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"]), .yum(["libX11-devel"])]
        ),
        .systemLibrary(
            name: "CXT",
            pkgConfig: "xt",
            providers: [.apt(["libxt-dev"]), .yum(["libXt-devel"])]
        ),
        .systemLibrary(
            name: "CXm",
            providers: [.apt(["libmotif-dev"]), .yum(["motif-devel"])]
        ),
        .systemLibrary(
            name: "CSM",
            pkgConfig: "sm",
            providers: [.apt(["libsm-dev"]), .yum(["libSM-devel"])]
        ),
        .systemLibrary(
            name: "CICE",
            pkgConfig: "ice",
            providers: [.apt(["libice-dev"]), .yum(["libICE-devel"])]
        ),
        .systemLibrary(
            name: "CCairo",
            pkgConfig: "cairo",
            providers: [.apt(["libcairo2-dev"]), .yum(["cairo-devel"])]
        ),
        .systemLibrary(
            name: "CXpm",
            pkgConfig: "xpm",
            providers: [.apt(["libxpm-dev"]), .yum(["libXpm-devel"])]
        ),
        .systemLibrary(
            name: "CXext",
            pkgConfig: "xext",
            providers: [.apt(["libxext-dev"]), .yum(["libXext-devel"])]
        ),

        // Layer 0: pure models.
        .target(name: "MotifTheme", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "DtwmCore"),
        // Layer 1: X11 runtime (event loop, timers, mailbox, atoms, properties).
        .target(name: "MotifX11", dependencies: ["CX11"], swiftSettings: [.swiftLanguageMode(.v6)]),
        // Layer 2: Cairo rasterization and upload (no widgets, no WM).
        .target(name: "MotifGraphics", dependencies: ["MotifTheme", "CX11", "CXext", "CCairo"], swiftSettings: [.swiftLanguageMode(.v6)]),
        // Layer 3: controls (buttons, toggles, sliders, lists, fields, menus), retained windows, forms.
        .target(name: "MotifControls", dependencies: ["MotifX11", "MotifGraphics", "MotifTheme", "CX11", "CCairo"], swiftSettings: [.swiftLanguageMode(.v6)]),
        // Layer 4: desktop shell pieces shared by dtwm's front panel and dtpanel
        // (launch menu model, application catalog, icon theme cache).
        .target(
            name: "MotifDesktop",
            dependencies: ["MotifControls", "CCairo", .product(name: "DtPanelCore", package: "dtpanel-core-swift")]
        ),
        .target(
            name: "MotifDtSvc",
            dependencies: [
                "MotifControls", "DtwmCore", "MotifGraphics", "MotifX11", "CX11", "CCairo",
                .product(name: "DtSvc", package: "dtsvc-swift"), .product(name: "DtSvcCore", package: "dtsvc-swift"),
            ]
        ),
        // Application: the window manager itself.
        .executableTarget(
            name: "Dtwm",
            dependencies: [
                "DtwmCore", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop",
                "CX11", "CXext", "CXT", "CXm", "CSM", "CICE", "CCairo", "CXpm",
                .product(name: "DtPanelCore", package: "dtpanel-core-swift"),
            ]
        ),
        .testTarget(name: "MotifControlsTests", dependencies: ["MotifControls", "MotifGraphics", "MotifX11", "MotifTheme"]),
        .testTarget(name: "DtwmCoreTests", dependencies: ["DtwmCore", "CX11"], exclude: ["Fixtures"]),
        .target(name: "WMToolSupport", dependencies: ["CX11"], path: "tools/WMToolSupport"),
        .executableTarget(name: "ewmhcheck", dependencies: ["WMToolSupport", "CX11", "CXext"], path: "tools/ewmhcheck"),
        .executableTarget(name: "wmstress", dependencies: ["WMToolSupport", "CX11"], path: "tools/wmstress"),
        .executableTarget(name: "wmclose", dependencies: ["WMToolSupport", "CX11"], path: "tools/wmclose"),
        .executableTarget(name: "xshot", dependencies: ["WMToolSupport", "CX11", "CCairo"], path: "tools/xshot"),
    ],
    // Dtwm, DtwmCore and the tools stay in Swift 5 mode; the toolkit
    // modules above opt into Swift 6 (strict concurrency) one by one.
    swiftLanguageModes: [.v5]
)
