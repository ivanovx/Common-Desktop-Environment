import Foundation

/// The page and the job of a printer that the print setup dialog changes
/// (PrinterBox.c, JobBox.c). The Xprint attributes of C are now the
/// options of CUPS, kept by `lpoptions` in ~/.cups/lpoptions.
public struct PrintSetup: Equatable, Sendable {
    /// `orientation-requested` (Portrait, Landscape, Reverse ...).
    public enum Orientation: Int, CaseIterable, Sendable {
        case portrait = 3, landscape = 4, reverseLandscape = 5, reversePortrait = 6

        public var label: String {
            switch self {
            case .portrait: "Portrait"
            case .landscape: "Landscape"
            case .reverseLandscape: "Reverse Landscape"
            case .reversePortrait: "Reverse Portrait"
            }
        }
    }

    /// `sides`: Simplex, Duplex (turn left to right), Tumble (turn top to bottom).
    public enum Plex: String, CaseIterable, Sendable {
        case simplex = "one-sided", duplex = "two-sided-long-edge", tumble = "two-sided-short-edge"

        public var label: String {
            switch self {
            case .simplex: "Simplex"
            case .duplex: "Duplex"
            case .tumble: "Tumble"
            }
        }
    }

    public var printer: String
    public var copies = 1
    public var orientation = Orientation.portrait
    public var plex = Plex.simplex
    /// A PageSize choice of the printer, or "" for the printer's default.
    public var pageSize = ""
    /// An InputSlot choice, or "" for "Auto-select".
    public var tray = ""
    /// Banner page (`job-sheets`).
    public var banner = false

    public init(printer: String) { self.printer = printer }

    /// What `lpoptions -p printer` prints: "copies=2 sides=one-sided ...".
    public init(printer: String, saved text: String) {
        self.init(printer: printer)
        let values = Self.values(text)
        if let text = values["copies"], let number = Int(text), number > 0 { copies = number }
        if let text = values["orientation-requested"], let number = Int(text), let value = Orientation(rawValue: number) { orientation = value }
        if let text = values["sides"], let value = Plex(rawValue: text) { plex = value }
        pageSize = values["PageSize"] ?? values["media"] ?? ""
        tray = values["InputSlot"] ?? ""
        if let sheets = values["job-sheets"] { banner = !sheets.hasPrefix("none") }
    }

    /// key=value words; a value may be in quotes.
    static func values(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var index = text.startIndex
        while index < text.endIndex {
            while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
            guard let equals = text[index...].firstIndex(of: "=") else { break }
            let key = String(text[index..<equals])
            var cursor = text.index(after: equals), value = ""
            if cursor < text.endIndex, text[cursor] == "'" || text[cursor] == "\"" {
                let quote = text[cursor]
                cursor = text.index(after: cursor)
                let end = text[cursor...].firstIndex(of: quote) ?? text.endIndex
                value = String(text[cursor..<end])
                cursor = end < text.endIndex ? text.index(after: end) : end
            } else {
                let end = text[cursor...].firstIndex(where: \.isWhitespace) ?? text.endIndex
                value = String(text[cursor..<end])
                cursor = end
            }
            result[key] = value
            index = cursor
        }
        return result
    }

    /// The command that keeps the setup for the user's later jobs.
    public var lpoptionsCommand: [String] {
        var words = ["lpoptions", "-p", printer, "-o", "copies=\(copies)", "-o", "orientation-requested=\(orientation.rawValue)",
                     "-o", "sides=\(plex.rawValue)", "-o", "job-sheets=\(banner ? "standard" : "none")"]
        if !pageSize.isEmpty { words += ["-o", "PageSize=\(pageSize)"] }
        if !tray.isEmpty { words += ["-o", "InputSlot=\(tray)"] }
        return words
    }

    /// `lp` with this setup for one job of `files`.
    public func lpCommand(_ files: [String]) -> [String] {
        ["lp", "-d", printer, "-n", "\(copies)"] + Array(lpoptionsCommand.dropFirst(5)) + ["--"] + files
    }
}
