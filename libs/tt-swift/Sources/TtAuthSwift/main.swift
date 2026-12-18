// ttauth: edits the ToolTalk authority file (bin/ttauth/ttauth.c,
// process.c), an xauth for `~/.TTauthority` / `$TTAUTHORITY`.

import Foundation
import ToolTalkCore
import ToolTalkTools
#if canImport(Glibc)
import Glibc
#endif

/// `_tt_AuthFileEntry`: five counted fields. The names are compared as C
/// strings, so they end at the first NUL.
struct AuthEntry {
    var protocolName: [UInt8]
    var protocolData: [UInt8]
    var networkID: [UInt8]
    var authName: [UInt8]
    var authData: [UInt8]

    static func cString(_ bytes: [UInt8]) -> [UInt8] { Array(bytes.prefix { $0 != 0 }) }
}

enum AuthFile {
    /// `tt_ReadAuthFileEntry` until the first incomplete entry.
    static func read(_ bytes: [UInt8]) -> [AuthEntry] {
        var cursor = 0, entries: [AuthEntry] = []
        func field() -> [UInt8]? {
            guard cursor + 2 <= bytes.count else { return nil }
            let length = Int(bytes[cursor]) << 8 | Int(bytes[cursor + 1])
            guard cursor + 2 + length <= bytes.count else { return nil }
            defer { cursor += 2 + length }
            return Array(bytes[(cursor + 2)..<(cursor + 2 + length)])
        }
        while let a = field(), let b = field(), let c = field(), let d = field(), let e = field() {
            entries.append(AuthEntry(protocolName: a, protocolData: b, networkID: c, authName: d, authData: e))
        }
        return entries
    }

    /// `tt_WriteAuthFileEntry`: the name fields are written as C strings.
    static func encode(_ entries: [AuthEntry]) -> [UInt8] {
        var out: [UInt8] = []
        func put(_ f: [UInt8]) {
            let f = f.prefix(0xffff)
            out.append(UInt8(f.count >> 8)); out.append(UInt8(f.count & 0xff)); out.append(contentsOf: f)
        }
        for e in entries {
            put(AuthEntry.cString(e.protocolName)); put(e.protocolData)
            put(AuthEntry.cString(e.networkID)); put(AuthEntry.cString(e.authName)); put(e.authData)
        }
        return out
    }

    /// `tt_LockAuthFile`: 0 locked, 1 error, 2 timeout.
    static func lock(_ file: String, retries: Int, timeout: UInt32, dead: Int) -> Int {
        let create = file + "-c", link = file + "-l"
        var info = stat()
        if stat(create, &info) == 0, dead == 0 || time(nil) - info.st_ctim.tv_sec > dead {
            unlink(create)
            unlink(link)
        }
        var created = false, left = retries
        while left > 0 {
            if !created {
                let fd = creat(create, 0o666)
                if fd >= 0 { close(fd); created = true } else if errno != EACCES { return 1 }
            }
            if created {
                if Glibc.link(create, link) == 0 { return 0 }
                if errno == ENOENT { created = false; continue }
                if errno != EEXIST { return 1 }
            }
            sleep(timeout)
            left -= 1
        }
        return 2
    }

    static func unlock(_ file: String) {
        unlink(file + "-c")
        unlink(file + "-l")
    }
}

let secureRPC = Array("SUN-DES-1".utf8), kerberos5 = Array("KERBEROS-V5-1".utf8)

struct Command {
    let name: String
    let minLength: Int
    let maxLength: Int
    let help: String
    let run: (Source, [String]) -> Int
}

/// Where a command line came from, for messages ("file:line").
struct Source {
    let name: String
    let line: Int
}

final class TtAuth {
    var verbose = -1
    var ignoreLocks = false
    var breakLocks = false
    var entries: [AuthEntry] = []
    var existed = false
    var modified = false
    var allowed = true
    var filename = ""
    var dying = false
    var allDone = false
    var stdinAvailable = true
    var originalUmask: mode_t = 0

