// swift-tools-version: 5.9
import PackageDescription

// Tools that run while CDE is built and installed. They replace the C
// helpers of the old tree: programs/localized/util/merge (messages into
// app-defaults and types) and util/tradcpp (the .src templates of types,
// session files, dtopen and dtprintegrate).
let package = Package(
    name: "dtbuild-swift",
    products: [
        .executable(name: "dtmerge", targets: ["dtmerge"]),
        .executable(name: "dtcpp", targets: ["dtcpp"]),
        .executable(name: "cdeinstall", targets: ["cdeinstall"]),
    ],
    targets: [
        .target(name: "DtBuildCore"),
        .executableTarget(name: "dtmerge", dependencies: ["DtBuildCore"]),
        .executableTarget(name: "dtcpp", dependencies: ["DtBuildCore"]),
        .executableTarget(name: "cdeinstall", dependencies: ["DtBuildCore"]),
        .testTarget(name: "DtBuildCoreTests", dependencies: ["DtBuildCore"]),
    ]
)
