// tttar: archives the ToolTalk objects (specs) of files, alone (L) or
// together with the files through tar(1). Port of bin/tttar; the archive
// stream ("tttarfile") keeps the XDR layout of the C tool, version 1.
//
// Difference from C: tar(1) is run without a shell, so names with blanks
// or shell characters work.

import Foundation
import ToolTalkCore
import ToolTalkSwift
import ToolTalkTools
#if canImport(Glibc)
import Glibc
#endif

enum Mode { case none, create, list, extract }

/// `Object_kind`.
enum Kind: Int32 { case noKind = 0, version, spec, end, sunLink }
let archiveVersion: Int32 = 1
/// The C tool writes with the global default, `TT_XDR_VERSION` (3).
let streamXDRVersion: Int32 = 3

struct Options {
    var mode = Mode.none
    var verbosity = 0
    var followSymlinks = false
    var recurse = true
    var preserveModes = false
    var preserveProperties = true
    var shouldTar = true
    var tarfile = ""
    var paths: [String] = []
    var renamings: [(old: String, new: String)] = []
    var onlyOneLook: Bool { tarfile.isEmpty || tarfile == "-" }
}

let program = (CommandLine.arguments.first.map { ($0 as NSString).lastPathComponent }) ?? "tttar"

func usage(_ code: Int32) -> Never {
    err("""
    Usage: \(program) {ctx}[fhpPv[v]] [tarfile] pathname ...
           \(program) {ctx}fL[hpPRv[v]] tttarfile pathname ...
           \(program) -v
           \(program) -h
    \tc       create an archive
    \tt       list an archive's contents
    \tx       extract from an archive
    \tf       use next arg <tarfile> as archive
    \th       follow symbolic links
    \tL       do not invoke tar(1)
    \tp       preserve file modes
    \tP       (root) do not preserve objects' owner, mod time, etc.
    \tR       do not recurse into directories
    \tv       be verbose
    \tvv      be very verbose
    \t-v      print the version number and quit
    \t-h[elp] print this message
    """)
    exit(code)
}

func parse(_ argv: [String]) -> Options {
    var o = Options()
    var nextIsTarfile = false
    var i = 1
    while i < argv.count {
        let arg = argv[i]
        if i == 1 {
            var chars = Array(arg)[...]
            while let c = chars.popFirst() {
                switch c {
                case "c", "t", "x":
                    guard o.mode == .none else { usage(1) }
                    o.mode = c == "c" ? .create : c == "t" ? .list : .extract
                case "-":
                    switch chars.popFirst() {
                    case "v": ToolVersion.print(program); exit(0)
                    case "h": usage(0)
                    default: usage(1)
                    }
                case "f": nextIsTarfile = true
                case "R": o.recurse = false
                case "h": o.followSymlinks = true
                case "p": o.preserveModes = true
                case "P": o.preserveProperties = false
                case "S", "E": break // links are no longer archived
                case "L": o.shouldTar = false
                case "v": o.verbosity += 1
                default: usage(1)
                }
            }
        } else if nextIsTarfile {
            o.tarfile = arg
            nextIsTarfile = false
        } else if arg == "-rename" {
            guard i + 2 < argv.count else { usage(1) }
            o.renamings.append((argv[i + 1], argv[i + 2]))
            i += 2
        } else {
            o.paths.append(arg)
        }
        i += 1
    }
    if (o.tarfile.isEmpty && !o.shouldTar) || o.mode == .none || (o.shouldTar && !o.recurse) { usage(1) }
    if !o.renamings.isEmpty && (o.shouldTar || o.mode != .extract) { usage(1) }
    return o
}

// MARK: - specs

/// `Lstar_spec`: an object, its file, type and properties.
struct ArchivedSpec {
    var id: String?
    var path: String?
    var type: String?
    var properties: [(name: String?, values: [[UInt8]])] = []

    func encode(_ w: inout XDRWriter) {
        w.ttString(id)
        w.ttString(path)
        w.ttString(type)
        w.pointer(properties) { w, list in
            w.list(list) { w, p in
                w.ttString(p.name)
                w.pointer(p.values) { w, values in w.list(values) { $0.ttBytes($1) } }
            }
        }
    }

