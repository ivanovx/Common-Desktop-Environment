import Foundation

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
