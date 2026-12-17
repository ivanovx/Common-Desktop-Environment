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
        // Motif toolkit layers, usable by any Swift CDE client.
        // Xlib and Cairo module maps, so clients share one definition of the C types.
        .library(name: "CX11", targets: ["CX11"]),
        .library(name: "CCairo", targets: ["CCairo"]),
        .library(name: "MotifX11", targets: ["MotifX11"]),
        .library(name: "MotifGraphics", targets: ["MotifGraphics"]),
        .library(name: "MotifControls", targets: ["MotifControls"]),
        .library(name: "MotifDesktop", targets: ["MotifDesktop"]),
        .library(name: "MotifTheme", targets: ["MotifTheme"]),
        // Window-manager model (no X11): policies, resources, .mwmrc, WSM.
        .library(name: "DtwmCore", targets: ["DtwmCore"]),
    ],
    dependencies: [
        .package(path: "../libs/dtpanel-core-swift"),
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
        .systemLibrary(
            name: "CXext",
            pkgConfig: "xext",
            providers: [.apt(["libxext-dev"])]
        ),

        // Layer 0: pure models.
        .target(name: "MotifTheme"),
        .target(name: "DtwmCore"),
        // Layer 1: X11 runtime (event loop, timers, mailbox, atoms, properties).
        .target(name: "MotifX11", dependencies: ["CX11"]),
        // Layer 2: Cairo rasterization and upload (no widgets, no WM).
        .target(name: "MotifGraphics", dependencies: ["MotifTheme", "CX11", "CCairo"]),
        // Layer 3: controls (buttons, check boxes, fields, menus, retained windows).
        .target(name: "MotifControls", dependencies: ["MotifX11", "MotifGraphics", "MotifTheme", "CX11", "CCairo"]),
        // Layer 4: desktop shell pieces shared by dtwm's front panel and dtpanel
        // (launch menu model, application catalog, icon theme cache).
        .target(
            name: "MotifDesktop",
            dependencies: ["MotifControls", "CCairo", .product(name: "DtPanelCore", package: "dtpanel-core-swift")]
        ),
        // Application: the window manager itself.
        .executableTarget(
            name: "Dtwm",
            dependencies: [
                "DtwmCore", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop",
                "CX11", "CXext", "CXT", "CXm", "CSM", "CSMBridge", "CICE", "CCairo", "CXpm",
                .product(name: "DtPanelCore", package: "dtpanel-core-swift"),
            ]
        ),
        .testTarget(name: "DtwmCoreTests", dependencies: ["DtwmCore", "CEXrm"], exclude: ["Fixtures"]),
    ]
)
