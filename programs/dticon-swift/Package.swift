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
            providers: [.apt(["libcairo2-dev", "librsvg2-dev"])]
        ),
        .executableTarget(
            name: "DTIcon",
            dependencies: ["CX11", "CCairo"],
            path: "Sources/DTIcon",
            linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]
        ),
    ]
)
