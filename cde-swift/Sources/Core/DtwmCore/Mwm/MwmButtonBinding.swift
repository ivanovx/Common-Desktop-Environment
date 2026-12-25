import Foundation

public struct MwmButtonBinding: Hashable, Sendable {
    public let button: Int
    public let modifiers: UInt32
    public let contexts: MwmContext
    public let kind: MwmButtonEvent
    public let action: MwmAction

    public var onRelease: Bool { kind == .release || kind == .click }

    public init(
        button: Int,
        modifiers: UInt32,
        contexts: MwmContext,
        kind: MwmButtonEvent = .press,
        action: MwmAction
    ) {
        self.button = button
        self.modifiers = modifiers
        self.contexts = contexts
        self.kind = kind
        self.action = action
    }

    public init(
        button: Int,
        modifiers: UInt32,
        contexts: MwmContext,
        onRelease: Bool,
        action: MwmAction
    ) {
        self.init(
            button: button,
            modifiers: modifiers,
            contexts: contexts,
            kind: onRelease ? .release : .press,
            action: action
        )
    }
}
