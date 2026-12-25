import XCTest
@testable import DtPadCore

class TempCase: XCTestCase {
    var dir = ""
    override func setUpWithError() throws {
        dir = NSTemporaryDirectory() + "dtpad-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: dir) }
    func path(_ n: String) -> String { dir + "/" + n }
    func put(_ n: String, _ d: Data) { FileManager.default.createFile(atPath: path(n), contents: d) }
    func get(_ n: String) -> String? { FileManager.default.contents(atPath: path(n)).map { String(decoding: $0, as: UTF8.self) } }
}

final class OptionsTests: XCTestCase {
    func testParse() throws {
        let o = try PadOptions.parse(["-statusLine", "-wrapToFit", "-noReadOnlyWarning", "-noNameChange", "-viewOnly",
                                      "-session", "s.dt", "/tmp/f.txt"])
        XCTAssertTrue(o.statusLine); XCTAssertTrue(o.wrapToFit); XCTAssertFalse(o.readOnlyWarning)
        XCTAssertFalse(o.nameChange); XCTAssertTrue(o.viewOnly); XCTAssertEqual(o.session, "s.dt")
        XCTAssertEqual(o.fileName, "/tmp/f.txt")
        XCTAssertTrue(try PadOptions.parse([]).readOnlyWarning)
        XCTAssertThrowsError(try PadOptions.parse(["-bogus"])) { XCTAssertEqual($0 as? PadOptions.ParseError, .badOption("-bogus")) }
        XCTAssertThrowsError(try PadOptions.parse(["-session"]))
        XCTAssertTrue(PadOptions.usage(badOption: "-x", program: "dtpad").hasPrefix("'-x' is a bad option."))
    }
}

final class DocumentTests: XCTestCase {
    func testTypingUndoCoalescing() {
        let d = TextDocument()
        for ch in "hello" { d.insert(String(ch)) }
        XCTAssertEqual(d.text, "hello"); XCTAssertTrue(d.modified)
        d.undo()
        XCTAssertEqual(d.text, ""); XCTAssertFalse(d.modified)   // обединено в една стъпка
        d.redo(); XCTAssertEqual(d.text, "hello"); XCTAssertEqual(d.cursor, 5)
        d.markSaved(); XCTAssertFalse(d.modified)
        d.insert("!"); XCTAssertTrue(d.modified)
        d.undo(); XCTAssertFalse(d.modified)
    }

    func testBackspaceDeleteAndSelection() {
        let d = TextDocument(text: "abcdef")
        d.setCursor(6); d.deleteBackward(); d.deleteBackward()
        XCTAssertEqual(d.text, "abcd")
        d.undo(); XCTAssertEqual(d.text, "abcdef")
        d.setCursor(1); d.setCursor(4, extendSelection: true)
        XCTAssertEqual(d.selectedText, "bcd")
        d.insert("X"); XCTAssertEqual(d.text, "aXef")
        d.selectAll(); d.cut(); XCTAssertEqual(d.text, ""); XCTAssertEqual(TextDocument.clipboard, "aXef")
        d.paste(); XCTAssertEqual(d.text, "aXef")
    }

    func testClearReplacesWithSpacesDeleteRemoves() {
        let d = TextDocument(text: "ab\ncd")
        d.select(1..<4); d.clearSelection()
        XCTAssertEqual(d.text, "a \n d")
        d.select(0..<2); d.deleteSelection()
        XCTAssertEqual(d.text, "\n d")
    }

    func testOverstrikeAndViewOnly() {
        let d = TextDocument(text: "abc\nd")
        d.overstrike = true; d.setCursor(1); d.insert("XY")
        XCTAssertEqual(d.text, "aXY\nd")
        d.setCursor(3); d.insert("Z")           // над нов ред не се презаписва
        XCTAssertEqual(d.text, "aXYZ\nd")
        d.viewOnly = true; d.insert("!"); d.deleteForward()
        XCTAssertEqual(d.text, "aXYZ\nd")
    }

