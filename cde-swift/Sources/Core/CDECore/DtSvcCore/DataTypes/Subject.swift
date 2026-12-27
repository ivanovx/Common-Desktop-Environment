import Foundation

/// What is asked about. Reads the file only when a criterion looks into it.
final class Subject {
    let path: String?
    let name: String?
    let status: stat?
    let link: String?
    private let buffer: [UInt8]?
    private var handle: Int32 = -1

    init(path: String) {
        self.path = path
        name = (path as NSString).lastPathComponent
        status = fileStatus(path) ?? linkStatus(path)
        link = linkStatus(path)?.kind == S_IFLNK ? try? FileManager.default.destinationOfSymbolicLink(atPath: path) : nil
        buffer = nil
    }

    init(buffer: [UInt8], name: String?) {
        path = nil
        self.name = name
        status = nil
        link = nil
        self.buffer = buffer
    }

    deinit { if handle >= 0 { close(handle) } }

    func bytes(at offset: Int, count: Int) -> [UInt8]? {
        if let buffer {
            let start = offset < 0 ? buffer.count + offset : offset
            return start >= 0 && start + count <= buffer.count ? Array(buffer[start..<start + count]) : nil
        }
        guard let path, let status, status.isRegular else { return nil }
        let start = offset < 0 ? Int(status.st_size) + offset : offset
        guard start >= 0, start + count <= Int(status.st_size) else { return nil }
        if handle < 0 { handle = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK) }
        guard handle >= 0 else { return nil }
        var result = [UInt8](repeating: 0, count: count)
        return pread(handle, &result, count, off_t(start)) == count ? result : nil
    }

    func has(mode letters: String) -> Bool {
        guard let status else { return path == nil }
        return letters.allSatisfy { letter in
            switch letter {
            case "f": status.isRegular
            case "d": status.isDirectory
            case "c": status.kind == S_IFCHR
            case "b": status.kind == S_IFBLK
            case "l": link != nil
            case "r": status.st_mode & 0o444 != 0
            case "w": status.st_mode & 0o222 != 0
            case "x": status.st_mode & 0o111 != 0
            case "u": status.st_mode & mode_t(S_ISUID) != 0
            case "g": status.st_mode & mode_t(S_ISGID) != 0
            default: false
            }
        }
    }

    func has(_ test: ContentTest) -> Bool {
        switch test.data {
        case .bytes(let expected): return bytes(at: test.offset, count: expected.count) == expected
        case .fileName(let name):
            guard let path, let status, status.isDirectory else { return false }
            return fileExists(path + "/" + name)
        case .never: return false
        }
    }

    func satisfies(_ criteria: DataCriteria) -> Bool {
        func matches(_ condition: Condition<Glob>?, _ text: String?) -> Bool {
            guard let condition else { return true }
            guard let text else { return false }
            return condition.evaluate { $0.matches(text) }
        }
        return (!criteria.isSynthetic || criteria.name == name)
            && matches(criteria.path, path ?? name) && matches(criteria.namePattern, name)
            && (criteria.mode.map { $0.evaluate(has(mode:)) } ?? true)
            && matches(criteria.linkPath, link) && matches(criteria.linkName, link.map { ($0 as NSString).lastPathComponent })
            && (criteria.content.map { $0.evaluate(has) } ?? true)
    }
}
