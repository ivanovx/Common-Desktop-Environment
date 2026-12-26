import CDEVersion
import DtBuildCore
import Foundation

// cdeinstall: builds, tests and installs the whole desktop. It takes the
// place of configure and make: it builds the Swift packages, makes the data
// files from their templates into a staging tree (build/root), and copies
// that tree to the system.
//
//   cdeinstall build    [options]   Swift programs and data into build/root
//   cdeinstall install  [options]   build, then copy into DESTDIR/
//   cdeinstall uninstall [options]  remove what install put in DESTDIR/
//   cdeinstall check    [options]   the tests of every package
//   cdeinstall clean    [options]   remove the build directory

let usage = """
usage: cdeinstall build|install|uninstall|check|clean [options]
  --prefix=DIR            programs and libraries (default /usr/dt)
  --data-dir=DIR          types, app-defaults, icons, ... (default PREFIX)
  --config-dir=DIR        system configuration (default /etc/dt)
  --state-dir=DIR         logs and state (default /var/dt)
  --pam-dir=DIR           PAM services (default /etc/pam.d or PREFIX/etc/pam.d)
  --without-pam           do not install PAM services
  --languages=LIST        de_DE.UTF-8,fr_FR.UTF-8,... or all (C is always built)
  --misc-fixed            use the misc-fixed font aliases
  --utmp-file=FILE        utmp file for sessreg
  --wtmp-file=FILE        wtmp file for sessreg
  --wallpapers=all        install every wallpaper, not a selection
  --destdir=DIR           install under DIR (packaging)
  --build-dir=DIR         where to build (default SOURCE/cde-swift/build)
  --source=DIR            the repository (default: found from here)
  --static-swift          Linux: the Swift runtime inside every program, not
                          shared from PREFIX/lib (more disk and memory)
  --debug                 build the Swift programs without optimization
  --version               the version of the desktop

Environment: DESTDIR (as --destdir), CDE_SWIFT_FLAGS (more swift build flags)

"""

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("cdeinstall: \(text)\n".utf8))
    exit(1)
}

func say(_ text: String) {
    print(text)
    fflush(stdout)
}

// MARK: Options

struct Options {
    var command = ""
    var layout = InstallLayout()
    var pam: Bool?
    var languages: [String] = []
    var allLanguages = false
    var miscFixed = false
    var utmpFile: String?
    var wtmpFile: String?
    var allWallpapers = false
    var destdir = ""
    var buildDir: String?
    var source: String?
    var staticSwift = false
    var configuration = "release"
}

var options = Options()
for arg in CommandLine.arguments.dropFirst() {
    let parts = arg.split(separator: "=", maxSplits: 1).map(String.init)
    let key = parts[0], value = parts.count > 1 ? parts[1] : ""
    func path() -> String {
        guard !value.isEmpty else { fail("\(key) needs a value") }
        return value.count > 1 && value.hasSuffix("/") ? String(value.dropLast()) : value
    }
    switch key {
    case "build", "install", "uninstall", "check", "clean": options.command = key
    case "--prefix": options.layout.prefix = path()
    case "--data-dir": options.layout.dataTop = path()
    case "--config-dir": options.layout.configTop = path()
    case "--state-dir": options.layout.logTop = path()
    case "--pam-dir": options.layout.pamDir = path()
    case "--without-pam": options.pam = false
    case "--with-pam": options.pam = true
    case "--languages":
        if value == "all" { options.allLanguages = true } else {
            options.languages = value.split(separator: ",").map(String.init)
        }
    case "--misc-fixed": options.miscFixed = true
    case "--utmp-file": options.utmpFile = path()
    case "--wtmp-file": options.wtmpFile = path()
    case "--wallpapers": options.allWallpapers = value == "all"
    case "--destdir": options.destdir = value.hasSuffix("/") ? String(value.dropLast()) : value
    case "--build-dir": options.buildDir = path()
    case "--source": options.source = path()
    case "--static-swift": options.staticSwift = true
    case "--debug": options.configuration = "debug"
    case "-h", "--help": print(usage, terminator: ""); exit(0)
    case "--version": print("cdeinstall (\(CDEVersion.title))\n\(CDEVersion.author)"); exit(0)
    default: fail("unknown argument \(arg)\n\(usage)")
    }
}
if options.command.isEmpty { fail("what to do?\n\(usage)") }
if ProcessInfo.processInfo.environment["DESTDIR"].map({ !$0.isEmpty }) == true && options.destdir.isEmpty {
    options.destdir = ProcessInfo.processInfo.environment["DESTDIR"]!
}

/// The repository: the directory with cde-swift/Package.swift in it.
func findSource() -> String {
    if let source = options.source { return absolute(source) }
    var candidates = [FileManager.default.currentDirectoryPath]
    candidates.append((CommandLine.arguments[0] as NSString).deletingLastPathComponent)
    for start in candidates {
        var dir = absolute(start)
        while dir != "/" && !dir.isEmpty {
            if FileManager.default.fileExists(atPath: dir + "/cde-swift/Package.swift")
                && FileManager.default.fileExists(atPath: dir + "/cde/programs") {
                return dir
            }
            dir = (dir as NSString).deletingLastPathComponent
        }
    }
    fail("cannot find the repository; give --source=DIR")
}

func absolute(_ path: String) -> String {
    let full = path.hasPrefix("/") ? path : FileManager.default.currentDirectoryPath + "/" + path
    return (full as NSString).standardizingPath
}

// MARK: Files