    static func decode(_ r: inout XDRReader) throws -> ArchivedSpec {
        var s = ArchivedSpec(id: try r.ttString(), path: try r.ttString(), type: try r.ttString())
        s.properties = try r.pointer { r in
            try r.list { r in
                (try r.ttString(), try r.pointer { r in try r.list { try $0.ttBytes() ?? [] } } ?? [])
            }
        } ?? []
        return s
    }

    func print(_ toStdout: Bool) {
        var text = "spec id: \(id ?? "")\nspec type: \(type ?? "")\nspec path: \(path ?? "")\n"
        for p in properties {
            text += "\(p.name ?? ""): " + p.values.map { String(decoding: $0, as: UTF8.self) }.joined(separator: " ") + "\n"
        }
        text += "\n"
        if toStdout { out(text, newline: false) } else { err(text, newline: false) }
    }
}

let client = ToolTalkClient.shared

func isError(_ s: TtStatus) -> Bool { s.rawValue > TtStatus.wrnLast.rawValue }
func status(_ error: Error) -> TtStatus { (error as? TtStatus) ?? .errInternal }

/// `Lstar_spec::read_self`.
func readSpec(_ id: String, path: String) throws -> ArchivedSpec {
    let spec = try client.spec(id)
    var s = ArchivedSpec(id: id, path: path, type: try spec.type())
    for name in spec.propertyNames {
        let values: [[UInt8]]
        do { values = try spec.values(of: name) } catch {
            let st = status(error)
            if st == .errPropName || st == .errObjid || st == .errDBAvail { continue }
            if isError(st) { continue }
            values = []
        }
        s.properties.append((name, values))
    }
    return s
}

/// `Lstar_spec::write_self`: the new spec's id, or nil.
func writeSpec(_ s: ArchivedSpec, where directory: String, preserveProperties: Bool) -> String? {
    guard var path = s.path, !path.isEmpty else { return nil }
    if path.hasPrefix("./") { path.removeFirst(2) }
    if !path.hasPrefix("/") { path = directory + "/" + path }
    do {
        let spec = try client.createSpec(inFile: path)
        try spec.setType(s.type ?? "")
        for p in s.properties {
            let name = p.name ?? ""
            // Blessed "_" properties only for root, and only with P off.
            if name.hasPrefix("_") && (!preserveProperties || getuid() != 0) { continue }
            for value in p.values { try spec.addValue(value, to: name) }
        }
        try spec.write()
        return spec.id
    } catch {
        return nil
    }
}

func isChild(_ path: String, of tree: String) -> Bool { path == tree || path.hasPrefix(tree + "/") }

func newName(_ old: String, _ renamings: [(old: String, new: String)]) -> String? {
    guard let best = renamings.filter({ isChild(old, of: $0.old) }).max(by: { $0.old.count < $1.old.count }),
          !best.old.isEmpty else { return nil }
    return old == best.old ? best.new : best.new + old.dropFirst(best.old.count)
}

func directoryEntries(_ path: String, follow: Bool) -> [String] {
    var st = stat()
    if !follow, lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK { return [] }
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return [] }
    return names.sorted().map { path + "/" + $0 }
}

// MARK: - the archive stream

func archive(_ o: Options) -> [UInt8]? {
    var w = XDRWriter(version: streamXDRVersion)
    w.int(Kind.version.rawValue)
    w.int(archiveVersion)
    var pending = o.paths
    while !pending.isEmpty {
        let path = pending.removeFirst()
        var count = 0
        if let ids = try? client.objects(inFile: path) {
            for id in ids {
                let spec: ArchivedSpec
                do { spec = try readSpec(id, path: path) } catch { return nil }
                w.int(Kind.spec.rawValue)
                spec.encode(&w)
                count += 1
                if o.verbosity > 1 { spec.print(false) }
            }
        }
        if (o.verbosity > 0 && count > 0) || o.verbosity > 1 {
            if o.verbosity > 1 { err("") }
            err("a \(path): \(count) \(count == 1 ? "spec" : "specs")")
        }
        if o.recurse { pending = directoryEntries(path, follow: o.followSymlinks) + pending }
    }
    w.int(Kind.end.rawValue)
    return w.bytes
}

func readKind(_ r: inout XDRReader) -> Kind? {
    guard let value = try? r.int() else {
        err("\(program): Could not read object kind from archive stream.")
        return nil
    }
    guard let kind = Kind(rawValue: value), kind != .noKind, kind != .sunLink else {
        err("\(program): found object of unknown kind \(value) in archive.")
        return nil
    }
    return kind
}

