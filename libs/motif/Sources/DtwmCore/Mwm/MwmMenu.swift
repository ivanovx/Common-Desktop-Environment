import Foundation

public struct MwmMenu: Hashable, Sendable {
    public let name: String
    public let items: [MwmMenuItem]

    public init(name: String, items: [MwmMenuItem]) {
        self.name = name
        self.items = items
    }
}
