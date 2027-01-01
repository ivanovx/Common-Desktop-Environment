import MotifGraphics
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// What a file selection shows: the folders and the files of one directory
/// that match a pattern (the part of XmFileSelectionBox that knows no X11).
public struct FileListing: Equatable, Sendable {
    public var directory: String
    public var pattern: String
    public private(set) var folders: [String] = []
    public private(set) var files: [String] = []

    /// `filter` is "directory/pattern" as in the Filter field; a leading
    /// "~" is the home directory.
    public init(filter: String, home: String = NSHomeDirectory()) {
        var text = filter.trimmingCharacters(in: .whitespaces)
        if text == "~" || text.hasPrefix("~/") { text = home + text.dropFirst() }
        if text.isEmpty { text = FileManager.default.currentDirectoryPath + "/*" }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: text, isDirectory: &isDirectory), isDirectory.boolValue {
            directory = text
            pattern = "*"
        } else {
            directory = (text as NSString).deletingLastPathComponent
            pattern = (text as NSString).lastPathComponent
            if directory.isEmpty { directory = "/" }
            if pattern.isEmpty { pattern = "*" }
        }
        directory = (directory as NSString).standardizingPath
        read()
    }

    public var filter: String { (directory as NSString).appendingPathComponent(pattern) }

    /// The path of `name` in this directory.
    public func path(_ name: String) -> String {
        ((directory as NSString).appendingPathComponent(name) as NSString).standardizingPath
    }

    /// The listing of the folder `name` ("..": the parent) with the same pattern.
    public func entering(_ name: String) -> FileListing {
        FileListing(filter: (path(name) as NSString).appendingPathComponent(pattern))
    }

    public static func matches(_ name: String, _ pattern: String) -> Bool {
        fnmatch(pattern, name, 0) == 0
    }

    private mutating func read() {
        let fileManager = FileManager.default
        let names = ((try? fileManager.contentsOfDirectory(atPath: directory)) ?? []).sorted()
        folders = directory == "/" ? [] : [".."]
        files = []
        for name in names where !name.hasPrefix(".") {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path(name), isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                folders.append(name)
            } else if Self.matches(name, pattern) {
                files.append(name)
            }
        }
    }
}
