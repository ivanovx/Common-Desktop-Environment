import Foundation

public final class SessionStore: Sendable {
    public let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileURL: URL? = nil) {
        let defaultURL = UserHome.url
            .appendingPathComponent(".dtwm-swift", isDirectory: true)
            .appendingPathComponent("session.json")
        self.fileURL = fileURL ?? defaultURL
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    public func save(_ state: WmSessionState) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: .atomic)
    }

    public func load() throws -> WmSessionState? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        return try decoder.decode(WmSessionState.self, from: Data(contentsOf: fileURL))
    }
}
