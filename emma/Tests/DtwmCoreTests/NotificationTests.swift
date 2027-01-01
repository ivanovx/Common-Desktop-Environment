import DtwmCore
import XCTest

final class NotificationTests: XCTestCase {
    func testPlainText() {
        XCTAssertEqual(DesktopNotification.plainText("<b>Bold</b> &amp; <a href=\"x\">link</a>"), "Bold & link")
        XCTAssertEqual(DesktopNotification.plainText("1 < 2 && 3 > 2"), "1 < 2 && 3 > 2")
        XCTAssertEqual(DesktopNotification.plainText("a<br/>b &#1078;&#x416;"), "a\nb жЖ")
        XCTAssertEqual(DesktopNotification.plainText("<b"), "<b")
    }

    func testActionsAndLifetime() {
        let mail = DesktopNotification(summary: "New\nmail", actions: ["default", "Open", "read", "Mark as read", "odd"])
        XCTAssertEqual(mail.summary, "New mail")
        XCTAssertTrue(mail.hasDefaultAction)
        XCTAssertEqual(mail.actions, [.init(key: "read", label: "Mark as read")])
        XCTAssertEqual(mail.lifetime, 7)
        XCTAssertNil(DesktopNotification(summary: "x", urgency: .critical).lifetime)
        XCTAssertNil(DesktopNotification(summary: "x", timeout: 0).lifetime)
        XCTAssertEqual(DesktopNotification(summary: "x", timeout: 2500).lifetime, 2.5)
    }

    func testList() {
        var list = NotificationList()
        let first = list.add(DesktopNotification(summary: "a")).id
        XCTAssertEqual(first, 1)
        XCTAssertEqual(list.add(DesktopNotification(summary: "b"), replacing: first).id, first)
        XCTAssertEqual(list.items.map(\.summary), ["b"])
        // A number that is gone is a new notification.
        XCTAssertEqual(list.add(DesktopNotification(summary: "c"), replacing: 77).id, 2)
        XCTAssertTrue(list.remove(1))
        XCTAssertFalse(list.remove(1))
        for _ in 0..<NotificationList.limit - 1 { XCTAssertNil(list.add(DesktopNotification(summary: "n")).evicted) }
        XCTAssertEqual(list.add(DesktopNotification(summary: "last")).evicted, 2)
    }
}
