// Порт на средата и аргументите от dtlogin/util.c:
// getEnv, setEnv, freeEnv, makeEnv, parseEnv, printEnv, parseArgs
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Вместо char** с ръчен malloc/free: масив от "ИМЕ=СТОЙНОСТ".
// Подава се на execve() през Child.swift, когато се портне session.c.
//
// РАЗЛИКА (поправка на грешка): C makeEnv() за празна стойност записваше само
// "ИМЕ" без '='. Такъв запис libc игнорира, getEnv() не го намира, и следващият
// setEnv() го дублираше. Тук се записва "ИМЕ=".

public struct ProcessEnvironment: Equatable {
    public private(set) var entries: [String]

    public init(_ entries: [String] = []) {
        self.entries = entries
    }

    /// getEnv: стойността на променлива, или nil.
    public func get(_ name: String) -> String? {
        let prefix = name + "="
        guard let entry = entries.first(where: { $0.hasPrefix(prefix) }) else { return nil }
        return String(entry.dropFirst(prefix.count))
    }

    /// setEnv: заменя съществуваща променлива или добавя нова.
    public mutating func set(_ name: String, _ value: String) {
        let prefix = name + "="
        let entry = prefix + value
        if let i = entries.firstIndex(where: { $0.hasPrefix(prefix) }) {
            entries[i] = entry
        } else {
            entries.append(entry)
        }
    }

    /// parseEnv: "A=1 B=2" (разделители интервал и табулация). Думи без '='
    /// и с празно име се пропускат.
    public mutating func parse(_ string: String) {
        for token in ProcessEnvironment.words(string) {
            guard let eq = token.firstIndex(of: "="), eq != token.startIndex else { continue }
            set(String(token[..<eq]), String(token[token.index(after: eq)...]))
        }
    }

    /// printEnv: един ред на запис, за Debug().
    public func print(to log: (String) -> Void) {
        for e in entries { log("    \(e)") }
    }

    /// parseArgs: добавя думите на `string` (разделени с интервал или таб) към `argv`.
    public static func parseArgs(_ argv: [String], _ string: String) -> [String] {
        argv + words(string)
    }

    static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }
}
