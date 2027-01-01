import DtTermCore
import XCTest

final class TerminalBufferTests: XCTestCase {
    private func terminal(_ columns: Int = 10, _ rows: Int = 3, scrollback: Int = 100) -> TerminalBuffer {
        TerminalBuffer(columns: columns, rows: rows, scrollbackLimit: scrollback)
    }

    private func row(_ terminal: TerminalBuffer, _ row: Int, offset: Int = 0) -> String {
        let text = terminal.visibleLine(row, scrollbackOffset: offset).map { terminal.text(of: $0) }.joined()
        return String(text.reversed().drop { $0 == " " }.reversed())
    }

    private func screen(_ terminal: TerminalBuffer) -> [String] { (0..<terminal.rows).map { row(terminal, $0) } }

    func testCellsAreSmall() {
        XCTAssertEqual(MemoryLayout<TerminalCell>.stride, 16)
    }

    func testTextWrapsAndScrollsIntoTheHistory() {
        var t = terminal(5, 2)
        t.feed(bytes: Array("abcdefgh\r\nxy\r\nz".utf8))
        XCTAssertEqual(screen(t), ["xy", "z"])
        XCTAssertEqual(t.historyRows, 2)
        XCTAssertEqual(row(t, 0, offset: 2), "abcde")
        XCTAssertEqual(row(t, 1, offset: 2), "fgh")
    }

    func testAFullLineWrapsOnlyWithTheNextCharacter() {
        var t = terminal(5, 2)
        t.feed(bytes: Array("abcde".utf8))
        XCTAssertEqual(t.cursorRow, 0)
        t.feed(bytes: Array("\rX".utf8))
        XCTAssertEqual(screen(t), ["Xbcde", ""])
        t.feed(bytes: Array("\u{1b}[?7l\u{1b}[H1234567".utf8))
        XCTAssertEqual(screen(t), ["12347", ""])
    }

    func testTheHistoryKeepsTheNewestLinesInOrder() {
        var t = terminal(5, 2, scrollback: 3)
        for number in 0..<10 { t.feed(bytes: Array("\(number)\r\n".utf8)) }
        XCTAssertEqual(t.historyRows, 3)
        XCTAssertEqual((0..<2).map { row(t, $0, offset: 3) }, ["6", "7"])
        XCTAssertEqual(screen(t), ["9", ""])
        t.resize(columns: 6, rows: 2)
        XCTAssertEqual(row(t, 0, offset: 3), "6")
    }

    func testShortLinesOfTheHistoryAreStillWholeRows() {
        var t = terminal(5, 2)
        // The third row goes on after its spaces; the first one ends there.
        t.feed(bytes: Array("a  \r\n\r\nb    c\r\nx\r\n".utf8))
        XCTAssertEqual((0..<2).map { t.visibleLine($0, scrollbackOffset: 4).count }, [5, 5])
        XCTAssertEqual(t.text(from: (0, 0), to: (4, 3)), "a\n\nb    c")
        t.resize(columns: 8, rows: 2)
        XCTAssertEqual(row(t, 0, offset: 1), "b    c")
    }

    func testNoHistory() {
        var t = terminal(5, 2, scrollback: 0)
        t.feed(bytes: Array("1\r\n2\r\n3".utf8))
        XCTAssertEqual(t.historyRows, 0)
        XCTAssertEqual(screen(t), ["2", "3"])
    }

    func testUTF8SplitBetweenReads() {
        var t = terminal()
        for byte in "Жъ漢😀".utf8 { t.feed(bytes: [byte]) }
        XCTAssertEqual(row(t, 0), "Жъ漢😀")
        XCTAssertEqual(t.cursorColumn, 6)
    }

    func testInvalidUTF8() {
        var t = terminal()
        t.feed(bytes: [0x41, 0xFF, 0xE0, 0x80, 0x80, 0xED, 0xA0, 0x80, 0x42])
        XCTAssertEqual(row(t, 0), "A\u{FFFD}\u{FFFD}\u{FFFD}B")
    }

