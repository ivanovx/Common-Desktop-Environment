import EDSGeometry
import MotifControls
import MotifGraphics
import XCTest

final class FormModelTests: XCTestCase {
    private let track = PixelRect(x: 10, y: 0, width: 122, height: 16)

    func testSliderClampsAndReportsChanges() {
        var slider = SliderModel(range: 0...100, value: 500)
        XCTAssertEqual(slider.value, 100)
        XCTAssertFalse(slider.set(101))
        XCTAssertTrue(slider.set(-5))
        XCTAssertEqual(slider.value, 0)
        XCTAssertEqual(slider.page, 10)
        XCTAssertEqual(SliderModel(range: 1...5, value: 1).page, 1)
    }

    func testSliderThumbAndValueAgree() {
        for value in 0...100 {
            let slider = SliderModel(range: 0...100, value: value)
            let thumb = slider.thumb(in: track, length: 22)
            XCTAssertEqual(slider.value(forThumbAt: thumb.x, in: track, length: 22), value)
        }
        let slider = SliderModel(range: 82...9000, value: 82)
        XCTAssertEqual(slider.value(forThumbAt: -50, in: track, length: 22), 82)
        XCTAssertEqual(slider.value(forThumbAt: 900, in: track, length: 22), 9000)
    }

    func testSliderWithoutRoom() {
        let slider = SliderModel(range: 5...5, value: 5)
        XCTAssertEqual(slider.thumb(in: track, length: 22).x, 10)
        XCTAssertEqual(SliderModel(range: 0...9, value: 4).value(forThumbAt: 50, in: track, length: 200), 4)
    }

    func testSingleSelectionFollowsTheCursor() {
        var list = ListModel(items: (0..<20).map(String.init), visibleRows: 5)
        XCTAssertTrue(list.activate(3))
        XCTAssertFalse(list.activate(3))
        XCTAssertFalse(list.activate(20))
        XCTAssertTrue(list.move(by: 4))
        XCTAssertEqual(list.selected, [7])
        XCTAssertEqual(list.top, 3)
        XCTAssertTrue(list.move(by: 100))
        XCTAssertEqual(list.selected, [19])
        XCTAssertEqual(list.top, list.maximumTop)
    }

    func testMultipleSelectionKeepsOneRow() {
        var list = ListModel(items: ["a", "b", "c"], visibleRows: 3, policy: .multiple)
        list.select([1, 9])
        XCTAssertEqual(list.selected, [1])
        XCTAssertFalse(list.activate(1))
        XCTAssertTrue(list.activate(2))
        XCTAssertTrue(list.activate(1))
        XCTAssertEqual(list.selected, [2])
        XCTAssertFalse(list.move(by: -1))
        XCTAssertEqual(list.selected, [2])
    }

    func testListScrollBar() {
        let bar = PixelRect(x: 0, y: 10, width: 14, height: 100)
        XCTAssertNil(ListModel(items: ["a"], visibleRows: 5).thumb(in: bar))
        var list = ListModel(items: (0..<50).map(String.init), visibleRows: 5)
        for top in 0...45 {
            list.scroll(to: top)
            XCTAssertEqual(list.top(forThumbAt: list.thumb(in: bar)!.y, in: bar), top)
        }
        list.scroll(to: 99)
        XCTAssertEqual(list.top, 45)
        list.replace(["x"], selected: [0])
        XCTAssertEqual(list.top, 0)
    }

    func testEmptyList() {
        var list = ListModel(items: [], visibleRows: 5)
        XCTAssertFalse(list.move(by: 1))
        XCTAssertFalse(list.activate(0))
        list.select([0])
        XCTAssertEqual(list.selected, [])
    }
}

final class TextModelTests: XCTestCase {
    func testTypingReplacesTheSelection() {
        var model = TextModel("hello world")
        model.selectWord(at: 8)
        XCTAssertEqual(model.selectedText, "world")
        model.insert("EDS")
        XCTAssertEqual(model.text, "hello EDS")
        model.deleteBackward()
        model.move(to: 0)
        model.deleteForward()
        XCTAssertEqual(model.text, "ello ED")
    }

    func testMaximumLength() {
        var model = TextModel("ab", maximumLength: 3)
        model.insert("cde")
        XCTAssertEqual(model.text, "abc")
        model.selectAll()
        model.insert("я")
        XCTAssertEqual(model.text, "я")
    }

    func testArrowsLeaveTheSelection() {
        var model = TextModel("abcd")
        model.move(to: 1)
        model.move(to: 3, extending: true)
        model.moveLeft()
        XCTAssertEqual(model.caret, 1)
        XCTAssertTrue(model.selection.isEmpty)
    }

    func testLinesAndPlaces() {
        let text = Array("one two three\n\nx"), lines = TextLines(text, columns: 8)
        XCTAssertEqual(lines.lines.map { String(text[$0]) }, ["one two ", "three", "", "x"])
        XCTAssertEqual(lines.place(of: 8).line, 1)
        XCTAssertEqual(lines.place(of: 8).column, 0)
        XCTAssertEqual(lines.place(of: text.count).line, 3)
        XCTAssertEqual(lines.position(line: 1, column: 99), 13)
        XCTAssertEqual(lines.position(line: 9, column: 0), text.count)
        XCTAssertEqual(TextLines([]).lines.count, 1)
        // A word longer than a line is cut.
        XCTAssertEqual(TextLines(Array("abcdefgh"), columns: 3).lines.map(\.count), [3, 3, 2])
    }

    func testMenuShortcuts() {
        var ran = ""
        let items = [FormMenuItem("A", shortcut: "Ctrl+A", isEnabled: false) { ran = "a" },
                     FormMenuItem("More", children: [FormMenuItem("B", shortcut: "F5") { ran = "b" }])]
        XCTAssertNil(FormMenuItem.find("Ctrl+A", in: items))
        FormMenuItem.find("F5", in: items)?.action()
        XCTAssertEqual(ran, "b")
    }
}
