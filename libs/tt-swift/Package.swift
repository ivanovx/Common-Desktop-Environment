// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "tooltalk-swift",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ToolTalkSwift", targets: ["ToolTalkSwift"]),
        .executable(name: "ttsession-swift", targets: ["TtSessionSwift"]),
    ],
    targets: [
        .target(name: "ToolTalkSwift"),
        .executableTarget(name: "TtSessionSwift", dependencies: ["ToolTalkSwift"]),
    ]
)
