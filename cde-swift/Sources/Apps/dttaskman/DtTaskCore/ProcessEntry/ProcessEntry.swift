public struct ProcessEntry: Equatable, Sendable {
    public var identity: ProcessIdentity
    public var name: String
    /// The whole command line.
    public var command: String
    /// The user with whose rights it runs (the effective one).
    public var user: UInt32
    public var state: Character
    /// Bytes. The swap is nil where the system does not say.
    public var memory: Int
    public var swap: Int?
    /// Seconds of processor time since its start.
    public var cpuTime: Double
    /// Share of all processors since the last sample, in percent.
    public var cpu = 0.0
    /// A thread of the kernel: nobody can end it.
    public var isKernel: Bool

    public init(identity: ProcessIdentity, name: String, command: String, user: UInt32, state: Character, memory: Int,
                swap: Int?, cpuTime: Double, isKernel: Bool = false) {
        self.identity = identity
        self.name = name
        self.command = command
        self.user = user
        self.state = state
        self.memory = memory
        self.swap = swap
        self.cpuTime = cpuTime
        self.isKernel = isKernel
    }

    public var pid: Int32 { identity.pid }
    /// Without process 1 the system stops.
    public var canEnd: Bool { !isKernel && pid > 1 }
    /// Only root may end it, so a password is needed.
    public var needsPassword: Bool { user == 0 }

    public var stateText: String {
        switch state {
        case "R": "Running"
        case "S", "I": "Sleeping"
        case "D", "L", "W": "Waiting"
        case "T", "t": "Stopped"
        case "Z", "X": "Ended"
        default: String(state)
        }
    }
}
