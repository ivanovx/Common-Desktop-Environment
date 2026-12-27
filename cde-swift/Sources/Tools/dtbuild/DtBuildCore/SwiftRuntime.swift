import Foundation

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
