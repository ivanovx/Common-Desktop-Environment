// The shared MIME database (mime/globs2, mime/subclasses): the type of a
// file by its name. Read when a file is opened and then forgotten.

import Foundation

public struct MimeTypes: Sendable {
    private struct Glob: Sendable {
        let weight: Int
        let type: String
        let isCaseSensitive: Bool
    }

    private var literals: [String: Glob] = [:]
    /// "*.tar.gz" by ".tar.gz".
    private var suffixes: [String: Glob] = [:]
    private var patterns: [(pattern: String, glob: Glob)] = []
    private var parents: [String: [String]] = [:]

    public init(globs: [String], subclasses: [String] = []) {
        globs.forEach { read(globs: $0) }
        for line in subclasses.flatMap({ $0.split(separator: "\n") }) {
            let words = line.split(separator: " ")
            if words.count == 2 { parents[String(words[0]), default: []].append(String(words[1])) }
        }
    }

    public init(directories: BaseDirectories = BaseDirectories()) {
        func texts(_ name: String) -> [String] {
            directories.data.compactMap { FileManager.default.contents(atPath: $0 + "/mime/" + name) }
                .map { String(decoding: $0, as: UTF8.self) }
        }
        self.init(globs: texts("globs2"), subclasses: texts("subclasses"))
    }

    /// `weight:type:glob[:flags]`; the first file is the more important one.
    private mutating func read(globs text: String) {
        for line in text.split(separator: "\n") where line.first != "#" {
            let words = line.split(separator: ":", maxSplits: 3, omittingEmptySubsequences: false)
            guard words.count >= 3, let weight = Int(words[0]) else { continue }
            let pattern = String(words[2])
            guard pattern != "__NOGLOBS__" else { continue }
            let glob = Glob(weight: weight, type: String(words[1]),
                            isCaseSensitive: words.count > 3 && words[3].split(separator: ",").contains("cs"))
            func isSpecial(_ text: Substring) -> Bool { text.contains { "*?[".contains($0) } }
            if pattern.first == "*", !isSpecial(pattern.dropFirst()) {
                keep(glob, as: String(pattern.dropFirst()), in: &suffixes)
            } else if isSpecial(pattern[...]) {
                patterns.append((pattern, glob))
            } else {
                keep(glob, as: pattern, in: &literals)
            }
        }
    }

    private func keep(_ glob: Glob, as name: String, in table: inout [String: Glob]) {
        let key = glob.isCaseSensitive ? name : name.lowercased()
        if let old = table[key], old.weight >= glob.weight { return }
        table[key] = glob
    }

    /// The type of the file called `name`; nil when its name does not tell.
    public func type(ofName name: String) -> String? {
        let lower = name.lowercased()
        func find(_ table: [String: Glob], _ exact: String, _ folded: String) -> Glob? {
            // A case sensitive glob ("*.C", C++) is there under its own name.
            table[exact] ?? table[folded].flatMap { $0.isCaseSensitive ? nil : $0 }
        }
        if let glob = find(literals, name, lower) { return glob.type }
        // Every suffix, the longest first: the longest match of the highest
        // weight is the type.
        var best: Glob?
        var rest = name[...], folded = lower[...]
        while !rest.isEmpty, !folded.isEmpty {
            if let glob = find(suffixes, String(rest), String(folded)), glob.weight > best?.weight ?? -1 { best = glob }
            rest = rest.dropFirst()
            folded = folded.dropFirst()
        }
        for (pattern, glob) in patterns where glob.weight > best?.weight ?? -1 {
            if fnmatch(pattern, glob.isCaseSensitive ? name : lower, 0) == 0 { best = glob }
        }
        return best?.type
    }

    /// `type` and what it is a kind of, nearest first: text/x-python is
    /// also text/plain.
    public func ancestry(_ type: String) -> [String] {
        var result = [type], index = 0
        while index < result.count {
            for parent in parents[result[index]] ?? [] where !result.contains(parent) { result.append(parent) }
            index += 1
        }
        if type.hasPrefix("text/"), !result.contains("text/plain") { result.append("text/plain") }
        return result
    }
}
