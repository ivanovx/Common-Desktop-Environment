// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif
// FreeBSD has no SwiftPM provider: pkg install libX11 libSM libICE

let package = Package(
    name: "dtsession-swift",
    products: [.executable(name: "dtsession-swift", targets: ["DtSessionSwift"])],
    // The Swift ToolTalk client: the session requests and DtActivity notices.
    // The shared CDE paths, session directories and host names.
    dependencies: [.package(path: "../../libs/tt-swift"), .package(path: "../../libs/dtsvc-swift")],
    targets: [
        .systemLibrary(
            name: "DtsessionX11",
            path: "Sources/DtsessionX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"]), .yum(["libX11-devel"])]
        ),
        .systemLibrary(
            name: "DtsessionSM",
            pkgConfig: "sm",
            providers: [.apt(["libsm-dev"]), .yum(["libSM-devel"])]
        ),
        .systemLibrary(
            name: "DtsessionICE",
            pkgConfig: "ice",
            providers: [.apt(["libice-dev"]), .yum(["libICE-devel"])]
        ),
        .executableTarget(
            name: "DtSessionSwift",
            dependencies: [
                "DtsessionX11", "DtsessionSM", "DtsessionICE",
                .product(name: "ToolTalkSwift", package: "tt-swift"),
                .product(name: "DtSvcCore", package: "dtsvc-swift"),
            ]
        ),
        .testTarget(name: "DtSessionSwiftTests", dependencies: ["DtSessionSwift", "DtsessionSM", "DtsessionICE"]),
    ]
)
