import DtSvcCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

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
