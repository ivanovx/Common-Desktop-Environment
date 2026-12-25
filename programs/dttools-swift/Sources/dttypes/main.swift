// dttypes: lists the records of the action and data type database
// (util/dttypes/dttypes.c). The C program read the database that libDtSvc
// had mapped into memory; this one reads the .dt files on the database
// path, as every Swift program does. Options and output are those of C.

import DtSvcCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

func usage() -> Never {
    FileHandle.standardError.write(Data("""
    usage:  dttypes [-help]
    \tdttypes [-type filename]
    \tdttypes [-db database] [-w [rec_name regexp] [fld_name regexp]
    \t\t\t[fld_value regexp]]
    \t\t[-l [rec_name] [rec_info] [fld_name regexp] [fld_value]]

    """.utf8))
    exit(1)
}

/// A POSIX basic regular expression, as regcomp(…, 0) in C.
final class Pattern {
    private var regex = regex_t()
    init(_ source: String?) {
        guard regcomp(&regex, source ?? "^.*", 0) == 0 else {
            FileHandle.standardError.write(Data("error in regular expression \(source ?? "(NULL)")\n".utf8))
            exit(1)
        }
    }
    deinit { regfree(&regex) }
    func matches(_ text: String) -> Bool { regexec(&regex, text, 0, nil, 0) == 0 }
}

struct Query {
    var database: String?
    var recordName: String?, fieldName: String?, fieldValue: String?
    /// fld_name with a pattern in -l: only those fields are shown.
    var shownField: String?
    var info = false, name = false, fields = false, values = false
}

var query = Query()
enum State { case none, whereClause, list }
var state = State.none
var arguments = Array(CommandLine.arguments.dropFirst())[...]
let keywords: Set<String> = ["fld_value", "fld_name", "rec_name", "rec_info"]
var bad = false

var reader = DatabaseReader(kinds: DesktopDatabase.kinds, environment: ProcessInfo.processInfo.environment)
for file in DatabasePath.files(in: DatabasePath.directories()) { reader.read(file: file) }
let records = reader.records

func value(_ word: String) -> String? {
    guard let next = arguments.popFirst() else { bad = true; return nil }
    return next
}

while let word = arguments.popFirst() {
    switch (word, state) {
    case ("-db", _):
        guard let name = value(word) else { break }
        guard DesktopDatabase.kinds.contains(name) else {
            FileHandle.standardError.write(Data("Invalid DataBase\n".utf8))
            exit(1)
        }
        query.database = name
    case ("-w", _): state = .whereClause
    case ("-l", _): state = .list
    case ("rec_info", .list): query.info = true
    case ("rec_name", .whereClause): query.recordName = value(word)
    case ("rec_name", .list): query.name = true
    case ("fld_name", .whereClause): query.fieldName = value(word)
    case ("fld_name", .list):
        query.fields = true
        if let next = arguments.first, !keywords.contains(next) { query.shownField = arguments.popFirst() }
    case ("fld_value", .whereClause), ("all", .whereClause): query.fieldValue = value(word)
    case ("fld_value", .list): query.values = true
    case ("all", .list): (query.info, query.name, query.fields, query.values) = (true, true, true, true)
    case ("-type", _):
        guard let file = value(word) else { break }
        let type = DesktopDatabase.load().dataTypes.type(ofFile: file)
        print("\(file) is of type \(type)")
        query.recordName = type + "$"
        query.database = "DATA_ATTRIBUTES"
        (query.info, query.name, query.fields, query.values) = (true, true, true, true)
    case ("-help", _): usage()
    case ("rec_info", .whereClause):
        FileHandle.standardError.write(Data("rec_info is not used with -w\n".utf8)); bad = true
    default:
        FileHandle.standardError.write(Data("Arg = \(word)\n".utf8)); bad = true
    }
}
if bad { usage() }

if !(query.info || query.fields || query.values || query.name) {
    (query.info, query.name, query.fields, query.values) = (true, true, true, true)
}
if query.info || query.fields || query.values { query.name = true }

func list(_ kind: String) {
    let recordPattern = Pattern(query.recordName), fieldPattern = Pattern(query.fieldName)
    let valuePattern = Pattern(query.fieldValue), shown = Pattern(query.shownField)
    // A record is listed when its name matches and one of its fields has a
    // matching name and value.
    let chosen = records.filter { record in
        record.kind == kind && recordPattern.matches(record.name)
            && record.fields.contains { fieldPattern.matches($0.name) && valuePattern.matches($0.value) }
    }
    for record in chosen {
        if query.info || (query.name && (query.fields || query.values)) {
            print("=============== \(record.name) ===============")
        } else if query.name {
            print(record.name)
        }
        if query.info { print("loaded from \(record.file)") }
        for field in record.fields {
            if query.shownField != nil {
                if shown.matches(field.name) { print("\t\(field.name) :\t\(field.value)") }
            } else {
                var line = ""
                if query.fields { line += "\t" + field.name }
                if query.values { line += " :\t" + field.value }
                if !line.isEmpty { print(line) }
            }
        }
    }
}

if let name = query.database {
    list(name)
} else {
    for name in ["DATA_CRITERIA", "DATA_ATTRIBUTES", "ACTION"] {
        print("--------------------- \(name) ----------------")
        list(name)
    }
}