let fm = FileManager.default

struct Step: Error, CustomStringConvertible { let description: String }

@discardableResult
func run(_ argv: [String], cwd: String? = nil, env: [String: String] = [:],
         stdin: String? = nil, stdout: String? = nil, quiet: Bool = false) throws -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = argv
    if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
    var environment = ProcessInfo.processInfo.environment
    for (k, v) in env { environment[k] = v }
    p.environment = environment
    if let stdin { p.standardInput = FileHandle(forReadingAtPath: stdin) }
    if let stdout {
        fm.createFile(atPath: stdout, contents: nil)
        p.standardOutput = FileHandle(forWritingAtPath: stdout)
    } else if quiet {
        p.standardOutput = FileHandle.nullDevice
    }
    try p.run()
    p.waitUntilExit()
    return p.terminationStatus
}

func mustRun(_ argv: [String], cwd: String? = nil, env: [String: String] = [:]) throws {
    let status = try run(argv, cwd: cwd, env: env)
    if status != 0 { throw Step(description: "\(argv.joined(separator: " ")) failed (\(status))") }
}

func makeDirectory(_ path: String) throws {
    try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
}

func setMode(_ path: String, _ mode: Int) throws {
    try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
}

func read(_ path: String) throws -> Data {
    guard let data = fm.contents(atPath: path) else { throw Step(description: "cannot read \(path)") }
    return data
}

func text(_ path: String) throws -> String {
    let data = try read(path)
    return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
}

func files(in dir: String) -> [String] {
    ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted()
}

// MARK: The staging tree

/// build/root holds the installation as it will be on the system.
final class Stage {
    let root: String
    private(set) var count = 0
    init(root: String) { self.root = root }

    func path(_ installed: String) -> String { root + installed }

