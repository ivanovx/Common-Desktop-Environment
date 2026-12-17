public enum KeyboardFocusPolicy: String, Sendable {
    case explicit
    case pointer
}

public enum ColormapFocusPolicy: String, Sendable {
    case keyboard
    case pointer
}

public struct FocusConfiguration: Sendable {
    public var keyboard: KeyboardFocusPolicy
    public var colormap: ColormapFocusPolicy
    public var autoRaise: Bool
    public var autoRaiseDelayMilliseconds: Int
    public var focusOnMap: Bool

    public init(
        keyboard: KeyboardFocusPolicy = .explicit,
        colormap: ColormapFocusPolicy = .keyboard,
        autoRaise: Bool = false,
        autoRaiseDelayMilliseconds: Int = 0,
        focusOnMap: Bool = true
    ) {
        self.keyboard = keyboard
        self.colormap = colormap
        self.autoRaise = autoRaise
        self.autoRaiseDelayMilliseconds = max(0, autoRaiseDelayMilliseconds)
        self.focusOnMap = focusOnMap
    }
}

public struct FocusCandidate<ID: Hashable & Sendable>: Sendable {
    public let id: ID
    public let priority: UInt64
    public let minimized: Bool
    public let visible: Bool
    public let acceptsInput: Bool

    public init(id: ID, priority: UInt64, minimized: Bool, visible: Bool, acceptsInput: Bool) {
        self.id = id
        self.priority = priority
        self.minimized = minimized
        self.visible = visible
        self.acceptsInput = acceptsInput
    }
}

public enum FocusTraversal: Sendable {
    public static func next<ID: Hashable & Sendable>(
        in candidates: [FocusCandidate<ID>],
        after current: ID?,
        backward: Bool
    ) -> ID? {
        let eligible = candidates.filter { !$0.minimized && $0.visible && $0.acceptsInput }.map(\.id)
        guard !eligible.isEmpty else { return nil }
        guard let current, let index = eligible.firstIndex(of: current) else {
            return backward ? eligible.last : eligible.first
        }
        return eligible[(index + (backward ? eligible.count - 1 : 1)) % eligible.count]
    }

    public static func last<ID: Hashable & Sendable>(
        in candidates: [FocusCandidate<ID>]
    ) -> ID? {
        candidates
            .filter { !$0.minimized && $0.visible && $0.acceptsInput }
            .max { $0.priority < $1.priority }?
            .id
    }
}
