import Foundation

public extension Dictionary where Key == String, Value == String {
    /// The value of a variable that is set to something.
    func nonEmpty(_ name: String) -> String? {
        guard let value = self[name], !value.isEmpty else { return nil }
        return value
    }

    var home: String { nonEmpty("HOME") ?? NSHomeDirectory() }
}
