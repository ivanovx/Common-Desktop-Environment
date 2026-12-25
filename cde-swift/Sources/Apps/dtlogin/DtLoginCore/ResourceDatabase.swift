// Замества Xrm* (XrmGetStringDatabase, XrmGetFileDatabase, XrmGetResource,
// XrmParseCommand), които resource.c ползва от libX11.
// Чист Swift: без Xlib, без C interop.
//
// Формат на файла (като xrdb): "спецификатор: стойност", коментари с '!' или '#',
// продължение на ред с '\' накрая, ескейпове \n \\ \<интервал> \<таб> \ooo.
// Връзките са tight ('.') и loose ('*'); '?' е универсален компонент.
//
// Предимство при съвпадение (както в документацията на Xlib), ниво по ниво
// отляво надясно: съвпаднал компонент > пропуснат; име > клас > '?';
// tight > loose.

public struct ResourceDatabase: Equatable {
    public enum Binding: Equatable { case tight, loose }

    struct Component: Equatable {
        var binding: Binding
        var name: String
    }

    struct Entry: Equatable {
        var components: [Component]
        var value: String
    }

    private(set) var entries: [Entry] = []

    public init() {}

    public init(string: String) {
        self.init()
        merge(string: string)
    }

    /// XrmGetFileDatabase: nil, ако файлът не може да се прочете.
    public static func load(path: String) -> ResourceDatabase? {
        guard let bytes = readFileBytes(path) else { return nil }
        return ResourceDatabase(string: String(decoding: bytes, as: UTF8.self))
    }

    // MARK: запис

    /// XrmPutLineResource върху всеки ред от текста (XrmCombineDatabase).
    public mutating func merge(string: String) {
        var current = ""
        var continuing = false

        for physical in string.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(physical)
            if line.hasSuffix("\r") { line.removeLast() }

            if !continuing {
                let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
                if trimmed.isEmpty || trimmed.first == "!" || trimmed.first == "#" { continue }
                current = ""
            }
            current += line

            let trailing = current.reversed().prefix(while: { $0 == "\\" }).count
            if trailing % 2 == 1 {
                current.removeLast()   // продължение: махаме '\' и слепваме следващия ред
                continuing = true
            } else {
                continuing = false
                putLine(current)
            }
        }
        if continuing { putLine(current) }
    }

    private mutating func putLine(_ line: String) {
        guard let colon = line.firstIndex(of: ":") else { return }
        let spec = line[..<colon].trimmingWhitespace()
        let rawValue = line[line.index(after: colon)...]
            .drop(while: { $0 == " " || $0 == "\t" })
        put(specifier: spec, value: ResourceDatabase.unescape(rawValue))
    }

    /// XrmPutStringResource: замества запис със същия спецификатор.
    public mutating func put(specifier: String, value: String) {
        guard let comps = ResourceDatabase.parseSpecifier(specifier) else { return }
        if let i = entries.firstIndex(where: { $0.components == comps }) {
            entries[i].value = value
        } else {
            entries.append(Entry(components: comps, value: value))
        }
    }

    static func parseSpecifier(_ s: String) -> [Component]? {
        var comps: [Component] = []
        var binding = Binding.tight
        var name = ""
        var sawSeparator = false

        func flush() -> Bool {
            if name.isEmpty { return false }
            comps.append(Component(binding: binding, name: name))
            name = ""
            return true
        }

        for ch in s {
            if ch == "." || ch == "*" {
                if !name.isEmpty {
                    _ = flush()
                    binding = .tight
                }
                if ch == "*" { binding = .loose }
                sawSeparator = true
            } else if ch == " " || ch == "\t" || ch == ":" {
                return nil
            } else {
                name.append(ch)
            }
        }
        guard flush(), !comps.isEmpty else { return nil }
        _ = sawSeparator
        return comps
    }

    static func unescape(_ v: Substring) -> String {
        let chars = Array(v)
        var out = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            guard c == "\\" else { out.append(c); i += 1; continue }
            guard i + 1 < chars.count else { break }   // самотен '\' накрая се губи
            let n = chars[i + 1]
            switch n {
            case " ", "\t", "\\": out.append(n); i += 2
            case "n": out.append("\n"); i += 2
            default:
                if i + 3 < chars.count,
                   let d1 = n.octalValue, let d2 = chars[i + 2].octalValue,
                   let d3 = chars[i + 3].octalValue {
                    let code = d1 * 64 + d2 * 8 + d3
                    out.unicodeScalars.append(Unicode.Scalar(UInt8(code & 0xFF)))
                    i += 4
                } else {
                    out.append("\\"); out.append(n); i += 2
                }
            }
        }
        return out
    }

    // MARK: четене

    /// XrmGetResource("A.b.c", "A.B.C"): стойността на най-добрия запис.
    public func get(name: String, class cls: String) -> String? {
        let names = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let classes = cls.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard !names.isEmpty, names.count == classes.count else { return nil }

        var bestScore: [Int]? = nil
        var bestValue: String? = nil
        for entry in entries {
            guard let score = ResourceDatabase.bestAlignment(entry.components, names, classes)
            else { continue }
            if bestScore == nil || ResourceDatabase.greater(score, bestScore!) {
                bestScore = score
                bestValue = entry.value
            }
        }
        return bestValue
    }

    private static func greater(_ a: [Int], _ b: [Int]) -> Bool {
        for (x, y) in zip(a, b) where x != y { return x > y }
        return false
    }

    /// Оценка по ниво: 0 пропуснато, иначе вид*2 + (tight ? 1 : 0),
    /// вид: 3 име, 2 клас, 1 '?'.
    private static func bestAlignment(_ comps: [Component], _ names: [String],
                                      _ classes: [String]) -> [Int]? {
        let n = names.count
        var current = [Int](repeating: 0, count: n)
        var best: [Int]? = nil

        func recurse(_ j: Int, _ level: Int) {
            if j == comps.count {
                if best == nil || greater(current, best!) { best = current }
                return
            }
            if level >= n { return }
            let comp = comps[j]
            let isLast = j == comps.count - 1
            let hi = comp.binding == .tight ? level : n - 1
            for l in level...hi {
                if isLast && l != n - 1 { continue }
                let kind: Int
                if comp.name == names[l] { kind = 3 }
                else if comp.name == classes[l] { kind = 2 }
                else if comp.name == "?" { kind = 1 }
                else { continue }
                current[l] = kind * 2 + (comp.binding == .tight ? 1 : 0)
                recurse(j + 1, l + 1)
                current[l] = 0
            }
        }
        recurse(0, 0)
        return best
    }
}

