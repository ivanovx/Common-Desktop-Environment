import Foundation

/// How dtwm treats windows (Dtwm.c).
public struct WindowBehavior: Equatable, Sendable {
    public var followsPointer = false, raisesOnFocus = false, primariesOnTop = true, movesOpaque = true, usesIconBox = false

    public init() {}

    /// Defaults are those of the Swift dtwm.
    public init(_ resource: (String) -> String?) {
        func flag(_ name: String, _ standard: Bool) -> Bool {
            guard let text = resource(name)?.trimmingCharacters(in: .whitespaces).lowercased() else { return standard }
            return ["true", "yes", "on", "1"].contains(text)
        }
        followsPointer = resource("keyboardFocusPolicy")?.trimmingCharacters(in: .whitespaces).lowercased() == "pointer"
        raisesOnFocus = flag("focusAutoRaise", false)
        primariesOnTop = !flag("secondariesOnTop", false)
        movesOpaque = flag("moveOpaque", true)
        usesIconBox = flag("useIconBox", false)
    }

    /// Only what is different from `old`.
    public func resources(changedFrom old: WindowBehavior) -> String {
        var text = ""
        func flag(_ name: String, _ path: KeyPath<WindowBehavior, Bool>, inverse: Bool = false) {
            if self[keyPath: path] != old[keyPath: path] { text += "Dtwm*\(name): \(self[keyPath: path] != inverse ? "True" : "False")\n" }
        }
        if followsPointer != old.followsPointer { text += "Dtwm.keyboardFocusPolicy: \(followsPointer ? "pointer" : "explicit")\n" }
        flag("focusAutoRaise", \.raisesOnFocus)
        flag("secondariesOnTop", \.primariesOnTop, inverse: true)
        flag("moveOpaque", \.movesOpaque)
        flag("useIconBox", \.usesIconBox)
        return text
    }
}
