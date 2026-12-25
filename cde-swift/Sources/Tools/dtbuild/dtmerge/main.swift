// dtmerge: merge [-bs] [-lang language] [-dfile Default.tmsg] Primary.tmsg
// < File.nls > File (programs/localized/util/merge.c). The C program ran
// gencat and catgets; this one reads the .tmsg files itself.

import DtBuildCore
import Foundation

var primaryPath: String?, defaultPath: String?
var words = Array(CommandLine.arguments.dropFirst())[...]
while let word = words.popFirst() {
    switch word {
    case "-bs": break                       // ignored by the C program too
    case "-lang": _ = words.popFirst()      // the files are read as UTF-8
    case "-dfile": defaultPath = words.popFirst()
    default: if !word.isEmpty { primaryPath = word }
    }
}

func fatal(_ text: String) -> Never {
    FileHandle.standardError.write(Data("*** Fatal: \(text)\n".utf8))
    exit(1)
}

guard let primaryPath else { fatal("Usage: merge [-lang language][-dfile Default.tmsg] Primary.tmsg < File.nls > File") }

func source(_ path: String?) -> MessageSource? {
    guard let path else { return nil }
    guard let data = FileManager.default.contents(atPath: path) else { return nil }
    return MessageSource(String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self))
}

let primary = source(primaryPath), fallback = source(defaultPath)
if primary == nil && fallback == nil { fatal("Can't open message files.") }
let input = FileHandle.standardInput.readDataToEndOfFile()
let template = String(data: input, encoding: .utf8) ?? String(decoding: input, as: UTF8.self)
do {
    let text = try MessageMerge.merge(template, primary: primary, fallback: fallback) { number in
        FileHandle.standardError.write(Data("*** Error: Missing message #\(number)\n".utf8))
    }
    FileHandle.standardOutput.write(Data(text.utf8))
} catch {
    fatal("\(error)")
}
