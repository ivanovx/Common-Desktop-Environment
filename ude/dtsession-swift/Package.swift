// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dtsession-swift",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "dtsession-swift", targets: ["DtSessionSwift"])],
    targets: [
        .systemLibrary(
            name: "DtsessionX11",
            path: "Sources/DtsessionX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"])]
        ),
        .target(name: "DtsessionX11Bridge", dependencies: ["DtsessionX11"]),
        .systemLibrary(
            name: "DtsessionSM",
            pkgConfig: "sm",
            providers: [.apt(["libsm-dev"])]
        ),
        .systemLibrary(
            name: "DtsessionICE",
            pkgConfig: "ice",
            providers: [.apt(["libice-dev"])]
        ),
        .target(name: "DtsessionXSMPBridge", dependencies: ["DtsessionSM", "DtsessionICE"]),
        .executableTarget(
            name: "DtSessionSwift",
            dependencies: ["DtsessionX11Bridge", "DtsessionXSMPBridge"]
        ),
    ]
)
