// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "tooltalk-swift",
    platforms: [.macOS(.v13)],
    products: [
        // The client library for Swift programs.
        .library(name: "ToolTalkSwift", targets: ["ToolTalkSwift"]),
        .executable(name: "ttsession-swift", targets: ["TtSessionSwift"]),
    ],
    targets: [
        .target(name: "ToolTalkCore"),
        .target(name: "ToolTalkServer", dependencies: ["ToolTalkCore"]),
        .target(name: "ToolTalkSwift", dependencies: ["ToolTalkCore"]),
        .executableTarget(name: "TtSessionSwift", dependencies: ["ToolTalkServer"]),
    ]
)