    func testLinesAndColumns() {
        let d = TextDocument(text: "one\ntwo\nthree")
        XCTAssertEqual(d.lineCount, 3)
        XCTAssertEqual(d.lineAndColumn(5).line, 2); XCTAssertEqual(d.lineAndColumn(5).column, 2)
        XCTAssertEqual(d.offset(ofLine: 3), 8)
        XCTAssertEqual(d.lineStart(6), 4); XCTAssertEqual(d.lineEnd(4), 7)
    }

    func testFindChange() {
        let d = TextDocument(text: "Foo bar foo BAZ foo")
        XCTAssertTrue(d.find("foo")); XCTAssertEqual(d.selection, 8..<11)
        XCTAssertTrue(d.find("foo")); XCTAssertEqual(d.selection, 16..<19)
        XCTAssertTrue(d.find("foo")); XCTAssertEqual(d.selection, 8..<11)    // обикаля
        XCTAssertTrue(d.find("foo", forward: false)); XCTAssertEqual(d.selection, 16..<19)   // „Foo“ в началото не съвпада (регистър) -> обикаля
        XCTAssertTrue(d.find("foo", forward: false, wrap: false)); XCTAssertEqual(d.selection, 8..<11)
        d.setCursor(0)
        XCTAssertTrue(d.find("FOO", caseSensitive: false)); XCTAssertEqual(d.selection, 0..<3)
        XCTAssertFalse(d.find("zzz"))
        XCTAssertTrue(d.change("foo", to: "X", caseSensitive: false)); XCTAssertEqual(d.text, "X bar foo BAZ foo")
        XCTAssertEqual(d.changeAll("foo", to: "qq"), 2); XCTAssertEqual(d.text, "X bar qq BAZ qq")
        d.undo(); XCTAssertEqual(d.text, "X bar foo BAZ foo")
    }

    func testWrapLayoutAndHardBreaks() {
        let d = TextDocument(text: "aaa bbb ccc\nxx")
        let l = LineLayout(d, columns: 8)
        XCTAssertEqual(l.lines.map { String(String.UnicodeScalarView(d.scalars[$0.start..<$0.end])) }, ["aaa bbb ", "ccc", "xx"])
        XCTAssertEqual(l.lines.map(\.soft), [true, false, false])
        XCTAssertEqual(LineLayout.textWithHardBreaks(d, columns: 8), "aaa bbb \nccc\nxx")
        XCTAssertEqual(l.index(of: 8), 1)
        XCTAssertEqual(l.move(from: 1, by: 1, desiredColumn: 1), 9)
        // дълга дума без интервали се реже по ширина
        let long = TextDocument(text: "abcdefghij")
        XCTAssertEqual(LineLayout(long, columns: 4).lines.map(\.end), [4, 8, 10])
        XCTAssertEqual(LineLayout(TextDocument(text: ""), columns: 5).lines.count, 1)
    }

