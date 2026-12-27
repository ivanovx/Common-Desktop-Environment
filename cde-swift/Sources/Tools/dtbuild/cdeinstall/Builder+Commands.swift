import CDEVersion
import DtBuildCore
import Foundation

extension Builder {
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
