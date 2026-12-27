import Foundation

/// A process for as long as it lives: the number alone is given to another
/// one later.
public struct ProcessIdentity: Hashable, Sendable {
    public var pid: Int32
    /// When it started, in the unit of the system.
    public var start: Int

    public init(pid: Int32, start: Int) {
        self.pid = pid
        self.start = start
    }
}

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

/// Which processes the list shows.
public enum ProcessScope: Int, CaseIterable, Sendable {
    case mine, root

    public func contains(_ entry: ProcessEntry, user: UInt32) -> Bool {
        entry.user == (self == .root ? 0 : user)
    }
}

public enum ProcessColumn: CaseIterable, Sendable {
    case name, pid, cpu, memory, swap, state, command

    public var title: String {
        switch self {
        case .name: "Process"
        case .pid: "PID"
        case .cpu: "CPU"
        case .memory: "RAM"
        case .swap: "Swap"
        case .state: "State"
        case .command: "Command"
        }
    }

    public var isNumber: Bool { [.pid, .cpu, .memory, .swap].contains(self) }
    /// Who uses most is what one looks for.
    public var startsDescending: Bool { [.cpu, .memory, .swap].contains(self) }

    public func text(_ entry: ProcessEntry) -> String {
        switch self {
        case .name: entry.name
        case .pid: String(entry.pid)
        case .cpu: String(format: "%.1f %%", entry.cpu)
        case .memory: SizeText.format(entry.memory)
        case .swap: entry.swap.map(SizeText.format) ?? "–"
        case .state: entry.stateText
        case .command: entry.command
        }
    }

    /// Equal ones stay in the order of their numbers.
    public func sort(_ entries: [ProcessEntry], descending: Bool) -> [ProcessEntry] {
        func sorted<Key: Comparable>(_ key: (ProcessEntry) -> Key) -> [ProcessEntry] {
            let keyed: [(key: Key, entry: ProcessEntry)] = entries.map { (key($0), $0) }
            return keyed.sorted { first, second in
                if first.key == second.key { return first.entry.pid < second.entry.pid }
                return descending ? first.key > second.key : first.key < second.key
            }.map { $0.entry }
        }
        return switch self {
        case .name: sorted { $0.name.lowercased() }
        case .pid: sorted { $0.pid }
        case .cpu: sorted { $0.cpu }
        case .memory: sorted { $0.memory }
        case .swap: sorted { $0.swap ?? -1 }
        case .state: sorted { $0.stateText }
        case .command: sorted { $0.command }
        }
    }
}

public enum SizeText {
    /// "512 KB", "14.2 MB", "3.1 GB".
    public static func format(_ bytes: Int) -> String {
        let value = Double(bytes)
        if value >= 1_073_741_824 { return String(format: "%.1f GB", value / 1_073_741_824) }
        if value >= 1_048_576 { return String(format: "%.1f MB", value / 1_048_576) }
        return "\(bytes / 1024) KB"
    }
}
