import Foundation

public struct MwmKeyBinding: Hashable, Sendable {
    public let key: String
    public let modifiers: UInt32
    public let contexts: MwmContext
    public let action: MwmAction
}
