import Foundation

/// An argument of an action.
public enum ActionObject: Equatable, Sendable {
    /// A file name, or any other word.
    case file(String)
    case buffer(ActionBuffer)
}
