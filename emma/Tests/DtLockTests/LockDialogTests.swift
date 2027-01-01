import MotifScreen
import MotifX11
import XCTest
@testable import dtlock

final class LockDialogTests: XCTestCase {
    private var actions: [LockDialog.Action] = []

    private func make(layout: String? = nil) -> LockDialog {
        let dialog = LockDialog(user: "nora", title: "Nora Berg", picture: nil)
        dialog.layout = layout
        dialog.perform = { [unowned self] in if $0 != .typed { actions.append($0) } }
        return dialog
    }

    private func type(_ text: String, _ dialog: LockDialog) {
        for scalar in text.unicodeScalars { dialog.key(KeyInput(symbol: UInt(scalar.value))) }
    }

    private func click(_ item: LockDialog.Item, _ dialog: LockDialog) {
        let area = dialog.frame(of: item)
        for event in [PointerEvent.motion, .press, .release] {
            dialog.pointer(event, x: area.x + area.width / 2, y: area.y + area.height / 2)
        }
    }

    func testPasswordAndEnter() {
        let dialog = make()
        type("s3 cret", dialog)
        dialog.key(KeyInput(symbol: XKey.enter))
        XCTAssertEqual(actions, [.unlock(password: "s3 cret")])
    }

    /// The key that wakes the screen must not count as a wrong password.
    func testNothingTypedIsNoAttempt() {
        let dialog = make()
        dialog.key(KeyInput(symbol: XKey.enter))
        XCTAssertEqual(actions, [])
    }

    /// A user without a password must get out too.
    func testButtonTriesTheEmptyPassword() {
        let dialog = make()
        click(.unlock, dialog)
        XCTAssertEqual(actions, [.unlock(password: "")])
    }

    func testBusyDialogTakesNothing() {
        let dialog = make()
        type("abc", dialog)
        dialog.isBusy = true
        dialog.key(KeyInput(symbol: XKey.enter))
        type("d", dialog)
        click(.clear, dialog)
        XCTAssertEqual(actions, [])
        XCTAssertEqual(dialog.password.text, "abc")
    }

    func testClear() {
        let dialog = make()
        type("abc", dialog)
        dialog.message = "wrong"
        dialog.key(KeyInput(symbol: XKey.escape))
        XCTAssertEqual(dialog.password.text, "")
        XCTAssertEqual(dialog.message, "")
    }

    func testTypingComesBackToThePassword() {
        let dialog = make()
        dialog.key(KeyInput(symbol: XKey.tab))
        XCTAssertEqual(dialog.focus, .unlock)
        type("a", dialog)
        XCTAssertEqual(dialog.focus, .password)
        XCTAssertEqual(dialog.password.text, "a")
    }

    func testLayoutButton() {
        let dialog = make(layout: "US")
        click(.layout, dialog)
        XCTAssertEqual(actions, [.nextLayout])
        XCTAssertEqual(make().frame(of: .layout), .zero)
    }

    func testLayoutNames() {
        XCTAssertEqual(KeyboardGroups.names(rules: ["evdev", "pc105", "us,bg", ",phonetic", ""]), ["US", "BG"])
        XCTAssertEqual(KeyboardGroups.names(rules: []), [])
    }

    func testItemsStayInTheFrame() {
        let dialog = make(layout: "US")
        let client = DialogFrame.client(width: dialog.size.width, height: dialog.size.height)
        for item in LockDialog.Item.allCases { XCTAssertEqual(dialog.frame(of: item).intersection(client), dialog.frame(of: item)) }
    }
}
