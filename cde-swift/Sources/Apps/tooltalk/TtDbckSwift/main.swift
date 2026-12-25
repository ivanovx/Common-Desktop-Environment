// ttdbck: inspects and repairs the ToolTalk object database of a partition.
// Port of bin/dbck. The original reads the four NetISAM tables of
// <mountpoint>/TT_DB; rpc.ttdbserver-swift keeps the same records in
// <mountpoint>/TT_DB/tt-swift.json, so that is what is inspected here.
// Repairs go through the database server, as in the original
// (`_Tt_db_object`), so a running server never overwrites them.
//
// Differences from C:
//  - object keys are the text keys of the Swift store, not hex dumps;
//  - -I has nothing to rebuild (no ISAM indexes): it only checks that the
//    store can be read;
//  - -b also reports objects without access information or whose file
//    has no entry, which the JSON store can hold but ISAM could not;
//  - an argument ending in ".json" names a store directly (the server's
//    alternate store directory);
//  - "no errors found" is printed only when no spec was found bad (the
//    original counted only directories it could not open).

import Foundation
import ToolTalkCore
import ToolTalkSwift
import ToolTalkTools
#if canImport(Glibc)
import Glibc
#endif

let program = "ttdbck"

// MARK: - options (`Dbck_specoptions`)

struct Options {
    var directories: [String] = []
    var selFilename: String?
    var selKey: String?
    var selType: String?
    var diagBadform = false
    var diagExist = false
    var dispID = false
    var dispMand = false
    var dispProp = false
    var repairNetisam = false
    var repairType: String?
    var repairFilename: String?
    var repairDelete = false
    var debugLevel = 0

    var selecting: Bool { selFilename != nil || selKey != nil || selType != nil }
    var diagnosing: Bool { diagBadform || diagExist }
    var displaying: Bool { dispID || dispMand || dispProp }
    var repairing: Bool { repairType != nil || repairDelete || repairFilename != nil }

    func print() {
        var t = "Dbck_specoptions <\n\nDirectories:\n" + directories.joined(separator: "\n") + "\n\n"
        if let f = selFilename { t += "Select by filename: \(f)\n" }
        if let k = selKey { t += "Select by objid key:\(k)\n" }
        if let s = selType { t += "Select by type: \(s)\n" }
        if diagBadform { t += "Diagnose badly formed entities\n" }
        if diagExist { t += "Diagnose references to non-existent entities\n" }
        if dispID { t += "Display ids\n" }
        if dispMand { t += "Display mandatory data\n" }
        if dispProp { t += "Display properties and values data\n" }
        if repairNetisam { t += "Invoke NetISAM isrepair() function before inspecting\n" }
        if let r = repairType { t += "Repair by setting to type: \(r)\n" }
        if repairDelete { t += "Repair by deleting\n" }
        t += "Debugging printout level \(debugLevel)\n"
        if let r = repairFilename { t += "Repair by setting to file: \(r)\n" }
        err(t + ">")
    }
}

func usage() -> Never {
    err("Usage:\nttdbck [-f file] [-k objkey] [-t type] [-bx] \n[-impa] [-IZ] [-F newfilename] [-T newtype] [mountpoints]")
    exit(1)
}

func parseOptions() -> Options {
    var o = Options()
    var g = GetOpt(CommandLine.arguments, "vhf:k:t:bximpaIF:T:Zd:")
    while let c = g.next() {
        switch c {
        case "v": ToolVersion.print(program); exit(0)
        case "d": o.debugLevel = Int(g.argument ?? "") ?? 0
        case "f": o.selFilename = g.argument
        case "k": o.selKey = g.argument.map { TtObjectID.key(of: $0) }
        case "t": o.selType = g.argument
        case "b": o.diagBadform = true
        case "x": o.diagExist = true
        case "i": o.dispID = true
        case "m": o.dispMand = true
        case "p": o.dispProp = true
        case "a": o.dispID = true; o.dispMand = true; o.dispProp = true
        case "I": o.repairNetisam = true
        case "F": o.repairFilename = g.argument
        case "T": o.repairType = g.argument
        case "Z": o.repairDelete = true
        default: usage()
        }
    }
    o.directories = g.rest
    return o
}

// MARK: - the store (a read-only mirror of PartitionDatabase.State)

struct Store: Decodable {
    struct File: Decodable {
        var access: TtDatabaseAccess?
        var properties: [String: [Data]] = [:]
    }

    struct Object: Decodable {
        var file: String
        var access: TtDatabaseAccess?
        var properties: [String: [Data]] = [:]
    }

    var files: [String: File] = [:]
    var objects: [String: Object] = [:]
}

/// `Spec`: everything known about one object, or about a file (docoid).
final class Spec {
    let key: String
    var filename: String
    var type = ""
    let isFilespec: Bool
    var access: TtDatabaseAccess?
    var properties: [(name: String, values: [Data])]
    var fileHasEntry = true