    func testCharactersOfSeveralScalarsShareACell() {
        var t = terminal(20, 2)
        t.feed(bytes: Array("e\u{301}x🇧🇬👩\u{200D}🚀!".utf8))
        XCTAssertEqual(row(t, 0), "e\u{301}x🇧🇬👩\u{200D}🚀!")
        XCTAssertEqual(t.text(of: t.visibleLine(0)[0]), "e\u{301}")
        XCTAssertEqual(t.cursorColumn, 7)
        var bytes: [UInt8] = []
        t.appendText(of: t.visibleLine(0)[0], to: &bytes)
        XCTAssertEqual(String(decoding: bytes, as: UTF8.self), "e\u{301}")
    }

    func testColoursAndAttributes() {
        var t = terminal()
        t.feed(bytes: Array("\u{1b}[1;4;31;48;5;20mA\u{1b}[0;7;38;2;1;2;3mB\u{1b}[mC".utf8))
        let line = t.visibleLine(0)
        XCTAssertEqual(line[0].foreground, 1)
        XCTAssertEqual(line[0].background, 36)
        XCTAssertEqual(line[0].attributes, .bold)
        XCTAssertEqual(line[0].underline, 1)
        XCTAssertEqual(line[1].foreground, 0x1010203)
        XCTAssertEqual(line[1].attributes, .inverse)
        XCTAssertEqual(line[2].foreground, 7)
        XCTAssertEqual(line[2].attributes, [])
    }

    func testEditingInTheLine() {
        var t = terminal()
        t.feed(bytes: Array("abcdef\u{1b}[3G\u{1b}[2P".utf8))
        XCTAssertEqual(row(t, 0), "abef")
        t.feed(bytes: Array("\u{1b}[2@".utf8))
        XCTAssertEqual(row(t, 0), "ab  ef")
        t.feed(bytes: Array("\u{1b}[4hXY\u{1b}[4l".utf8))
        XCTAssertEqual(row(t, 0), "abXY  ef")
        t.feed(bytes: Array("\u{1b}[K".utf8))
        XCTAssertEqual(row(t, 0), "abXY")
    }

    func testScrollRegion() {
        var t = terminal(5, 4)
        t.feed(bytes: Array("1\r\n2\r\n3\r\n4\u{1b}[2;3r\u{1b}[3;1H\n".utf8))
        XCTAssertEqual(screen(t), ["1", "3", "", "4"])
        XCTAssertEqual(t.historyRows, 0)
        t.feed(bytes: Array("\u{1b}[2;1H\u{1b}M".utf8))
        XCTAssertEqual(screen(t), ["1", "", "3", "4"])
    }

    func testInsertedAndDeletedLines() {
        var t = terminal(5, 4)
        t.feed(bytes: Array("1\r\n2\r\n3\r\n4\u{1b}[2;1H\u{1b}[L".utf8))
        XCTAssertEqual(screen(t), ["1", "", "2", "3"])
        t.feed(bytes: Array("\u{1b}[2M".utf8))
        XCTAssertEqual(screen(t), ["1", "3", "", ""])
    }

    func testErasingPartsOfTheScreen() {
        var t = terminal(5, 3)
        t.feed(bytes: Array("abc\r\ndef\r\nghi\u{1b}[2;2H\u{1b}[J".utf8))
        XCTAssertEqual(screen(t), ["abc", "d", ""])
        t.feed(bytes: Array("\u{1b}[1J".utf8))
        XCTAssertEqual(screen(t), ["", "", ""])
    }

    func testTabStops() {
        var t = terminal(20, 2)
        t.feed(bytes: Array("a\tb\t\tc".utf8))
        XCTAssertEqual(row(t, 0), "a       b          c")
        t.feed(bytes: Array("\u{1b}[3g\r\td".utf8))
        XCTAssertEqual(t.visibleLine(0)[19].glyph, 0x64)
    }

    func testLineDrawing() {
        var t = terminal()
        t.feed(bytes: Array("\u{1b}(0lqkx|}\u{1b}(Bq".utf8))
        XCTAssertEqual(row(t, 0), "┌─┐│≠£q")
    }

    func testHugeNumbersDoNoHarm() {
        var t = terminal()
        for final in "ABCDEFGHJKLMPSTXdr@b" { t.feed(bytes: Array("a\u{1b}[9223372036854775807\(final)".utf8)) }
        t.feed(bytes: Array("\u{1b}[99999999999999999999;1Hx".utf8))
        XCTAssertEqual(t.visibleLine(0).count, 10)
    }

