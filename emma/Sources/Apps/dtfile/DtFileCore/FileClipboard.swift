import Foundation

/// The files on the clipboard (or being dragged) in the formats other file
/// managers understand: `x-special/gnome-copied-files` carries copy/cut,
/// `text/uri-list` is the XDND standard, plain text gives the paths.
public struct FileClipboard: Equatable, Sendable {
    public var paths: [String]
    /// Cut: pasting moves the files.
    public var move: Bool

    public init(paths: [String], move: Bool) {
        self.paths = paths
        self.move = move
    }

    public static let gnomeTarget = "x-special/gnome-copied-files"
    public static let uriListTarget = "text/uri-list"
    public static let textTargets = ["UTF8_STRING", "text/plain;charset=utf-8", "text/plain", "STRING", "TEXT"]
    /// Offered targets, best first.
    public static var targets: [String] { [gnomeTarget, uriListTarget] + textTargets }

    public func data(for target: String) -> [UInt8]? {
        switch target {
        case Self.gnomeTarget:
            return Array(([move ? "cut" : "copy"] + paths.map(Self.uri)).joined(separator: "\n").utf8)
        case Self.uriListTarget:
            return Array(paths.map { Self.uri($0) + "\r\n" }.joined().utf8)
        case _ where Self.textTargets.contains(target):
            return Array(paths.joined(separator: "\n").utf8)
        default:
            return nil
        }
    }

    public static func parse(target: String, bytes: [UInt8]) -> FileClipboard? {
        var lines = String(decoding: bytes, as: UTF8.self).split(whereSeparator: { $0.isNewline || $0 == "\0" })
            .map(String.init)
        var move = false
        switch target {
        case gnomeTarget:
            guard let verb = lines.first, verb == "copy" || verb == "cut" else { return nil }
            move = verb == "cut"
            lines.removeFirst()
        case uriListTarget:
            lines.removeAll { $0.hasPrefix("#") }
        default:
            return nil
        }
        let paths = lines.compactMap(path)
        return paths.isEmpty ? nil : FileClipboard(paths: paths, move: move)
    }

    /// `file:///home/a%20b`; every byte outside the unreserved set is escaped.
    public static func uri(_ path: String) -> String {
        var result = "file://"
        for byte in path.utf8 {
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "/"), UInt8(ascii: "-"),
                 UInt8(ascii: "_"), UInt8(ascii: "."), UInt8(ascii: "~"):
                result.unicodeScalars.append(UnicodeScalar(byte))
            default:
                let hex = String(byte, radix: 16, uppercase: true)
                result += hex.count == 1 ? "%0\(hex)" : "%\(hex)"
            }
        }
        return result
    }

    /// The local path of a `file:` URI; nil for other schemes and hosts.
    public static func path(_ uri: String) -> String? {
        guard uri.lowercased().hasPrefix("file:") else { return nil }
        var rest = uri.dropFirst(5)
        if rest.hasPrefix("//") {
            rest = rest.dropFirst(2)
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            let host = String(rest[..<slash])
            guard host.isEmpty || host == "localhost" || host == ProcessInfo.processInfo.hostName else { return nil }
            rest = rest[slash...]
        }
        guard rest.hasPrefix("/"), let path = String(rest).removingPercentEncoding,
              !path.contains("\0") else { return nil }
        return path
    }
}
