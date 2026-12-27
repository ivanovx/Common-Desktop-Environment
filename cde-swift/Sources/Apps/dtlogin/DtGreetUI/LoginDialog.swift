// Диалогът за вход: състояние, подредба, рисуване и поведение. Без X.
//
// Подредбата е тази на kdm от KDE 2: заглавие, бял списък с потребителите, редове
// Login, Password и Session Type, знакът вдясно и ред бутони отдолу.

import CCairo
import DtLoginCore
import DtPanelCore
import MotifGraphics
import MotifTheme

/// Диалог, който ScreenWindow показва в средата на екрана.
protocol ScreenDialog: AnyObject {
    /// С рамката, в логически пиксели.
    var size: (width: Int, height: Int) { get }
    /// Рисува от (0, 0).
    func draw(_ context: OpaquePointer)
    func key(_ key: KeyInput)
    func pointer(_ event: PointerEvent, x: Int, y: Int)
    /// Вдига се при промяна и се сваля от прозореца след рисуване.
    var needsDisplay: Bool { get set }
}

struct LoginUser: Equatable {
    var name: String
    var isRoot = false
    var picture: OpaquePointer?
}

struct LoginDialogOptions {
    var title = "Common Desktop Environment"
    var users: [LoginUser] = []
    var sessions = [SessionChoice(code: Notify.dt, name: "CDE Desktop")]
    /// Празно: без ред за езика.
    var languages: [String] = []
    var language = ""
    var isLocal = true
    var allowShutdown = true
}

final class LoginDialog: ScreenDialog {
    enum Action: Equatable {
        case submit(login: String, password: String)
        case clear, restartServer, disconnect, shutdown, reboot
        case language(String)
    }

    enum Item: Equatable { case users, login, password, session, language, go, clear, restart, shutdown }
    enum Popup { case session, language }

    let options: LoginDialogOptions
    var perform: (Action) -> Void = { _ in }
    var needsDisplay = true

    var login = TextField()
    var password = TextField()
    var focus = Item.login
    private(set) var selectedSession = 0
    var selectedLanguage = 0
    var message = ""
    var capsLock = false
    /// Въпрос на PAM модул вместо "Password:".
    var prompt: String?
    var promptEchoes = false
    var isBusy = false { didSet { if isBusy != oldValue { needsDisplay = true } } }
    var cursorVisible = true { didSet { if cursorVisible != oldValue { needsDisplay = true } } }

    var popup: Popup?
    var popupOffset = 0
    var popupHover = 0
    var confirmsShutdown = false
    var confirmFocus = 2
    var userOffset = 0
    var hovered: Item?
    var pressed: Item?

    init(_ options: LoginDialogOptions) {
        self.options = options
        selectedLanguage = options.languages.firstIndex(of: options.language) ?? 0
    }

    var session: SessionChoice { options.sessions[selectedSession] }

    // MARK: промени отвън

    func focusLogin() { focus = .login; needsDisplay = true }
    func focusPassword() { focus = .password; needsDisplay = true }
    func setLogin(_ name: String) { login.text = name; needsDisplay = true }
    func clearPassword() { password.wipe(); needsDisplay = true }
    func show(_ text: String) { message = text; needsDisplay = true }
    func setPrompt(_ text: String?, echo: Bool) { prompt = text; promptEchoes = echo; needsDisplay = true }

    // MARK: подредба

    static let width = 440
    static let rowHeight = 24
    private static let itemHeight = 22
    static let cell = (width: 80, height: 82)

    var showsUsers: Bool { !options.users.isEmpty }
    var rowsTop: Int { showsUsers ? 166 : 58 }
    var rows: Int { options.languages.isEmpty ? 3 : 4 }
    var rowsBottom: Int { rowsTop + rows * 30 }

    var size: (width: Int, height: Int) { DialogFrame.size(client: Self.width, rowsBottom + 70) }

    var origin: Area { DialogFrame.client(width: size.width, height: size.height) }

