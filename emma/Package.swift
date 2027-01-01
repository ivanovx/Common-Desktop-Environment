// swift-tools-version: 6.0
import PackageDescription

// Emma Desktop System (EDS) in Swift: one package, layered as described in README.md.
// Version 2026.12 (Sources/Core/EDSVersion), by Ivan Ivanov <me@ivanov.pro>.
// Dependencies point downwards only: Apps, Tools -> Kits -> Platform -> Core -> CShim.
// Tests/ArchitectureTests holds every target to it.
//
// EDS is built on Linux (apt, dnf/yum) and FreeBSD (pkg); macOS is not supported.
// FreeBSD has no SwiftPM provider: install_freebsd.sh installs the C libraries.
#if os(macOS)
#error("EDS builds on Linux and FreeBSD only, not on macOS")
#endif

let package = Package(
    name: "EmmaDesktopSystem",
    products: [
        .executable(name: "dtmerge", targets: ["dtmerge"]),
        .executable(name: "dtcpp", targets: ["dtcpp"]),
        .executable(name: "edsinstall", targets: ["edsinstall"]),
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
        .executable(name: "dticon", targets: ["DTIcon"]),
        .executable(name: "dtlogin", targets: ["DtLogin"]),
        .executable(name: "dtgreet", targets: ["DtGreet"]),
        .executable(name: "dtchooser", targets: ["DtChooser"]),
        .executable(name: "dtpad", targets: ["DtPad"]),
        .executable(name: "dtpanel", targets: ["DtPanel"]),
        .executable(name: "dtpdm", targets: ["dtpdm"]),
        .executable(name: "dtprintinfo", targets: ["dtprintinfo"]),
        .executable(name: "dtscreen", targets: ["dtscreen"]),
        .executable(name: "dtsession", targets: ["DtSession"]),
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
        .executable(name: "dtwm", targets: ["Dtwm"]),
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
        // programs/dtbuild
        // The version and author of the desktop.
        .target(name: "EDSVersion", path: "Sources/Core/EDSVersion"),
        // Dates, order and search of text without ICU.
        .target(name: "EDSText", path: "Sources/Core/EDSText"),
        // Background jobs that leave no ticking thread behind.
        .target(name: "EDSWork", path: "Sources/Core/EDSWork"),
        .target(name: "EDSSystemPaths", path: "Sources/Core/EDSSystemPaths"),
        .testTarget(name: "EDSSystemPathsTests", dependencies: ["EDSSystemPaths"], path: "Tests/EDSSystemPathsTests"),
        .testTarget(name: "EDSWorkTests", dependencies: ["EDSWork"], path: "Tests/EDSWorkTests"),
        // Desktop files, autostart and MIME types of freedesktop.org.
        .target(name: "EDSFreedesktop", dependencies: ["EDSSystemPaths"], path: "Sources/Core/EDSFreedesktop"),
        .testTarget(name: "EDSFreedesktopTests", dependencies: ["EDSFreedesktop"], path: "Tests/EDSFreedesktopTests"),
        .testTarget(name: "EDSTextTests", dependencies: ["EDSText"], path: "Tests/EDSTextTests"),
        .target(name: "DtBuildCore", dependencies: ["EDSVersion"], path: "Sources/Tools/dtbuild/DtBuildCore"),
        .executableTarget(name: "dtmerge", dependencies: ["DtBuildCore"], path: "Sources/Tools/dtbuild/dtmerge"),
        .executableTarget(name: "dtcpp", dependencies: ["DtBuildCore"], path: "Sources/Tools/dtbuild/dtcpp"),
        .executableTarget(name: "edsinstall", dependencies: ["EDSImages", "DtBuildCore", "EDSVersion", "SVGRendering"], path: "Sources/Tools/dtbuild/edsinstall"),
        .testTarget(name: "DtBuildCoreTests", dependencies: ["EDSImages", "DtBuildCore"], path: "Tests/DtBuildCoreTests"),
        // The Control Panel
        .target(name: "DtControlCore", dependencies: ["EDSVersion", "DtPanelCore"], path: "Sources/Apps/dtcontrol/DtControlCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .executableTarget(name: "dtcontrol", dependencies: ["EDSImages", "EDSText", "EDSWork", "DesktopModel", "DtControlCore", "DtSvcCore", "DtPanelCore", "EDSBus", "EDSVersion", "CX11", "CCairo", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "EDSGeometry"], path: "Sources/Apps/dtcontrol/dtcontrol", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "DtControlCoreTests", dependencies: ["DtControlCore"], path: "Tests/DtControlCoreTests"),
        // The welcome window
        .target(name: "DtWelcomeCore", path: "Sources/Apps/dtwelcome/DtWelcomeCore"),
        .executableTarget(name: "dtwelcome", dependencies: ["CCairo", "EDSGeometry", "EDSVersion", "CX11", "DtPanelCore", "DtWelcomeCore", "MotifControls", "MotifDesktop", "MotifGraphics", "MotifTheme", "MotifX11"], path: "Sources/Apps/dtwelcome/dtwelcome"),
        .testTarget(name: "DtWelcomeCoreTests", dependencies: ["DtWelcomeCore"], path: "Tests/DtWelcomeCoreTests"),
        // The Task Manager
        .target(name: "DtTaskCore", dependencies: ["DtPanelCore", "DtSvcCore"], path: "Sources/Apps/dttaskman/DtTaskCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .executableTarget(name: "dttaskman", dependencies: ["EDSBus", "EDSVersion", "EDSWork", "CCairo", "CX11", "DtTaskCore", "MotifControls", "MotifDesktop", "MotifGraphics", "MotifX11", "EDSGeometry"], path: "Sources/Apps/dttaskman/dttaskman"),
        .testTarget(name: "DtTaskCoreTests", dependencies: ["DtTaskCore"], path: "Tests/DtTaskCoreTests"),
        // programs/dtcalc
        .target(name: "DtCalcCore", path: "Sources/Apps/dtcalc/DtCalcCore"),
        .executableTarget(name: "dtcalc", dependencies: ["DtCalcCore", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDtSvc", "DtwmCore", "EDSGeometry"], path: "Sources/Apps/dtcalc/dtcalc"),
        .testTarget(name: "DtCalcCoreTests", dependencies: ["DtCalcCore"], path: "Tests/DtCalcCoreTests"),
        // programs/dtcm
        .target(name: "DtCmCore", dependencies: ["EDSText"], path: "Sources/Apps/dtcm/DtCmCore"),
        .executableTarget(name: "dtcm", dependencies: ["DtCmCore", "CX11", "CCairo", "MotifTheme", "MotifGraphics", "MotifControls", "MotifDtSvc", "DtSvcCore", "EDSGeometry"], path: "Sources/Apps/dtcm/dtcm"),
        .executableTarget(name: "dtcm_insert", dependencies: ["DtCmCore"], path: "Sources/Apps/dtcm/dtcm_insert"),
        .executableTarget(name: "dtcm_delete", dependencies: ["DtCmCore"], path: "Sources/Apps/dtcm/dtcm_delete"),
        .executableTarget(name: "dtcm_lookup", dependencies: ["DtCmCore"], path: "Sources/Apps/dtcm/dtcm_lookup"),
        .testTarget(name: "DtCmCoreTests", dependencies: ["DtCmCore"], path: "Tests/DtCmCoreTests"),
        // programs/dtcreate
        .target(name: "DtCreateCore", dependencies: ["EDSText"], path: "Sources/Apps/dtcreate/DtCreateCore"),
        .executableTarget(name: "dtcreate", dependencies: ["DtCreateCore", "CCairo", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "DtSvcCore", "EDSGeometry"], path: "Sources/Apps/dtcreate/dtcreate"),
        .testTarget(name: "DtCreateCoreTests", dependencies: ["DtCreateCore"], path: "Tests/DtCreateCoreTests"),
        // programs/dtfile
        .target(name: "DtFileCore", dependencies: ["EDSText"], path: "Sources/Apps/dtfile/DtFileCore"),
        .executableTarget(name: "DtFile", dependencies: ["EDSText", "EDSWork", "EDSFreedesktop", "DtFileCore", "DtPanelCore", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "DesktopModel", "EDSGeometry"], path: "Sources/Apps/dtfile/DtFile"),
        .executableTarget(name: "DtCopy", dependencies: ["DtFileCore"], path: "Sources/Apps/dtfile/DtCopy"),
        .testTarget(name: "DtFileCoreTests", dependencies: ["DtFileCore", "DesktopModel"], path: "Tests/DtFileCoreTests"),
        // programs/dthello
        .target(name: "DtHelloCore", path: "Sources/Apps/dthello/DtHelloCore"),
        .executableTarget(name: "dthello", dependencies: ["DtHelloCore", "DtPanelCore", "MotifDesktop", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "DtwmCore", "EDSGeometry"], path: "Sources/Apps/dthello/dthello"),
        .testTarget(name: "DtHelloCoreTests", dependencies: ["DtHelloCore"], path: "Tests/DtHelloCoreTests"),
        // programs/dticon
        .executableTarget(name: "DTIcon", dependencies: ["CX11", "CCairo", "MotifGraphics", "MotifX11", "SVGRendering", "EDSGeometry", "EDSImages"], path: "Sources/Apps/dticon/DTIcon", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        // programs/dtlogin
        .target(name: "DtLoginCore", dependencies: ["EDSSystemPaths", "CLogin", "PAMCore", "EDSResources", "EDSWork"], path: "Sources/Apps/dtlogin/DtLoginCore"),
        .target(name: "DtLoginX11", dependencies: ["DtLoginCore", "CX11"], path: "Sources/Apps/dtlogin/DtLoginX11"),
        .target(name: "DtGreetUI", dependencies: ["EDSText", "DtLoginCore", "DtPanelCore", "CCairo", "MotifX11", "MotifGraphics", "MotifTheme", "MotifDesktop", "MotifScreen", "DesktopModel"], path: "Sources/Apps/dtlogin/DtGreetUI"),
        .executableTarget(name: "DtLogin", dependencies: ["DtLoginCore", "DtLoginX11"], path: "Sources/Apps/dtlogin/DtLogin", linkerSettings: [.unsafeFlags(["-Xlinker", "--export-dynamic"])]),
        .executableTarget(name: "DtGreet", dependencies: ["DtGreetUI"], path: "Sources/Apps/dtlogin/DtGreet"),
        .executableTarget(name: "DtChooser", dependencies: ["DtGreetUI"], path: "Sources/Apps/dtlogin/DtChooser"),
        .testTarget(name: "DtLoginCoreTests", dependencies: ["DtLoginCore", "PAMCore"], path: "Tests/DtLoginCoreTests"),
        .testTarget(name: "DtGreetUITests", dependencies: ["DtGreetUI", "CCairo", "DtLoginCore", "MotifScreen", "MotifX11"], path: "Tests/DtGreetUITests"),
        // programs/dtpad
        .target(name: "DtPadCore", path: "Sources/Apps/dtpad/DtPadCore"),
        .executableTarget(name: "DtPad", dependencies: ["DtPadCore", "CX11", "MotifControls", "MotifGraphics", "MotifX11", "EDSGeometry", "MotifTheme"], path: "Sources/Apps/dtpad/DtPad"),
        .testTarget(name: "DtPadCoreTests", dependencies: ["DtPadCore"], path: "Tests/DtPadCoreTests"),
        // libs/dtpanel-core
        // SVG pictures through librsvg, opened at run time.
        .target(name: "SVGRendering", dependencies: ["CCairo"], path: "Sources/Platform/SVGRendering", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        // What the programs share about the desktop: its settings, icon places and folders.
        .target(name: "DesktopModel", path: "Sources/Kits/DesktopModel"),
        .target(name: "DtPanelCore", dependencies: ["EDSWork", "EDSText", "EDSFreedesktop", "SVGRendering", "EDSGeometry", "EDSImages"], path: "Sources/Kits/DtPanelCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "DtPanelCoreTests", dependencies: ["DtPanelCore", "SVGRendering", "EDSGeometry", "EDSImages"], path: "Tests/DtPanelCoreTests"),
        // programs/dtpanel
        .executableTarget(name: "DtPanel", dependencies: ["EDSText", "EDSWork", "DtPanelCore", "CX11", "CCairo", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "EDSGeometry", "MotifDtSvc", "MotifTheme", "EDSImages", "EDSBus"], path: "Sources/Apps/dtpanel/DtPanel"),
        // programs/dtpdm
        .target(name: "DtPdmCore", path: "Sources/Apps/dtpdm/DtPdmCore"),
        .executableTarget(name: "dtpdm", dependencies: ["DtPdmCore", "MotifGraphics", "MotifControls", "MotifDtSvc", "DtSvcCore", "EDSGeometry"], path: "Sources/Apps/dtpdm/dtpdm"),
        .testTarget(name: "DtPdmCoreTests", dependencies: ["DtPdmCore"], path: "Tests/DtPdmCoreTests"),
        // programs/dtprintinfo
        .target(name: "DtPrintCore", dependencies: ["EDSText", "EDSVersion", "DtSvcCore"], path: "Sources/Apps/dtprintinfo/DtPrintCore"),
        .executableTarget(name: "dtprintinfo", dependencies: ["DtPrintCore", "CCairo", "MotifTheme", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "DtwmCore", "DtSvcCore", "EDSGeometry"], path: "Sources/Apps/dtprintinfo/dtprintinfo"),
        .testTarget(name: "DtPrintCoreTests", dependencies: ["DtPrintCore"], path: "Tests/DtPrintCoreTests"),
        // programs/dtscreen
        .target(name: "DtScreenCore", path: "Sources/Apps/dtscreen/DtScreenCore"),
        .executableTarget(name: "dtscreen", dependencies: ["DtScreenCore", "CX11", "DtwmCore"], path: "Sources/Apps/dtscreen/dtscreen"),
        .testTarget(name: "DtScreenCoreTests", dependencies: ["DtScreenCore"], path: "Tests/DtScreenCoreTests"),
        // programs/dtsession
        .executableTarget(name: "DtSession", dependencies: ["EDSText", "DesktopModel", "EDSSystemPaths", "EDSBus", "EDSFreedesktop", "EDSWork", "DtSvcCore", "EDSVersion", "CICE", "CReaper", "CSM", "CX11", "MotifX11", "EDSICE"], path: "Sources/Apps/dtsession/DtSession"),
        .testTarget(name: "DtSessionTests", dependencies: ["DtSession", "DtSvcCore", "CICE", "CSM"], path: "Tests/DtSessionTests"),
        // programs/dtstyle
        .target(name: "DtStyleCore", dependencies: ["DtSvcCore"], path: "Sources/Apps/dtstyle/DtStyleCore"),
        .executableTarget(name: "dtstyle", dependencies: ["EDSText", "EDSWork", "DtStyleCore", "DtSvcCore", "DtSvc", "DtPanelCore", "CX11", "CCairo", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "MotifDtSvc", "DtwmCore", "DesktopModel", "EDSGeometry"], path: "Sources/Apps/dtstyle/dtstyle"),
        .testTarget(name: "DtStyleCoreTests", dependencies: ["DtStyleCore", "DtSvcCore"], path: "Tests/DtStyleCoreTests"),
        // libs/dtsvc
        .target(name: "DtSvcCore", path: "Sources/Core/EDSCore/DtSvcCore"),
        .target(name: "DtSvc", dependencies: ["DtSvcCore", "EDSBus"], path: "Sources/Kits/DtSvc"),
        .testTarget(name: "DtSvcCoreTests", dependencies: ["DtSvcCore"], path: "Tests/DtSvcCoreTests"),
        .testTarget(name: "DtSvcTests", dependencies: ["DtSvc", "EDSBus", "DtSvcCore"], path: "Tests/DtSvcTests"),
        // programs/dtterm
        .systemLibrary(name: "DtTermSystem", path: "Sources/CShim/DtTermSystem", pkgConfig: "x11", providers: [.apt(["libx11-dev", "libc6-dev"]), .yum(["libX11-devel", "glibc-devel"])]),
        .systemLibrary(name: "DtTermPango", path: "Sources/CShim/DtTermPango", pkgConfig: "pangocairo", providers: [.apt(["libpango1.0-dev", "libcairo2-dev"]), .yum(["pango-devel", "cairo-devel"])]),
        .systemLibrary(name: "DtTermWideChar", path: "Sources/CShim/DtTermWideChar", providers: [.apt(["libc6-dev"]), .yum(["glibc-devel"])]),
        .target(name: "DtTermCore", dependencies: ["DtTermWideChar"], path: "Sources/Apps/dtterm/DtTermCore"),
        .testTarget(name: "DtTermCoreTests", dependencies: ["DtTermCore"], path: "Tests/DtTermCoreTests"),
        .executableTarget(name: "DtTerm", dependencies: ["CMemory", "DtTermCore", "DtTermSystem", "DtTermPango", "MotifTheme", "MotifX11", "EDSWork"], path: "Sources/Apps/dtterm/DtTerm"),
        // programs/dttools
        .target(name: "DtSearchPaths", dependencies: ["DtSvcCore"], path: "Sources/Apps/dttools/DtSearchPaths"),
        .target(name: "DtChildMonitor", dependencies: ["DtSvcCore", "EDSWork"], path: "Sources/Apps/dttools/DtChildMonitor"),
        .target(name: "DtAppGathering", path: "Sources/Apps/dttools/DtAppGathering"),
        .target(name: "DtMessageText", path: "Sources/Apps/dttools/DtMessageText"),
        .systemLibrary(name: "CNLTypes", path: "Sources/CShim/CNLTypes", providers: [.apt(["libc6-dev"]), .yum(["glibc-devel"])]),
        .executableTarget(name: "dtaction", dependencies: ["DtSvc", "DtSvcCore", "MotifDtSvc", "MotifX11", "MotifGraphics", "CX11"], path: "Sources/Apps/dttools/dtaction"),
        .executableTarget(name: "dtexec", dependencies: ["DtChildMonitor", "EDSWork"], path: "Sources/Apps/dttools/dtexec"),
        .executableTarget(name: "dtdbcache", dependencies: ["DtSvcCore", "EDSBus", "EDSWork"], path: "Sources/Apps/dttools/dtdbcache"),
        .executableTarget(name: "dtdspmsg", dependencies: ["DtMessageText", "CNLTypes"], path: "Sources/Apps/dttools/dtdspmsg"),
        .executableTarget(name: "dtshutdown", dependencies: ["EDSBus", "EDSSystemPaths", "EDSVersion", "DtPanelCore", "DtSvcCore", "MotifControls", "MotifDesktop", "MotifDtSvc"], path: "Sources/Apps/dtshutdown/dtshutdown"),
        .executableTarget(name: "dtlock", dependencies: ["CCairo", "EDSSystemPaths", "EDSVersion", "EDSWork", "CX11", "MotifGraphics", "MotifScreen", "MotifX11", "PAMCore"], path: "Sources/Apps/dtlock/dtlock", linkerSettings: [.unsafeFlags(["-Xlinker", "--export-dynamic"])]),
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
        .target(name: "EDSGeometry", path: "Sources/Core/EDSGeometry", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "EDSResources", path: "Sources/Core/EDSResources"),
        .target(name: "EDSImages", dependencies: ["EDSSystemPaths"], path: "Sources/Core/EDSImages"),
        .target(name: "MotifTheme", path: "Sources/Core/EDSTheme/MotifTheme", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "DtwmCore", dependencies: ["EDSSystemPaths", "EDSResources"], path: "Sources/Core/DtwmCore"),
        .target(name: "MotifX11", dependencies: ["CX11", "EDSWork"], path: "Sources/Platform/EDSMotifBridge/MotifX11", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "MotifGraphics", dependencies: ["CMemory", "EDSWork", "MotifTheme", "MotifX11", "CX11", "CXext", "CCairo", "EDSGeometry", "EDSImages"], path: "Sources/Platform/EDSMotifBridge/MotifGraphics", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "MotifControls", dependencies: ["MotifX11", "MotifGraphics", "MotifTheme", "CX11", "CCairo", "EDSGeometry"], path: "Sources/Platform/EDSMotifBridge/MotifControls", swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(name: "MotifDesktop", dependencies: ["EDSSystemPaths", "EDSWork", "MotifControls", "CCairo", "DtPanelCore", "MotifGraphics", "MotifTheme", "MotifX11", "EDSImages"], path: "Sources/Kits/MotifDesktop"),
        .target(name: "MotifScreen", dependencies: ["CCairo", "EDSGeometry", "CLogin", "CX11", "DesktopModel", "DtPanelCore", "MotifDesktop", "MotifGraphics", "MotifTheme", "MotifX11"], path: "Sources/Kits/MotifScreen", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .target(name: "MotifDtSvc", dependencies: ["MotifControls", "DtwmCore", "MotifGraphics", "MotifX11", "CX11", "CCairo", "DtSvc", "DtSvcCore", "EDSGeometry"], path: "Sources/Kits/MotifDtSvc"),
        .executableTarget(name: "Dtwm", dependencies: ["EDSSystemPaths", "EDSText", "EDSWork", "DtwmCore", "DtSvcCore", "MotifTheme", "MotifX11", "MotifGraphics", "MotifControls", "MotifDesktop", "CX11", "CXext", "CSM", "CICE", "CCairo", "CXpm", "DtPanelCore", "EDSVersion", "EDSBus", "EDSGeometry", "EDSImages", "EDSICE"], path: "Sources/Apps/dtwm/Dtwm"),
        .testTarget(name: "MotifControlsTests", dependencies: ["MotifControls", "MotifDesktop", "MotifGraphics", "MotifX11", "MotifTheme", "CCairo", "EDSGeometry", "EDSImages", "DtPanelCore", "EDSWork"], path: "Tests/MotifControlsTests"),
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
        .target(name: "PAMCore", dependencies: ["CLogin", "CPAM"], path: "Sources/Platform/EDSAuth/PAMCore", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .testTarget(name: "PAMCoreTests", dependencies: ["PAMCore", "CPAM"], path: "Tests/PAMCoreTests", exclude: ["Fixtures"]),
        // EDSMessaging: the D-Bus session bus
        .systemLibrary(name: "CDBus", path: "Sources/CShim/CDBus", pkgConfig: "dbus-1", providers: [.apt(["libdbus-1-dev"]), .yum(["dbus-devel"])]),
        .target(name: "EDSICE", dependencies: ["CICE"], path: "Sources/Platform/EDSICE"),
        .target(name: "EDSBus", dependencies: ["CDBus", "EDSWork"], path: "Sources/Platform/EDSMessaging/EDSBus"),
        .testTarget(name: "EDSBusTests", dependencies: ["EDSBus"], path: "Tests/EDSBusTests"),
    ],
    // The toolkit modules opt into Swift 6 (strict concurrency) one by one;
    // everything else is still Swift 5.
    swiftLanguageModes: [.v5]
)
