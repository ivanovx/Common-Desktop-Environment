import Foundation

/// The descriptions of the cursors in assets/icons/cursors.
public enum CursorSources {
    /// One line of a `.in` file of xcursorgen: "24 7 4 24x24/default.png [delay]".
    public struct Frame: Equatable {
        public var size: Int, x: Int, y: Int
        /// The drawing, "default" here.
        public var name: String
        public var delay: Int
    }

    public static func frames(_ text: String) -> [Frame] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let words = line.split(whereSeparator: \.isWhitespace)
            guard words.count >= 4, let size = Int(words[0]), let x = Int(words[1]), let y = Int(words[2]),
                  let file = words[3].split(separator: "/").last, file.hasSuffix(".png") else { return nil }
            return Frame(size: size, x: x, y: y, name: String(file.dropLast(4)), delay: words.count > 4 ? Int(words[4]) ?? 0 : 0)
        }
    }

    /// Other names of the cursors, from meson.build of the icon theme:
    /// `links += [[ 'wait', [ 'watch' ] ]]`. Alias -> cursor.
    public static func aliases(meson text: String) -> [String: String] {
        var result: [String: String] = [:]
        for block in text.components(separatedBy: "links += ").dropFirst() {
            let end = block.range(of: "]]")?.lowerBound ?? block.endIndex
            let names = block[..<end].split(separator: "'", omittingEmptySubsequences: false).enumerated()
                .filter { $0.offset % 2 == 1 }.map { String($0.element) }
            guard let cursor = names.first else { continue }
            for alias in names.dropFirst() { result[alias] = cursor }
        }
        return result
    }
}