func checkVersion(_ r: inout XDRReader) -> Bool {
    guard let version = try? r.int() else {
        err("\(program): Could not read archive version from archive stream.")
        return false
    }
    guard version == archiveVersion else {
        err("\(program): Found archive version \(version), but expected version \(archiveVersion).")
        return false
    }
    return true
}

func selected(_ path: String, _ paths: [String]) -> Bool {
    paths.isEmpty || paths.contains { isChild(path, of: $0) }
}

func list(_ bytes: [UInt8], _ o: Options) -> Bool {
    var r = XDRReader(bytes, version: streamXDRVersion)
    var lastPath = "", thisPath = "", count = 0, lastValid = false
    while true {
        guard let kind = readKind(&r) else { return false }
        switch kind {
        case .version:
            if !checkVersion(&r) { return false }
        case .spec:
            guard let spec = try? ArchivedSpec.decode(&r) else { return false }
            guard selected(spec.path ?? "", o.paths) else { continue }
            thisPath = spec.path ?? ""
            count += 1
            if o.verbosity > 1 { spec.print(true) }
        default:
            break
        }
        if lastPath != thisPath || kind == .end {
            if lastValid {
                if kind == .spec { count -= 1 }
                out("\(lastPath) \(count) \(count == 1 ? "spec" : "specs")")
                count = kind == .spec ? 1 : 0
            }
            lastPath = thisPath
            lastValid = true
        }
        if kind == .end { return true }
    }
}

func extract(_ bytes: [UInt8], _ o: Options) -> Bool {
    var r = XDRReader(bytes, version: streamXDRVersion)
    let directory = FileManager.default.currentDirectoryPath
    var lastPath = "", thisPath = "", count = 0, lastValid = false
    while true {
        guard let kind = readKind(&r) else { return false }
        var justExtracted = false
        switch kind {
        case .version:
            if !checkVersion(&r) { return false }
        case .spec:
            guard var spec = try? ArchivedSpec.decode(&r) else { return false }
            thisPath = spec.path ?? ""
            if selected(thisPath, o.paths) {
                if let renamed = newName(thisPath, o.renamings) {
                    if o.verbosity > 2 { err("\(thisPath) => \(renamed)") }
                    spec.path = renamed
                }
                if writeSpec(spec, where: directory, preserveProperties: o.preserveProperties) != nil {
                    count += 1
                    justExtracted = true
                    if o.verbosity > 1 { spec.print(true) }
                }
            }
        default:
            break
        }
        if o.verbosity > 0 && (lastPath != thisPath || kind == .end) {
            if lastValid {
                if justExtracted { count -= 1 }
                if o.verbosity > 1 { err("") }
                if count > 0 { err("x \(lastPath) \(count) \(count == 1 ? "spec" : "specs")") }
                count = justExtracted ? 1 : 0
            }
            lastPath = thisPath
            lastValid = true
        }
        if kind == .end { return true }
    }
}

/// `archiver::do_tttar`.
func doTTTar(_ name: String, _ o: Options, silent: Bool) -> Bool {
    let isPipe = name.isEmpty || name == "-"
    var input: [UInt8] = []
    if o.mode != .create {
        if isPipe {
            input = ToolFiles.readAll(FileHandle.standardInput)
        } else if let bytes = ToolFiles.read(name) {
            input = bytes
        } else {
            if !silent { err("\(program): \(name): \(ToolLog.errnoText)") }
            return false
        }
    } else if !isPipe {
        let fd = open(name, O_WRONLY | O_CREAT | O_TRUNC, 0o666)
        if fd < 0 {
            if !silent { err("\(program): \(name): \(ToolLog.errnoText)") }
            return false
        }
        close(fd)
    }
    do { _ = try client.open() } catch {
        let s = status(error)
        if isError(s) { return false }
    }
    defer { try? client.close() }
    switch o.mode {
    case .create:
        guard let bytes = archive(o) else { return false }
        if isPipe { FileHandle.standardOutput.write(Data(bytes)) } else { ToolFiles.write(bytes, to: name) }
        return true
    case .list: return list(input, o)
    case .extract: return extract(input, o)
    case .none: return false
    }
}