    func area(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Area {
        Area(x: origin.x + x, y: origin.y + y, width: width, height: height)
    }

    private func row(_ index: Int) -> Area { area(116, rowsTop + index * 30, 196, Self.rowHeight) }

    var buttons: [(item: Item, title: String, mnemonic: Int)] {
        var list: [(Item, String, Int)] = [(.go, "Go!", 1), (.clear, "Clear", 0)]
        list.append(options.isLocal ? (.restart, "Restart X Server", 1) : (.restart, "Disconnect", 0))
        if options.allowShutdown { list.append((.shutdown, "Shutdown...", 0)) }
        return list
    }

    func frame(of item: Item) -> Area {
        switch item {
        case .users: return area(14, 50, Self.width - 28, 104)
        case .login: return row(0)
        case .password:
            // Въпросите на PAM ("Retype new password:") са по-дълги от надписите.
            let inset = promptWidth, line = row(1)
            return Area(x: line.x + inset, y: line.y, width: line.width - inset, height: line.height)
        case .session: return row(2)
        case .language: return row(3)
        case .go, .clear, .restart, .shutdown:
            let widths: [Item: Int] = [.go: 78, .clear: 78, .restart: 136, .shutdown: 102]
            var x = 14
            for button in buttons {
                if button.item == item { return area(x, rowsBottom + 30, widths[item.self]!, 28) }
                x += widths[button.item]! + 6
            }
            return .zero
        }
    }

    /// Колко място взима въпросът от полето си.
    var promptWidth: Int { min(96, max(0, (prompt?.count ?? 0) * 8 - 98)) }

    var focusOrder: [Item] {
        (showsUsers ? [.users] : []) + [.login, .password, .session]
            + (options.languages.isEmpty ? [] : [.language]) + buttons.map(\.item)
    }

    // Потребители

    var usersPerRow: Int { (frame(of: .users).width - 18) / Self.cell.width }
    var userRows: Int { (options.users.count + usersPerRow - 1) / max(1, usersPerRow) }

    func frame(ofUser index: Int) -> Area? {
        let line = index / usersPerRow - userOffset
        guard line == 0 else { return nil }
        let list = frame(of: .users)
        return Area(x: list.x + 6 + index % usersPerRow * Self.cell.width, y: list.y + 11,
                    width: Self.cell.width, height: Self.cell.height)
    }

    // Падащ списък

    var popupTitles: [String] {
        switch popup {
        case .session: return options.sessions.map(\.name)
        case .language: return options.languages
        case nil: return []
        }
    }

    var popupVisible: Int { min(popupTitles.count, 8) }

    var popupArea: Area {
        let anchor = frame(of: popup == .language ? .language : .session)
        let height = popupVisible * Self.itemHeight + 4
        let below = anchor.maxY + height <= size.height
        return Area(x: anchor.x, y: below ? anchor.maxY : anchor.y - height, width: anchor.width, height: height)
    }

    func popupItem(_ line: Int) -> Area {
        let box = popupArea
        return Area(x: box.x + 2, y: box.y + 2 + line * Self.itemHeight, width: box.width - 4, height: Self.itemHeight)
    }

    // Въпросът за спиране

    static let confirmTitles = ["Turn Off", "Restart", "Cancel"]
    var confirmArea: Area {
        let size = DialogFrame.size(client: 330, 104)
        return Area(x: (self.size.width - size.width) / 2, y: (self.size.height - size.height) / 2,
                    width: size.width, height: size.height)
    }

    func confirmButton(_ index: Int) -> Area {
        let box = confirmArea
        return Area(x: box.x + 19 + index * 102, y: box.maxY - 46, width: 96, height: 28)
    }

    // MARK: действия

    func activate(_ item: Item) {
        needsDisplay = true
        switch item {
        case .go: submit()
        case .clear:
            message = ""
            perform(.clear)
        case .restart: perform(options.isLocal ? .restartServer : .disconnect)
        case .shutdown:
            confirmsShutdown = true
            confirmFocus = 2
        case .session: open(.session, selected: selectedSession)
        case .language: open(.language, selected: selectedLanguage)
        case .users, .login, .password: break
        }
    }

    func submit() {
        guard !isBusy else { return }
        message = ""
        perform(.submit(login: login.text, password: password.text))
    }

    func selectUser(_ index: Int) {
        let name = options.users[index].name
        if name != login.text { password.wipe() }
        login.text = name
        userOffset = index / usersPerRow
        message = ""
    }

    private func open(_ kind: Popup, selected: Int) {
        popup = kind
        popupHover = selected
        popupOffset = 0
        revealPopupItem()
    }

    func revealPopupItem() {
        popupOffset = min(max(popupOffset, popupHover - popupVisible + 1), popupHover)
    }

    func choosePopupItem() {
        switch popup {
        case .session: selectedSession = popupHover
        case .language:
            if popupHover != selectedLanguage {
                selectedLanguage = popupHover
                perform(.language(options.languages[popupHover]))
            }
        case nil: break
        }
        popup = nil
    }

    func confirm(_ index: Int) {
        confirmsShutdown = false
        if index == 0 { perform(.shutdown) } else if index == 1 { perform(.reboot) }
    }

}
