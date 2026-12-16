// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "dtlogin-swift",
    targets: [
        // Портовани модули от dtlogin. Само Linux и BSD.
        .target(name: "DtLoginCore"),
        .testTarget(name: "DtLoginCoreTests", dependencies: ["DtLoginCore"]),
    ]
)
