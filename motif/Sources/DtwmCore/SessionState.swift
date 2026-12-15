import Foundation

public struct WindowSessionState: Codable, Sendable {
    public let clientIdentifier: String
    public let title: String
    public let command: [String]
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int
    public let workspace: Int?
    public let occupiedWorkspaces: [Int]?
    public let minimized: Bool
    public let maximized: Bool

    public init(
        clientIdentifier: String,
        title: String,
        command: [String],
        x: Int,
        y: Int,
        width: Int,
        height: Int,
        workspace: Int?,
        occupiedWorkspaces: [Int]? = nil,
        minimized: Bool,
        maximized: Bool
    ) {
        self.clientIdentifier = clientIdentifier
        self.title = title
        self.command = command
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.workspace = workspace
        self.occupiedWorkspaces = occupiedWorkspaces
        self.minimized = minimized
        self.maximized = maximized
    }
}

public struct WmSessionState: Codable, Sendable {
    public var version = 1
    public var currentWorkspace = 0
    public var windows: [WindowSessionState]

    public init(currentWorkspace: Int, windows: [WindowSessionState]) {
        self.currentWorkspace = currentWorkspace
        self.windows = windows
    }
}

public final class SessionStore: Sendable {
    public let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(fileURL: URL? = nil) {
        let defaultURL = FileManager.default.homeDirectoryForCurrentUser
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