    init(key: String, filename: String, isFilespec: Bool, access: TtDatabaseAccess?, properties: [String: [Data]]) {
        self.key = key
        self.filename = filename
        self.isFilespec = isFilespec
        self.access = access
        self.properties = properties.keys.sorted().map { ($0, properties[$0]!) }
    }

    func values(_ name: String) -> [Data]? { properties.first { $0.name == name }?.values }

    func printKey() { out("-----------\nobjkey:       \(key)") }

    func printMand() {
        if isFilespec { out("file: \(filename)") } else { out("type: \(type)\nfile: \(filename)") }
    }

    func printProps() {
        for p in properties {
            for (i, value) in p.values.enumerated() {
                let name = String(repeating: " ", count: max(0, 32 - p.name.count)) + p.name
                out("prop \(name)[\(i < 10 ? " " : "")\(i)] = \(Self.text(value))")
            }
        }
    }

    /// `_Tt_string::print`: printable bytes as they are, the rest escaped.
    static func text(_ value: Data) -> String {
        var s = ""
        for b in value {
            if b >= 0x20 && b < 0x7f && b != UInt8(ascii: "\\") { s.unicodeScalars.append(Unicode.Scalar(b)) }
            else if b == 0 && value.last == 0 { continue }
            else { s += String(format: "\\%03o", b) }
        }
        return s
    }
}

// MARK: - checking (`Spec::process_spec`)

struct Bad: OptionSet {
    let rawValue: Int
    static let noFile = Bad(rawValue: 1)
    static let noType = Bad(rawValue: 2)
    static let multiType = Bad(rawValue: 4)
    static let fileStat = Bad(rawValue: 8)
    static let type = Bad(rawValue: 0x10)
    static let typedFilespec = Bad(rawValue: 0x20)
    static let noAccess = Bad(rawValue: 0x40)
    static let noFileEntry = Bad(rawValue: 0x80)
}

nonisolated(unsafe) var badSpecs = 0

func shMatch(_ text: String, _ pattern: String) -> Bool { fnmatch(pattern, text, 0) == 0 }

/// The local part of "host:/path".
func localPart(_ file: String) -> String {
    guard let colon = file.firstIndex(of: ":"), !file[..<colon].contains("/") else { return file }
    return String(file[file.index(after: colon)...])
}

func process(_ s: Spec, _ o: Options, _ types: TtTypeDatabase?, repairs: inout [Spec]) {
    let typeList = s.values(TtDatabaseProtocol.typeProperty) ?? []
    s.type = typeList.count == 1 ? String(decoding: typeList[0].prefix { $0 != 0 }, as: UTF8.self) : ""
    let localPath = localPart(s.filename)

    if let f = o.selFilename, !shMatch(localPath, f) { return }
    if let t = o.selType, !shMatch(s.type, t) { return }
    if let k = o.selKey, s.key != k { return }

    var bad: Bad = []
    var savedErrno: Int32 = 0
    if o.diagBadform {
        if s.filename.isEmpty { bad.insert(.noFile) }
        switch typeList.count {
        case 0:
            if !s.isFilespec { bad.insert(.noType) } // docoids have no type
        case 1:
            if types?.otypes[s.type] == nil { bad.insert(.type) } else if s.isFilespec { bad.insert(.typedFilespec) }
        default:
            bad.insert(.multiType)
        }
        if !s.isFilespec {
            if s.access == nil { bad.insert(.noAccess) }
            if !s.fileHasEntry { bad.insert(.noFileEntry) }
        }
    }
    if o.diagExist && !s.filename.isEmpty && !s.filename.hasPrefix(":") {
        var st = stat()
        if stat(localPath, &st) == -1 {
            savedErrno = errno
            bad.insert(.fileStat)
        }
    }
    // A forward pointer may lack everything else.
    if s.values(TtDatabaseProtocol.forwardPointerProperty) != nil { bad = [] }

    guard !bad.isEmpty || !o.diagnosing else { return }
    if !bad.isEmpty { badSpecs += 1 }
    if o.displaying || !bad.isEmpty { s.printKey() }
    if o.dispMand { s.printMand() }
    if o.dispProp { s.printProps() }
    if bad.contains(.noFile) { out("Error: no file for spec.") }
    if bad.contains(.noType) { out("Error: no type for spec.") }
    if bad.contains(.type) { out("Error: \"\(s.type)\" is not an installed otype.") }
    if bad.contains(.multiType) { out("Error: spec has multiple values for type property.") }
    if bad.contains(.fileStat) { out("Error: \(s.filename): \(String(cString: strerror(savedErrno)))") }
    if bad.contains(.typedFilespec) { out("Error: \(s.filename): internal spec for file has an otype.") }
    if bad.contains(.noAccess) { out("Error: no access information for spec.") }
    if bad.contains(.noFileEntry) { out("Error: \(s.filename): spec's file has no entry in the database.") }
    // A filespec cannot be repaired.
    if !s.isFilespec && o.repairing { repairs.append(s) }
}

// MARK: - repairing (`Spec::repair_spec`)

