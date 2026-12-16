// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "dtfile-swift",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "dtfile", targets: ["DtFile"]),
        .executable(name: "dtfile_copy", targets: ["DtCopy"]),
        .library(name: "DtFileCore", targets: ["DtFileCore"]),
    ],
    targets: [
        .systemLibrary(name: "CX11", pkgConfig: "x11",
                       providers: [.apt(["libx11-dev"]), .brew(["libx11"])]),
        // Логика без UI: файлови записи, филтри, сортиране, кошче, синхронизация (dtcopy), търсене
        .target(name: "DtFileCore"),
        .executableTarget(name: "DtFile", dependencies: ["DtFileCore", "CX11"]),
        .executableTarget(name: "DtCopy", dependencies: ["DtFileCore"]),
        .testTarget(name: "DtFileCoreTests", dependencies: ["DtFileCore"]),
    ]
)
