import Foundation

/// Options of dthello. What is nil comes from the resources (class Dthello).
public struct HelloOptions: Equatable, Sendable {
    public static let maximumFiles = 5, defaultTimeout = 240
    public static let defaultText = "Starting the\nCommon Desktop Environment\n\n"

    public var display: String?, background: String?, foreground: String?, font: String?, string: String?
    public var timeout: Int?
    public var files: [String] = []
    /// Messages for standard error.
    public private(set) var warnings: [String] = []

    /// Nil for an unknown option: the caller shows the usage.
    public init?(_ arguments: [String], program: String = "dthello") {
        var rest = arguments[...]
        while let option = rest.popFirst() {
            guard ["-display", "-bground", "-fground", "-font", "-fnt", "-string", "-timeout", "-file"].contains(option),
                  let value = rest.popFirst() else { return nil }
            switch option {
            case "-display": display = value
            case "-bground": background = value
            case "-fground": foreground = value
            case "-string": string = value
            case "-timeout":
                timeout = Int(value).flatMap { $0 > 0 ? $0 : nil }
                if timeout == nil {
                    warnings.append("\(program): timeout must be positive")
                    timeout = Self.defaultTimeout
                }
            case "-file":
                if files.count < Self.maximumFiles { files.append(value) } else {
                    warnings.append("\(program): Maximum of \(Self.maximumFiles) files allowed, skipping \(value)")
                }
            default: font = value
            }
        }
    }

    public static func usage(_ program: String) -> String {
        """
        usage: \(program) [-display <display>] [-bground <color>] [-fground <color>]
        \t[-font <font>] [-string <message>] [-timeout <seconds>] [-file <name>]

        """
    }
}

/// The lines of the message: those of the string, then those of the files.
public enum HelloText {
    public static let maximumColumns = 160

    public static func lines(string: String, files: [String], maximum: Int) -> [String] {
        // The string may have "\n" as two characters, from a resource file.
        var lines = string.replacingOccurrences(of: "\\n", with: "\n").components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        for file in files {
            var new = file.components(separatedBy: "\n")
            if new.last == "" { new.removeLast() }
            lines += new.map { String($0.drop { $0 == " " || $0 == "\t" }.prefix(maximumColumns)) }
        }
        return Array(lines.prefix(max(0, maximum)))
    }
}

/// Sizes for the three classes of screen (`_DtGetDisplayResolution`).
public struct HelloMetrics: Equatable, Sendable {
    public var fontSize: Double, offset: Int, box: Int

    public init(screenWidth: Int) {
        self = screenWidth <= 800 ? .init(17, 25, 4) : screenWidth < 1176 ? .init(21, 50, 6) : .init(28, 125, 8)
    }

    private init(_ fontSize: Double, _ offset: Int, _ box: Int) { (self.fontSize, self.offset, self.box) = (fontSize, offset, box) }

    /// The size in an XLFD ("-dt-interface user-medium-r-normal-l*-*-*-*...")
    /// or a plain number; nil keeps the default.
    public static func size(ofFont name: String) -> Double? {
        if let number = Double(name) { return number > 0 ? number : nil }
        let fields = name.split(separator: "-", omittingEmptySubsequences: false)
        guard fields.count > 8 else { return nil }
        if let pixels = Double(fields[7]), pixels > 0 { return pixels }
        return Double(fields[8]).flatMap { $0 > 0 ? $0 * 100 / 720 : nil }
    }
}