    /// vim sends "ESC [ > 4 ; 2 m" for xterm's key modes: it is no colour.
    func testSequencesOfOtherTerminalsAreIgnored() {
        var t = terminal()
        t.feed(bytes: Array("\u{1b}[31m\u{1b}[>4;2mA".utf8))
        XCTAssertEqual(t.visibleLine(0)[0].foreground, 1)
        XCTAssertEqual(t.visibleLine(0)[0].attributes, [])
    }

    func testReflowKeepsTheText() {
        var t = terminal(10, 3)
        t.feed(bytes: Array("0123456789abcde\r\nend".utf8))
        t.resize(columns: 5, rows: 3)
        XCTAssertEqual(screen(t), ["56789", "abcde", "end"])
        t.resize(columns: 20, rows: 3)
        XCTAssertEqual(screen(t).filter { !$0.isEmpty }, ["0123456789abcde", "end"])
        t.feed(bytes: Array("!".utf8))
        XCTAssertTrue(screen(t).contains("end!"))
    }

    func testAShorterWindowKeepsThePromptInSight() {
        var t = terminal(10, 6)
        t.feed(bytes: Array("$ ".utf8))
        t.resize(columns: 10, rows: 3)
        XCTAssertEqual(screen(t), ["$", "", ""])
        XCTAssertEqual(t.historyRows, 0)
        XCTAssertEqual(t.cursorRow, 0)
    }

    /// Resizing the window under vim or less, and leaving it.
    func testResizeInTheAlternateScreen() {
        for (columns, rows) in [(20, 6), (4, 2), (10, 6), (20, 3)] {
            var t = terminal(10, 3)
            t.feed(bytes: Array("shell\u{1b}[?1049hprogram\r\n2\r\n3".utf8))
            t.resize(columns: columns, rows: rows)
            XCTAssertEqual(t.visibleLine(0).count, columns)
            XCTAssertEqual(t.historyRows, 0, "the program's screen is no history")
            t.feed(bytes: Array("\u{1b}[?1049l".utf8))
            XCTAssertEqual((0..<rows).map { t.visibleLine($0).count }, Array(repeating: columns, count: rows))
            t.feed(bytes: Array("!".utf8))
            XCTAssertTrue(t.text(from: (0, 0), to: (columns - 1, t.historyRows + rows - 1))
                .replacingOccurrences(of: "\n", with: "").contains("shell!"), "\(columns)x\(rows)")
        }
    }

    func testWordsAndSelectedText() {
        var t = terminal(10, 2)
        t.feed(bytes: Array("one\r\ntwo три\r\nx".utf8))
        let word = t.wordRange(at: 1, column: 5)
        XCTAssertEqual(word?.start.column, 4)
        XCTAssertEqual(word?.end.column, 6)
        XCTAssertEqual(t.text(from: (4, 1), to: (6, 1)), "три")
        XCTAssertNil(t.wordRange(at: 99, column: 0))
    }

    /// The cursor waits at the end of a full row; a move must end that wait.
    func testMovingTheCursorAfterAFullRow() {
        for move in ["\u{1b}[1;1H", "\u{1b}[1d\u{1b}[1G", "\u{1b}[1F"] {
            var t = terminal(5, 3)
            t.feed(bytes: Array("\r\nabcde\(move)X".utf8))
            XCTAssertEqual(screen(t), ["X", "abcde", ""], move)
        }
    }

    func testErasedRowsAreNoLongerOneLine() {
        var t = terminal(5, 3)
        t.feed(bytes: Array("abcdefg\u{1b}[1;1H\u{1b}[2Kone".utf8))
        t.resize(columns: 10, rows: 3)
        XCTAssertEqual(screen(t), ["one", "fg", ""])
    }

