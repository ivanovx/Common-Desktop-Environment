import DtFileCore
import Foundation

// dtfile_copy – Swift реализация на dtcopy (синхронизация/копиране/преместване на директории).
// Опциите са тези от main_dtcopy.c; GUI-специфичните (-popDown, -confirmErrors, -checkPerms, ...)
// се приемат и игнорират, защото dtfile ги подава.

func usage() -> Never {
    FileHandle.standardError.write(Data("""
    Употреба: dtfile_copy [опции] източник цел
      -from SRC -to DST      (алтернатива на позиционните аргументи)
      -n                     само показва какво би се случило
      -kn                    не заменя по-нови целеви файлове
      -ko ШАБЛОН             никога не заменя файлове с такова име
      -nd                    не трие излишните файлове в целта (режим „merge“)
      -na                    не добавя липсващи; -nr  не заменя съществуващи
      -fc                    символичните връзки се копират като файлове
      -ct                    копира самата папка в целта (цел/име)
      -move | -mv            премества (изтрива източника след успех)
      -cr                    пита при презаписване (o=презапиши r=преименувай s=пропусни)
      -rename | -skip        политика при презаписване без въпрос (по подразб. презаписва)
      -v | -q                подробен / тих изход\n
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
            print("\(t) вече съществува\(isDir ? " (папка)" : ""). [o]презапиши [r]преименувай [s]пропусни (главна буква = за всички): ",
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
    print("\(report.files) файла, \(report.directories) папки, \(report.deleted) изтрити, \(report.skipped) пропуснати")
}
for e in report.errors { FileHandle.standardError.write(Data("dtfile_copy: \(e)\n".utf8)) }
exit(report.ok ? 0 : 1)
