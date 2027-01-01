// Порт на LoadXloginResources и LoadAltDtsResources от dtlogin/session.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

/// Избор в списъка "Session Type". `code` е изходният код на екрана (Notify).
public struct SessionChoice: Equatable {
    public var code: Int
    public var name: String
    public init(code: Int, name: String) { self.code = code; self.name = name }

    /// Форматът на GreeterVariable.sessions: ред "код=име" за всеки избор.
    public static func encode(_ list: [SessionChoice]) -> String {
        list.map { "\($0.code)=" + String($0.name.map { $0 == "\n" ? " " : $0 }) }.joined(separator: "\n")
    }

    public static func decode(_ text: String) -> [SessionChoice] {
        text.split(separator: "\n").compactMap { line in
            guard let eq = line.firstIndex(of: "="), let code = Int(line[..<eq]) else { return nil }
            return SessionChoice(code: code, name: String(line[line.index(after: eq)...]))
        }
    }
}
