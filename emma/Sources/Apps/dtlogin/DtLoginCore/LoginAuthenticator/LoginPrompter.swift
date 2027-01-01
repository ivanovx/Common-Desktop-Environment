/// Екранът за вход, както го вижда проверката.
public protocol LoginPrompter: AnyObject {
    /// nil: потребителят се е отказал или екранът го няма.
    func ask(_ prompt: String, echo: Bool) -> String?
    func show(_ message: String)
}