/// Runs tar(1) with `argv`; returns its exit status.
func runTar(_ argv: [String]) -> Int32 {
    var pid: pid_t = 0
    let cArgs = argv.map { strdup($0) } + [nil]
    defer { cArgs.forEach { free($0) } }
    let rc = posix_spawnp(&pid, "tar", nil, nil, cArgs, environ)
    guard rc == 0 else {
        err("\(program): tar: \(String(cString: strerror(rc)))")
        return 1
    }
    var status: Int32 = 0
    while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
    if status & 0x7f == 0 { return (status >> 8) & 0xff }
    err("\(program): \(argv.joined(separator: " ")): \(status)")
    return 1
}

/// `archiver::do_tar`: with `tttarfile` it adds (create) or takes out
/// (extract) only our tttarfile, in `directory`.
@discardableResult
func doTar(_ o: Options, mode: Mode, directory: String, tttarfile: Bool) -> Int32 {
    var flags: String
    switch mode {
    case .create: flags = "c"
    case .extract: flags = "x"
    case .list: flags = "t"
    case .none: return 1
    }
    flags += String(repeating: "v", count: o.verbosity)
    if o.followSymlinks { flags += "h" }
    if o.preserveModes { flags += "p" }
    if !o.tarfile.isEmpty { flags += "f" }
    var argv = ["tar"]
    var excludeFile = ""
    let previous = FileManager.default.currentDirectoryPath
    var tarfile = o.tarfile
    if tttarfile && mode == .extract {
        if !tarfile.isEmpty, !tarfile.hasPrefix("/"), tarfile != "-" { tarfile = previous + "/" + tarfile }
        guard chdir(directory) == 0 else { return errno }
    }
    if mode == .extract && !tttarfile && !o.onlyOneLook {
        excludeFile = directory + "/tar.exclude"
        flags += "X"
    }
    argv.append(flags)
    if !tarfile.isEmpty { argv.append(tarfile) }
    switch mode {
    case .create:
        argv += o.paths
        if tttarfile { argv += ["-C", directory, "tttarfile"] }
    case .extract:
        if tttarfile {
            argv.append("tttarfile")
        } else {
            if o.onlyOneLook {
                if !o.paths.isEmpty { argv.append("tttarfile") }
            } else {
                argv.append(ToolFiles.write(Array("tttarfile\n".utf8), to: excludeFile) == 0 ? excludeFile : "/dev/null")
            }
            argv += o.paths
        }
    default:
        break
    }
    let result = runTar(argv)
    if mode == .extract {
        if tttarfile {
            if chdir(previous) != 0 {
                err("\(program): chdir(\"\(previous)\"): \(ToolLog.errnoText)")
                exit(1)
            }
        } else if !excludeFile.isEmpty, unlink(excludeFile) != 0 {
            perror(excludeFile)
        }
    }
    return result
}

// MARK: - main

setlocale(LC_ALL, "")
let options = parse(CommandLine.arguments)
ToolLog.program = program
var tttarfileName = ""
var directory = ""
var worked = false
var shouldTTTar = false
if options.shouldTar {
    directory = (ProcessInfo.processInfo.environment["TMPDIR"].flatMap { $0.isEmpty ? nil : $0 } ?? "/tmp")
        + "/tttardir\(getpid())"
    if mkdir(directory, S_IRWXU) == 0 {
        tttarfileName = directory + "/tttarfile"
        shouldTTTar = true
        if options.mode == .extract || options.mode == .list {
            doTar(options, mode: options.mode, directory: directory, tttarfile: false)
            // Then the tttarfile, silently.
            var quiet = options
            quiet.verbosity = 0
            if !options.onlyOneLook {
                doTar(quiet, mode: .extract, directory: directory, tttarfile: true)
            } else if options.mode == .extract {
                tttarfileName = "tttarfile" // the first tar put it here
            }
        }
    }
} else {
    tttarfileName = options.tarfile
    shouldTTTar = true
}
if shouldTTTar { worked = doTTTar(tttarfileName, options, silent: options.shouldTar) }
if options.shouldTar && options.mode == .create { doTar(options, mode: .create, directory: directory, tttarfile: worked) }
if options.shouldTar {
    unlink(tttarfileName)
    if rmdir(directory) != 0 {
        err("\(program): \(directory): \(ToolLog.errnoText)")
        exit(1)
    }
}
exit(0)
