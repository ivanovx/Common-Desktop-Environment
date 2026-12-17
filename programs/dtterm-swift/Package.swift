// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dtterm-swift",
    products: [
        .executable(name: "dtterm", targets: ["DtTerm"]),
        .library(name: "DtTermCore", targets: ["DtTermCore"]),
    ],
    dependencies: [
        .package(path: "../../libs/motif"),
    ],
    targets: [
        .systemLibrary(name: "DtTermSystem", path: "SwiftSystem", pkgConfig: "x11",
                       providers: [.apt(["libx11-dev", "libc6-dev"])]),
        .systemLibrary(name: "DtTermPango", path: "SwiftPango", pkgConfig: "pangocairo",
                       providers: [.apt(["libpango1.0-dev", "libcairo2-dev"])]),
        .systemLibrary(name: "DtTermWideChar", path: "SwiftWideChar",
                       providers: [.apt(["libc6-dev"])]),
        .target(name: "DtTermCore", dependencies: ["DtTermWideChar"]),
        .executableTarget(name: "DtTerm", dependencies: [
            "DtTermCore", "DtTermSystem", "DtTermPango",
            .product(name: "MotifTheme", package: "motif"),
        ]),
    ]
)