// MARK: опции на командния ред

public struct ResourceOption {
    public enum Kind {
        case sepArg            // -opt значение
        case noArg(String)     // -opt (стойност по подразбиране)
        case skipArg           // -opt значение: оставя ги в argv
        case resArg            // -xrm "ред от ресурс"
    }
    public var option: String
    public var specifier: String?
    public var kind: Kind

    public init(_ option: String, _ specifier: String?, _ kind: Kind) {
        self.option = option
        self.specifier = specifier
        self.kind = kind
    }
}

extension ResourceDatabase {
    /// XrmParseCommand: връща аргументите, които не са изядени (argv[0] остава).
    /// Съвпадението на опция е точно (без съкращения).
    public mutating func parseCommand(options: [ResourceOption], appName: String,
                                      argv: [String]) -> [String] {
        guard let program = argv.first else { return [] }
        var rest = [program]
        var i = 1
        while i < argv.count {
            let arg = argv[i]
            guard let opt = options.first(where: { $0.option == arg }) else {
                rest.append(arg); i += 1; continue
            }
            let hasNext = i + 1 < argv.count
            switch opt.kind {
            case .noArg(let value):
                if let spec = opt.specifier { put(specifier: appName + spec, value: value) }
                i += 1
            case .sepArg:
                if hasNext, let spec = opt.specifier {
                    put(specifier: appName + spec, value: argv[i + 1]); i += 2
                } else { rest.append(arg); i += 1 }
            case .skipArg:
                rest.append(arg)
                if hasNext { rest.append(argv[i + 1]) }
                i += hasNext ? 2 : 1
            case .resArg:
                if hasNext { merge(string: argv[i + 1]); i += 2 }
                else { rest.append(arg); i += 1 }
            }
        }
        return rest
    }
}

// MARK: помощни

extension Substring {
    func trimmingWhitespace() -> String {
        var s = self
        while let f = s.first, f == " " || f == "\t" { s.removeFirst() }
        while let l = s.last, l == " " || l == "\t" { s.removeLast() }
        return String(s)
    }
}

private extension Character {
    var octalValue: Int? {
        guard let v = asciiValue, v >= 48, v <= 55 else { return nil }
        return Int(v) - 48
    }
}
