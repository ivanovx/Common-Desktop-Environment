// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "tooltalk-swift",
    platforms: [.macOS(.v13)],
    products: [
        // The client library for Swift programs.
        .library(name: "ToolTalkSwift", targets: ["ToolTalkSwift"]),
        // libtt for C programs: the functions of <Tt/tt_c.h>.
        .library(name: "tt-swift", type: .dynamic, targets: ["ToolTalkC"]),
        .executable(name: "ttsession-swift", targets: ["TtSessionSwift"]),
        .executable(name: "rpc.ttdbserver-swift", targets: ["TtDbServerSwift"]),
        .executable(name: "tt_type_comp-swift", targets: ["TtTypeCompSwift"]),
    ],
    targets: [
        .target(name: "ToolTalkCore"),
        .target(name: "ToolTalkServer", dependencies: ["ToolTalkCore"]),
        .target(name: "ToolTalkSwift", dependencies: ["ToolTalkCore"]),
        .target(name: "TttkConstants"),
        .target(name: "ToolTalkC", dependencies: ["ToolTalkSwift", "ToolTalkCore", "TttkConstants"]),
        .target(name: "ToolTalkDatabase", dependencies: ["ToolTalkCore", "ToolTalkSwift"]),
        .executableTarget(name: "TtDbServerSwift", dependencies: ["ToolTalkDatabase", "ToolTalkCore"]),
        .executableTarget(name: "TtSessionSwift", dependencies: ["ToolTalkServer"]),
        .target(name: "ToolTalkTools", dependencies: ["ToolTalkCore"]),
        .executableTarget(name: "TtTypeCompSwift", dependencies: ["ToolTalkTools", "ToolTalkSwift", "ToolTalkCore"]),
    ]
)
