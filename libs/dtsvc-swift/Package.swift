// swift-tools-version: 5.9
import PackageDescription

// The parts of DtSvc that the Swift programs need. No X11 here: the windows
// (prompts, errors) and the workspace client live in MotifDtSvc, in
// libs/motif, so that dtwm itself can use this package.
let package = Package(
    name: "dtsvc-swift",
    platforms: [.macOS(.v13)],
    products: [
        // .dt files, actions, data types, paths, environment, log. Foundation only.
        .library(name: "DtSvcCore", targets: ["DtSvcCore"]),
        // Running actions: commands, terminals and ToolTalk messages.
        .library(name: "DtSvc", targets: ["DtSvc"]),
    ],
    dependencies: [.package(path: "../tt-swift")],
    targets: [
        .target(name: "DtSvcCore"),
        .target(
            name: "DtSvc",
            dependencies: ["DtSvcCore", .product(name: "ToolTalkSwift", package: "tt-swift")]
        ),
        .testTarget(name: "DtSvcCoreTests", dependencies: ["DtSvcCore"]),
        .testTarget(name: "DtSvcTests", dependencies: ["DtSvc"]),
    ]
)