    lazy var commands: [Command] = [
        Command(name: "add", minLength: 2, maxLength: 3,
                help: "add       add an entry\n          add protoname protodata netid authname authdata", run: add),
        Command(name: "exit", minLength: 3, maxLength: 4, help: "exit      save changes and exit program") { _, _ in
            self.allDone = true
            return 0
        },
        Command(name: "extract", minLength: 3, maxLength: 7,
                help: "extract   extract entries into file\n          extract filename <protoname=$> <protodata=$> <netid=$> <authname=$>",
                run: extract),
        Command(name: "help", minLength: 1, maxLength: 4, help: "help      print help\n          help <topic>", run: help),
        Command(name: "info", minLength: 1, maxLength: 4, help: "info      print information about entries", run: info),
        Command(name: "list", minLength: 1, maxLength: 4,
                help: "list      list entries\n          list <protoname=$> <protodata=$> <netid=$> <authname=$>", run: list),
        Command(name: "merge", minLength: 1, maxLength: 5,
                help: "merge     merge entries from files\n          merge filename1 <filename2> <filename3> ...", run: merge),
        Command(name: "quit", minLength: 1, maxLength: 4, help: "quit      abort changes and exit program") { _, _ in
            self.die()
        },
        Command(name: "remove", minLength: 1, maxLength: 6,
                help: "remove    remove entries\n          remove <protoname=$> <protodata=$> <netid=$> <authname=$>", run: remove),
        Command(name: "source", minLength: 1, maxLength: 6,
                help: "source    read commands from file\n          source filename", run: source),
        Command(name: "?", minLength: 1, maxLength: 1, help: "?         list available commands", run: questionMark),
    ]

    // MARK: messages

    func prefix(_ source: Source) {
        err("\(ToolLog.program): \(source.name):\(source.line):  ", newline: false)
    }

    func badCommandLine(_ source: Source, _ command: String) -> Int {
        prefix(source)
        err("bad \"\(command)\" command line")
        return 1
    }

    // MARK: files

    enum Stream { case stdin, stdout, file(String) }

    /// `open_file`: "-" is stdin (once) or stdout.
    func open(_ name: String, reading: Bool, _ source: Source, _ command: String) -> (Stream, String)? {
        if name == "-" {
            if !reading { return (.stdout, "(stdout)") }
            guard stdinAvailable else {
                prefix(source)
                err("\(command):  stdin already in use")
                return nil
            }
            stdinAvailable = false
            return (.stdin, "(stdin)")
        }
        if reading ? access(name, R_OK) != 0 : false {
            prefix(source)
            err("\(command):  unable to open file \(name)")
            return nil
        }
        return (.file(name), name)
    }

    func readAll(_ stream: Stream) -> [UInt8]? {
        switch stream {
        case .stdin: return ToolFiles.readAll(FileHandle.standardInput)
        case .stdout: return nil
        case .file(let path): return ToolFiles.read(path)
        }
    }

    // MARK: lifecycle

    func initialize(_ path: String) -> Bool {
        for sig in [SIGINT, SIGTERM, SIGHUP] {
            signal(sig) { _ in
                if instance.verbose > 0 && instance.modified { out("\r") }
                instance.die()
            }
        }
        if breakLocks && verbose > 0 { out("Attempting to break locks on authority file \(path)") }
        if ignoreLocks {
            if breakLocks { AuthFile.unlock(path) }
        } else {
            let n = AuthFile.lock(path, retries: 10, timeout: 2, dead: breakLocks ? 0 : 600)
            if n != 0 {
                let reason = n == 1 ? "error" : n == 2 ? "timeout" : "unknown error"
                err("\(ToolLog.program):  \(reason) in locking authority file \(path)")
                return false
            }
        }
        let exists = access(path, F_OK) == 0
        if exists && access(path, W_OK) != 0 {
            err("\(ToolLog.program):  \(path) not writable, changes will be ignored")
            allowed = false
        }
        originalUmask = umask(0o077)
        if let bytes = ToolFiles.read(path) {
            existed = true
            entries = AuthFile.read(bytes)
        } else {
            if access(path, F_OK) == 0 { return false }
            err("\(ToolLog.program):  creating new authority file \(path)")
        }
        filename = path
        modified = false
        if verbose > 0 { out("\(ignoreLocks ? "Ignoring locks on" : "Using") authority file \(path)") }
        return true
    }

