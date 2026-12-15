/// ICCCM WM_STATE lifecycle for one client window.
public struct WindowLifecycle: Equatable, Sendable {
    public enum State: Int, Sendable {
        case withdrawn = 0
        case normal = 1
        case iconic = 3
        case destroyed = 4 // Internal terminal state; never written to WM_STATE.
    }

    public private(set) var state: State

    public init(state: State = .normal) {
        self.state = state
    }

    public var isManaged: Bool { state == .normal || state == .iconic }
    public var isIconic: Bool { state == .iconic }
    public var isTerminal: Bool { state == .destroyed }

    /// Begin managing/adopting a client using its initial ICCCM state.
    @discardableResult
    public mutating func manage(initialState: State = .normal) -> Bool {
        guard state == .withdrawn, initialState == .normal || initialState == .iconic else { return false }
        state = initialState
        return true
    }

    /// A MapRequest on a withdrawn client makes it a normal managed client.
    @discardableResult
    public mutating func mapRequested() -> Bool {
        guard state == .withdrawn else { return false }
        state = .normal
        return true
    }

    @discardableResult
    public mutating func minimize() -> Bool {
        guard state == .normal else { return false }
        state = .iconic
        return true
    }

    @discardableResult
    public mutating func restore() -> Bool {
        guard state == .iconic else { return false }
        state = .normal
        return true
    }

    @discardableResult
    public mutating func withdraw() -> Bool {
        guard state == .normal || state == .iconic else { return false }
        state = .withdrawn
        return true
    }

    /// DestroyNotify is valid from any live state and is terminal.
    @discardableResult
    public mutating func destroy() -> Bool {
        guard state != .destroyed else { return false }
        state = .destroyed
        return true
    }
}
