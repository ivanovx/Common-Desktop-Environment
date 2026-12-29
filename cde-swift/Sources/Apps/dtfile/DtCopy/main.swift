import DtFileCore
import Foundation

// dtfile_copy – Swift реализация на dtcopy (синхронизация/копиране/преместване на директории).
// Опциите са тези от main_dtcopy.c; GUI-специфичните (-popDown, -confirmErrors, -checkPerms, ...)
// се приемат и игнорират, защото dtfile ги подава.

func usage() -> Never {
    FileHandle.standardError.write(Data("""
    Usage: dtfile_copy [options] source target
      -from SRC -to DST      (instead of the two arguments)
      -n                     only shows what would be done
      -kn                    keeps target files that are newer
      -ko PATTERN            never replaces files with such a name
      -nd                    does not delete the extra files of the target ("merge")
      -na                    does not add the missing ones; -nr  does not replace existing ones
      -fc                    copies symbolic links as files
      -ct                    copies the folder itself into the target (target/name)
      -move | -mv            moves (deletes the source when it is done)
      -cr                    asks before it overwrites (o=overwrite r=rename s=skip)
      -rename | -skip        what to do without asking (default: overwrite)
      -v | -q                more / less output\n
    """.utf8))
    exit(1)
}

var o = SyncOptions()
var from: String?, to: String?
var verbose = false, quiet = false, confirm = false
var positional: [String] = []
var args = Array(CommandLine.arguments.dropFirst())
func next() -> String { guard !args.isEmpty else { usage() }; return args.removeFirst() }

while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "-from": from = next()
    case "-to": to = next()
    case "-n": o.dryRun = true
    case "-kn", "-keepNew": o.keepNew = true
    case "-ko", "-keepOld": o.keepOld.append(next())
    case "-nd", "-dontDelete": o.dontDelete = true
    case "-na", "-dontAdd": o.dontAdd = true
    case "-nr", "-dontReplace": o.dontReplace = true
    case "-fc", "-forceCopies": o.forceCopies = true
    case "-ct", "-copyTop": o.copyTop = true
    case "-move", "-mv": o.move = true
    case "-cr", "-confirmReplace": confirm = true
    case "-rename": o.defaultOverwrite = .rename
    case "-skip": o.defaultOverwrite = .skip
    case "-v", "-verbose": verbose = true
    case "-q", "-quiet": quiet = true
    case "-delay": _ = next()
    case "-confirmErrors", "-popDown", "-checkPerms", "-checkPermissions", "-slow", "-toggle", "-notoggle",
         "-kl", "-kc", "-ll", "-lc", "-ld", "-lf", "-cd", "-cf": break
    default:
        if a.hasPrefix("-") && a.count > 1 { usage() }
        positional.append(a)
    }
}
if from == nil, positional.count > 0 { from = positional.removeFirst() }
if to == nil, positional.count > 0 { to = positional.removeFirst() }
guard let source = from, let target = to, positional.isEmpty else { usage() }

let engine = SyncEngine(options: o)
if verbose { engine.log = { print($0) } }
if confirm {
    var sticky: OverwritePolicy?
    engine.confirmReplace = { _, t, isDir in
        if let s = sticky { return s }
        while true {
            print("\(t) already exists\(isDir ? " (folder)" : ""). [o]verwrite [r]ename [s]kip (capital letter = for all): ",
                  terminator: "")
            guard let line = readLine(), let c = line.first else { return .skip }
            let policy: OverwritePolicy?
            switch c.lowercased() { case "o": policy = .overwrite; case "r": policy = .rename; case "s": policy = .skip; default: policy = nil }
            if let p = policy { if c.isUppercase { sticky = p }; return p }
        }
    }
}

let report = engine.run(from: source, to: target)
if !quiet {
    print("\(report.files) files, \(report.directories) folders, \(report.deleted) deleted, \(report.skipped) skipped")
}
for e in report.errors { FileHandle.standardError.write(Data("dtfile_copy: \(e)\n".utf8)) }
exit(report.ok ? 0 : 1)
