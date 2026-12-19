// dtdspmsg: prints a message of a catalog, for shell scripts.

import CNLTypes
import DtMessageText
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

func isOpen(_ catalog: nl_catd?) -> Bool { catalog != nil && Int(bitPattern: catalog) != -1 }

/// The message, or nil when the catalog does not have it.
func message(_ catalog: nl_catd?, _ set: Int32, _ number: Int32) -> [UInt8]? {
    guard let catalog, isOpen(catalog) else { return nil }
    // catgets gives back the pointer of the default when there is none.
    var none: CChar = 0
    guard let text = withUnsafePointer(to: &none, { pointer in
        let found = catgets(catalog, set, number, pointer)
        return found.map { UnsafePointer($0) } == pointer ? nil : found
    }) else { return nil }
    return Array(UnsafeBufferPointer(start: text, count: strlen(text))).map { UInt8(bitPattern: $0) }
}

func printBytes(_ bytes: [UInt8]) { fwrite(bytes, 1, bytes.count, stdout) }

func fail(_ number: Int32, _ text: String) -> Never {
    let messageSet: Int32 = 4
    printBytes((message(catopen("msgfac.cat", 0), messageSet, number) ?? Array(text.utf8)) + [10])
    exit(1)
}

setlocale(LC_ALL, "")
guard let request = MessageRequest(Array(CommandLine.arguments.dropFirst())) else {
    fail(1, "Usage: dtdspmsg [-s setno] <catname> <msgno> ['default' arg ... ]")
}
let found = message(catopen(request.catalog, 0), request.set, request.message)
let text = MessageText(found ?? Array(request.text.utf8), arguments: request.arguments.map { Array($0.utf8) },
                       hasEscapes: found == nil) { rest in
    rest.withUnsafeBytes { Int(mblen($0.bindMemory(to: CChar.self).baseAddress, $0.count)) }
}
printBytes(text.output)
switch text.failure {
case nil: exit(0)
case .mixedOrder: fail(2, "\nNone or all arguments must use %n$ format")
case .missingDollar: fail(3, "\n$ missing from %n$ format")
case .noArgument: fail(4, "\nInvalid argument index")
case .unknownConversion: exit(1)
}
