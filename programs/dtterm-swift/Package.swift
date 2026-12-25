// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif
// FreeBSD has no SwiftPM provider: pkg install libX11 pango cairo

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
                       providers: [.apt(["libx11-dev", "libc6-dev"]), .yum(["libX11-devel", "glibc-devel"])]),
        .systemLibrary(name: "DtTermPango", path: "SwiftPango", pkgConfig: "pangocairo",
                       providers: [.apt(["libpango1.0-dev", "libcairo2-dev"]), .yum(["pango-devel", "cairo-devel"])]),
        .systemLibrary(name: "DtTermWideChar", path: "SwiftWideChar",
                       providers: [.apt(["libc6-dev"]), .yum(["glibc-devel"])]),
        .target(name: "DtTermCore", dependencies: ["DtTermWideChar"]),
        .executableTarget(name: "DtTerm", dependencies: [
            "DtTermCore", "DtTermSystem", "DtTermPango",
            .product(name: "MotifTheme", package: "motif"),
        ]),
    ]
)
