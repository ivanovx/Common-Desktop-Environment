// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "pam-swift",
    products: [
        .library(name: "pam-swift", type: .dynamic, targets: ["PAMCore"]),
    ],
    targets: [
        .systemLibrary(name: "CPAM", path: "Sources/CPAM"),
        .target(name: "PAMCore", dependencies: ["CPAM"],
                linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
    ]
)
