// swift-tools-version:5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// pam_* символите трябва да се виждат от PAM модулите, които се зареждат с dlopen.
let exportSymbols: [LinkerSetting] = [.unsafeFlags(["-Xlinker", "--export-dynamic"])]

let package = Package(
    name: "dtlogin-swift",
    products: [
        .executable(name: "dtlogin-swift", targets: ["DtLogin"]),
        .executable(name: "dtgreet-swift", targets: ["DtGreet"]),
        .executable(name: "dtchooser-swift", targets: ["DtChooser"]),
    ],
    dependencies: [
        .package(path: "../../libs/dtpanel-core-swift"),
        .package(path: "../../libs/motif"),
        .package(path: "../../libs/pam-swift"),
        .package(path: "../dtfile-swift"),
    ],
    targets: [
        // Логиката на демона, без X код.
        .target(name: "DtLoginCore", dependencies: [.product(name: "PAMCore", package: "pam-swift")]),
        // Xlib зад протоколите на DtLoginCore.
        .target(name: "DtLoginX11", dependencies: [
            "DtLoginCore", .product(name: "CX11", package: "motif"),
        ]),
        // Екраните: вход и избор на хост.
        .target(name: "DtGreetUI", dependencies: [
            "DtLoginCore",
            // Цветовете на панела и настройките на работния плот.
            .product(name: "DtPanelCore", package: "dtpanel-core-swift"),
            .product(name: "DtFileCore", package: "dtfile-swift"),
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifDesktop", package: "motif"),
        ]),
        .executableTarget(name: "DtLogin", dependencies: ["DtLoginCore", "DtLoginX11"],
                          linkerSettings: exportSymbols),
        .executableTarget(name: "DtGreet", dependencies: ["DtGreetUI"]),
        .executableTarget(name: "DtChooser", dependencies: ["DtGreetUI"]),
        .testTarget(name: "DtLoginCoreTests", dependencies: [
            "DtLoginCore", .product(name: "PAMCore", package: "pam-swift"),
        ]),
        .testTarget(name: "DtGreetUITests", dependencies: ["DtGreetUI"]),
    ]
)
