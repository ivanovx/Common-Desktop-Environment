import CCairo
import DtLoginCore
import MotifX11
import XCTest
@testable import DtGreetUI
@testable import MotifScreen
#if canImport(Glibc)
import Glibc
#endif

final class LoginDialogTests: XCTestCase {
    private var actions: [LoginDialog.Action] = []

    private func make(users: [String] = ["niels", "nora", "root"], local: Bool = true, shutdown: Bool = true,
                      languages: [String] = []) -> LoginDialog {
        var options = LoginDialogOptions()
        options.users = users.map { LoginUser(name: $0, isRoot: $0 == "root") }
        options.sessions = [SessionChoice(code: 9, name: "CDE Desktop"), SessionChoice(code: 12, name: "Last Session"),
                            SessionChoice(code: 6, name: "Failsafe Session")]
        options.languages = languages
        options.language = languages.last ?? ""
        options.isLocal = local
        options.allowShutdown = shutdown
        let dialog = LoginDialog(options)
        dialog.perform = { [unowned self] in actions.append($0) }
        return dialog
    }

    private func type(_ text: String, _ dialog: LoginDialog, alt: Bool = false) {
        for scalar in text.unicodeScalars { dialog.key(KeyInput(symbol: UInt(scalar.value), alt: alt)) }
    }
    private func press(_ symbol: UInt, _ dialog: LoginDialog, shift: Bool = false) {
        dialog.key(KeyInput(symbol: symbol, shift: shift))
    }
    private func click(_ area: Area, _ dialog: LoginDialog) {
        for event in [PointerEvent.motion, .press, .release] {
            dialog.pointer(event, x: area.x + area.width / 2, y: area.y + area.height / 2)
        }
    }

    func testTypingAndSubmitting() {
        let dialog = make()
        type("niels", dialog)
        press(XKey.enter, dialog)
        XCTAssertEqual(dialog.focus, .password)
        type("s3cret", dialog)
        press(XKey.enter, dialog)
        XCTAssertEqual(actions, [.submit(login: "niels", password: "s3cret")])
    }

    func testBusyDialogDoesNotSubmitAgain() {
        let dialog = make()
        dialog.isBusy = true
        type("x", dialog)
        click(dialog.frame(of: .go), dialog)
        XCTAssertEqual(actions, [])
        XCTAssertEqual(dialog.login.text, "")
    }

    func testClickingAUserFillsTheNameAndForgetsThePassword() {
        let dialog = make()
        dialog.focusPassword()
        type("old", dialog)
        click(dialog.frame(ofUser: 1)!, dialog)
        XCTAssertEqual(dialog.login.text, "nora")
        XCTAssertEqual(dialog.password.text, "")
        XCTAssertEqual(dialog.focus, .password)
    }

    func testUserListWithTheKeyboard() {
        let dialog = make()
        press(XKey.leftTab, dialog)
        XCTAssertEqual(dialog.focus, .users)
        press(XKey.right, dialog)
        XCTAssertEqual(dialog.login.text, "niels")
        press(XKey.right, dialog)
        XCTAssertEqual(dialog.login.text, "nora")
        type("r", dialog)
        XCTAssertEqual(dialog.login.text, "root")
    }

    func testMnemonicsAndButtons() {
        let dialog = make()
        type("ce", dialog, alt: true)
        click(dialog.frame(of: .clear), dialog)
        type("o", dialog, alt: true)
        XCTAssertEqual(actions, [.clear, .restartServer, .clear, .submit(login: "", password: "")])
    }

    /// Копче се задейства само ако е пуснато върху него.
    func testReleasingOutsideCancelsAButton() {
        let dialog = make()
        let area = dialog.frame(of: .restart)
        dialog.pointer(.press, x: area.x + 4, y: area.y + 4)
        dialog.pointer(.release, x: 2, y: 2)
        XCTAssertEqual(actions, [])
    }

    func testSessionList() {
        let dialog = make()
        type("t", dialog, alt: true)
        press(XKey.down, dialog)
        press(XKey.enter, dialog)
        XCTAssertEqual(dialog.session.code, 12)
        type("t", dialog, alt: true)
        press(XKey.end, dialog)
        press(XKey.escape, dialog)
        XCTAssertEqual(dialog.session.code, 12)
    }

