// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dticon-swift",
    products: [.executable(name: "dticon-swift", targets: ["DTIcon"])],
    targets: [
        .systemLibrary(
            name: "CX11",
            pkgConfig: "x11",
            providers: [.apt(["libx11-dev"])]
        ),
        .systemLibrary(
            name: "CCairo",
            pkgConfig: "cairo",
            providers: [.apt(["libcairo2-dev"])]
        ),
        .systemLibrary(
            name: "CRsvg",
            pkgConfig: "librsvg-2.0",
            providers: [.apt(["librsvg2-dev"])]
        ),
        .target(
            name: "SvgBridge",
            dependencies: ["CCairo", "CRsvg"],
            path: "Sources/SvgBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "DTIcon",
            dependencies: ["CX11", "CCairo", "SvgBridge"],
            path: "Sources/DTIcon"
        ),
    ]
)
