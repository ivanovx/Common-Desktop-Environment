// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dtsession-swift",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "dtsession-swift", targets: ["DtSessionSwift"])],
    // The Swift ToolTalk client: the session requests and DtActivity notices.
    // The shared CDE paths, session directories and host names.
    dependencies: [.package(path: "../../libs/tt-swift"), .package(path: "../../libs/dtsvc-swift")],
    targets: [
        .systemLibrary(
            name: "DtsessionX11",
            path: "Sources/DtsessionX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"])]
        ),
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
            dependencies: [
                "DtsessionX11", "DtsessionXSMPBridge",
                .product(name: "ToolTalkSwift", package: "tt-swift"),
                .product(name: "DtSvcCore", package: "dtsvc-swift"),
            ]
        ),
        .testTarget(name: "DtSessionSwiftTests", dependencies: ["DtSessionSwift"]),
    ]
)
