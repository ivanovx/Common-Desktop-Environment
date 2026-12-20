// Palettes and the files they live in (ColorFile.c, ColorMain.c).

import DtSvcCore
import Foundation

public typealias RGB = MotifColorCalculation.RGB

public extension MotifColorCalculation.RGB {
    /// `#RGB` with 1 to 4 digits for each colour.
    init?(hex text: String) {
        let digits = Array(text.dropFirst())
        guard text.hasPrefix("#"), [3, 6, 9, 12].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        let count = digits.count / 3
        let parts = (0..<3).compactMap { UInt16(String(digits[$0 * count..<($0 + 1) * count]), radix: 16) }
        // As XParseColor does: the digits are the high bits.
        let shift = 16 - 4 * count
        self.init(red: parts[0] << shift, green: parts[1] << shift, blue: parts[2] << shift)
    }

    var hex: String { String(format: "#%04x%04x%04x", Int(red), Int(green), Int(blue)) }
}

/// The eight background colours of a desktop.
public struct Palette: Equatable, Sendable {
    public static let colorCount = 8
    /// For a line that is missing or is no colour.
    public static let fallback = RGB(red: 0x7200, green: 0x9f00, blue: 0xff00)
    static let maximumFileSize = 1024

    /// The file name without ".dp".
    public var name: String
    public var colors: [RGB]

    public init(name: String, colors: [RGB]) {
        self.name = name
        self.colors = Array((colors + Array(repeating: Self.fallback, count: Self.colorCount)).prefix(Self.colorCount))
    }

    /// Nil when the text has nothing of a palette.
    public init?(name: String, text: String) {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let colors = lines.prefix(Self.colorCount).map { RGB(hex: $0) }
        guard colors.contains(where: { $0 != nil }) else { return nil }
        self.init(name: name, colors: colors.map { $0 ?? Self.fallback })
    }

    public var fileName: String { name + ".dp" }
    public var text: String { colors.map { $0.hex + "\n" }.joined() }
}

/// The palettes of the system and of the user. Those in later directories
/// replace earlier ones; `~Name.dp` in the user's directory hides Name.
public struct PaletteStore: Sendable {
    public let systemDirectories: [String], userDirectory: String
    private let descriptionDirectories: [String], language: String

    private static let monochrome: Set<String> = ["BlackWhite", "WhiteBlack", "White", "Black"]
    private static let mark = "~", suffix = ".dp"

    /// `extraDirectories` is the resource paletteDirectories.
    public init(environment: Environment = ProcessInfo.processInfo.environment, extraDirectories: [String] = []) {
        let top = CDEPaths.installation(environment)
        systemDirectories = [top + "/palettes", CDEPaths.configuration(environment) + "/palettes"] + extraDirectories
        descriptionDirectories = [top + "/share/palettes"] + systemDirectories
        userDirectory = environment.home + "/.dt/palettes"
        language = environment.nonEmpty("LANG") ?? "C"
    }

    public func load(showsMonochrome: Bool = false) -> [Palette] {
        var found: [String: Palette] = [:]
        func add(_ directory: String) {
            for name in Self.names(in: directory) {
                if let palette = Self.read(name, in: directory) { found[name] = palette }
            }
        }
        systemDirectories.forEach(add)
        for name in Self.names(in: userDirectory, marked: true) { found[name] = nil }
        if !showsMonochrome { Self.monochrome.forEach { found[$0] = nil } }
        add(userDirectory)
        return found.values.sorted { $0.name < $1.name }
    }