    func testShutdownNeedsAConfirmation() {
        let dialog = make()
        click(dialog.frame(of: .shutdown), dialog)
        XCTAssertTrue(dialog.confirmsShutdown)
        press(XKey.enter, dialog)      // по подразбиране е Cancel
        XCTAssertEqual(actions, [])
        click(dialog.frame(of: .shutdown), dialog)
        click(dialog.confirmButton(1), dialog)
        type("s", dialog, alt: true)
        type("t", dialog)
        XCTAssertEqual(actions, [.reboot, .shutdown])
    }

    func testRemoteDisplayCanOnlyDisconnect() {
        let dialog = make(users: [], local: false, shutdown: false)
        XCTAssertEqual(dialog.frame(of: .shutdown), .zero)
        type("s", dialog, alt: true)
        XCTAssertFalse(dialog.confirmsShutdown)
        click(dialog.frame(of: .restart), dialog)
        XCTAssertEqual(actions, [.disconnect])
    }

    func testLanguage() {
        let dialog = make(languages: ["C", "bg_BG.UTF-8"])
        type("a", dialog, alt: true)
        press(XKey.up, dialog)
        press(XKey.enter, dialog)
        XCTAssertEqual(actions, [.language("C")])
    }

    /// Всичко е в рамката и нищо не се застъпва, с и без списъка и езика.
    func testLayout() {
        for dialog in [make(), make(users: []), make(languages: ["C"]), make(local: false, shutdown: false)] {
            let client = DialogFrame.client(width: dialog.size.width, height: dialog.size.height)
            let items: [LoginDialog.Item] = [.users, .login, .password, .session, .go, .clear, .restart, .shutdown]
            let areas = items.map { dialog.frame(of: $0) }.filter { !$0.isEmpty }
            for area in areas { XCTAssertEqual(area.intersection(client), area) }
            for (i, a) in areas.dropFirst().enumerated() {
                for b in areas.dropFirst(i + 2) { XCTAssertTrue(a.intersection(b).isEmpty) }
            }
        }
    }

    func testDrawsEveryState() {
        let dialog = make(users: (0..<30).map { "потребител\($0)" }, languages: ["C", "bg_BG.UTF-8"])
        let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 500, 420)!
        let context = cairo_create(surface)!
        func draw() { dialog.draw(context); XCTAssertEqual(cairo_status(context), CAIRO_STATUS_SUCCESS) }
        draw()
        dialog.setPrompt("New password:", echo: false)
        dialog.show("Много дълго съобщение " + String(repeating: "x", count: 300))
        type(String(repeating: "w", count: 300), dialog)
        XCTAssertEqual(dialog.login.text.count, TextField.limit)
        draw()
        type("t", dialog, alt: true); draw()
        press(XKey.escape, dialog)
        type("s", dialog, alt: true); draw()
        cairo_destroy(context)
        cairo_surface_destroy(surface)
    }
}

final class InputTests: XCTestCase {
    func testKeySymbols() {
        XCTAssertEqual(KeySymbolText.character(for: 0x61), "a")
        XCTAssertEqual(KeySymbolText.character(for: 0xE9), "é")
        XCTAssertEqual(KeySymbolText.character(for: 0x6C1), "а")       // Cyrillic_a
        XCTAssertEqual(KeySymbolText.character(for: 0x6E1), "А")
        XCTAssertEqual(KeySymbolText.character(for: 0x6D1), "я")
        XCTAssertEqual(KeySymbolText.character(for: 0x6DF), "ъ")
        XCTAssertEqual(KeySymbolText.character(for: 0x0100_0431), "б")
        XCTAssertEqual(KeySymbolText.character(for: 0xFFB7), "7")
        XCTAssertNil(KeySymbolText.character(for: 0xFFE1))
        XCTAssertNil(KeySymbolText.character(for: 0x0100_D800))
        // Никой keysym от таблиците не излиза извън тях.
        for symbol in UInt(0x6A0)...0x6FF { _ = KeySymbolText.character(for: symbol) }
    }

