// swift-tools-version: 6.0
import PackageDescription

// CDE in Swift: one package, layered as described in README.md.
// Version 0.0.209 (Sources/Core/CDEVersion), by Ivan Ivanov <me@ivanov.pro>.
// Dependencies point downwards only: Apps, Tools -> Kits -> Platform -> Core -> CShim.
// Tests/ArchitectureTests holds every target to it.
//
// CDE is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
// FreeBSD has no SwiftPM provider: install_freebsd.sh installs the C libraries.
#if os(macOS)
#error("CDE builds on Linux and FreeBSD only, not on macOS")
#endif

let package = Package(
    name: "CDE",
    products: [
        .executable(name: "dtmerge", targets: ["dtmerge"]),
        .executable(name: "dtcpp", targets: ["dtcpp"]),
        .executable(name: "cdeinstall", targets: ["cdeinstall"]),
        .executable(name: "dtcalc", targets: ["dtcalc"]),
        .executable(name: "dtcm", targets: ["dtcm"]),
        .executable(name: "dtcontrol", targets: ["dtcontrol"]),
        .executable(name: "dttaskman", targets: ["dttaskman"]),
        .executable(name: "dtwelcome", targets: ["dtwelcome"]),
        .executable(name: "dtcm_insert", targets: ["dtcm_insert"]),
        .executable(name: "dtcm_delete", targets: ["dtcm_delete"]),
        .executable(name: "dtcm_lookup", targets: ["dtcm_lookup"]),
        .executable(name: "dtcreate", targets: ["dtcreate"]),
        .executable(name: "dtfile", targets: ["DtFile"]),
        .executable(name: "dtfile_copy", targets: ["DtCopy"]),
        .executable(name: "dthello", targets: ["dthello"]),
        .executable(name: "dticon-swift", targets: ["DTIcon"]),
        .executable(name: "dtlogin-swift", targets: ["DtLogin"]),
        .executable(name: "dtgreet-swift", targets: ["DtGreet"]),
        .executable(name: "dtchooser-swift", targets: ["DtChooser"]),
        .executable(name: "dtpad", targets: ["DtPad"]),
        .executable(name: "dtpanel", targets: ["DtPanel"]),
        .executable(name: "dtpdm", targets: ["dtpdm"]),
        .executable(name: "dtprintinfo", targets: ["dtprintinfo"]),
        .executable(name: "dtscreen", targets: ["dtscreen"]),
        .executable(name: "dtsession-swift", targets: ["DtSessionSwift"]),
        .executable(name: "dtstyle", targets: ["dtstyle"]),
        .executable(name: "dtterm", targets: ["DtTerm"]),
        .executable(name: "dtaction", targets: ["dtaction"]),
        .executable(name: "dtexec", targets: ["dtexec"]),
        .executable(name: "dtdbcache", targets: ["dtdbcache"]),
        .executable(name: "dtdspmsg", targets: ["dtdspmsg"]),
        .executable(name: "dterror", targets: ["dterror"]),
        .executable(name: "dtshutdown", targets: ["dtshutdown"]),
        .executable(name: "dtlock", targets: ["dtlock"]),
        .executable(name: "dtcheckpass", targets: ["dtcheckpass"]),
        .executable(name: "dtsearchpath", targets: ["dtsearchpath"]),
        .executable(name: "dtappgather", targets: ["dtappgather"]),
        .executable(name: "dttypes", targets: ["dttypes"]),
        .executable(name: "mwm", targets: ["Dtwm"]),
        .executable(name: "mwm-swift", targets: ["Dtwm"]),
        .executable(name: "dtwm", targets: ["Dtwm"]),
        .executable(name: "dtwm-swift", targets: ["Dtwm"]),
        .executable(name: "ewmhcheck", targets: ["ewmhcheck"]),
        .executable(name: "wmstress", targets: ["wmstress"]),
        .executable(name: "wmclose", targets: ["wmclose"]),
        .executable(name: "xshot", targets: ["xshot"]),
        .executable(name: "dtperf", targets: ["dtperf"]),
        .library(name: "pam-swift", type: .dynamic, targets: ["PAMCore"]),
    ],
    targets: [
        // The layers of this manifest and the imports of the sources.
        .testTarget(name: "ArchitectureTests", path: "Tests/ArchitectureTests"),
        // programs/dtbuild-swift
        // The version and author of the desktop.
        .target(name: "CDEVersion", path: "Sources/Core/CDEVersion"),
        // Dates, order and search of text without ICU.
        .target(name: "CDEText", path: "Sources/Core/CDEText"),
        // Background jobs that leave no ticking thread behind.
        .target(name: "CDEWork", path: "Sources/Core/CDEWork"),
        .target(name: "CDESystemPaths", path: "Sources/Core/CDESystemPaths"),
        .testTarget(name: "CDESystemPathsTests", dependencies: ["CDESystemPaths"], path: "Tests/CDESystemPathsTests"),
        .testTarget(name: "CDEWorkTests", dependencies: ["CDEWork"], path: "Tests/CDEWorkTests"),
        // Desktop files, autostart and MIME types of freedesktop.org.
        .target(name: "CDEFreedesktop", dependencies: ["CDESystemPaths"], path: "Sources/Core/CDEFreedesktop"),
        .testTarget(name: "CDEFreedesktopTests", dependencies: ["CDEFreedesktop"], path: "Tests/CDEFreedesktopTests"),
        .testTarget(name: "CDETextTests", dependencies: ["CDEText"], path: "Tests/CDETextTests"),
        .target(name: "DtBuildCore", dependencies: ["CDEVersion"], path: "Sources/Tools/dtbuild/DtBuildCore"),
        .executableTarget(name: "dtmerge", dependencies: ["DtBuildCore"], path: "Sources/Tools/dtbuild/dtmerge"),
        .executableTarget(name: "dtcpp", dependencies: ["DtBuildCore"], path: "Sources/Tools/dtbuild/dtcpp"),
        .executableTarget(name: "cdeinstall", dependencies: ["CDEImages", "DtBuildCore", "CDEVersion", "SVGRendering"], path: "Sources/Tools/dtbuild/cdeinstall"),
        .testTarget(name: "DtBuildCoreTests", dependencies: ["CDEImages", "DtBuildCore"], path: "Tests/DtBuildCoreTests"),
        // The Control Panel
        .target(name: "DtControlCore", dependencies: ["CDEVersion", "DtPanelCore"], path: "Sources/Apps/dtcontrol/DtControlCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .executableTarget(name: "dtcontrol", dependencies: ["CDEImages", "CDEText", "CDEWork", "DesktopModel", "DtControlCore", "DtSvcCore", "DtPanelCore", "CDEBus", "CDEVersion", "CX11", "CCairo", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "CDEGeometry"], path: "Sources/Apps/dtcontrol/dtcontrol", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "DtControlCoreTests", dependencies: ["DtControlCore"], path: "Tests/DtControlCoreTests"),
        // The welcome window
        .target(name: "DtWelcomeCore", path: "Sources/Apps/dtwelcome/DtWelcomeCore"),
        .executableTarget(name: "dtwelcome", dependencies: ["CCairo", "CDEGeometry", "CDEVersion", "CX11", "DtPanelCore", "DtWelcomeCore", "MotifControls", "MotifDesktop", "MotifGraphics", "MotifTheme", "MotifX11"], path: "Sources/Apps/dtwelcome/dtwelcome"),
        .testTarget(name: "DtWelcomeCoreTests", dependencies: ["DtWelcomeCore"], path: "Tests/DtWelcomeCoreTests"),
        // The Task Manager
        .target(name: "DtTaskCore", dependencies: ["DtPanelCore", "DtSvcCore"], path: "Sources/Apps/dttaskman/DtTaskCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .executableTarget(name: "dttaskman", dependencies: ["CDEBus", "CDEVersion", "CDEWork", "CCairo", "CX11", "DtTaskCore", "MotifControls", "MotifDesktop", "MotifGraphics", "MotifX11", "CDEGeometry"], path: "Sources/Apps/dttaskman/dttaskman"),
        .testTarget(name: "DtTaskCoreTests", dependencies: ["DtTaskCore"], path: "Tests/DtTaskCoreTests"),
        // programs/dtcalc-swift
        .target(name: "DtCalcCore", path: "Sources/Apps/dtcalc/DtCalcCore"),
        .executableTarget(name: "dtcalc", dependencies: ["DtCalcCore", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDtSvc", "DtwmCore", "CDEGeometry"], path: "Sources/Apps/dtcalc/dtcalc"),
        .testTarget(name: "DtCalcCoreTests", dependencies: ["DtCalcCore"], path: "Tests/DtCalcCoreTests"),
        // programs/dtcm-swift
        .target(name: "DtCmCore", dependencies: ["CDEText"], path: "Sources/Apps/dtcm/DtCmCore"),
        .executableTarget(name: "dtcm", dependencies: ["DtCmCore", "CX11", "CCairo", "MotifTheme", "MotifGraphics", "MotifControls", "MotifDtSvc", "DtSvcCore", "CDEGeometry"], path: "Sources/Apps/dtcm/dtcm"),
        .executableTarget(name: "dtcm_insert", dependencies: ["DtCmCore"], path: "Sources/Apps/dtcm/dtcm_insert"),
        .executableTarget(name: "dtcm_delete", dependencies: ["DtCmCore"], path: "Sources/Apps/dtcm/dtcm_delete"),
        .executableTarget(name: "dtcm_lookup", dependencies: ["DtCmCore"], path: "Sources/Apps/dtcm/dtcm_lookup"),
        .testTarget(name: "DtCmCoreTests", dependencies: ["DtCmCore"], path: "Tests/DtCmCoreTests"),
        // programs/dtcreate-swift
        .target(name: "DtCreateCore", dependencies: ["CDEText"], path: "Sources/Apps/dtcreate/DtCreateCore"),
        .executableTarget(name: "dtcreate", dependencies: ["DtCreateCore", "CCairo", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "DtSvcCore", "CDEGeometry"], path: "Sources/Apps/dtcreate/dtcreate"),
        .testTarget(name: "DtCreateCoreTests", dependencies: ["DtCreateCore"], path: "Tests/DtCreateCoreTests"),
        // programs/dtfile-swift
        .target(name: "DtFileCore", dependencies: ["CDEText"], path: "Sources/Apps/dtfile/DtFileCore"),
        .executableTarget(name: "DtFile", dependencies: ["CDEText", "CDEWork", "CDEFreedesktop", "DtFileCore", "DtPanelCore", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "DesktopModel", "CDEGeometry"], path: "Sources/Apps/dtfile/DtFile"),
        .executableTarget(name: "DtCopy", dependencies: ["DtFileCore"], path: "Sources/Apps/dtfile/DtCopy"),
        .testTarget(name: "DtFileCoreTests", dependencies: ["DtFileCore", "DesktopModel"], path: "Tests/DtFileCoreTests"),
        // programs/dthello-swift
        .target(name: "DtHelloCore", path: "Sources/Apps/dthello/DtHelloCore"),
        .executableTarget(name: "dthello", dependencies: ["DtHelloCore", "DtPanelCore", "MotifDesktop", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "DtwmCore", "CDEGeometry"], path: "Sources/Apps/dthello/dthello"),
        .testTarget(name: "DtHelloCoreTests", dependencies: ["DtHelloCore"], path: "Tests/DtHelloCoreTests"),
        // programs/dticon-swift
        .executableTarget(name: "DTIcon", dependencies: ["CX11", "CCairo", "MotifGraphics", "MotifX11", "SVGRendering", "CDEGeometry", "CDEImages"], path: "Sources/Apps/dticon/DTIcon", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        // programs/dtlogin-swift
        .target(name: "DtLoginCore", dependencies: ["CDESystemPaths", "CLogin", "PAMCore", "CDEResources", "CDEWork"], path: "Sources/Apps/dtlogin/DtLoginCore"),
        .target(name: "DtLoginX11", dependencies: ["DtLoginCore", "CX11"], path: "Sources/Apps/dtlogin/DtLoginX11"),
        .target(name: "DtGreetUI", dependencies: ["CDEText", "DtLoginCore", "DtPanelCore", "CCairo", "MotifX11", "MotifGraphics", "MotifTheme", "MotifDesktop", "MotifScreen", "DesktopModel"], path: "Sources/Apps/dtlogin/DtGreetUI"),
        .executableTarget(name: "DtLogin", dependencies: ["DtLoginCore", "DtLoginX11"], path: "Sources/Apps/dtlogin/DtLogin", linkerSettings: [.unsafeFlags(["-Xlinker", "--export-dynamic"])]),
        .executableTarget(name: "DtGreet", dependencies: ["DtGreetUI"], path: "Sources/Apps/dtlogin/DtGreet"),
        .executableTarget(name: "DtChooser", dependencies: ["DtGreetUI"], path: "Sources/Apps/dtlogin/DtChooser"),
        .testTarget(name: "DtLoginCoreTests", dependencies: ["DtLoginCore", "PAMCore"], path: "Tests/DtLoginCoreTests"),
        .testTarget(name: "DtGreetUITests", dependencies: ["DtGreetUI", "CCairo", "DtLoginCore", "MotifScreen", "MotifX11"], path: "Tests/DtGreetUITests"),
        // programs/dtpad-swift
        .target(name: "DtPadCore", path: "Sources/Apps/dtpad/DtPadCore"),
        .executableTarget(name: "DtPad", dependencies: ["DtPadCore", "CX11", "MotifControls", "MotifGraphics", "MotifX11", "CDEGeometry", "MotifTheme"], path: "Sources/Apps/dtpad/DtPad"),
        .testTarget(name: "DtPadCoreTests", dependencies: ["DtPadCore"], path: "Tests/DtPadCoreTests"),
        // libs/dtpanel-core-swift
        // SVG pictures through librsvg, opened at run time.
        .target(name: "SVGRendering", dependencies: ["CCairo"], path: "Sources/Platform/SVGRendering", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        // What the programs share about the desktop: its settings, icon places and folders.
        .target(name: "DesktopModel", path: "Sources/Kits/DesktopModel"),
        .target(name: "DtPanelCore", dependencies: ["CDEWork", "CDEText", "CDEFreedesktop", "SVGRendering", "CDEGeometry", "CDEImages"], path: "Sources/Kits/DtPanelCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "DtPanelCoreTests", dependencies: ["DtPanelCore", "SVGRendering", "CDEGeometry", "CDEImages"], path: "Tests/DtPanelCoreTests"),
        // programs/dtpanel-swift
        .executableTarget(name: "DtPanel", dependencies: ["CDEText", "CDEWork", "DtPanelCore", "CX11", "CCairo", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "CDEGeometry", "MotifDtSvc", "MotifTheme", "CDEImages", "CDEBus"], path: "Sources/Apps/dtpanel/DtPanel"),
        // programs/dtpdm-swift
        .target(name: "DtPdmCore", path: "Sources/Apps/dtpdm/DtPdmCore"),
        .executableTarget(name: "dtpdm", dependencies: ["DtPdmCore", "MotifGraphics", "MotifControls", "MotifDtSvc", "DtSvcCore", "CDEGeometry"], path: "Sources/Apps/dtpdm/dtpdm"),
        .testTarget(name: "DtPdmCoreTests", dependencies: ["DtPdmCore"], path: "Tests/DtPdmCoreTests"),
        // programs/dtprintinfo-swift
        .target(name: "DtPrintCore", dependencies: ["CDEText", "DtSvcCore"], path: "Sources/Apps/dtprintinfo/DtPrintCore"),
        .executableTarget(name: "dtprintinfo", dependencies: ["DtPrintCore", "CCairo", "MotifTheme", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "DtwmCore", "DtSvcCore", "CDEGeometry"], path: "Sources/Apps/dtprintinfo/dtprintinfo"),
        .testTarget(name: "DtPrintCoreTests", dependencies: ["DtPrintCore"], path: "Tests/DtPrintCoreTests"),
        // programs/dtscreen-swift
        .target(name: "DtScreenCore", path: "Sources/Apps/dtscreen/DtScreenCore"),
        .executableTarget(name: "dtscreen", dependencies: ["DtScreenCore", "CX11", "DtwmCore"], path: "Sources/Apps/dtscreen/dtscreen"),
        .testTarget(name: "DtScreenCoreTests", dependencies: ["DtScreenCore"], path: "Tests/DtScreenCoreTests"),
        // programs/dtsession-swift
        .executableTarget(name: "DtSessionSwift", dependencies: ["CDEText", "DesktopModel", "CDESystemPaths", "CDEBus", "CDEFreedesktop", "CDEWork", "DtSvcCore", "CDEVersion", "CICE", "CReaper", "CSM", "CX11", "MotifX11", "CDEICE"], path: "Sources/Apps/dtsession/DtSessionSwift"),
        .testTarget(name: "DtSessionSwiftTests", dependencies: ["DtSessionSwift", "DtSvcCore", "CICE", "CSM"], path: "Tests/DtSessionSwiftTests"),
        // programs/dtstyle-swift
        .target(name: "DtStyleCore", dependencies: ["DtSvcCore"], path: "Sources/Apps/dtstyle/DtStyleCore"),
        .executableTarget(name: "dtstyle", dependencies: ["CDEText", "CDEWork", "DtStyleCore", "DtSvcCore", "DtSvc", "DtPanelCore", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "DtwmCore", "DesktopModel", "CDEGeometry"], path: "Sources/Apps/dtstyle/dtstyle"),
        .testTarget(name: "DtStyleCoreTests", dependencies: ["DtStyleCore", "DtSvcCore"], path: "Tests/DtStyleCoreTests"),
        // libs/dtsvc-swift
        .target(name: "DtSvcCore", path: "Sources/Core/CDECore/DtSvcCore"),
        .target(name: "DtSvc", dependencies: ["DtSvcCore", "CDEBus"], path: "Sources/Kits/DtSvc"),
        .testTarget(name: "DtSvcCoreTests", dependencies: ["DtSvcCore"], path: "Tests/DtSvcCoreTests"),
        .testTarget(name: "DtSvcTests", dependencies: ["DtSvc", "CDEBus", "DtSvcCore"], path: "Tests/DtSvcTests"),
        // programs/dtterm-swift
        .systemLibrary(name: "DtTermSystem", path: "Sources/CShim/DtTermSystem", pkgConfig: "x11", providers: [.apt(["libx11-dev", "libc6-dev"]), .yum(["libX11-devel", "glibc-devel"])]),
        .systemLibrary(name: "DtTermPango", path: "Sources/CShim/DtTermPango", pkgConfig: "pangocairo", providers: [.apt(["libpango1.0-dev", "libcairo2-dev"]), .yum(["pango-devel", "cairo-devel"])]),
        .systemLibrary(name: "DtTermWideChar", path: "Sources/CShim/DtTermWideChar", providers: [.apt(["libc6-dev"]), .yum(["glibc-devel"])]),
        .target(name: "DtTermCore", dependencies: ["DtTermWideChar"], path: "Sources/Apps/dtterm/DtTermCore"),
        .testTarget(name: "DtTermCoreTests", dependencies: ["DtTermCore"], path: "Tests/DtTermCoreTests"),
        .executableTarget(name: "DtTerm", dependencies: ["CMemory", "DtTermCore", "DtTermSystem", "DtTermPango", "MotifTheme", "MotifX11", "CDEWork"], path: "Sources/Apps/dtterm/DtTerm"),
        // programs/dttools-swift
        .target(name: "DtSearchPaths", dependencies: ["DtSvcCore"], path: "Sources/Apps/dttools/DtSearchPaths"),
        .target(name: "DtChildMonitor", dependencies: ["DtSvcCore", "CDEWork"], path: "Sources/Apps/dttools/DtChildMonitor"),
        .target(name: "DtAppGathering", path: "Sources/Apps/dttools/DtAppGathering"),
        .target(name: "DtMessageText", path: "Sources/Apps/dttools/DtMessageText"),
        .systemLibrary(name: "CNLTypes", path: "Sources/CShim/CNLTypes", providers: [.apt(["libc6-dev"]), .yum(["glibc-devel"])]),
        .executableTarget(name: "dtaction", dependencies: ["DtSvc", "DtSvcCore", "MotifDtSvc", "MotifX11", "MotifGraphics", "CX11"], path: "Sources/Apps/dttools/dtaction"),
        .executableTarget(name: "dtexec", dependencies: ["DtChildMonitor", "CDEWork"], path: "Sources/Apps/dttools/dtexec"),
        .executableTarget(name: "dtdbcache", dependencies: ["DtSvcCore", "CDEBus", "CDEWork"], path: "Sources/Apps/dttools/dtdbcache"),
        .executableTarget(name: "dtdspmsg", dependencies: ["DtMessageText", "CNLTypes"], path: "Sources/Apps/dttools/dtdspmsg"),
        .executableTarget(name: "dtshutdown", dependencies: ["CDEBus", "CDESystemPaths", "CDEVersion", "DtPanelCore", "DtSvcCore", "MotifControls", "MotifDesktop", "MotifDtSvc"], path: "Sources/Apps/dtshutdown/dtshutdown"),
        .executableTarget(name: "dtlock", dependencies: ["CCairo", "CDESystemPaths", "CDEVersion", "CDEWork", "CX11", "MotifGraphics", "MotifScreen", "MotifX11", "PAMCore"], path: "Sources/Apps/dtlock/dtlock", linkerSettings: [.unsafeFlags(["-Xlinker", "--export-dynamic"])]),
        .executableTarget(name: "dtcheckpass", dependencies: ["PAMCore"], path: "Sources/Apps/dtlock/dtcheckpass"),
        .testTarget(name: "DtLockTests", dependencies: ["dtlock", "MotifScreen", "MotifX11", "PAMCore"], path: "Tests/DtLockTests"),
        .executableTarget(name: "dterror", dependencies: ["MotifControls", "MotifDtSvc"], path: "Sources/Apps/dttools/dterror"),
        .executableTarget(name: "dtsearchpath", dependencies: ["DtSearchPaths"], path: "Sources/Apps/dttools/dtsearchpath"),
        .executableTarget(name: "dtappgather", dependencies: ["DtAppGathering"], path: "Sources/Apps/dttools/dtappgather"),
        .executableTarget(name: "dttypes", dependencies: ["DtSvcCore"], path: "Sources/Apps/dttools/dttypes"),
        .testTarget(name: "DtToolsTests", dependencies: ["DtSearchPaths", "DtChildMonitor", "DtAppGathering", "DtMessageText"], path: "Tests/DtToolsTests"),
        // libs/motif
        .systemLibrary(name: "CX11", path: "Sources/CShim/CX11", pkgConfig: "x11", providers: [.apt(["libx11-dev"]), .yum(["libX11-devel"])]),
        .systemLibrary(name: "CSM", path: "Sources/CShim/CSM", pkgConfig: "sm", providers: [.apt(["libsm-dev"]), .yum(["libSM-devel"])]),
        .systemLibrary(name: "CICE", path: "Sources/CShim/CICE", pkgConfig: "ice", providers: [.apt(["libice-dev"]), .yum(["libICE-devel"])]),
        .systemLibrary(name: "CCairo", path: "Sources/CShim/CCairo", pkgConfig: "cairo", providers: [.apt(["libcairo2-dev"]), .yum(["cairo-devel"])]),
        .systemLibrary(name: "CXpm", path: "Sources/CShim/CXpm", pkgConfig: "xpm", providers: [.apt(["libxpm-dev"]), .yum(["libXpm-devel"])]),
        .systemLibrary(name: "CXext", path: "Sources/CShim/CXext", pkgConfig: "xext", providers: [.apt(["libxext-dev"]), .yum(["libXext-devel"])]),
        // Rectangles, damage and what a window shows: no X11, no Cairo.
        .target(name: "CDEGeometry", path: "Sources/Core/CDEGeometry", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "CDEResources", path: "Sources/Core/CDEResources"),
        .target(name: "CDEImages", dependencies: ["CDESystemPaths"], path: "Sources/Core/CDEImages"),
        .target(name: "MotifTheme", path: "Sources/Core/CDETheme/MotifTheme", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "DtwmCore", dependencies: ["CDESystemPaths", "CDEResources"], path: "Sources/Core/DtwmCore"),
        .target(name: "MotifX11", dependencies: ["CX11", "CDEWork"], path: "Sources/Platform/CDEMotifBridge/MotifX11", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "MotifGraphics", dependencies: ["CMemory", "CDEWork", "MotifTheme", "MotifX11", "CX11", "CXext", "CCairo", "CDEGeometry", "CDEImages"], path: "Sources/Platform/CDEMotifBridge/MotifGraphics", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "MotifControls", dependencies: ["MotifX11", "MotifGraphics", "MotifTheme", "CX11", "CCairo", "CDEGeometry"], path: "Sources/Platform/CDEMotifBridge/MotifControls", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "MotifDesktop", dependencies: ["CDESystemPaths", "CDEWork", "MotifControls", "CCairo", "DtPanelCore", "MotifGraphics", "MotifTheme", "MotifX11", "CDEImages"], path: "Sources/Kits/MotifDesktop"),
        .target(name: "MotifScreen", dependencies: ["CCairo", "CDEGeometry", "CLogin", "CX11", "DesktopModel", "DtPanelCore", "MotifDesktop", "MotifGraphics", "MotifTheme", "MotifX11"], path: "Sources/Kits/MotifScreen", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .target(name: "MotifDtSvc", dependencies: ["MotifControls", "DtwmCore", "MotifGraphics", "MotifX11", "CX11", "CCairo", "DtSvc", "DtSvcCore", "CDEGeometry"], path: "Sources/Kits/MotifDtSvc"),
        .executableTarget(name: "Dtwm", dependencies: ["CDESystemPaths", "CDEText", "CDEWork", "DtwmCore", "DtSvcCore", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "CX11", "CXext", "CSM", "CICE", "CCairo", "CXpm", "DtPanelCore", "CDEVersion", "CDEBus", "CDEGeometry", "CDEImages", "CDEICE"], path: "Sources/Apps/dtwm/Dtwm"),
        .testTarget(name: "MotifControlsTests", dependencies: ["MotifControls", "MotifDesktop", "MotifGraphics", "MotifX11", "MotifTheme", "CCairo", "CDEGeometry", "CDEImages", "DtPanelCore", "CDEWork"], path: "Tests/MotifControlsTests"),
        .testTarget(name: "DtwmCoreTests", dependencies: ["DtwmCore", "CX11"], path: "Tests/DtwmCoreTests"),
        .target(name: "WMToolSupport", dependencies: ["CX11"], path: "Sources/Tools/WMToolSupport"),
        .executableTarget(name: "ewmhcheck", dependencies: ["WMToolSupport", "CX11", "CXext"], path: "Sources/Tools/ewmhcheck"),
        .executableTarget(name: "wmstress", dependencies: ["WMToolSupport", "CX11"], path: "Sources/Tools/wmstress"),
        .executableTarget(name: "wmclose", dependencies: ["WMToolSupport", "CX11"], path: "Sources/Tools/wmclose"),
        .executableTarget(name: "xshot", dependencies: ["WMToolSupport", "CX11", "CCairo"], path: "Sources/Tools/xshot"),
        // Memory, CPU and wakeups of the desktop, against an earlier run.
        .target(name: "DtPerfCore", path: "Sources/Tools/dtperf/DtPerfCore"),
        .executableTarget(name: "dtperf", dependencies: ["DtPerfCore"], path: "Sources/Tools/dtperf/dtperf"),
        .testTarget(name: "DtPerfCoreTests", dependencies: ["DtPerfCore"], path: "Tests/DtPerfCoreTests"),
        // libs/pam-swift
        .target(name: "CPAM", path: "Sources/CShim/CPAM"),
        .systemLibrary(name: "CLogin", path: "Sources/CShim/CLogin"),
        .systemLibrary(name: "CMemory", path: "Sources/CShim/CMemory"),
        .systemLibrary(name: "CReaper", path: "Sources/CShim/CReaper"),
        .target(name: "PAMCore", dependencies: ["CLogin", "CPAM"], path: "Sources/Platform/CDEAuth/PAMCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "PAMCoreTests", dependencies: ["PAMCore", "CPAM"], path: "Tests/PAMCoreTests", exclude: ["Fixtures"]),
        // CDEMessaging: the D-Bus session bus
        .systemLibrary(name: "CDBus", path: "Sources/CShim/CDBus", pkgConfig: "dbus-1", providers: [.apt(["libdbus-1-dev"]), .yum(["dbus-devel"])]),
        .target(name: "CDEICE", dependencies: ["CICE"], path: "Sources/Platform/CDEICE"),
        .target(name: "CDEBus", dependencies: ["CDBus", "CDEWork"], path: "Sources/Platform/CDEMessaging/CDEBus"),
        .testTarget(name: "CDEBusTests", dependencies: ["CDEBus"], path: "Tests/CDEBusTests"),
    ],
    // The toolkit modules opt into Swift 6 (strict concurrency) one by one;
    // everything else is still Swift 5.
    swiftLanguageModes: [.v5]
)