    func testResizeKeepsTheTextInItsPlace() {
        var t = terminal(10, 3)
        t.feed(bytes: Array("a\r\nb".utf8))
        t.resize(columns: 10, rows: 6)
        XCTAssertEqual(screen(t), ["a", "b", "", "", "", ""])
        // After "clear" the old text must not come back.
        t.feed(bytes: Array("\r\n1\r\n2\r\n3\r\n4\r\n5\u{1b}[H\u{1b}[2J$ ".utf8))
        XCTAssertEqual(t.historyRows, 1)
        t.resize(columns: 12, rows: 6)
        XCTAssertEqual(screen(t), ["$", "", "", "", "", ""])
        XCTAssertEqual([t.cursorRow, t.cursorColumn], [0, 2])
        t.resize(columns: 3, rows: 6)
        t.resize(columns: 12, rows: 6)
        XCTAssertEqual(screen(t), ["$", "", "", "", "", ""])
    }

    func testAShortWindowGetsItsTextBack() {
        var t = terminal(10, 4)
        t.feed(bytes: Array("1\r\n2\r\n3\r\n4".utf8))
        t.resize(columns: 10, rows: 2)
        XCTAssertEqual(screen(t), ["3", "4"])
        t.resize(columns: 10, rows: 4)
        XCTAssertEqual(screen(t), ["1", "2", "3", "4"])
        XCTAssertEqual(t.historyRows, 0)
    }

    func testResizeAfterAFullRow() {
        for columns in [5, 7] {
            var t = terminal(5, 3)
            t.feed(bytes: Array("abcde".utf8))
            t.resize(columns: columns, rows: 4)
            t.feed(bytes: Array("fg".utf8))
            XCTAssertEqual(t.text(from: (0, 0), to: (columns - 1, 1)).filter { $0 != "\n" }, "abcdefg")
        }
    }

    func testDefaultColoursComeBack() {
        var t = TerminalBuffer(columns: 5, rows: 2, defaultForeground: 0x1000000, defaultBackground: 0x1ffffff)
        t.feed(bytes: Array("\u{1b}[31;44mA\u{1b}[0mB\u{1b}[31;44m\u{1b}[39;49mC".utf8))
        for column in 1...2 {
            XCTAssertEqual(t.visibleLine(0)[column].foreground, 0x1000000)
            XCTAssertEqual(t.visibleLine(0)[column].background, 0x1ffffff)
        }
    }

    func testErasingLeavesTheColourOfTheBackground() {
        var t = terminal(5, 2)
        t.feed(bytes: Array("\u{1b}[44m\u{1b}[K".utf8))
        XCTAssertEqual(t.visibleLine(0)[4].background, 4)
    }

    func testUnknownSequencesPrintNothing() {
        var t = terminal()
        t.feed(bytes: Array("ab\u{1b} F\u{1b}[?u\u{1b}[?1\u{1b}[31mc".utf8))
        XCTAssertEqual(row(t, 0), "abc")
        XCTAssertEqual(t.visibleLine(0)[2].foreground, 1)
    }

    func testALongLineIsCopiedAsOne() {
        var t = terminal(5, 4)
        t.feed(bytes: Array("abcdefg\r\nxy".utf8))
        XCTAssertEqual(t.text(from: (0, 0), to: (4, 2)), "abcdefg\nxy")
    }

    func testDroppedRows() {
        var t = terminal(5, 2, scrollback: 2)
        for number in 0..<6 { t.feed(bytes: Array("\(number)\r\n".utf8)) }
        XCTAssertEqual([t.historyRows, t.droppedRows], [2, 3])
        t.clearScrollback()
        XCTAssertEqual([t.historyRows, t.droppedRows], [0, 5])
    }

    func testPastedText() {
        XCTAssertEqual(PastedText.bytes("a\r\nb\n\n", isBracketed: false), Array("a\rb\r\r".utf8))
        XCTAssertEqual(PastedText.bytes("x\u{1b}[201~y", isBracketed: true), Array("\u{1b}[200~x[201~y\u{1b}[201~".utf8))
    }

    func testReports() {
        var t = terminal()
        t.feed(bytes: Array("ab\u{1b}[6n\u{1b}[c\u{1b}]0;Title\u{7}\u{7}".utf8))
        XCTAssertEqual(String(decoding: t.takeResponses(), as: UTF8.self), "\u{1b}[1;3R\u{1b}[?1;2c")
        XCTAssertEqual(t.title, "Title")
        XCTAssertEqual(t.bellCount, 1)
    }
}
