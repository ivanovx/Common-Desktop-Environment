// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// The small programs on top of dtsvc-swift. They have the names and the
// options of the C programs that they replace.
let package = Package(
    name: "dttools-swift",
    products: ["dtaction", "dtexec", "dtdbcache", "dtdspmsg", "dtsearchpath", "dtappgather", "dttypes"]
        .map { .executable(name: $0, targets: [$0]) },
    dependencies: [
        .package(path: "../../libs/dtsvc-swift"),
        .package(path: "../../libs/tt-swift"),
        .package(path: "../../libs/motif"),
    ],
    targets: [
        .target(name: "DtSearchPaths", dependencies: [
            .product(name: "DtSvcCore", package: "dtsvc-swift"),
            .product(name: "ToolTalkSwift", package: "tt-swift"),
        ]),
        .target(name: "DtChildMonitor", dependencies: [
            .product(name: "DtSvcCore", package: "dtsvc-swift"),
            .product(name: "ToolTalkSwift", package: "tt-swift"),
        ]),
        // Runs as root: the C library only, no Foundation.
        .target(name: "DtAppGathering"),
        .target(name: "DtMessageText"),
        .systemLibrary(name: "CNLTypes", providers: [.apt(["libc6-dev"]), .yum(["glibc-devel"])]),
        .executableTarget(name: "dtaction", dependencies: [
            .product(name: "DtSvc", package: "dtsvc-swift"),
            .product(name: "DtSvcCore", package: "dtsvc-swift"),
            .product(name: "MotifDtSvc", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "CX11", package: "motif"),
        ]),
        .executableTarget(name: "dtexec", dependencies: ["DtChildMonitor"]),
        .executableTarget(name: "dtdbcache", dependencies: [
            .product(name: "DtSvcCore", package: "dtsvc-swift"),
            .product(name: "ToolTalkSwift", package: "tt-swift"),
        ]),
        .executableTarget(name: "dtdspmsg", dependencies: ["DtMessageText", "CNLTypes"]),
        .executableTarget(name: "dtsearchpath", dependencies: ["DtSearchPaths"]),
        .executableTarget(name: "dtappgather", dependencies: ["DtAppGathering"]),
        .executableTarget(name: "dttypes", dependencies: [.product(name: "DtSvcCore", package: "dtsvc-swift")]),
        .testTarget(name: "DtToolsTests", dependencies: [
            "DtSearchPaths", "DtChildMonitor", "DtAppGathering", "DtMessageText",
        ]),
    ]
)
