import Foundation

public struct WmSessionState: Codable, Sendable {
    public var version = 1
    public var currentWorkspace = 0
    public var windows: [WindowSessionState]

    public init(currentWorkspace: Int, windows: [WindowSessionState]) {
        self.currentWorkspace = currentWorkspace
        self.windows = windows
    }
}