    func testFormat() {
        let s = FormatSettings(leftMargin: 3, rightMargin: 14, alignment: .left)
        XCTAssertEqual(TextFormatter.reflow("the quick brown fox jumps over", s), "  the quick\n  brown fox\n  jumps over")
        let j = FormatSettings(leftMargin: 1, rightMargin: 12, alignment: .justify)
        XCTAssertEqual(TextFormatter.reflow("aa bb cc dd ee", j), "aa  bb cc dd\nee")
        let r = FormatSettings(leftMargin: 1, rightMargin: 10, alignment: .right)
        XCTAssertEqual(TextFormatter.reflow("hi", r), "        hi")

        let d = TextDocument(text: "one two\nthree\n\nfour five six seven")
        d.setCursor(0)
        XCTAssertTrue(d.formatParagraph(FormatSettings(rightMargin: 9)))
        XCTAssertEqual(d.text, "one two\nthree\n\nfour five six seven")   // вече е ≤ 9? „one two“ (7) + three
        XCTAssertTrue(d.formatAll(FormatSettings(rightMargin: 40)))
        XCTAssertEqual(d.text, "one two three\n\nfour five six seven")
        d.undo(); XCTAssertEqual(d.text, "one two\nthree\n\nfour five six seven")
        XCTAssertNil(TextDocument(text: "  \n").paragraphRange(at: 0))
    }
}

final class FileIOTests: TempCase {
    func testLoadStatuses() {
        put("a.txt", Data("héllo\nwörld".utf8))
        XCTAssertEqual(PadFileIO.load(path("a.txt")).status, .ok)
        XCTAssertEqual(PadFileIO.load(path("a.txt")).text, "héllo\nwörld")
        XCTAssertEqual(PadFileIO.load(path("missing")).status, .nonexistentFile)
        XCTAssertEqual(PadFileIO.load(dir).status, .directory)
        XCTAssertEqual(PadFileIO.load("/dev/null").status, .charSpecialFile)
        put("n.bin", Data([0x61, 0, 0x62]))
        let n = PadFileIO.load(path("n.bin"))
        XCTAssertEqual(n.status, .nullsRemoved); XCTAssertEqual(n.text, "ab")
        put("l1.txt", Data([0x63, 0x61, 0x66, 0xE9]))          // „café“ в Latin-1
        let l = PadFileIO.load(path("l1.txt"))
        XCTAssertEqual(l.text, "café"); XCTAssertEqual(l.encoding, .latin1)
        XCTAssertEqual(PadFileIO.save("café!", to: path("l1.txt"), overwrite: true, encoding: .latin1), .ok)
        XCTAssertEqual(FileManager.default.contents(atPath: path("l1.txt")), Data([0x63, 0x61, 0x66, 0xE9, 0x21]))
        if getuid() != 0 {
            put("ro.txt", Data("x".utf8)); chmod(path("ro.txt"), 0o444)
            XCTAssertEqual(PadFileIO.load(path("ro.txt")).status, .readOnlyFile)
        }
    }

    func testSaveRules() {
        XCTAssertEqual(PadFileIO.save("x", to: path("s.txt"), overwrite: false), .ok)
        XCTAssertEqual(PadFileIO.save("y", to: path("s.txt"), overwrite: false), .fileExists)
        XCTAssertEqual(get("s.txt"), "x")
        XCTAssertEqual(PadFileIO.save("y", to: path("s.txt"), overwrite: true), .ok)
        XCTAssertEqual(PadFileIO.save("y", to: dir, overwrite: true), .directory)
        XCTAssertEqual(PadFileIO.save("y", to: path("no/such/f"), overwrite: true), .noSuchDirectory)
        // запис на място запазва права
        chmod(path("s.txt"), 0o640)
        _ = PadFileIO.save("z", to: path("s.txt"), overwrite: true)
        var st = stat(); stat(path("s.txt"), &st); XCTAssertEqual(st.st_mode & 0o777, 0o640)
    }

    func testAddPoundAndPanicNames() {
        XCTAssertEqual(PadFileIO.addPound(nil), "#UNTITLED#")
        XCTAssertEqual(PadFileIO.addPound("/tmp/a.txt"), "/tmp/#a.txt#")
        XCTAssertEqual(PadFileIO.addPound("rel.txt"), "#rel.txt#")
        XCTAssertEqual(PadFileIO.addPound("/a"), "/#a#")
        XCTAssertEqual(PadFileIO.addPound("/tmp/#a.txt#"), "/tmp/##a.txt#")
        put("#f#", Data())
        XCTAssertEqual(PadFileIO.panicSavePath(for: path("f")), path("##f#"))   // като AddPound в C: без втори краен #
        put("#f#", Data()); put("##f#", Data()); put("###f#", Data())
        XCTAssertNil(PadFileIO.panicSavePath(for: path("f")))
    }
}

final class SessionTests: TempCase {
    func testLoadScenariosAndMessages() {
        var o = PadOptions(); o.missingFileWarning = true
        let s = PadSession(options: o)
        XCTAssertEqual(s.load(path("new.txt")), .nonexistentFile)
        XCTAssertEqual(s.fileName, path("new.txt"))
        XCTAssertFalse(s.fileExists)
        XCTAssertEqual(s.drainMessages(), [PadMessage(text: "This file does not exist.", severity: .warning)])
        XCTAssertEqual(s.title, "Text Editor - new.txt")

        XCTAssertEqual(s.load(dir), .directory)
        XCTAssertNil(s.fileName); XCTAssertEqual(s.title, "Text Editor - (UNTITLED)")
        XCTAssertEqual(s.drainMessages().first?.severity, .error)

        XCTAssertEqual(s.load(path("-weird")), .nonexistentFile)
        XCTAssertNil(s.fileName)

        let quiet = PadSession(options: PadOptions())          // по подразбиране няма предупреждение за липсващ файл
        quiet.load(path("nothing")); XCTAssertTrue(quiet.drainMessages().isEmpty)
        var vo = PadOptions(); vo.viewOnly = true
        let v = PadSession(options: vo); v.load(path("nothing"))
        XCTAssertEqual(v.drainMessages().first?.severity, .error)
        XCTAssertEqual(v.statusMessage, "View Only")
    }