    func testEditing() {
        var field = TextField()
        field.text = "abcd"
        func key(_ symbol: UInt, control: Bool = false) { _ = field.handle(KeyInput(symbol: symbol, control: control)) }
        key(XKey.left); key(XKey.backSpace)
        XCTAssertEqual(field.text, "abd")
        key(0x78)
        XCTAssertEqual(field.text, "abxd")
        key(XKey.home); key(XKey.delete); key(XKey.backSpace)
        XCTAssertEqual(field.text, "bxd")
        key(XKey.right); key(0x6B, control: true)
        XCTAssertEqual(field.text, "b")
        key(0x75, control: true)
        XCTAssertEqual(field.text, "")
        XCTAssertFalse(field.handle(KeyInput(symbol: XKey.tab)))
    }
}

final class SystemTests: XCTestCase {
    func testUserSelection() {
        func entry(_ name: String, _ uid: uid_t, _ shell: String = "/bin/sh") -> PasswdEntry {
            PasswdEntry(name: name, passwd: "", uid: uid, gid: 0, dir: "/", shell: shell)
        }
        let list = [entry("root", 0), entry("daemon", 1), entry("zoe", 1001), entry("adam", 1000),
                    entry("nobody", 65534), entry("ftp", 1002, "/usr/sbin/nologin"), entry("adam", 1000)]
        XCTAssertEqual(UserDirectory.select(list, range: 1000...60000).map(\.name), ["adam", "zoe", "root"])
        XCTAssertEqual(UserDirectory.uidRange("# UID_MIN 5\nUID_MIN\t 500\nUID_MAX 600\n"), 500...600)
        XCTAssertEqual(UserDirectory.uidRange("UID_MIN 70000\n"), 70000...70000)
    }

    func testChooserArguments() {
        let parsed = ChooserArguments(["-xdmaddress", "0002" + "1f90" + "7f000001", "-clientaddress", "0a000001",
                                       "-connectionType", "0", "BROADCAST", "0a000002"])
        XCTAssertEqual(parsed.manager?.port, 8080)
        XCTAssertEqual(parsed.manager?.address, [127, 0, 0, 1])
        XCTAssertEqual(parsed.client, [10, 0, 0, 1])
        XCTAssertEqual(parsed.hosts, ["BROADCAST", "0a000002"])
        XCTAssertNil(ChooserArguments(["-xdmaddress", "zz"]).manager)
        XCTAssertNil(ChooserArguments(["-xdmaddress"]).manager)
    }

    func testWillingPacket() {
        let packet = XdmcpWriter.packet(.willing) {
            $0.writeArray8([]); $0.writeArray8(Array("host\u{1B}[1m".utf8)); $0.writeArray8(Array("load: 0.1".utf8))
        }
        XCTAssertEqual(HostQuery.decode(packet, from: [10, 0, 0, 9]),
                       FoundHost(name: "host[1m", status: "load: 0.1", address: [10, 0, 0, 9]))
        XCTAssertNil(HostQuery.decode(Array(packet.dropLast(3)), from: [10, 0, 0, 9]))
        XCTAssertNil(HostQuery.decode(XdmcpWriter.packet(.query) { $0.writeArrayOfArray8([]) }, from: [10, 0, 0, 9]))
    }

    /// Изборът минава през истинския приемник на демона.
    func testChoiceReachesTheManager() {
        #if os(Linux)
        let stream = Int32(SOCK_STREAM.rawValue)
        #else
        let stream = SOCK_STREAM
        #endif
        let fd = socket(AF_INET, stream, 0)
        defer { close(fd) }
        var sin = sockaddr_in()
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                XCTAssertEqual(bind(fd, address, length), 0)
                listen(fd, 1)
                getsockname(fd, address, &length)
            }
        }
        var arguments = ChooserArguments(["-clientaddress", "0a000001", "-connectionType", "0"])
        arguments.manager = ([127, 0, 0, 1], UInt16(bigEndian: sin.sin_port))
        XCTAssertTrue(HostQuery.reply([10, 0, 0, 9], arguments))
        let registry = IndirectRegistry()
        XCTAssertTrue(ChooserService(registry: registry).processChooserSocket(listenFd: fd))
        XCTAssertEqual(registry.indirectChoice(client: [10, 0, 0, 1], type: 0), [10, 0, 0, 9])
    }

    func testRenderArguments() {
        XCTAssertEqual(RenderRequest(["x", "-render", "a.png", "-size", "800x600"])?.height, 600)
        XCTAssertNil(RenderRequest(["x", "-render"]))
        XCTAssertNil(RenderRequest(["x", "-render", "a", "-size", "0x0"]))
    }
}
