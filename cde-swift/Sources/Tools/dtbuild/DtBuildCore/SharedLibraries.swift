import Foundation

/// What a 64-bit little-endian ELF file asks of the dynamic linker.
public struct ELFDynamic: Equatable {
    /// DT_NEEDED, in the order of the file.
    public var needed: [String] = []
    /// DT_RUNPATH, or the older DT_RPATH; nil if the file has neither.
    public var runPath: String?

    /// nil if `data` is not such a file; a static program has nothing needed.
    public init?(_ data: Data) {
        let bytes = [UInt8](data)
        func number(_ at: Int, _ size: Int) -> Int? {
            guard at >= 0, at <= bytes.count - size else { return nil }
            var value: UInt64 = 0
            for i in 0..<size { value |= UInt64(bytes[at + i]) << UInt64(8 * i) }
            return Int(exactly: value)
        }
        guard bytes.starts(with: [0x7f, 0x45, 0x4c, 0x46, 2, 1]),
              let table = number(32, 8), let entry = number(54, 2), let count = number(56, 2),
              table <= bytes.count, entry >= 56 else { return nil }

        var loads: [(address: Int, offset: Int, size: Int)] = []
        var dynamic: (offset: Int, size: Int)?
        for i in 0..<count {
            let at = table + i * entry
            guard let type = number(at, 4), let offset = number(at + 8, 8),
                  let address = number(at + 16, 8), let size = number(at + 32, 8) else { return nil }
            if type == 1 { loads.append((address, offset, size)) }
            if type == 2 { dynamic = (offset, size) }
        }
        guard let dynamic else { return }

        var names: [Int] = [], path: Int?, oldPath: Int?, strings: Int?
        for i in 0..<(min(dynamic.size, bytes.count) / 16) {
            guard dynamic.offset <= bytes.count, let tag = number(dynamic.offset + i * 16, 8), tag != 0 else { break }
            // Some values (flags) do not fit an Int; none of those is used here.
            guard let value = number(dynamic.offset + i * 16 + 8, 8) else { continue }
            switch tag {
            case 1: names.append(value)
            case 5: strings = value
            case 15: oldPath = value
            case 29: path = value
            default: break
            }
        }
        guard let strings,
              let load = loads.first(where: { strings >= $0.address && strings - $0.address < $0.size }),
              load.offset <= bytes.count else { return nil }
        let start = strings - load.address + load.offset
        func string(_ offset: Int) -> String? {
            guard start <= bytes.count, offset < bytes.count - start else { return nil }
            return String(decoding: bytes[(start + offset)...].prefix { $0 != 0 }, as: UTF8.self)
        }
        needed = names.compactMap(string)
        runPath = (path ?? oldPath).flatMap(string)
    }
}

/// The libraries of the Swift runtime that a set of programs needs.
public enum SwiftRuntime {
    /// Names, sorted, of the files in `directory` that `programs` need,
    /// directly or through one another. Libraries that are not there belong
    /// to the system and are left out.
    public static func libraries(for programs: [String], in directory: String) -> [String] {
        var found: Set<String> = []
        var queue = programs
        while let path = queue.popLast() {
            guard let data = FileManager.default.contents(atPath: path), let elf = ELFDynamic(data) else { continue }
            for name in elf.needed where !found.contains(name) {
                let library = directory + "/" + name
                guard FileManager.default.fileExists(atPath: library) else { continue }
                found.insert(name)
                queue.append(library)
            }
        }
        return found.sorted()
    }

    /// The directory of the runtime, from `swift -print-target-info`.
    public static func directory(targetInfo: Data) -> String? {
        let info = (try? JSONSerialization.jsonObject(with: targetInfo)) as? [String: Any]
        let paths = info?["paths"] as? [String: Any]
        return (paths?["runtimeLibraryPaths"] as? [String])?.first
    }
}
