// A .desktop file: the Desktop Entry group and its Exec line.

public struct DesktopEntry: Equatable, Sendable {
    /// "org.kde.kate.desktop", with - for the folders above it.
    public let id: String
    public let path: String
    private let fields: [String: String]

    public init?(_ text: String, id: String, path: String) {
        guard let fields = KeyFile(text, groups: ["Desktop Entry"]).groups["Desktop Entry"] else { return nil }
        self.id = id
        self.path = path
        self.fields = fields
    }

    public func value(_ key: String) -> String? { fields[key].flatMap(KeyFile.unescape) }
    public func flag(_ key: String) -> Bool { fields[key]?.lowercased() == "true" }
    public func list(_ key: String) -> [String] { KeyFile.list(value(key) ?? "") }

    public var name: String { value("Name") ?? id }
    public var isApplication: Bool { fields["Type"] == "Application" }
    public var isHidden: Bool { flag("Hidden") }
    public var runsInTerminal: Bool { flag("Terminal") }

    /// The command of the entry. Field codes for files are replaced by
    /// `files`; an application that takes one file gets the first.
    public func arguments(files: [String] = []) -> [String] {
        guard let exec = fields["Exec"], let words = Self.words(exec) else { return [] }
        var result: [String] = []
        for word in words {
            switch word {
            case "%i":
                if let icon = value("Icon"), !icon.isEmpty { result += ["--icon", icon] }
            case "%F": result += files
            case "%U": result += files.map(Self.url)
            default:
                let expanded = expand(word, file: files.first)
                if !expanded.isEmpty { result.append(expanded) }
            }
        }
        return result
    }

    /// Whether the command takes files at all.
    public var takesFiles: Bool {
        guard let exec = fields["Exec"] else { return false }
        return ["%f", "%F", "%u", "%U"].contains { exec.contains($0) }
    }

    private func expand(_ word: String, file: String?) -> String {
        guard word.utf8.contains(UInt8(ascii: "%")) else { return word }
        var output = "", isCode = false
        for character in word {
            guard isCode else {
                if character == "%" { isCode = true } else { output.append(character) }
                continue
            }
            isCode = false
            switch character {
            case "%": output.append("%")
            case "c": output += name
            case "k": output += path
            case "f": output += file ?? ""
            case "u": output += file.map(Self.url) ?? ""
            default: break // %d, %D, %n, %N, %v, %m: deprecated, removed
            }
        }
        return output
    }

    /// The words of an Exec line; nil when a quote is not closed.
    static func words(_ exec: String) -> [String]? {
        var words: [String] = [], word = ""
        var quoted = false, escaped = false, started = false
        for character in exec {
            if escaped {
                word.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
                started = true
            } else if character == "\"" {
                quoted.toggle()
                started = true
            } else if !quoted, character == " " || character == "\t" {
                if started { words.append(word) }
                word = ""
                started = false
            } else {
                word.append(character)
                started = true
            }
        }
        if escaped { word.append("\\") }
        if started { words.append(word) }
        return quoted ? nil : words
    }

    public static func url(_ path: String) -> String {
        guard path.hasPrefix("/") else { return path }
        let hex = Array("0123456789ABCDEF".utf8)
        var bytes = Array("file://".utf8)
        for byte in path.utf8 {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "/"), UInt8(ascii: "-"),
                 UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"): bytes.append(byte)
            default: bytes += [UInt8(ascii: "%"), hex[Int(byte >> 4)], hex[Int(byte & 15)]]
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