func repair(_ s: Spec, partition: String, _ o: Options, _ client: TtDatabaseClient) {
    func fail(_ what: String, _ status: TtStatus) {
        err("ttdbck: error \(what) spec: \(status.message)")
    }
    let type = o.repairType ?? s.type
    let file = o.repairFilename.map { NetworkPath.make($0) } ?? s.filename
    let objid = TtObjectID.make(key: s.key, host: LocalHost.name, partition: partition)
    let access = (try? client.objectAccess(objid)) ?? s.access ?? TtDatabaseClient.me
    do {
        try client.removeObject(objid)
    } catch let result as TtDatabaseResult {
        switch result {
        case .noSuchObject, .noSuchProperty, .forwardPointer: break
        case .accessDenied: fail("destroying", .errAccess); return
        default: fail("destroying", .errDBAvail); return
        }
    } catch {
        fail("destroying", .errDBAvail)
        return
    }
    if o.repairDelete { return }
    let properties = s.properties
        .filter { $0.name != TtDatabaseProtocol.typeProperty && $0.name != TtDatabaseProtocol.modificationProperty }
        .filter { !$0.values.isEmpty } // theoretically impossible: dropped
        .map { TtDatabaseProperty($0.name, $0.values.map { [UInt8]($0) }) }
    do {
        try client.createObject(objid, file: file, otype: type, properties: properties, access: access)
        // The new object belongs to the caller: give it back its owner.
        try? client.setObjectAccess(objid, access)
    } catch {
        fail("creating", .errInternal)
    }
}

// MARK: - directories (`do_directories`, `process_directory`)

/// The store and partition named by a command line argument.
func locate(_ argument: String) -> (store: String, partition: String) {
    if argument.hasSuffix(".json") {
        let name = ((argument as NSString).lastPathComponent as NSString).deletingPathExtension
        return (argument, name == "root" ? "/" : "/" + name.replacingOccurrences(of: "%2F", with: "/"))
    }
    var directory = argument.hasSuffix("/") ? argument : argument + "/"
    if !directory.hasSuffix("TT_DB/") { directory += "TT_DB/" }
    let mount = ToolFiles.real((directory as NSString).deletingLastPathComponent + "/..")
    return (directory + "tt-swift.json", NetworkPath.locate(mount).mountPoint)
}

func processDirectory(_ argument: String, _ o: Options, _ types: TtTypeDatabase?) -> Bool {
    let (path, partition) = locate(argument)
    guard let data = FileManager.default.contents(atPath: path) else {
        err("ttdbck: open(\"\(path)\"): \(ToolLog.errnoText)")
        return false
    }
    let store: Store
    do { store = try JSONDecoder().decode(Store.self, from: data) } catch {
        err("ttdbck: \(path): the database cannot be read: \(error)")
        if o.repairNetisam { err("ttdbck: the store is not an index that -I could rebuild; restore it from a backup.") }
        return false
    }
    if o.repairNetisam && o.debugLevel > 0 { err("ttdbck: \(path): readable, nothing to rebuild.") }

    var specs: [Spec] = store.objects.keys.sorted().map { key in
        let object = store.objects[key]!
        let s = Spec(key: key, filename: object.file, isFilespec: false, access: object.access, properties: object.properties)
        s.fileHasEntry = store.files[object.file] != nil
        return s
    }
    specs += store.files.keys.sorted().map { file in
        Spec(key: file, filename: file, isFilespec: true, access: store.files[file]!.access,
             properties: store.files[file]!.properties)
    }
    var repairs: [Spec] = []
    for s in specs { process(s, o, types, repairs: &repairs) }
    if !repairs.isEmpty {
        do {
            let client = try TtDatabaseClient.on(LocalHost.name)
            for s in repairs { repair(s, partition: partition, o, client) }
        } catch {
            err("ttdbck: cannot reach the database server: \(TtStatus.errDBAvail.message)")
            return false
        }
    }
    return true
}

// MARK: - main

setlocale(LC_ALL, "")
ToolLog.program = program
let options = parseOptions()
if options.debugLevel >= 1 { options.print() }
if options.repairing && !options.selecting && !options.diagnosing {
    err("ttdbck: you must specify a selection [-fkt] option or a diagnosis [-bx] option\nif a repair [-FTZ] option is specified")
    exit(1)
}
var types: TtTypeDatabase?
if options.diagBadform {
    var problems: [String] = []
    let db = TtTypeDatabase.load(report: { problems.append($0) })
    if db.otypes.isEmpty && !problems.isEmpty {
        err("ttdbck: Cannot read types in database")
        exit(1)
    }
    types = db
}
var failures: Int32 = 0
for directory in options.directories.isEmpty ? ["."] : options.directories {
    if !processDirectory(directory, options, types) { failures += 1 }
}
// Not the UNIX way, but whoever runs ttdbck already suspects damage.
if failures == 0 && badSpecs == 0 { err("ttdbck: no errors found.") }
exit(failures)