    func write(_ data: Data, to installed: String, mode: Int = 0o644) throws {
        let target = path(installed)
        try makeDirectory((target as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: target)
        guard fm.createFile(atPath: target, contents: data) else {
            throw Step(description: "cannot write \(target)")
        }
        try setMode(target, mode)
        count += 1
    }

    func write(_ text: String, to installed: String, mode: Int = 0o644) throws {
        try write(Data(text.utf8), to: installed, mode: mode)
    }

    func copy(_ source: String, to installed: String, mode: Int = 0o644) throws {
        try write(read(source), to: installed, mode: mode)
    }

    func link(_ installed: String, to target: String) throws {
        let at = path(installed)
        try makeDirectory((at as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: at)
        try fm.createSymbolicLink(atPath: at, withDestinationPath: target)
        count += 1
    }
}

// MARK: What is built

/// The one Swift package of the desktop (cde-swift/), and where it builds.
let swiftPackage = "cde-swift"
let swiftScratch = "cde"

/// Packages with one program of the same name.
let desktopPrograms = ["dtstyle", "dtscreen", "dthello", "dtcalc", "dtcreate", "dtprintinfo", "dtpdm", "dtcm", "dtcontrol"]

/// (program, names it is installed as)
let binaries: [(String, [String])] = [
    ("dtfile", ["dtfile"]), ("dtfile_copy", ["dtfile_copy"]),
    ("dtpad", ["dtpad"]), ("dtpanel", ["dtpanel"]),
    ("dticon-swift", ["dticon-swift", "dticon"]),
    ("dtwm-swift", ["dtwm-swift", "dtwm"]), ("mwm-swift", ["mwm-swift", "mwm"]),
    ("dtsession-swift", ["dtsession-swift", "dtsession"]),
    ("dtlogin-swift", ["dtlogin-swift", "dtlogin"]),
    ("dtgreet-swift", ["dtgreet-swift", "dtgreet"]),
    ("dtchooser-swift", ["dtchooser-swift", "dtchooser"]),
    ("dtterm", ["dtterm"]),
    ("dtcm_insert", ["dtcm_insert"]), ("dtcm_delete", ["dtcm_delete"]),
    ("dtcm_lookup", ["dtcm_lookup"]),
]
  + ["dtaction", "dtexec", "dtdbcache", "dtdspmsg", "dtsearchpath", "dtappgather", "dttypes"]
    .map { ($0, [$0]) }
  + desktopPrograms.map { ($0, [$0]) }

/// Programs installed setuid root. The dynamic linker ignores $ORIGIN in
/// them, so they carry the Swift runtime inside.
let setuidPrograms = ["dtappgather"]

/// Wallpapers installed unless --wallpapers=all: the whole set is ~700 MB.
let wallpaperSelection = [
    "default.jpg", "explorer_green_day.jpg", "explorer_orange_sunset.jpg", "northern-night.jpg",
    "mountain-with-snow.jpg", "lake-mcdonald.jpg", "nature.jpg", "fantasy-mountain2.jpg",
    "lofoten1.jpg", "sand-dunes.jpg", "deer_and_sunset.jpg", "stars-as-minimal.jpg",
    "blackhole.jpg", "space-city.jpg", "orange-desert.jpg", "frequency.jpg", "dunes-sun.jpg",
    "sunset_layers.png", "minimal-boxes.jpg", "tree.jpg",
]

// MARK: Data

/// session-files: (template in utils/, name, installed where, mode)
/// Files with no place are made only for programs/localized.
let sessionTemplates: [(String, String)] = [
    ("dtlogin/0060.dtsysenv.src", "0060.dtsysenv"), ("dtlogin/Dtlogin.src", "Dtlogin"),
    ("dtlogin/Xaccess.src", "Xaccess"), ("dtlogin/Xconfig.src", "Xconfig"),
    ("dtlogin/Xfailsafe.src", "Xfailsafe"), ("dtlogin/Xreset.src", "Xreset"),
    ("dtlogin/Xresources.src", "Xresources"), ("dtlogin/Xservers.src", "Xservers"),
    ("dtlogin/Xsession.src", "Xsession"), ("dtlogin/Xsetup.src", "Xsetup"),
    ("dtlogin/Xstartup.src", "Xstartup"), ("dtlogin/current.session.src", "current.session"),
    ("dtlogin/display.current.session.src", "display.current.session"),
    ("dtlogin/display.home.session.src", "display.home.session"),
    ("dtlogin/home.session.src", "home.session"), ("dtlogin/dtlslocale.src", "dtlslocale"),
    ("dtlogin/dtprofile.src", "dtprofile"), ("dtsession/Dtsession.src", "Dtsession"),
    ("dtsession/dtloadresources.src", "dtloadresources"),
    ("dtsession/dtsession.msg.src", "dtsession.msg"), ("dtsession/sys.font.src", "sys.font"),
    ("dtsession/sys.resources.src", "sys.resources"), ("dtsession/sys.session.src", "sys.session"),
    ("dtfile/dtfile.config.src", "dtfile.config"), ("dtterm/Dtterm.ad.src", "Dtterm.ad"),
    ("dtwm/Dtwm.defs.src", "Dtwm.defs"), ("dtwm/sys.dtwmrc.src", "sys.dtwmrc"),
    ("dthello/Dthello.src", "Dthello"), ("dtscreen/Dtscreen.src", "Dtscreen"),
    ("dtstyle/Dtstyle.src", "Dtstyle"), ("dtstyle/Palettes.src", "Palettes"),
    ("dtsearchpath/0010.dtpaths.src", "0010.dtpaths"),
    ("dtsearchpath/0030.dttmpdir.src", "0030.dttmpdir"),
]

/// The types of every locale (programs/localized/templates/types.am).
let localizedTypes = """
    autoStart.dt user-prefs.dt uxstd.dt dt.dt develop.dt datatypes.dt dtappman.dt dtfile.dt
    dtinfo.dt dtpad.dt xclients.dt dthelp.dt print.dt dtmail.dt
    dtwm.fp dtscreen.dt dtcm.dt miscActions.dt miscImages.dt IconBrowse.dt
    DisplayImage.dt DisplayPDF.dt DisplayVideo.dt DisplayPS.dt videoTypes.dt Education.dt
    gcompris.dt geogebra.dt stellarium.dt tuxpaint.dt dreamchess.dt eboard.dt Games.dt
    ktuberling.dt lbreakout2.dt powermanga.dt pychess.dt supertux.dt xboard.dt fontforge.dt
    gimp.dt Graphics.dt inkscape.dt okular.dt xv.dt chromium.dt firefox.dt Internet.dt
    nxclient.dt skype.dt thunderbird.dt amarok.dt brasero.dt k3b.dt k9copy.dt Media_Tools.dt
    pavucontrol.dt rhythmbox.dt rosegarden.dt sound-juicer.dt vlc.dt xine.dt
    libreoffice-base.dt libreoffice-calc.dt libreoffice-draw.dt libreoffice-impress.dt
    libreoffice-main.dt libreoffice-math.dt libreoffice-writer.dt nedit.dt Office.dt
    xournal.dt caja.dt engrampa.dt file-roller.dt firestarter.dt pgadmin.dt synaptic.dt
    System.dt virtualbox.dt wicd.dt acroread.dt emacs.dt gv.dt kile.dt mgv.dt TeX.dt xdvi.dt
    xpdf.dt
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)

/// app-defaults: (name, made from, relative to the repository or "gen:")
let appDefaults: [(String, String)] = [
    ("Dtlogin", "gen:Dtlogin"), ("Dthello", "gen:Dthello"), ("Dtsession", "gen:Dtsession"),
    ("Dtscreen", "gen:Dtscreen"), ("Dtwm", "gen:Dtwm.defs"), ("Dtfile", "utils/dtfile/Dtfile"),
    ("Dtstyle", "gen:Dtstyle"), ("Dtpad", "utils/dtpad/Dtpad"), ("Dtcreate", "utils/dtcreate/Dtcreate"),
    ("Dtcalc", "utils/dtcalc/Dtcalc"), ("Dtcm", "utils/dtcm/Dtcm.ad"), ("Dtterm", "gen:Dtterm.ad"),
    ("Dt", "utils/dtsvc/Dt.ad"),
]

/// The message catalogs of the C locale.
let catalogs: [(String, String)] = [
    ("dt", "utils/dtsvc/dtsvc.msg"), ("dtact", "utils/dtaction/dtact.msg"),
    ("dtcalc", "utils/dtcalc/dtcalc.msg"), ("dtcm", "utils/dtcm/dtcm.msg"),
    ("dtcopy", "utils/dtfile/dtcopy.msg"), ("dtcreate", "utils/dtcreate/dtcreate.msg"),
    ("dtfile", "utils/dtfile/dtfile.msg"), ("dthello", "utils/dthello/dthello.msg"),
    ("dtlogin", "utils/dtlogin/dtlogin.msg"), ("dtlp", "cde/programs/dtprintegrate/dtlp.msg"),
    ("dtpad", "utils/dtpad/dtpad.msg"), ("dtpdm", "utils/dtpdm/dtpdm.msg"),
    ("dtscreen", "utils/dtscreen/dtscreen.msg"), ("dtsession", "gen:dtsession.msg"),
    ("dtstyle", "utils/dtstyle/dtstyle.msg"), ("dtterm", "utils/dtterm/dtterm.msg"),
    ("dttypes", "utils/dttypes/dttypes.msg"), ("dtwm", "utils/dtwm/dtwm.msg"),
    ("libdtcm", "utils/dtcm/libdtcm.msg"),
]

/// config files: (name, made from, message file)
let configFiles: [(String, String, String)] = [
    ("sys.resources", "sys.resources", "sys.resources"), ("sys.session", "sys.session", "sys.session"),
    ("sys.font", "sys.font", "sys.font"), ("sys.dtwmrc", "sys.dtwmrc", "sys.dtwmrc"),
    ("Xresources", "Xresources", "Xresources"), ("dtfile.config", "dtfile.config", "dtfile.config"),
]
/// The session files of each locale, installed as Xresources.d/NNNN.session.
let sessionResources: [(String, String)] = [
    ("0100.session", "current.session"), ("0120.session", "home.session"),
    ("0140.session", "display.current.session"), ("0160.session", "display.home.session"),
]

/// The application manager: group and the actions in it.
let appManager: [(String, [String])] = [
    ("Desktop_Apps", ["Dtmanpageview", "Dthelpview", "DtPrintManager", "Dtcreate", "Dtstyle", "Dtmail",
                      "Dttrash", "DtLoadInfoLib", "Dtterm", "Dtappbuild", "Dtpad", "Dticon", "Dtcm",
                      "Dtfile", "Dtcalc"]),
    ("Graphics", ["xv", "fontforge", "gimp", "inkscape", "okular"]),
    ("Internet", ["firefox", "nxclient", "thunderbird", "skype", "chromium"]),
    ("Games", ["pychess", "powermanga", "eboard", "supertux", "dreamchess", "lbreakout2", "gcompris",
               "xboard", "ktuberling"]),
    ("TeX", ["xdvi", "acroread", "xpdf", "TeX", "mgv", "emacs", "gv", "kile", "xournal"]),
    ("Office", ["nedit", "libreoffice-calc", "libreoffice-writer", "acroread", "xpdf", "libreoffice-draw",
                "libreoffice-base", "libreoffice-main", "libreoffice-math", "libreoffice-impress", "xournal"]),
    ("System", ["caja", "firestarter", "virtualbox", "engrampa", "wicd", "synaptic", "file-roller", "pgadmin"]),
    ("Desktop_Tools", ["Rm", "DttermRlogin", "Env", "Uncompress", "Xclipboard", "Xwd", "XtermRlogin", "Xload",
                       "DttermConsole", "Compress", "Tar", "DuSort", "TarList", "DttermErrorlog", "Xprop",
                       "XclockDig", "Spell", "Xterm", "Diff", "Xdpyinfo", "Xrefresh", "Grep", "ReloadApps",
                       "Xlsfonts", "RestorePanel", "Df", "Xwud", "SaveSession", "Make", "ExecuteCmd", "CodeGen",
                       "ReloadResources", "TarUnpack", "Dttypes", "Vi", "Wc", "Xfd", "File", "ReloadActions",
                       "Xwininfo", "Nm", "Bitmap", "DtwmrcEdit"]),
    ("Media_Tools", ["k3b", "rhythmbox", "xine", "vlc", "rosegarden", "pavucontrol", "sound-juicer", "amarok",
                     "brasero", "k9copy"]),
    ("Education", ["tuxpaint", "gcompris", "stellarium", "geogebra"]),
    ("Information", ["OpenDtIntro"]),
]

/// Desktop operations a program does when D-Bus starts it for a request:
/// (operation, program).
let busActivated = [("DtDtsCache", "dtdbcache")]

/// The .in templates that configure filled in; made into build/contrib for packagers.
let contribTemplates = [
    "contrib/desktopentry/cde.desktop", "contrib/rc/systemd/dtlogin.service",
    "contrib/rc/linux/dtlogin", "contrib/rc/freebsd/dtlogin", "contrib/rc/netbsd/dtlogin",
    "contrib/rc/openbsd/dtlogin", "contrib/desktop2dt/desktop2dt",
]

// MARK: Building

final class Builder {
    let o: Options
    let source: String
    let build: String
    let stage: Stage
    let gen: String
    let platform = Platform.host
    let defines: TemplateDefines
    var l: InstallLayout { o.layout }

    init(_ o: Options) {
        self.o = o
        source = findSource()
        build = absolute(o.buildDir ?? source + "/cde-swift/build")
        stage = Stage(root: build + "/root")
        gen = build + "/gen"
        defines = TemplateDefines(layout: o.layout, platform: platform, tools: HostTools.detect(),
                                  utmpFile: o.utmpFile, wtmpFile: o.wtmpFile)
    }

    func src(_ relative: String) -> String { source + "/" + relative }
    var swiftOut: String { build + "/swift/\(swiftScratch)/\(o.configuration)" }

    /// The Swift runtime is installed once, in PREFIX/lib, and all programs
    /// share it (Linux; on the BSDs it belongs to the system's Swift).
    var sharedRuntime: Bool { platform == .linux && !o.staticSwift }
    var staticScratch: String { build + "/swift/\(swiftScratch)-static" }

    /// Where the C libraries are: on the BSDs the packages in /usr/local;
    /// then CDE_SWIFT_FLAGS (for headers and libraries in other places).
    var libraryFlags: [String] {
        let extra = ProcessInfo.processInfo.environment["CDE_SWIFT_FLAGS"] ?? ""
        let packages = ["-Xcc", "-I/usr/local/include", "-Xlinker", "-L/usr/local/lib",
                        "-Xlinker", "-rpath", "-Xlinker", "/usr/local/lib"]
        return (platform.isBSD ? packages : []) + extra.split(separator: " ").map(String.init)
    }

    /// How the programs find the Swift runtime (Linux), and libraryFlags.
    func swiftFlags(shared: Bool) -> [String] {
        var flags: [String] = []
        if shared {
            // Not the path of the toolchain, which is only on this machine.
            flags += ["-Xswiftc", "-no-toolchain-stdlib-rpath",
                      "-Xlinker", "-rpath", "-Xlinker", "$ORIGIN/../lib"]
        } else if platform == .linux {
            flags += ["-Xswiftc", "-static-stdlib"]
        }
        return flags + libraryFlags
    }

    // MARK: Swift

    /// One `swift build` of cde-swift makes every program and library; with
    /// a shared runtime the setuid programs are built once more, static.
    func compile() throws {
        say("  SWIFT    \(swiftPackage)")
        func swiftBuild(_ more: [String], shared: Bool, scratch: String) throws {
            try mustRun(["swift", "build", "-c", o.configuration] + swiftFlags(shared: shared) + more
                        + ["--package-path", src(swiftPackage), "--scratch-path", scratch])
        }
        try swiftBuild([], shared: sharedRuntime, scratch: build + "/swift/\(swiftScratch)")
        if sharedRuntime {
            for program in setuidPrograms {
                say("  SWIFT    \(program) (static)")
                try swiftBuild(["--product", program], shared: false, scratch: staticScratch)
            }
        }
    }

    /// The libraries of the Swift runtime the staged programs need, into PREFIX/lib.
    func stageRuntime() throws {
        let info = build + "/target-info.json"
        guard try run(["swift", "-print-target-info"], stdout: info) == 0,
              let directory = SwiftRuntime.directory(targetInfo: try read(info)) else {
            throw Step(description: "swift -print-target-info does not name the runtime libraries")
        }
        let programs = files(in: stage.path(l.bin)).map { stage.path(l.bin) + "/" + $0 }
        let libraries = SwiftRuntime.libraries(for: programs + [stage.path(l.lib) + "/libpam-swift.so"], in: directory)
        guard libraries.contains("libswiftCore.so") else {
            throw Step(description: "no Swift runtime libraries in \(directory); try --static-swift")
        }
        for name in libraries { try stage.copy(directory + "/" + name, to: l.lib + "/" + name, mode: 0o755) }
    }

    func stagePrograms() throws {
        for (program, names) in binaries {
            let built = sharedRuntime && setuidPrograms.contains(program)
                ? "\(staticScratch)/\(o.configuration)/\(program)" : swiftOut + "/" + program
            guard fm.isExecutableFile(atPath: built) else {
                throw Step(description: "missing \(built); the Swift build did not make it")
            }
            for name in names { try stage.copy(built, to: l.bin + "/" + name, mode: 0o755) }
        }
        try stage.copy(swiftOut + "/libpam-swift.so", to: l.lib + "/libpam-swift.so", mode: 0o755)
        if sharedRuntime { try stageRuntime() }
        for h in ["pam_appl.h", "pam_modules.h"] {
            try stage.copy(src(swiftPackage + "/Sources/Platform/CDEAuth/Include/security/" + h), to: l.include + "/pam-swift/security/" + h)
        }
        // D-Bus activation: dbus-daemon reads $XDG_DATA_DIRS/dbus-1/services.
        for (operation, program) in busActivated {
            try stage.write("[D-BUS Service]\nName=org.cde.Handler.\(operation)\nExec=\(l.bin)/\(program)\n",
                            to: l.share + "/dbus-1/services/org.cde.Handler.\(operation).service")
        }
        try stage.copy(src(swiftPackage + "/Sources/Apps/dtsession/dtsession-swift.resources"),
                       to: l.config + "/dtsession-swift.resources")
    }

    // MARK: Templates

    func generate(_ template: String, _ d: [TemplateDefines.Define], comments: Bool = false) throws -> Data {
        Data(try Preprocessor.generate(template, defines: d, comments: comments))
    }

    var pamEnabled: Bool {
        o.pam ?? (fm.fileExists(atPath: l.pam) || fm.fileExists(atPath: "/etc/pam.d"))
    }

    func stageSessionFiles() throws {
        let dir = gen + "/session-files"
        try makeDirectory(dir)
        for (template, name) in sessionTemplates {
            try generate(src("utils/" + template), defines.session).write(to: URL(fileURLWithPath: dir + "/" + name))
        }
        func put(_ name: String, _ installed: String, _ mode: Int) throws {
            try stage.copy(dir + "/" + name, to: installed, mode: mode)
        }
        for name in ["Xaccess", "Xconfig", "Xservers"] { try put(name, l.config + "/" + name, 0o644) }
        try stage.copy(src("utils/dtterm/dtterm.ti"), to: l.config + "/dtterm.ti")
        try put("dtprofile", l.config + "/sys.dtprofile", 0o755)
        for name in ["Xfailsafe", "Xreset", "Xsetup", "Xstartup"] { try put(name, l.config + "/" + name, 0o755) }
        for name in ["0010.dtpaths", "0030.dttmpdir", "0060.dtsysenv"] {
            try put(name, l.config + "/Xsession.d/" + name, 0o755)
        }
        try put("Xsession", l.bin + "/Xsession", 0o755)
        try put("dtloadresources", l.bin + "/dtsession_res", 0o755)
        // Xresources names it as the command that lists the login languages.
        try put("dtlslocale", l.bin + "/dtlslocale", 0o755)
        for desktop in ["dtfile/dtfile.desktop", "dtpad/dtpad.desktop", "dtterm/dtterm.desktop"] {
            try stage.copy(src("utils/" + desktop),
                           to: l.share + "/applications/" + (desktop as NSString).lastPathComponent)
        }
        if pamEnabled {
            let stack = fm.fileExists(atPath: l.pam + "/common-auth") ? "PAM_STACK_DEBIAN"
                : fm.fileExists(atPath: l.pam + "/system-auth") ? "PAM_STACK_REDHAT" : nil
            try stage.write(generate(src("utils/pam/dtlogin.src"), defines.pam(stack: stack)), to: l.pam + "/dtlogin")
            try stage.write(generate(src("utils/pam/dtsession.src"), defines.pam(stack: nil)), to: l.pam + "/dtsession")
        }
    }

    func stageTypes() throws {
        let dir = gen + "/types"
        try makeDirectory(dir)
        let types = src("cde/programs/types")
        for name in files(in: types) where name.hasSuffix(".src") {
            let out = String(name.dropLast(4))
            try generate(types + "/" + name, defines.types, comments: true)
                .write(to: URL(fileURLWithPath: dir + "/" + out))
        }
        for name in files(in: types) where !name.hasSuffix(".src") && !name.hasPrefix("Makefile") {
            if !fm.fileExists(atPath: dir + "/" + name) {
                try fm.copyItem(atPath: types + "/" + name, toPath: dir + "/" + name)
            }
        }
    }

    func stageScripts() throws {
        try stage.write(generate(src("cde/programs/dtopen/dtopen.src"), defines.dtopen), to: l.bin + "/dtopen", mode: 0o755)
        for kind in ["video", "image", "ps", "pdf"] { try stage.link(l.bin + "/dtopen_" + kind, to: "dtopen") }
        for name in ["dtprintegrate", "dtlp", "dtlpsetup"] {
            try stage.write(generate(src("cde/programs/dtprintegrate/\(name).src"), defines.dtprintegrate),
                            to: l.bin + "/" + name, mode: 0o755)
        }
    }

    // MARK: Plain data

    /// The SVG icons of assets/icons (elementary, arranged as
    /// `<context>/<size>/<name>.svg`): for each name the largest size, and the
    /// `-symbolic` icons, as `appconfig/icons/C/<context>/<name>.svg`.
    /// IconLocator finds them by the freedesktop names of IconNames.
    func stageSVGIcons() throws {
        let assets = src("assets/icons")
        for context in files(in: assets) {
            let dir = assets + "/" + context
            let sizes = files(in: dir).compactMap(Int.init).sorted(by: >)
            guard !sizes.isEmpty else { continue }
            var chosen: [String: String] = [:]
            for size in sizes {
                // Links are followed; one that leads nowhere is skipped.
                for name in files(in: dir + "/\(size)")
                where name.hasSuffix(".svg") && chosen[name] == nil && fm.fileExists(atPath: dir + "/\(size)/\(name)") {
                    chosen[name] = dir + "/\(size)/\(name)"
                }
            }
            for name in files(in: dir + "/symbolic")
            where name.hasSuffix("-symbolic.svg") && chosen[name] == nil && fm.fileExists(atPath: dir + "/symbolic/" + name) {
                chosen[name] = dir + "/symbolic/" + name
            }
            for (name, source) in chosen.sorted(by: { $0.key < $1.key }) {
                try stage.copy(source, to: l.data + "/appconfig/icons/C/\(context)/\(name)")
            }
        }
    }

    func stageData() throws {
        let icons = src("cde/programs/icons")
        for name in files(in: icons) where !name.hasPrefix("Makefile") {
            try stage.copy(icons + "/" + name, to: l.data + "/appconfig/icons/C/" + name)
        }
        try stageSVGIcons()
        let palettes = src("cde/programs/palettes")
        for name in files(in: palettes) where name.hasSuffix(".dp") {
            try stage.copy(palettes + "/" + name, to: l.data + "/palettes/" + name)
        }
        let walls = src("assets/wallpapers")
        for name in o.allWallpapers ? files(in: walls) : wallpaperSelection where fm.fileExists(atPath: walls + "/" + name) {
            try stage.copy(walls + "/" + name, to: l.prefix + "/wallpapers/" + name)
        }
        let fonts = src("cde/programs/fontaliases")
        for name in ["fixed.alias", "mixed.alias"] {
            try stage.copy(fonts + "/" + name, to: l.fontAliasesData + "/" + name)
        }
        try stage.copy(fonts + "/" + (o.miscFixed ? "fixed.alias" : "mixed.alias"),
                       to: l.fontAliasesConf + "/fonts.alias")
        // The documents of the release, those that are there: cde/ first,
        // else the ones at the top of the repository.
        for name in ["CONTRIBUTORS", "COPYING", "HISTORY", "README.md", "LICENSE"] {
            guard let file = [src("cde/" + name), src(name)].first(where: { fm.fileExists(atPath: $0) }) else { continue }
            try stage.copy(file, to: l.prefix + "/" + name)
        }
        let copyright = src("cde/copyright.in")
        try stage.write(fm.fileExists(atPath: copyright) ? defines.substitute(text(copyright)) : """

                    \(CDEVersion.title)
                    \(CDEVersion.author)

            Based on CDE: (c) Copyright 1993-2012 The Open Group,
            (c) Copyright 2012-2022 CDE Project contributors.

            See LICENSE for the terms of use.

            """, to: l.prefix + "/copyright")
        for template in contribTemplates {
            let out = build + "/" + template
            try makeDirectory((out as NSString).deletingLastPathComponent)
            try defines.substitute(text(src("cde/" + template + ".in"))).write(toFile: out, atomically: true, encoding: .utf8)
            if !template.hasSuffix(".desktop") && !template.hasSuffix(".service") { try setMode(out, 0o755) }
        }
    }

    // MARK: Languages

    func merge(_ template: String, messages: String) throws -> String {
        let primary = MessageSource(try text(messages))
        return try MessageMerge.merge(try text(template), primary: primary, fallback: nil) { n in
            FileHandle.standardError.write(Data("cdeinstall: \(messages): missing message #\(n)\n".utf8))
        }
    }

    /// As in the Makefiles (`gencat $@ $^ || rm $@`): a catalog that does not
    /// compile, usually for a locale the system lacks, is left out.
    func gencat(_ catalog: String, _ messages: String, lang: String) throws {
        try makeDirectory((catalog as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: catalog)
        let status = try run(["gencat", catalog, messages], env: ["LANG": lang, "LC_ALL": lang])
        if status != 0 {
            try? fm.removeItem(atPath: catalog)
            warn("gencat \(messages) failed; \((catalog as NSString).lastPathComponent) left out")
        }
    }

    var warnings = 0
    func warn(_ text: String) {
        warnings += 1
        FileHandle.standardError.write(Data("cdeinstall: warning: \(text)\n".utf8))
    }

    /// A merged file; nil (and a warning) if the messages are broken, as the
    /// Makefiles' `merge ... || rm $@` left such files out.
    func merged(_ template: String, messages: String) -> String? {
        do { return try merge(template, messages: messages) } catch {
            warn("\(messages): \(error); \((template as NSString).lastPathComponent) left out")
            return nil
        }
    }

    var locales: [String] {
        let dir = src("cde/programs/localized")
        let all = files(in: dir).filter { $0.contains(".") && fm.fileExists(atPath: dir + "/" + $0 + "/app-defaults") }
        let wanted = o.allLanguages ? all : o.languages
        for name in wanted where !all.contains(name) {
            FileHandle.standardError.write(Data("cdeinstall: no translations for \(name)\n".utf8))
        }
        return ["C"] + wanted.filter { all.contains($0) && $0 != "C" }
    }

    func stageLocale(_ lang: String) throws {
        let here = src("cde/programs/localized/" + lang)
        let session = gen + "/session-files"
        let out = gen + "/" + lang
        try makeDirectory(out)
        func origin(_ name: String) -> String {
            name.hasPrefix("gen:") ? session + "/" + name.dropFirst(4) : src(name)
        }

        // Message catalogs
        if lang == "C" {
            for (name, file) in catalogs {
                try gencat(stage.path(l.data + "/lib/nls/msg/C/\(name).cat"), origin(file), lang: "C")
            }
        } else {
            for name in files(in: here + "/msg") where name.hasSuffix(".msg") {
                try gencat(stage.path(l.data + "/lib/nls/msg/\(lang)/" + name.dropLast(4) + ".cat"),
                           here + "/msg/" + name, lang: lang)
            }
        }

        // app-defaults
        for (name, from) in appDefaults where fm.fileExists(atPath: here + "/app-defaults/\(name).tmsg") {
            if let text = merged(origin(from), messages: here + "/app-defaults/\(name).tmsg") { try stage.write(text, to: l.data + "/app-defaults/\(lang)/\(name)") }
        }

        // config
        let config = here + "/config"
        for (name, from, messages) in configFiles where fm.fileExists(atPath: "\(config)/\(messages).tmsg") {
            if let text = merged(session + "/" + from, messages: "\(config)/\(messages).tmsg") { try stage.write(text, to: l.config + "/\(lang)/\(name)") }
        }
        if fm.fileExists(atPath: config + "/_common.session.tmsg") {
            for (name, from) in sessionResources {
                if let text = merged(session + "/" + from, messages: config + "/_common.session.tmsg") { try stage.write(text, to: l.config + "/\(lang)/Xresources.d/\(name)") }
            }
        }

        // palette names
        if fm.fileExists(atPath: here + "/palettes/Palettes.tmsg") {
            if let text = merged(session + "/Palettes", messages: here + "/palettes/Palettes.tmsg") { try stage.write(text, to: l.data + "/share/palettes/desc.\(lang)") }
        }

        // types and the application manager
        let types = here + "/types"
        if fm.fileExists(atPath: types + "/_common.dt.tmsg") {
            for name in localizedTypes {
                let from = gen + "/types/" + name
                guard fm.fileExists(atPath: from) else { throw Step(description: "missing type file \(name)") }
                if let text = merged(from, messages: types + "/_common.dt.tmsg") { try stage.write(text, to: l.data + "/appconfig/types/\(lang)/\(name)") }
            }
        }
        if fm.fileExists(atPath: types + "/action.tmsg") {
            if let action = merged(gen + "/types/action", messages: types + "/action.tmsg") {
            for (group, names) in appManager {
                for name in names {
                    try stage.write(action, to: l.data + "/appconfig/appmanager/\(lang)/\(group)/\(name)", mode: 0o755)
                }
            }
            }
        }

        if lang == "C" {
            try stage.link(l.data + "/app-defaults/en_US.UTF-8", to: "C")
            try stage.link(l.data + "/appconfig/appmanager/en_US.UTF-8", to: "C")
            try stage.link(l.config + "/en_US.UTF-8", to: "C")
            try stage.link(l.data + "/lib/nls/msg/en_US.UTF-8", to: "C")
            try stage.link(l.data + "/share/palettes/desc.en_US.UTF-8", to: "desc.C")
            try stage.link(l.data + "/appconfig/types/en_US.UTF-8", to: "C")
        }
    }

    // MARK: Commands

    func buildAll() throws {
        say("Building \(CDEVersion.title) in \(build) for \(platform.rawValue), prefix \(l.prefix)")
        try compile()
        try? fm.removeItem(atPath: stage.root)
        try? fm.removeItem(atPath: gen)
        say("  STAGE    programs")
        try stagePrograms()
        say("  STAGE    session files, types, scripts")
        try stageSessionFiles()
        try stageTypes()
        try stageScripts()
        say("  STAGE    icons, palettes, wallpapers, fonts")
        try stageData()
        for lang in locales {
            say("  STAGE    \(lang)")
            try stageLocale(lang)
        }
        try stampText.write(toFile: stamp, atomically: true, encoding: .utf8)
        say("Built \(stage.count) files into \(stage.root)" + (warnings > 0 ? ", \(warnings) warnings" : ""))
    }

    /// What the staging tree was built for: install builds again if it differs.
    var stamp: String { build + "/root.options" }
    var stampText: String {
        "\(l) pam=\(pamEnabled) languages=\(locales) fixed=\(o.miscFixed) utmp=\(o.utmpFile ?? "")"
            + " wtmp=\(o.wtmpFile ?? "") wallpapers=\(o.allWallpapers) runtime=\(sharedRuntime ? "shared" : "own") \(o.configuration)\n"
    }

    /// Every file and link of the staging tree, as installed paths; links
    /// to directories are not followed.
    func staged() -> [String] {
        var out: [String] = []
        func walk(_ rel: String) {
            for name in files(in: stage.root + rel) {
                let path = rel + "/" + name
                let type = (try? fm.attributesOfItem(atPath: stage.root + path))?[.type] as? FileAttributeType
                if type == .typeDirectory { walk(path) } else { out.append(path) }
            }
        }
        walk("")
        return out
    }

    func install() throws {
        // As make install: the tree made by a build with the same options is
        // installed as it is, so that root needs no Swift.
        if (try? String(contentsOfFile: stamp, encoding: .utf8)) != stampText || staged().isEmpty {
            try buildAll()
        }
        let dest = o.destdir
        say("Installing into \(dest.isEmpty ? "/" : dest)")
        for path in staged() {
            let from = stage.root + path, to = dest + path
            try makeDirectory((to as NSString).deletingLastPathComponent)
            if let target = try? fm.destinationOfSymbolicLink(atPath: from) {
                try? fm.removeItem(atPath: to)
                try fm.createSymbolicLink(atPath: to, withDestinationPath: target)
                continue
            }
            let mode = (try fm.attributesOfItem(atPath: from)[.posixPermissions] as? Int) ?? 0o644
            let tmp = to + ".cdeinstall"
            try? fm.removeItem(atPath: tmp)
            try fm.copyItem(atPath: from, toPath: tmp)
            try setMode(tmp, mode)
            if rename(tmp, to) != 0 { throw Step(description: "cannot install \(to)") }
        }
        // dtappgather makes directories under CDE_LOGFILES_TOP for every user.
        for program in setuidPrograms.map({ dest + l.bin + "/" + $0 })
        where getuid() == 0 && chown(program, 0, 0) == 0 { try setMode(program, 0o4755) }
        if dest.isEmpty, let tic = HostTools.find(["tic"]) {
            try? run([tic, l.config + "/dtterm.ti"])
        }
        say("Installed \(staged().count) files")
    }

    func uninstall() throws {
        let list = staged()
        if list.isEmpty { throw Step(description: "nothing staged in \(stage.root); run build with the same options first") }
        var removed = 0
        for path in list.reversed() where (try? fm.removeItem(atPath: o.destdir + path)) != nil { removed += 1 }
        say("Removed \(removed) files")
    }

    func check() throws {
        say("  TEST     \(swiftPackage)")
        let argv = ["swift", "test"] + libraryFlags + ["--package-path", src(swiftPackage), "--scratch-path", build + "/swift/\(swiftScratch)-tests"]
        // The login tests start and signal processes: a process namespace of their own if possible.
        let isolate = (try? run(["unshare", "-Urpf", "--mount-proc", "true"], quiet: true)) == 0
        try mustRun((isolate ? ["unshare", "-Urpf", "--mount-proc"] : []) + argv)
    }
}

let builder = Builder(options)
do {
    switch options.command {
    case "build": try builder.buildAll()
    case "install": try builder.install()
    case "uninstall": try builder.uninstall()
    case "check": try builder.check()
    case "clean":
        try? fm.removeItem(atPath: builder.build)
        say("Removed \(builder.build)")
    default: break
    }
} catch {
    fail("\(error)")
}
