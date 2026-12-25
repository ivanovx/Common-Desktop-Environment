import Foundation

/// Ресурсите `view`, `order`, `direction` (Prefs.h) и техните имена от man страницата.
public enum ViewMode: String, Sendable, CaseIterable {
    case noIcon = "no_icon", largeIcon = "large_icon", smallIcon = "small_icon", attributes = "attributes"
    public var next: ViewMode {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

public enum SortOrder: String, Sendable, CaseIterable {
    case alphabetical, fileType = "file_type", date, size
    public var next: SortOrder {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

public enum SortDirection: String, Sendable { case ascending, descending }

/// Параметри на командния ред на `dtfile` (виж dtfile.man).
public struct DtFileOptions: Equatable, Sendable {
    public struct Location: Equatable, Sendable { public var host: String?; public var path: String }

    public var noView = false
    /// `-desktop`: управлява десктопа (икони, тапет, меню) вместо да отваря прозорец.
    public var desktop = false
    public var session: String?
    public var directories: [Location] = []
    public var view: ViewMode = .largeIcon
    public var order: SortOrder = .alphabetical
    public var direction: SortDirection = .ascending
    public var grid = true
    public var restricted = false
    public var title: String?
    public var helpVolume: String?
    public var showHidden = false

    // Ресурси с подразбиращи се стойности от man страницата
    public var dirWidth = 555
    public var dirHeight = 305
    public var rereadTime = 2

    public init() {}

    public enum ParseError: Error, Equatable, CustomStringConvertible {
        case missingValue(String), invalidValue(String, String), unknown(String)
        public var description: String {
            switch self {
            case .missingValue(let f): return "\(f) очаква стойност"
            case .invalidValue(let f, let v): return "невалидна стойност за \(f): \(v)"
            case .unknown(let f): return "непозната опция \(f)"
            }
        }
    }

    /// `host:path,host:path,path` -> списък. Само `host:` с непразен хост и път, започващ с '/', е хост.
    public static func parseLocations(_ s: String) -> [Location] {
        s.split(separator: ",").map { part in
            let p = String(part)
            if let c = p.firstIndex(of: ":"), p[p.index(after: c)...].hasPrefix("/"), c != p.startIndex {
                return Location(host: String(p[..<c]), path: String(p[p.index(after: c)...]))
            }
            return Location(host: nil, path: p)
        }
    }

    public static func parse(_ args: [String]) throws -> DtFileOptions {
        var o = DtFileOptions()
        var it = args.makeIterator()
        func value(_ flag: String) throws -> String {
            guard let v = it.next() else { throw ParseError.missingValue(flag) }
            return v
        }
        while let a = it.next() {
            switch a {
            case "-noview": o.noView = true
            case "-desktop": o.desktop = true
            case "-session": o.session = try value(a)
            case "-dir", "-directory": o.directories += parseLocations(try value(a))
            case "-view":
                let v = try value(a)
                guard let m = ViewMode(rawValue: v) else { throw ParseError.invalidValue(a, v) }
                o.view = m
            case "-order":
                let v = try value(a)
                guard let m = SortOrder(rawValue: v) else { throw ParseError.invalidValue(a, v) }
                o.order = m
            case "-direction":
                let v = try value(a)
                guard let m = SortDirection(rawValue: v) else { throw ParseError.invalidValue(a, v) }
                o.direction = m
            case "-grid":
                let v = try value(a)
                guard v == "on" || v == "off" else { throw ParseError.invalidValue(a, v) }
                o.grid = v == "on"
            case "-restricted": o.restricted = true
            case "-title": o.title = try value(a)
            case "-help_volume": o.helpVolume = try value(a)
            case "-hidden": o.showHidden = true
            default: throw ParseError.unknown(a)
            }
        }
        return o
    }
}
