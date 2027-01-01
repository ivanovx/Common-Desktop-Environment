import DtSvcCore
import Foundation

/// The palettes of the system and of the user. Those in later directories
/// replace earlier ones; `~Name.dp` in the user's directory hides Name.
public struct PaletteStore: Sendable {
    public let systemDirectories: [String], userDirectory: String
    private let descriptionDirectories: [String], language: String

    private static let monochrome: Set<String> = ["BlackWhite", "WhiteBlack", "White", "Black"]
    private static let mark = "~", suffix = ".dp"

    /// `extraDirectories` is the resource paletteDirectories.
    public init(environment: Environment = ProcessInfo.processInfo.environment, extraDirectories: [String] = []) {
        let top = EDSPaths.installation(environment)
        systemDirectories = [top + "/palettes", EDSPaths.configuration(environment) + "/palettes"] + extraDirectories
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
