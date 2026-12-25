// tt_type_comp: compiles ToolTalk ptype/otype definitions and manages the
// XDR types databases (bin/tt_type_comp/mp_type_comp.C). The Classing
// Engine (-E) is not supported, as on every platform but old SunOS.

import Foundation
import ToolTalkCore
import ToolTalkSwift
import ToolTalkTools
#if canImport(Glibc)
import Glibc
#endif

enum Level: String {
    case user, system, network
}

struct Options {
    var input = ""
    var output = ""
    var level: Level?
    var all = false // -d omitted where "all databases" is the default
    var operands: [String] = []
    var cppOptions: [String] = []
}

let usage = """
Usage:
tt_type_comp [-s] [-d db] [-mM] source_file
tt_type_comp [-s] [-d db] -r type ...
-M	merge source types into specified database, not updating existing types
-m	merge, but update existing types.  Default.
-r	remove source types from the specified database
-d db	database to operate on. One of: user, system, or network. Default: user
-G	perform garbage collection on the ToolTalk database server.

tt_type_comp [-sE] -p|O|P [-d db]
tt_type_comp [-s]  -p|O|P compiled_file
-O	enumerate on stdout the names of all otypes read
-P	enumerate on stdout the names of all ptypes read
-p	pretty-print on stdout all the ToolTalk types read
-E	use the Classing Engine database(s) instead of the XDR database(s)
-d db	database to read from. One of: user, system, or network. Default: all

tt_type_comp [-s] -x [-o compiled_file] source_file
-x	compile types from source_file (or stdin, if file is "-")
-o	write compiled types to compiled_file (or stdout, if file is "-")
	Default: source_file.xdr, or "types.xdr" if source is stdin

tt_type_comp [-hv]
-v	print out version number
-h	print out this message
-s	do not print out any status messages.

These cpp options will be passed through:
        -undef -Dname -Idirectory -Uname -Ydirectory
"""

func usageExit() -> Never {
    ToolLog.error(usage)
    exit(1)
}

// MARK: - reading sources

/// The preprocessor `tt_type_comp` runs the source through, if any.
let cppPath: String? = {
    if let configured = ProcessInfo.processInfo.environment["TT_CPP"], !configured.isEmpty { return configured }
    return ["/usr/bin/cpp", "/lib/cpp", "/usr/lib/cpp"].first { access($0, X_OK) == 0 }
}()

func preprocess(_ path: String, options: [String]) -> [UInt8]? {
    guard let cpp = cppPath else {
        ToolLog.error("no preprocessing done because: cpp: \(String(cString: strerror(ENOENT)))")
        return ToolFiles.read(path)
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: cpp)
    process.arguments = options + [path]
    let pipe = Pipe()
    process.standardOutput = pipe
    do { try process.run() } catch {
        ToolLog.error("popen(\"\(cpp) \(path)\"): \(error)")
        return nil
    }
    let bytes = ToolFiles.readAll(pipe.fileHandleForReading)
    process.waitUntilExit()
    return process.terminationStatus == 0 ? bytes : nil
}

/// `read_types`: parse and check; exits 2 on any error.
func readTypes(_ file: String, cppOptions: [String]) -> TtTypeDatabase {
    let bytes: [UInt8]?
    if file == "-" {
        bytes = ToolFiles.readAll(FileHandle.standardInput)
    } else if access(file, R_OK) != 0 {
        ToolLog.error("\(file): \(ToolLog.errnoText)")
        bytes = nil
    } else {
        bytes = preprocess(file, options: cppOptions)
    }
    var parser = bytes.map { TypeParser($0, file: file == "-" ? "<standard input>" : file) }
    do {
        guard parser != nil else { throw SyntaxError(file: file, line: 0) }
        try parser!.parse()
    } catch let e as SyntaxError {
        if bytes != nil { err("\"\(e.file)\", line \(e.line): syntax error") }
        ToolLog.error("Not a valid ToolTalk types file" + (file.isEmpty ? "" : ": \(file)"))
        exit(2)
    } catch {
        exit(2)
    }
    var checker = TypeChecker(ptypes: parser!.ptypes, otypes: parser!.otypes)
    if !checker.check() {
        ToolLog.error("Semantic error in types file")
        exit(2)
    }
    return checker.database
}

// MARK: - XDR databases

/// `_tt_map_xdr_dbpaths`: first, second and last entries of the path.
func levelPath(_ level: Level) -> String {
    let paths = TtTypeDatabase.searchPaths()
    switch level {
    case .user: return paths.first ?? ""
    case .system: return paths.count > 1 ? paths[1] : ""
    case .network: return paths.count > 2 ? paths[paths.count - 1] : ""
    }
}

enum ReadFailure: Error { case version, damaged }

