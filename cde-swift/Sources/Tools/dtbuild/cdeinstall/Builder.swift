import CDEVersion
import DtBuildCore
import Foundation

final class Builder {
    let o: Options
    let source: String
    let build: String
    let stage: Stage
    let gen: String
    let platform = Platform.host
    let defines: TemplateDefines
    var l: InstallLayout { o.layout }

    var warnings = 0

    init(_ o: Options) {
        self.o = o
        source = findSource(o.source)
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

}