    func finalize() -> Int32 {
        if modified {
            if dying {
                if verbose > 0 { out("Aborting changes to authority file \(filename)") }
            } else if !allowed {
                err("\(ToolLog.program):  \(filename) not writable, changes ignored")
            } else {
                if verbose > 0 {
                    out("\(ignoreLocks ? "Ignoring locks and writing" : "Writing") authority file \(filename)")
                }
                let temporary = filename + "-n"
                unlink(temporary)
                if ToolFiles.write(AuthFile.encode(entries), to: temporary) != 0 {
                    err("\(ToolLog.program):  unable to open tmp file \"\(temporary)\"")
                    err("\(ToolLog.program):  unable to write authority file \(temporary)")
                } else {
                    unlink(filename)
                    if link(temporary, filename) == -1 {
                        err("\(ToolLog.program):  unable to link authority file \(filename), use \(temporary)")
                    } else {
                        unlink(temporary)
                    }
                }
            }
        }
        if !ignoreLocks { AuthFile.unlock(filename) }
        umask(originalUmask)
        return 0
    }

    func die() -> Never {
        dying = true
        exit(finalize())
    }

    // MARK: dispatch

    func process(_ source: Source, _ argv: [String]) -> Int {
        guard let command = argv.first else { return 1 }
        let n = command.count
        for c in commands where n >= c.minLength && n <= c.maxLength && c.name.hasPrefix(command) {
            return c.run(source, argv)
        }
        prefix(source)
        err("unknown command \"\(command)\"")
        return 1
    }