    private static func names(in directory: String, marked: Bool = false) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? [])
            .filter { $0.hasSuffix(suffix) && $0.hasPrefix(mark) == marked }
            .map { String($0.dropFirst(marked ? mark.count : 0).dropLast(suffix.count)) }
            .filter { !$0.isEmpty }
    }

    private static func read(_ name: String, in directory: String) -> Palette? {
        guard let data = FileManager.default.contents(atPath: "\(directory)/\(name)\(suffix)"),
              data.count < Palette.maximumFileSize else { return nil }
        return Palette(name: name, text: String(decoding: data, as: UTF8.self))
    }

    /// What the list calls the palettes: `Palettes*Alpine.desc: text` in
    /// `desc.<language>`, and `desc.palettes` of the user.
    public func titles() -> [String: String] {
        let parts = LocaleParts(language)
        var result: [String: String] = [:]
        func add(_ path: String) -> Bool {
            guard let data = FileManager.default.contents(atPath: path) else { return false }
            for entry in ResourceEntries(String(decoding: data, as: UTF8.self) + "\n").entries {
                guard entry.tag.hasPrefix("Palettes*"), entry.tag.hasSuffix(".desc") else { continue }
                result[String(entry.tag.dropFirst("Palettes*".count).dropLast(".desc".count))] = entry.value
            }
            return true
        }
        for directory in descriptionDirectories {
            _ = [language, parts.language, "C"].first { add("\(directory)/desc.\($0)") }
        }
        _ = add(userDirectory + "/desc.palettes")
        return result
    }

    public func save(_ palette: Palette) throws {
        try FileManager.default.createDirectory(atPath: userDirectory, withIntermediateDirectories: true)
        try Data(palette.text.utf8).write(to: URL(fileURLWithPath: userDirectory + "/" + palette.fileName), options: .atomic)
    }

    public func delete(_ name: String) throws {
        let own = "\(userDirectory)/\(name)\(Self.suffix)"
        if FileManager.default.fileExists(atPath: own) { try FileManager.default.removeItem(atPath: own) }
        guard systemDirectories.contains(where: { FileManager.default.fileExists(atPath: "\($0)/\(name)\(Self.suffix)") }) else { return }
        try FileManager.default.createDirectory(atPath: userDirectory, withIntermediateDirectories: true)
        try Data().write(to: URL(fileURLWithPath: "\(userDirectory)/\(Self.mark)\(name)\(Self.suffix)"))
    }

    // MARK: names

    public enum NameProblem: Equatable, Sendable { case empty, tooLong, badCharacter }
    public static let maximumNameLength = 10

    public static func problem(withName name: String) -> NameProblem? {
        if name.isEmpty { return .empty }
        if name.contains(where: { $0.isWhitespace || "*:()[]{}<>!|\"/\\~".contains($0) }) { return .badCharacter }
        return name.count > maximumNameLength ? .tooLong : nil
    }
}

/// How many colours the desktop takes (resource `colorUse`).
public enum ColorUse: String, CaseIterable, Sendable {
    case high = "HIGH_COLOR", medium = "MEDIUM_COLOR", low = "LOW_COLOR", blackWhite = "B_W", standard = "DEFAULT"

    public init(resource: String?) { self = resource.flatMap { ColorUse(rawValue: $0.uppercased()) } ?? .standard }

    public var title: String {
        switch self {
        case .high: "More Colors for Desktop"
        case .medium: "More Colors for Applications"
        case .low: "Most Colors for Applications"
        case .blackWhite: "Black and White"
        case .standard: "Default"
        }
    }

    /// Colours of the palette in use. The colour server takes medium by default.
    public var colorCount: Int {
        switch self {
        case .high: 8
        case .medium, .standard: 4
        case .low, .blackWhite: 2
        }
    }

    /// The colour that windows get.
    public var primary: Int { self == .high ? 4 : 1 }
}

public enum ColorResources {
    /// What OK writes. Programs without dynamic colours read the last two.
    public static func text(_ palette: Palette, use: ColorUse, screen: Int, writesColors: Bool) -> String {
        var text = "*\(screen)*ColorPalette: \(palette.fileName)\n"
        guard writesColors else { return text }
        let background = palette.colors[use.primary]
        text += "*background: \(background.hex.uppercased())\n"
        text += "*foreground: \(MotifColorCalculation.derive(from: background).foreground.hex.uppercased())\n"
        return text
    }

    public static func text(_ use: ColorUse, screen: Int) -> String { "*\(screen)*ColorUse: \(use.rawValue)\n" }
}

/// A colour as the editor shows it: hue 0-359, the others 0-1.
public struct HSV: Equatable, Sendable {
    public var hue: Double, saturation: Double, value: Double

    public init(hue: Double, saturation: Double, value: Double) {
        (self.hue, self.saturation, self.value) = (hue, saturation, value)
    }

    public init(_ color: RGB) {
        let r = Double(color.red) / 65535, g = Double(color.green) / 65535, b = Double(color.blue) / 65535
        let top = max(r, g, b), spread = top - min(r, g, b)
        value = top
        saturation = top > 0 ? spread / top : 0
        guard spread > 0 else { hue = 0; return }
        let sixth = top == r ? (g - b) / spread : top == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
        hue = (sixth < 0 ? sixth + 6 : sixth) * 60
    }

    public var rgb: RGB {
        func channel(_ offset: Double) -> UInt16 {
            let k = (offset + hue / 60).truncatingRemainder(dividingBy: 6)
            return UInt16(((value - value * saturation * max(0, min(k, 4 - k, 1))) * 65535).rounded())
        }
        return RGB(red: channel(5), green: channel(3), blue: channel(1))
    }
}
