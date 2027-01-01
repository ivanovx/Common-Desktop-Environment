import DtFileCore
import Foundation

let usage = """
dtfile - the file manager of EDS, in Swift

Usage: dtfile [-dir FOLDERS] [-view no_icon|large_icon|small_icon|attributes]
                 [-order alphabetical|file_type|date|size] [-direction ascending|descending]
                 [-grid on|off] [-restricted] [-title NAME] [-hidden]
       dtfile -list FOLDER [same options]    (text output, without X)
       dtfile -trash [FILE...]               (move the files to the trash; without files open it)
       dtfile -empty-trash                   (ask, and empty the trash)
       dtfile -desktop                       (the desktop: wallpaper, icons and menu; started by the session)
FOLDERS: path,path,... or host:path (only the local host is supported)\n
"""

var args = Array(CommandLine.arguments.dropFirst())
var listPath: String?
var exitAfter: Double?
if let i = args.firstIndex(of: "-list"), i + 1 < args.count { listPath = args[i + 1]; args.removeSubrange(i...(i + 1)) }
if let i = args.firstIndex(of: "-exit-after"), i + 1 < args.count { exitAfter = Double(args[i + 1]); args.removeSubrange(i...(i + 1)) }
if args.contains("-h") || args.contains("--help") { print(usage); exit(0) }

let options: DtFileOptions
do { options = try DtFileOptions.parse(args) } catch {
    FileHandle.standardError.write(Data("dtfile: \(error)\n\(usage)".utf8))
    exit(2)
}

// Текстов режим – полезен за скриптове и проверка без X.
if let path = listPath {
    var f = FileFilter(); f.showHidden = options.showHidden
    do {
        let entries = try DirectoryListing.read(path, filter: f, sort: SortSpec(order: options.order, direction: options.direction))
        for e in entries { print(options.view == .attributes ? AttributeFormatter.line(e) : "\(e.type.rawValue)\t\(e.name)") }
    } catch { FileHandle.standardError.write(Data("dtfile: \(error)\n".utf8)); exit(1) }
    exit(0)
}

if options.desktop {
    guard let context = AppContext() else {
        FileHandle.standardError.write(Data("dtfile: cannot open the X display\n".utf8))
        exit(1)
    }
    // A second desktop on the same screen has nothing to do.
    guard let desktop = DesktopView(context: context) else { exit(0) }
    if let exitAfter { context.after(exitAfter) { context.stopped = true } }
    withExtendedLifetime(desktop) { context.run() }
    exit(0)
}

if options.emptiesTrash { exit(TrashCommand.empty()) }
if let files = options.trash {
    if !files.isEmpty { exit(TrashCommand.move(files)) }
    try? TrashCan().ensureDirectory()
}

if options.session != nil { FileHandle.standardError.write(Data("dtfile: -session is not supported, ignored\n".utf8)) }

let cwd = FileManager.default.currentDirectoryPath
var dirs = options.directories.isEmpty ? [options.trash == nil ? cwd : TrashCan().directory] : []
for l in options.directories {
    if let h = l.host, h != "localhost", h != ProcessInfo.processInfo.hostName {
        FileHandle.standardError.write(Data("dtfile: remote host \(h) is not supported, ignored\n".utf8))
        continue
    }
    dirs.append(l.path)
}
guard let first = dirs.first else { exit(1) }

// Допълнителните папки се отварят в отделни процеси (един прозор на процес).
for extra in dirs.dropFirst() {
    var a = args
    if let i = a.firstIndex(where: { $0 == "-dir" || $0 == "-directory" }), i + 1 < a.count { a.removeSubrange(i...(i + 1)) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    p.arguments = ["-dir", extra] + a
    try? p.run()
}

guard let view = FileView(options: options, startPath: first) else { exit(1) }
view.run(exitAfter: exitAfter)