    // MARK: entry helpers

    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    /// `cvthexkey`: spaces are skipped; odd length or a non-hex digit fails.
    static func unhex(_ text: String) -> [UInt8]? {
        let digits = text.unicodeScalars.filter { !($0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\u{0B}" || $0 == "\u{0C}") }
        guard digits.allSatisfy({ $0.isASCII && $0.properties.isASCIIHexDigit }), digits.count % 2 == 0 else { return nil }
        let values = digits.map { UInt8(String($0), radix: 16)! }
        return stride(from: 0, to: values.count, by: 2).map { values[$0] << 4 | values[$0 + 1] }
    }

    func dump(_ e: AuthEntry) {
        var line = String(decoding: AuthEntry.cString(e.protocolName), as: UTF8.self) + " "
        line += e.protocolData.isEmpty ? "\"\"" : Self.hex(e.protocolData)
        line += " " + String(decoding: AuthEntry.cString(e.networkID), as: UTF8.self)
        let authName = AuthEntry.cString(e.authName)
        line += " " + String(decoding: authName, as: UTF8.self) + " "
        if e.authData.isEmpty {
            line += "\"\""
        } else if authName == secureRPC || authName == kerberos5 {
            line += String(decoding: e.authData, as: UTF8.self)
        } else {
            line += Self.hex(e.authData)
        }
        out(line)
    }

    /// `match_auth`: protocol, network id and auth name; plus whether the data matches.
    static func matches(_ a: AuthEntry, _ b: AuthEntry) -> (match: Bool, sameData: Bool) {
        let match = AuthEntry.cString(a.protocolName) == AuthEntry.cString(b.protocolName)
            && AuthEntry.cString(a.networkID) == AuthEntry.cString(b.networkID)
            && AuthEntry.cString(a.authName) == AuthEntry.cString(b.authName)
        return (match, match && a.authData == b.authData)
    }

    /// `merge_entries`: a match with other data replaces the old entry in
    /// place; an identical one is dropped. Returns (entries, new, replaced, duplicates).
    func mergeIn(_ incoming: [AuthEntry]) -> (Int, Int, Int, Int) {
        if entries.isEmpty {
            entries = incoming
            return (incoming.count, incoming.count, 0, 0)
        }
        var n = 0, new = 0, replaced = 0, duplicates = 0
        for b in incoming {
            if let index = entries.firstIndex(where: { Self.matches($0, b).match }) {
                if Self.matches(entries[index], b).sameData {
                    duplicates += 1
                    continue
                }
                entries[index] = b
                replaced += 1
                new -= 1
            } else {
                entries.append(b)
            }
            n += 1
            new += 1
        }
        return (n, new, replaced, duplicates)
    }

    /// `search_and_do`: the selectors of the C code (a missing selector
    /// matches nothing at all, as there).
    func select(_ argv: [String], from start: Int) -> [Int] {
        var protoName: String?, protoData: String?, netID: String?, authName: String?
        for a in argv.dropFirst(start) {
            if a.hasPrefix("protoname=") { protoName = String(a.dropFirst(10)) }
            else if a.hasPrefix("protodata=") { protoData = String(a.dropFirst(10)) }
            else if a.hasPrefix("netid=") { netID = String(a.dropFirst(6)) }
            else if a.hasPrefix("authname=") { authName = String(a.dropFirst(9)) }
        }
        guard protoName != nil || protoData != nil || netID != nil || authName != nil else { return [] }
        return entries.indices.filter { i in
            let e = entries[i]
            if let protoName, Array(protoName.utf8) != AuthEntry.cString(e.protocolName) { return false }
            if let protoData, !Array(protoData.utf8).starts(with: e.protocolData) { return false }
            if let netID, Array(netID.utf8) != AuthEntry.cString(e.networkID) { return false }
            if let authName, Array(authName.utf8) != AuthEntry.cString(e.authName) { return false }
            return true
        }
    }

    // MARK: commands

    func help(_ source: Source, _ argv: [String]) -> Int {
        let topic = argv.count > 1 ? argv[1] : nil
        let n = printHelp(topic, toStdout: true)
        if n == 0 {
            prefix(source)
            if let topic {
                err("no help for noexistent command \"\(topic)\"")
            } else {
                err("internal error with help")
                return 1
            }
        }
        return 0
    }

    @discardableResult
    func printHelp(_ topic: String?, toStdout: Bool) -> Int {
        var text = "\n", n = 0
        for c in commands where topic == nil || c.name.hasPrefix(topic!) {
            text += c.help + "\n\n"
            n += 1
        }
        if toStdout { out(text, newline: false) } else { err(text, newline: false) }
        return n
    }

    func questionMark(_ source: Source, _ argv: [String]) -> Int {
        var text = "Commands:\n", column = 72, first = true
        for c in commands {
            if column + c.maxLength > 72 {
                if !first { text += "\n" }
                text += "        "
                column = 8
            }
            first = false
            text += c.name + String(repeating: " ", count: max(0, 10 - c.maxLength))
            column += max(10, c.maxLength)
        }
        out(text)
        return 0
    }

    func list(_ source: Source, _ argv: [String]) -> Int {
        if argv.count == 1 {
            entries.forEach(dump)
        } else {
            select(argv, from: 1).forEach { dump(entries[$0]) }
        }
        return 0
    }

    func merge(_ source: Source, _ argv: [String]) -> Int {
        guard argv.count >= 2 else { return badCommandLine(source, argv[0]) }
        var incoming: [AuthEntry] = []
        for name in argv.dropFirst() {
            guard let (stream, shown) = open(name, reading: true, source, argv[0]) else { continue }
            let read = readAll(stream).map(AuthFile.read) ?? []
            if read.isEmpty {
                prefix(source)
                err("unable to read any entries from file \"\(shown)\"")
            } else {
                incoming += read
            }
        }
        if !incoming.isEmpty {
            let (n, new, replaced, _) = mergeIn(incoming)
            if verbose > 0 { out("\(n) entries read in:  \(new) new, \(replaced) replacement\(replaced != 1 ? "s" : "")") }
            if n > 0 { modified = true }
        }
        return 0
    }

    func extract(_ source: Source, _ argv: [String]) -> Int {
        guard argv.count >= 3 else { return badCommandLine(source, argv[0]) }
        let chosen = select(argv, from: 2).map { entries[$0] }
        guard !chosen.isEmpty else {
            err("No matches found, authority file \"\(argv[1])\" not written")
            return 0
        }
        guard let (stream, shown) = open(argv[1], reading: false, source, argv[0]) else {
            prefix(source)
            err("unable to open extraction file \"\(argv[1])\"")
            return 1
        }
        let bytes = AuthFile.encode(chosen)
        switch stream {
        case .stdout: FileHandle.standardOutput.write(Data(bytes))
        case .file(let path):
            if ToolFiles.write(bytes, to: path) != 0 {
                prefix(source)
                err("\(argv[0]):  unable to open file \(path)")
                prefix(source)
                err("unable to open extraction file \"\(path)\"")
                return 1
            }
        case .stdin: break
        }
        if verbose > 0 { out("\(chosen.count) entries written to \"\(shown)\"") }
        return 0
    }

    func add(_ source: Source, _ argv: [String]) -> Int {
        guard argv.count == 6 else { return badCommandLine(source, argv[0]) }
        let protoName = argv[1], protoText = argv[2], netID = argv[3], authName = argv[4], authText = argv[5]
        func quoted(_ s: String) -> [UInt8]? {
            guard s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") else { return nil }
            return Array(s.dropFirst().dropLast().utf8)
        }
        var protoData: [UInt8] = []
        if !protoText.isEmpty {
            if let q = quoted(protoText) {
                protoData = q
            } else if let bytes = Self.unhex(protoText) {
                protoData = bytes
            } else {
                prefix(source)
                err("protodata_hex contains odd number of or non-hex characters")
                return 1
            }
        }
        let authData: [UInt8]
        if let q = quoted(authText) {
            authData = q
        } else if Array(protoName.utf8) == secureRPC || Array(protoName.utf8) == kerberos5 {
            authData = Array(authText.utf8)
        } else if let bytes = Self.unhex(authText) {
            authData = bytes
        } else {
            prefix(source)
            err("authdata_hex contains odd number of or non-hex characters")
            return 1
        }
        let entry = AuthEntry(protocolName: Array(protoName.utf8), protocolData: protoData,
                              networkID: Array(netID.utf8), authName: Array(authName.utf8), authData: authData)
        let (n, _, _, duplicates) = mergeIn([entry])
        if n > 0 {
            modified = true
            return 0
        }
        prefix(source)
        if duplicates > 0 {
            err("no records added - all duplicate")
            return 0
        }
        err("unable to merge in added record")
        return 1
    }

    func remove(_ source: Source, _ argv: [String]) -> Int {
        guard argv.count >= 2 else { return badCommandLine(source, argv[0]) }
        let chosen = Set(select(argv, from: 1))
        if !chosen.isEmpty {
            entries = entries.enumerated().filter { !chosen.contains($0.offset) }.map(\.element)
            modified = true
        }
        if verbose > 0 { out("\(chosen.count) entries removed") }
        return 0
    }

    func info(_ source: Source, _ argv: [String]) -> Int {
        guard argv.count == 1 else { return badCommandLine(source, argv[0]) }
        out("Authority file:       \(filename.isEmpty ? "(none)" : filename)")
        out("File new:             \(existed ? "no" : "yes")")
        out("File locked:          \(ignoreLocks ? "no" : "yes")")
        out("Number of entries:    \(entries.count)")
        out("Changes honored:      \(allowed ? "yes" : "no")")
        out("Changes made:         \(modified ? "yes" : "no")")
        out("Current input:        \(source.name):\(source.line)")
        return 0
    }

    func source(_ source: Source, _ argv: [String]) -> Int {
        guard argv.count == 2 else { return badCommandLine(source, argv[0]) }
        guard let (stream, script) = open(argv[1], reading: true, source, argv[0]) else { return 1 }
        let handle: FileHandle
        switch stream {
        case .stdin: handle = FileHandle.standardInput
        case .file(let path):
            guard let h = FileHandle(forReadingAtPath: path) else { return 1 }
            handle = h
        case .stdout: return 1
        }
        let prompt = verbose > 0 && { if case .stdin = stream { return isatty(0) != 0 }; return false }()
        var errors = 0, line = 0
        var pending: [UInt8] = []
        func nextLine() -> [UInt8]? {
            while true {
                if let nl = pending.firstIndex(of: 10) {
                    let result = Array(pending[...nl])
                    pending.removeSubrange(...nl)
                    return result
                }
                let chunk = handle.availableData
                if chunk.isEmpty {
                    if pending.isEmpty { return nil }
                    defer { pending = [] }
                    return pending
                }
                pending += chunk
            }
        }
        while !allDone {
            if prompt { out("ttauth> ", newline: false); fflush(stdout) }
            guard var bytes = nextLine() else { break }
            line += 1
            if bytes.isEmpty || bytes[0] == UInt8(ascii: "#") { continue }
            if bytes.count >= 8192 || bytes.last != 10 {
                prefix(Source(name: script, line: line))
                err("line too long")
                errors += 1
                break
            }
            bytes.removeLast()
            let words = String(decoding: bytes, as: UTF8.self)
                .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\u{0B}" || $0 == "\u{0C}" })
                .map(String.init)
            errors += process(Source(name: script, line: line), words)
        }
        if case .file = stream { try? handle.close() }
        return errors
    }
}

nonisolated(unsafe) let instance = TtAuth()

func usage() -> Never {
    err("usage:  \(ToolLog.program) [-options ...] [command arg ...]")
    for line in ["", "where options include:",
                 "    -f authfilename                name of authority file to use",
                 "    -v                             turn on extra messages",
                 "    -q                             turn off extra messages",
                 "    -i                             ignore locks on authority file",
                 "    -b                             break locks on authority file",
                 "", "and commands have the following syntax:", ""] {
        err(line)
    }
    instance.printHelp(nil, toStdout: false)
    err("")
    for line in ["A dash may be used with the \"merge\" and \"source\" to read from the",
                 "standard input.  Commands beginning with \"n\" use numeric format.", ""] {
        err(line)
    }
    exit(1)
}

ToolLog.program = CommandLine.arguments.first ?? "ttauth"
let argv = CommandLine.arguments
var authFile: String?
var sourceName = "(stdin)"
var commandLine = ["source", "-"]
var i = 1
parsing: while i < argv.count {
    let arg = argv[i]
    if arg.hasPrefix("-") {
        for flag in arg.dropFirst() {
            switch flag {
            case "f":
                i += 1
                if i >= argv.count { usage() }
                authFile = argv[i]
            case "v": instance.verbose = 1
            case "q": instance.verbose = 0
            case "b": instance.breakLocks = true
            case "i": instance.ignoreLocks = true
            default: usage()
            }
        }
        i += 1
    } else {
        sourceName = "(argv)"
        commandLine = Array(argv[i...])
        if instance.verbose == -1 { instance.verbose = 0 }
        break parsing
    }
}
if instance.verbose == -1 { instance.verbose = isatty(1) != 0 ? 1 : 0 }
guard let path = authFile ?? TtAuthority.path else {
    err("\(ToolLog.program):  unable to generate an authority file name")
    exit(1)
}
if !instance.initialize(path) { exit(1) }
let status = instance.process(Source(name: sourceName, line: 1), commandLine)
_ = instance.finalize()
exit(status != 0 ? 1 : 0)
