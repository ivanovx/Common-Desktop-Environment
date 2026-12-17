import Foundation

/// Command-line options shared by the mwm and dtwm entry points.  The option
/// table follows Xt's standard option spellings and accepts only unambiguous
/// leading abbreviations, as Xt does.
public struct WMCommandLineOptions: Sendable {
    public var displayName: String?
    public var showHelp = false
    public var showVersion = false
    public var multiScreen = false
    public var screens: [Int32]?
    public var screenNames: [String]?
    public var instanceName: String?
    public var commandLineResources: [String] = []
    public var synchronous = false
    public var language: String?

    public init() {}

    public static func parse(_ arguments: [String], applicationIdentity: String) throws -> Self {
        var result = Self()
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if argument == "-multiscreen" || argument == "--multiscreen" {
                result.multiScreen = true
            } else if argument == "-screens" {
                index += 1
                var names: [String] = []
                while index < arguments.count, !arguments[index].hasPrefix("-") {
                    names.append(arguments[index])
                    index += 1
                }
                guard !names.isEmpty else { throw WMCommandLineError("-screens requires one or more screen names") }
                result.screenNames = names.map { name in
                    name.count >= 2 && name.first == "\"" && name.last == "\""
                        ? String(name.dropFirst().dropLast()) : name
                }
                result.multiScreen = true
                index -= 1
            } else if argument == "--screens" {
                index += 1
                var values: [Int32] = []
                while index < arguments.count, !arguments[index].hasPrefix("-"),
                      let screen = Int32(arguments[index]) {
                    values.append(screen)
                    index += 1
                }
                guard !values.isEmpty else { throw WMCommandLineError("--screens requires one or more screen numbers") }
                result.screens = values
                index -= 1
            } else if argument == "-help" || argument == "--help" || argument == "-h" {
                result.showHelp = true
            } else if argument == "-version" || argument == "--version" {
                result.showVersion = true
            } else if argument == "--display" {
                result.displayName = try value(after: argument, in: arguments, index: &index)
            } else if argument == "+rv" || argument == "+synchronous" {
                let key = argument == "+rv" ? "reverseVideo" : "synchronous"
                result.commandLineResources.append("__MWM_APP__*\(key): off")
                if argument == "+synchronous" { result.synchronous = false }
            } else {
                guard let option = resolveXtOption(argument) else {
                    // Xt leaves unknown/ambiguous options in argv. The legacy
                    // MWM post-Xt parser only consumes -multiscreen/-screens
                    // and ignores the remaining arguments, so preserve that
                    // behavior instead of making a typo fatal here.
                    index += 1
                    continue
                }
                switch option {
                case .display:
                    result.displayName = try value(after: argument, in: arguments, index: &index)
                case .name:
                    result.instanceName = try value(after: argument, in: arguments, index: &index)
                case .xrm:
                    result.commandLineResources.append(try value(after: argument, in: arguments, index: &index))
                case .background, .foreground, .borderColor, .borderWidth, .font, .geometry,
                     .language, .selectionTimeout:
                    let value = try value(after: argument, in: arguments, index: &index)
                    let resource: String
                    switch option {
                    case .background: resource = "*background"
                    case .foreground: resource = "*foreground"
                    case .borderColor: resource = "*borderColor"
                    case .borderWidth: resource = ".borderWidth"
                    case .font: resource = "*font"
                    case .geometry: resource = ".geometry"
                    case .language:
                        result.language = value
                        resource = ".xnllanguage"
                    case .selectionTimeout: resource = ".selectionTimeout"
                    default: fatalError("unreachable option")
                    }
                    let binding = ["background", "foreground", "borderColor", "font"].contains {
                        resource.lowercased().hasSuffix($0.lowercased())
                    } ? "__MWM_APP__*\(resource.split(separator: "*").last!)" :
                        "__MWM_APP__.\(resource.split(separator: ".").last!)"
                    result.commandLineResources.append("\(binding): \(value)")
                case .iconic:
                    result.commandLineResources.append("__MWM_APP__.iconic: true")
                case .reverse:
                    result.commandLineResources.append("__MWM_APP__*reverseVideo: on")
                case .synchronous:
                    result.commandLineResources.append("__MWM_APP__*synchronous: on")
                    result.synchronous = true
                }
            }
            index += 1
        }
        let resourceApplicationName = result.instanceName ?? applicationIdentity
        result.commandLineResources = result.commandLineResources.map {
            $0.replacingOccurrences(of: "__MWM_APP__", with: resourceApplicationName)
        }
        return result
    }

    private enum XtOption {
        case display, name, xrm, background, foreground, borderColor, borderWidth
        case font, geometry, iconic, reverse, synchronous, language, selectionTimeout
    }

    private static let optionSpellings: [(String, XtOption)] = [
        ("-display", .display), ("-name", .name), ("-xrm", .xrm),
        ("-background", .background), ("-bg", .background),
        ("-foreground", .foreground), ("-fg", .foreground),
        ("-bordercolor", .borderColor), ("-bd", .borderColor),
        ("-borderwidth", .borderWidth), ("-bw", .borderWidth),
        ("-font", .font), ("-fn", .font), ("-geometry", .geometry),
        ("-iconic", .iconic), ("-reverse", .reverse), ("-rv", .reverse),
        ("-synchronous", .synchronous), ("-xnllanguage", .language),
        ("-selectionTimeout", .selectionTimeout),
    ]

    private static func resolveXtOption(_ value: String) -> XtOption? {
        guard value.hasPrefix("-") else { return nil }
        let matches = optionSpellings.filter { $0.0.hasPrefix(value) }
        guard let first = matches.first, matches.allSatisfy({ sameOption($0.1, first.1) }) else { return nil }
        return first.1
    }

    private static func sameOption(_ lhs: XtOption, _ rhs: XtOption) -> Bool {
        switch (lhs, rhs) {
        case (.display, .display), (.name, .name), (.xrm, .xrm),
             (.background, .background), (.foreground, .foreground),
             (.borderColor, .borderColor), (.borderWidth, .borderWidth),
             (.font, .font), (.geometry, .geometry), (.iconic, .iconic),
             (.reverse, .reverse), (.synchronous, .synchronous),
             (.language, .language), (.selectionTimeout, .selectionTimeout): return true
        default: return false
        }
    }

    private static func value(after option: String, in arguments: [String], index: inout Int) throws -> String {
        index += 1
        guard index < arguments.count else { throw WMCommandLineError("\(option) requires a value") }
        let value = arguments[index]
        guard !value.isEmpty else { throw WMCommandLineError("\(option) requires a value") }
        return value
    }
}

public struct WMCommandLineError: Error, LocalizedError, CustomStringConvertible, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
    public var description: String { message }
}
