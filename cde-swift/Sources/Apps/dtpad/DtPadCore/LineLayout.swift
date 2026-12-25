import Foundation

/// Разбиване на текста на визуални редове (Wrap to Fit) и движение на курсора по тях.
public struct VisualLine: Equatable, Sendable {
    public var start: Int
    /// Край (изключен); за логическите редове е позицията на '\n' (или края на текста).
    public var end: Int
    /// true, ако редът е прекъснат от пренасяне (мек нов ред), а не от '\n'.
    public var soft: Bool
}

public struct LineLayout: Sendable {
    public private(set) var lines: [VisualLine] = []

    /// `columns == nil` – без пренасяне. Прекъсването е след последния интервал в колоните, иначе по ширина.
    public init(_ doc: TextDocument, columns: Int?) {
        let s = doc.scalars
        var start = 0
        let n = s.count
        while true {
            var end = start
            while end < n && s[end] != "\n" { end += 1 }
            // логически ред [start, end)
            if let cols = columns, cols > 0 {
                var ls = start
                while end - ls > cols {
                    var brk = ls + cols               // най-късно място за разкъсване
                    var found = false
                    var i = ls + cols
                    while i > ls {                     // търси интервал в рамките на ширината
                        if s[i - 1] == " " || s[i - 1] == "\t" { brk = i; found = true; break }
                        i -= 1
                    }
                    if !found { brk = ls + cols }
                    lines.append(VisualLine(start: ls, end: brk, soft: true))
                    ls = brk
                }
                lines.append(VisualLine(start: ls, end: end, soft: false))
            } else {
                lines.append(VisualLine(start: start, end: end, soft: false))
            }
            if end >= n { break }
            start = end + 1
        }
    }

    /// Индекс на визуалния ред, съдържащ позицията.
    public func index(of pos: Int) -> Int {
        for (i, l) in lines.enumerated() {
            if pos < l.end || (pos == l.end && !l.soft) { return i }
            if pos == l.end && l.soft { continue }   // началото на следващия ред
        }
        return max(0, lines.count - 1)
    }

    public func column(of pos: Int) -> Int { pos - lines[index(of: pos)].start }

    /// Позиция при преместване на `delta` визуални реда, със запазване на колоната.
    public func move(from pos: Int, by delta: Int, desiredColumn: Int) -> Int {
        let i = max(0, min(lines.count - 1, index(of: pos) + delta))
        let l = lines[i]
        let maxCol = l.end - l.start
        return l.start + min(desiredColumn, maxCol)
    }

    /// Текст със „твърди“ нови редове на местата на меко пренасяне (`saveWithNewlines`).
    public static func textWithHardBreaks(_ doc: TextDocument, columns: Int) -> String {
        let layout = LineLayout(doc, columns: columns)
        let s = doc.scalars
        var out = String.UnicodeScalarView()
        var pos = 0
        for l in layout.lines {
            out.append(contentsOf: s[l.start..<l.end])
            pos = l.end
            if l.soft { out.append("\n") }
            else if l.end < s.count { out.append("\n"); pos = l.end + 1 }
        }
        _ = pos
        return String(out)
    }
}
