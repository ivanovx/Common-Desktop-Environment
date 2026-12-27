import DtBuildCore
import Foundation

// MARK: The staging tree

/// build/root holds the installation as it will be on the system.
final class Stage {
    let root: String
    private(set) var count = 0
    init(root: String) { self.root = root }

    func path(_ installed: String) -> String { root + installed }

    func write(_ data: Data, to installed: String, mode: Int = 0o644) throws {
        let target = path(installed)
        try makeDirectory((target as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: target)
        guard fm.createFile(atPath: target, contents: data) else {
            throw Step(description: "cannot write \(target)")
        }
        try setMode(target, mode)
        count += 1
    }

    func write(_ text: String, to installed: String, mode: Int = 0o644) throws {
        try write(Data(text.utf8), to: installed, mode: mode)
    }

    func copy(_ source: String, to installed: String, mode: Int = 0o644) throws {
        try write(read(source), to: installed, mode: mode)
    }

    func link(_ installed: String, to target: String) throws {
        let at = path(installed)
        try makeDirectory((at as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: at)
        try fm.createSymbolicLink(atPath: at, withDestinationPath: target)
        count += 1
    }
}