    func testSaveAsNameChangeAndOverwrite() {
        let s = PadSession()
        XCTAssertEqual(s.save(), .needsFileName)
        s.doc.insert("hello")
        XCTAssertEqual(s.saveAs(path("a.txt")), .ok)
        XCTAssertEqual(s.fileName, path("a.txt")); XCTAssertFalse(s.doc.modified)
        s.doc.insert("!")
        XCTAssertEqual(s.saveAs(path("a.txt")), .fileExists)           // UI трябва да пита
        XCTAssertTrue(s.doc.modified)
        XCTAssertEqual(s.saveAs(path("a.txt"), overwrite: true), .ok)
        XCTAssertEqual(get("a.txt"), "hello!")

        var o = PadOptions(); o.nameChange = false
        let t = PadSession(options: o)
        t.load(path("a.txt")); t.doc.insert("Z")
        XCTAssertEqual(t.saveAs(path("copy.txt")), .ok)
        XCTAssertEqual(t.fileName, path("a.txt"))                       // -noNameChange
        XCTAssertNotNil(get("copy.txt"))
    }

    func testWrapSaveWithNewlinesAndInclude() {
        var o = PadOptions(); o.wrapToFit = true
        let s = PadSession(options: o)
        s.wrapColumns = 8; s.doc.insert("aaa bbb ccc")
        XCTAssertEqual(s.saveAs(path("w.txt")), .ok); XCTAssertEqual(get("w.txt"), "aaa bbb ccc")
        s.saveWithNewlines = true
        XCTAssertEqual(s.saveAs(path("w2.txt")), .ok); XCTAssertEqual(get("w2.txt"), "aaa bbb \nccc")

        put("inc.txt", Data("INC".utf8))
        s.doc.setCursor(3)
        XCTAssertEqual(s.include(path("inc.txt")), .ok)
        XCTAssertEqual(s.doc.text, "aaaINC bbb ccc")
        XCTAssertEqual(s.include(path("none")), .nonexistentFile)
        XCTAssertEqual(s.drainMessages().last?.severity, .error)
    }

    func testCloseDecisionAndPanicSave() {
        let s = PadSession()
        XCTAssertEqual(s.closeDecision(), .close)
        s.doc.insert("x"); XCTAssertEqual(s.closeDecision(), .askUser)

        var o = PadOptions(); o.saveOnClose = true
        let a = PadSession(options: o)
        a.load(path("auto.txt")); a.doc.insert("data")
        XCTAssertEqual(a.closeDecision(), .close); XCTAssertEqual(get("auto.txt"), "data")

        let bad = PadSession(options: o)
        bad.load(path("no/dir/f.txt")); bad.doc.insert("q")
        if case .stay = bad.closeDecision() {} else { XCTFail("expected stay") }
        XCTAssertFalse(bad.options.saveOnClose)
        XCTAssertEqual(bad.closeDecision(), .askUser)

        let p = PadSession(); p.load(path("p.txt")); p.doc.insert("rescue")
        XCTAssertEqual(p.panicSave(), path("#p.txt#")); XCTAssertEqual(get("#p.txt#"), "rescue")
    }
}