func decodeFile(_ path: String) throws -> TtTypeDatabase {
    guard let bytes = path == "-" ? ToolFiles.readAll(FileHandle.standardInput) : ToolFiles.read(path),
          !bytes.isEmpty else { return TtTypeDatabase() }
    if bytes.count >= 4 {
        let version = Int32(bitPattern: UInt32(bytes[0]) << 24 | UInt32(bytes[1]) << 16 | UInt32(bytes[2]) << 8 | UInt32(bytes[3]))
        if version > TtProtocol.pushRotateXDRVersion {
            ToolLog.error("\(path) is a version \(version) types database, and this version can only read versions \(TtProtocol.pushRotateXDRVersion) and earlier")
            throw ReadFailure.version
        }
    }
    do { return try TtTypeDatabase.decode(bytes) } catch {
        ToolLog.error("could not decode types from types database: \(path). It may be damaged.")
        throw ReadFailure.damaged
    }
}

/// `init_xdr(level)`: like the C library, a damaged database reads as empty.
func loadLevel(_ level: Level?) -> TtTypeDatabase {
    if let level { return (try? decodeFile(levelPath(level))) ?? TtTypeDatabase() }
    var db = TtTypeDatabase()
    for path in TtTypeDatabase.searchPaths().reversed() {
        db.merge((try? decodeFile(path)) ?? TtTypeDatabase())
    }
    return db
}

/// `begin_write`: create the directory and take `.tt_lock` (6 tries).
func lockDatabase(_ path: String) -> String? {
    let directory = (path as NSString).deletingLastPathComponent.isEmpty ? "." : (path as NSString).deletingLastPathComponent
    mkdir(directory, 0o777)
    let lock = directory + "/.tt_lock"
    for attempt in 0...5 {
        let fd = open(lock, O_WRONLY | O_CREAT | O_EXCL, 0o777)
        if fd >= 0 { close(fd); return lock }
        guard errno == EEXIST else { break }
        ToolLog.error("\(lock): \(ToolLog.errnoText)")
        if attempt < 5 { sleep(2) }
    }
    return nil
}

/// `write(FILE*)`: the oldest XDR version able to hold the types.
func encoded(_ db: TtTypeDatabase) -> [UInt8] { db.encode(version: db.requiredVersion) }

/// `end_write`: write `<db>_tmp`, rename over the database, announce it.
func commit(_ db: TtTypeDatabase, to path: String, lock: String) -> Bool {
    defer { unlink(lock) }
    let temporary = path + "_tmp"
    let status = ToolFiles.write(encoded(db), to: temporary)
    guard status == 0 else {
        ToolLog.error("\(temporary): \(String(cString: strerror(status)))")
        unlink(temporary)
        return false
    }
    guard rename(temporary, path) == 0 else {
        ToolLog.error("rename( \"\(temporary)\", \"\(path)\" ): \(ToolLog.errnoText)")
        unlink(temporary)
        return false
    }
    sendSaved(path)
    ToolLog.info("Overwrote \(path)")
    return true
}

/// `_Tt_typedb::send_saved`: a file-scoped "Saved" notice, so a running
/// ttsession reloads its types. Silently skipped without a session.
func sendSaved(_ path: String) {
    let client = ToolTalkClient.shared
    do {
        _ = try client.open()
        let message = try client.createMessage(.notice, scope: .file, op: "Saved")
        message.setFile(path)
        message.addArg(.in, "File", nil)
        let status = try message.send()
        if status != .ok { ToolLog.error("tt_message_send(): \(status)") }
        try? client.close()
    } catch {
        return
    }
}

// MARK: - commands

func merge(_ options: Options, overwrite: Bool) {
    let level = options.level ?? .user
    let source = readTypes(options.input, cppOptions: options.cppOptions)
    let path = levelPath(level)
    var db: TtTypeDatabase
    do { db = try decodeFile(path) } catch ReadFailure.version {
        ToolLog.error("Cannot read types in \(level.rawValue) database - version mismatch")
        exit(3)
    } catch {
        ToolLog.error("Cannot read types in \(level.rawValue) database")
        exit(3)
    }
    guard let lock = lockDatabase(path) else {
        ToolLog.error("Cannot initialize \(level.rawValue) database for writing")
        exit(3)
    }
    for id in source.otypeOrder {
        let exists = db.otypes[id] != nil
        if exists && !overwrite { continue }
        if exists { _ = db.removeOtype(id) }
        if !ToolLog.silent { out("\(exists ? "Overwriting" : "Writing") \(id)...") }
        db.insert(source.otypes[id]!)
    }
    for id in source.ptypeOrder {
        let exists = db.ptypes[id] != nil
        if exists && !overwrite { continue }
        if exists { _ = db.removePtype(id) }
        if !ToolLog.silent { out("\(exists ? "Overwriting" : "Writing") \(id)...") }
        db.insert(source.ptypes[id]!)
    }
    if !commit(db, to: path, lock: lock) { exit(3) }
}

func readForListing(_ options: Options) -> TtTypeDatabase {
    if !options.input.isEmpty {
        do { return try decodeFile(options.input) } catch ReadFailure.version {
            ToolLog.error("Version mismatch in compiled types")
        } catch {
            ToolLog.error("Cannot read types in database")
        }
        exit(3)
    }
    return loadLevel(options.level)
}

