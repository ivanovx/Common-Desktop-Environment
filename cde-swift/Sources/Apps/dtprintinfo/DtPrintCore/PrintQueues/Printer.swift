/// A print queue (Queue.C).
public struct Printer: Equatable, Sendable {
    public var name: String
    /// The device or the URI of the queue.
    public var device = ""
    /// For a queue of another computer: the queue there and the computer.
    public var remote: (printer: String, server: String)? {
        get { remoteQueue.map { ($0, remoteServer) } }
        set { (remoteQueue, remoteServer) = (newValue?.printer, newValue?.server ?? "") }
    }
    private var remoteQueue: String?, remoteServer = ""
    /// `lpstat -a`: the queue takes jobs.
    public var isAccepting = true
    /// `lpstat -p`: the printer prints them.
    public var isEnabled = true

    public init(name: String, device: String = "") {
        self.name = name
        self.device = device
    }

    /// Something is wrong: the problem flag.
    public var hasProblem: Bool { !isAccepting || !isEnabled }

    /// "Printer Queue:" and "Device Name:" of the properties.
    public var deviceText: String {
        if let remote { return "\(remote.printer) on \(remote.server)" }
        return device
    }

    public var statusText: [String] {
        var lines: [String] = []
        if !isAccepting { lines.append("The \(name) printer queue is out of service.") }
        if !isEnabled { lines.append("The \(name) device is out of service.") }
        return lines
    }
}
