// Strings with keywords in them: `dtpad %(File)Arg_1"File to edit:"%`
// (DtSvc ActionFind.c, ParseMessage and ValidKeyword).

public struct ActionKeyword: Equatable, Sendable {
    public enum Subject: Equatable, Sendable {
        case localHost, databaseHost, displayHost, sessionHost
        /// Every argument that no `Arg_n` before it has taken.
        case arguments
        case argument(Int)
        /// `%"Question"%`: only what the user answers.
        case answer
    }
    public var subject: Subject
    /// `(File)`: an absolute path that the command can open. `(String)`:
    /// the text as it was given.
    public var isFile: Bool
    public var prompt: String?
}

/// How many arguments an action can use, which decides what happens to more.
public enum ActionArity: Sendable { case none, single, multiple }

public struct ActionTemplate: Equatable, Sendable {
    public enum Piece: Equatable, Sendable { case text(String), keyword(ActionKeyword) }
    public private(set) var pieces: [Piece] = []

    public init(_ source: String) {
        var text = "", rest = Substring(source)
        while let percent = rest.firstIndex(of: "%") {
            text += rest[..<percent]
            rest = rest[rest.index(after: percent)...]
            if rest.first == "%" {
                text += "%"
                rest = rest.dropFirst()
            } else if let (keyword, after) = Self.keyword(rest) {
                if !text.isEmpty { pieces.append(.text(text)); text = "" }
                pieces.append(.keyword(keyword))
                rest = after
            } else {
                text += "%"
            }
        }
        text += rest
        if !text.isEmpty { pieces.append(.text(text)) }
    }

    /// The keyword that `source` starts with, after its first `%`.
    private static func keyword(_ source: Substring) -> (ActionKeyword, Substring)? {
        var rest = source, isFile: Bool?
        if rest.hasPrefix("(File)") {
            isFile = true
            rest = rest.dropFirst(6)
        } else if rest.hasPrefix("(String)") {
            isFile = false
            rest = rest.dropFirst(8)
        }
        var subject: ActionKeyword.Subject?, takesArguments = false
        let names: [(String, ActionKeyword.Subject)] = [
            ("LocalHost", .localHost), ("DatabaseHost", .databaseHost), ("DisplayHost", .displayHost),
            ("SessionHost", .sessionHost), ("Args", .arguments),
        ]
        if let (name, found) = names.first(where: { rest.hasPrefix($0.0) }) {
            subject = found
            takesArguments = found == .arguments
            rest = rest.dropFirst(name.count)
        } else if rest.hasPrefix("Arg_") {
            let digits = rest.dropFirst(4).prefix { $0.isASCII && $0.isNumber }
            guard let n = Int(digits), n > 0 else { return nil }
            subject = .argument(n)
            takesArguments = true
            rest = rest.dropFirst(4 + digits.count)
        }
        var prompt: String?
        if rest.first == "\"" {
            rest = rest.dropFirst()
            guard let quote = rest.firstIndex(of: "\"") else { return nil }
            prompt = String(rest[..<quote])
            rest = rest[rest.index(after: quote)...]
        }
        guard rest.first == "%", subject != nil || prompt != nil else { return nil }
        return (ActionKeyword(subject: subject ?? .answer, isFile: isFile ?? takesArguments, prompt: prompt),
                rest.dropFirst())
    }

    public var keywords: [ActionKeyword] {
        pieces.compactMap { if case .keyword(let keyword) = $0 { keyword } else { nil } }
    }

    static func arity(of templates: [ActionTemplate]) -> ActionArity {
        var arity = ActionArity.none
        for keyword in templates.flatMap(\.keywords) {
            switch keyword.subject {
            case .argument(1): arity = .single
            case .argument, .arguments: return .multiple
            default: break
            }
        }
        return arity
    }
}
