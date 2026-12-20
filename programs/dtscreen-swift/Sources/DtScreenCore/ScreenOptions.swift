import Foundation

/// The command line of dtscreen. What is not given there comes from the X
/// resources, then from the saver itself.
public struct ScreenOptions: Equatable, Sendable {
    public enum Request: Equatable, Sendable { case run, help, resources }
    public struct Failure: Error, Equatable, Sendable { public var option: String }

    public var request = Request.run
    public var display: String?
    public var name = "dtscreen"
    /// Open a window instead of drawing in those of DTSAVERINFO.
    public var create: Bool?
    /// Resource lines of -xrm.
    public var resources: [String] = []
    private var mode: String?, mono: Bool?
    private var nice: Int?, delay: Int?, count: Int?, saturation: Double?

    public init(_ arguments: [String]) throws {
        var rest = arguments[...]
        while let option = rest.popFirst() {
            func value() throws -> String {
                guard let value = rest.popFirst() else { throw Failure(option: option) }
                return value
            }
            func number<Number: LosslessStringConvertible>() throws -> Number {
                guard let number = Number(try value()) else { throw Failure(option: option) }
                return number
            }
            switch option {
            case "-help": request = .help
            case "-resources": request = .resources
            case "-display": display = try value()
            case "-name": name = try value()
            case "-mode": mode = try value()
            case "-mono": mono = true
            case "+mono": mono = false
            case "-create": create = true
            case "-nice": nice = try number()
            case "-delay": delay = try number()
            case "-batchcount": count = try number()
            case "-saturation": saturation = try number()
            case "-xrm": resources.append(try value())
            default: throw Failure(option: option)
            }
        }
    }

    public struct Run: Equatable, Sendable {
        public var mode: SaverMode
        public var settings: SaverMode.Settings
        public var isMono: Bool, creates: Bool
        public var nice: Int
    }
    public struct UnknownMode: Error, Equatable { public var name: String }

    /// Puts everything together. `resource` looks up "mode" or "life.delay"
    /// below the program's name.
    public func run(_ dice: Dice, resource: ([String]) -> String?) throws -> Run {
        let name = mode ?? resource(["mode"]) ?? "swarm"
        guard let wanted = SaverMode(prefix: name) else { throw UnknownMode(name: name) }
        let mode = wanted.chosen(dice)
        func lookup<Number: LosslessStringConvertible>(_ name: String) -> Number? {
            (resource([mode.rawValue, name]) ?? resource([name])).flatMap { Number($0.trimmingCharacters(in: .whitespaces)) }
        }
        func flag(_ name: String) -> Bool { ["on", "true", "yes", "1"].contains(resource([name])?.lowercased() ?? "") }
        var settings = mode.settings
        // As in C, a single picture takes at least this long, so the saver leaves the processor alone.
        settings.delay = max(1000, delay ?? lookup("delay") ?? settings.delay)
        settings.count = min(max(1, count ?? lookup("batchcount") ?? settings.count), 100_000)
        settings.saturation = saturation ?? lookup("saturation") ?? settings.saturation
        return Run(mode: mode, settings: settings, isMono: mono ?? flag("mono"), creates: create ?? flag("create"),
                   nice: min(max(0, nice ?? lookup("nice") ?? 10), 19))
    }

    public static func usage(_ program: String) -> String {
        "usage:  \(program) [-help] [-resources] [-display displayname] [-name resourcename]\n"
            + "   [-/+mono] [-nice level] [-create] [-xrm resource] [-delay usecs]\n"
            + "   [-batchcount num] [-saturation value] [-mode mode]\n"
    }

    public static func help(_ program: String) -> String {
        usage(program) + """

            -help                   print out this message
            -resources              print the default resources
            -display displayname    X server to contact
            -name resourcename      name for the resources instead of \(program)
            -/+mono                 black and white, or colours
            -nice level             nice level of the process
            -create                 draw in a window of its own
            -xrm resource           a resource
            -delay usecs            microseconds between two pictures
            -batchcount num         number of things in a picture
            -saturation value       saturation of the colours, 0 to 1
            -mode mode              one of:

        """ + SaverMode.allCases.map { "        \($0.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0))\($0.summary)\n" }.joined()
    }

    public static var defaultResources: String {
        "Dtscreen.mode: swarm\nDtscreen.nice: 10\nDtscreen.mono: off\nDtscreen.create: off\n"
            + SaverMode.allCases.filter { $0 != .random }.map { mode in
                let name = "Dtscreen.\(mode.rawValue)", settings = mode.settings
                return "\(name).delay: \(settings.delay)\n\(name).batchcount: \(settings.count)\n\(name).saturation: \(settings.saturation)\n"
            }.joined()
    }
}
