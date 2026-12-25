// swift-tools-version: 5.9
import PackageDescription

// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

// Calendar. DtCmCore knows no X11: entries, repeat rules, the iCalendar
// file in ~/.dt/calendars that replaces rpc.cmsd, and the import of the
// old callog files. dtcm_insert, dtcm_delete and dtcm_lookup use only it.
let package = Package(
    name: "dtcm-swift",
    products: [
        .executable(name: "dtcm", targets: ["dtcm"]),
        .executable(name: "dtcm_insert", targets: ["dtcm_insert"]),
        .executable(name: "dtcm_delete", targets: ["dtcm_delete"]),
        .executable(name: "dtcm_lookup", targets: ["dtcm_lookup"]),
    ],
    dependencies: [.package(path: "../../libs/motif"), .package(path: "../../libs/dtsvc-swift")],
    targets: [
        .target(name: "DtCmCore"),
        .executableTarget(name: "dtcm", dependencies: [
            "DtCmCore",
            .product(name: "CX11", package: "motif"),
            .product(name: "CCairo", package: "motif"),
            .product(name: "MotifTheme", package: "motif"),
            .product(name: "MotifX11", package: "motif"),
            .product(name: "MotifGraphics", package: "motif"),
            .product(name: "MotifControls", package: "motif"),
            .product(name: "MotifDesktop", package: "motif"),
            .product(name: "MotifDtSvc", package: "motif"),
            .product(name: "DtwmCore", package: "motif"),
            .product(name: "DtSvcCore", package: "dtsvc-swift"),
        ]),
        .executableTarget(name: "dtcm_insert", dependencies: ["DtCmCore"]),
        .executableTarget(name: "dtcm_delete", dependencies: ["DtCmCore"]),
        .executableTarget(name: "dtcm_lookup", dependencies: ["DtCmCore"]),
        .testTarget(name: "DtCmCoreTests", dependencies: ["DtCmCore"]),
    ]
)
