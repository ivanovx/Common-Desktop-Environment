// swift-tools-version:5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// The file manager and the desktop. Windows, menus, icons and drawing come
// from the Motif libraries shared with dtwm and dtpanel.
let package = Package(
    name: "dtfile-swift",
    products: [
        .executable(name: "dtfile", targets: ["DtFile"]),
        .executable(name: "dtfile_copy", targets: ["DtCopy"]),
        .library(name: "DtFileCore", targets: ["DtFileCore"]),
    ],
    dependencies: [
        .package(path: "../../libs/dtpanel-core-swift"),
        .package(path: "../../libs/motif"),
    ],
    targets: [
        // Логика без UI: файлови записи, филтри, сортиране, кошче, синхронизация (dtcopy), търсене,
        // клипборд, подредба и настройки на десктопа
        .target(name: "DtFileCore"),
        .executableTarget(name: "DtFile", dependencies: [
            "DtFileCore",
            .product(name: "DtPanelCore", package: "dtpanel-core-swift"),
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifControls", package: "motif"),
            .product(name: "MotifDesktop", package: "motif"),
        ]),
        .executableTarget(name: "DtCopy", dependencies: ["DtFileCore"]),
        .testTarget(name: "DtFileCoreTests", dependencies: ["DtFileCore"]),
    ]
)
