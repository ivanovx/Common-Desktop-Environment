// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

let package = Package(
    name: "tooltalk-swift",
    products: [
        // The client library for Swift programs.
        .library(name: "ToolTalkSwift", targets: ["ToolTalkSwift"]),
        // libtt for C programs: the functions of <Tt/tt_c.h>.
        .library(name: "tt-swift", type: .dynamic, targets: ["ToolTalkC"]),
        .executable(name: "ttsession-swift", targets: ["TtSessionSwift"]),
        .executable(name: "rpc.ttdbserver-swift", targets: ["TtDbServerSwift"]),
        .executable(name: "tt_type_comp-swift", targets: ["TtTypeCompSwift"]),
        .executable(name: "ttauth-swift", targets: ["TtAuthSwift"]),
        .executable(name: "tttrace-swift", targets: ["TtTraceSwift"]),
        .executable(name: "tttar-swift", targets: ["TtTarSwift"]),
        .executable(name: "ttdbck-swift", targets: ["TtDbckSwift"]),
        .executable(name: "ttcp-swift", targets: ["TtCpSwift"]),
        .executable(name: "ttmv-swift", targets: ["TtMvSwift"]),
        .executable(name: "ttrm-swift", targets: ["TtRmSwift"]),
        .executable(name: "ttrmdir-swift", targets: ["TtRmdirSwift"]),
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
        .executableTarget(name: "TtAuthSwift", dependencies: ["ToolTalkTools", "ToolTalkCore"]),
        .executableTarget(name: "TtTraceSwift", dependencies: ["ToolTalkTools", "ToolTalkSwift", "ToolTalkCore"]),
        .executableTarget(name: "TtDbckSwift", dependencies: ["ToolTalkTools", "ToolTalkSwift", "ToolTalkCore"]),
        .executableTarget(name: "TtTarSwift", dependencies: ["ToolTalkTools", "ToolTalkSwift", "ToolTalkCore"]),
        .target(name: "TtShellTools", dependencies: ["ToolTalkTools", "ToolTalkSwift", "ToolTalkCore"]),
        .executableTarget(name: "TtCpSwift", dependencies: ["TtShellTools"]),
        .executableTarget(name: "TtMvSwift", dependencies: ["TtShellTools"]),
        .executableTarget(name: "TtRmSwift", dependencies: ["TtShellTools"]),
        .executableTarget(name: "TtRmdirSwift", dependencies: ["TtShellTools"]),
    ]
)
