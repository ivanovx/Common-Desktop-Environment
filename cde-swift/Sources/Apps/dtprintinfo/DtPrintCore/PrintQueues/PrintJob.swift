/// A job in a queue (PrintJob.C).
public struct PrintJob: Equatable, Sendable {
    public var printer: String
    public var name: String
    public var number: String
    public var owner: String
    /// 1 for the job that prints now.
    public var position: Int
    public var date = "not available"
    public var time = "not available"
    public var size: String

    public init(printer: String, name: String, number: String, owner: String, position: Int, size: String) {
        self.printer = printer
        self.name = name
        self.number = number
        self.owner = owner
        self.position = position
        self.size = size
    }

    /// The owner without the computer: "ivan" for "ivan@host".
    public var user: String { String(owner.prefix { $0 != "@" }) }

    /// `cancel printer-number` (PrintJob::CancelJob).
    public var cancelCommand: [String] { ["cancel", "\(printer)-\(number)"] }
}
