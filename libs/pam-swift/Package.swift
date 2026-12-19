// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "pam-swift",
    products: [
        .library(name: "pam-swift", type: .dynamic, targets: ["PAMCore"]),
        // За Swift програми: свързва се статично. За да работят и C модулите,
        // програмата трябва да изнася pam_* символите си (--export-dynamic).
        .library(name: "PAMCore", targets: ["PAMCore"]),
    ],
    targets: [
        .target(name: "CPAM"),
        .target(name: "PAMCore", dependencies: ["CPAM"],
                linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "PAMCoreTests", dependencies: ["PAMCore", "CPAM"], exclude: ["Fixtures"]),
    ]
)
