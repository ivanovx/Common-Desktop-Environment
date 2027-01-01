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