func list(_ options: Options, otypes: Bool) {
    let db = readForListing(options)
    for id in otypes ? db.otypeOrder : db.ptypeOrder { out(id) }
}

func prettyPrint(_ options: Options) {
    out(TypePrinter.text(readForListing(options)), newline: false)
}

func remove(_ options: Options) {
    let level = options.level ?? .user
    let path = levelPath(level)
    var db: TtTypeDatabase
    do { db = try decodeFile(path) } catch ReadFailure.version {
        ToolLog.error("Cannot read types in \(level.rawValue) database - version mismatch")
        exit(3)
    } catch {
        ToolLog.error("Cannot read types in \(level.rawValue) database")
        exit(3)
    }
    guard let lock = lockDatabase(path) else { exit(3) }
    var changed = false
    for name in options.operands {
        if db.ptypes[name] != nil {
            if !ToolLog.silent { out("Removing ptype \(name)") }
            _ = db.removePtype(name)
            changed = true
        } else if db.otypes[name] != nil {
            if !ToolLog.silent { out("Removing otype \(name)") }
            _ = db.removeOtype(name)
            changed = true
        }
    }
    if changed {
        if !commit(db, to: path, lock: lock) { exit(3) }
    } else {
        unlink(lock)
    }
}

func compile(_ options: Options) {
    var output = options.output
    if output.isEmpty { output = options.input == "-" ? "types.xdr" : options.input + ".xdr" }
    let db = readTypes(options.input, cppOptions: options.cppOptions)
    let status = ToolFiles.write(encoded(db), to: output)
    if status != 0 {
        ToolLog.error("\(output): \(String(cString: strerror(status)))")
        exit(3)
    }
    if output != "-" {
        sendSaved(output)
        out("output written to \(output)")
    }
}

/// -G: drop the database server's records of sessions that are gone.
func garbageCollect() {
    guard let server = try? TtDatabaseClient.on(LocalHost.name) else { return }
    for session in (try? server.allSessions()) ?? [] where !ClientSession.isAlive(session) {
        try? server.deleteSessionRecord(session)
    }
    try? server.garbageCollect()
}

// MARK: - main

ToolLog.open(CommandLine.arguments.first ?? "tt_type_comp")
setlocale(LC_ALL, "")

var arguments = CommandLine.arguments
var options = Options()
// cpp options pass through and are hidden from getopt as -Y.
for i in arguments.indices.dropFirst() {
    let a = arguments[i]
    guard a.count >= 2, a.hasPrefix("-"), "uDIUY".contains(a[a.index(after: a.startIndex)]) else { continue }
    if a.hasPrefix("-u"), a != "-undef" { usageExit() }
    options.cppOptions.append(a)
    arguments[i] = "-Y"
}

enum Command { case mergeOverwrite, mergeKeep, listOtypes, listPtypes, print, remove, compile, collect }
var command = Command.mergeOverwrite
var commandsGiven = 0
var needFile = true
var onlyOneInput = false
var getopt = GetOpt(arguments, "XEGOPsd:hmMo:prvxY")
while let c = getopt.next() {
    switch c {
    case "X": break
    case "E":
        ToolLog.error("the Classing Engine is not supported; using the XDR databases")
    case "O": commandsGiven += 1; command = .listOtypes; needFile = false; onlyOneInput = true
    case "P": commandsGiven += 1; command = .listPtypes; needFile = false; onlyOneInput = true
    case "s": ToolLog.silent = true
    case "d":
        guard let level = Level(rawValue: getopt.argument ?? "") else {
            ToolLog.error("Invalid database: \(getopt.argument ?? "")")
            usageExit()
        }
        options.level = level
    case "h": usageExit()
    case "m": commandsGiven += 1; command = .mergeOverwrite
    case "M": commandsGiven += 1; command = .mergeKeep
    case "o": options.output = getopt.argument ?? ""
    case "p": commandsGiven += 1; command = .print; needFile = false; onlyOneInput = true
    case "r": commandsGiven += 1; command = .remove
    case "v":
        ToolVersion.print(ToolLog.program)
        exit(0)
    case "x": commandsGiven += 1; command = .compile
    case "Y": break
    case "G": needFile = false; command = .collect
    default: usageExit()
    }
}
if commandsGiven > 1 {
    ToolLog.error("Specify only one of the options -O -P -m -M -p -r -x")
    usageExit()
}
options.operands = getopt.rest
options.input = options.operands.first ?? ""
if options.input.isEmpty {
    if needFile { usageExit() }
} else if onlyOneInput, options.level != nil {
    usageExit()
}
if !options.output.isEmpty, command != .compile { usageExit() }

switch command {
case .mergeOverwrite: merge(options, overwrite: true)
case .mergeKeep: merge(options, overwrite: false)
case .listOtypes: list(options, otypes: true)
case .listPtypes: list(options, otypes: false)
case .print: prettyPrint(options)
case .remove: remove(options)
case .compile: compile(options)
case .collect: garbageCollect()
}
exit(0)
