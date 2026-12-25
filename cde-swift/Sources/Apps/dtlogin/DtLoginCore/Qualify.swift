// Порт на dtlogin/qualify.c
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Връща пълното име на първия четим файл `filename` в списъка `searchPath`
/// (директории, разделени с ':'), или nil, ако няма такъв.
/// Празен елемент в пътя значи корен, както в C версията ("" -> "/filename").
public func qualifyWithFirst(_ filename: String, searchPath: String) -> String? {
    for dir in searchPath.split(separator: ":", omittingEmptySubsequences: false) {
        let candidate = "\(dir)/\(filename)"
        let fd = open(candidate, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return candidate
        }
    }
    return nil
}
