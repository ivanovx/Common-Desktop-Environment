// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dtsession-swift",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "dtsession-swift", targets: ["DtSessionSwift"])],
    targets: [.executableTarget(name: "DtSessionSwift")]
)
