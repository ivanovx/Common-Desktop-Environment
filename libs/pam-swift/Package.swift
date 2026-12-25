// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif
// PAM headers: apt libpam0g-dev, dnf pam-devel; FreeBSD has OpenPAM in the base system.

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
