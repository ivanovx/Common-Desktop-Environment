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
    private enum Popup { case session, language }

    private let options: LoginDialogOptions
    var perform: (Action) -> Void = { _ in }
    var needsDisplay = true

    private(set) var login = TextField()
    private(set) var password = TextField()
    private(set) var focus = Item.login
    private(set) var selectedSession = 0
    private var selectedLanguage = 0
    private(set) var message = ""
    private var capsLock = false
    /// Въпрос на PAM модул вместо "Password:".
    private var prompt: String?
    private var promptEchoes = false
    var isBusy = false { didSet { if isBusy != oldValue { needsDisplay = true } } }
    var cursorVisible = true { didSet { if cursorVisible != oldValue { needsDisplay = true } } }

    private var popup: Popup?
    private var popupOffset = 0
    private var popupHover = 0
    private(set) var confirmsShutdown = false
    private var confirmFocus = 2
    private var userOffset = 0
    private var hovered: Item?
    private var pressed: Item?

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

    private static let width = 440
    private static let rowHeight = 24
    private static let itemHeight = 22
    private static let cell = (width: 80, height: 82)

    private var showsUsers: Bool { !options.users.isEmpty }
    private var rowsTop: Int { showsUsers ? 166 : 58 }
    private var rows: Int { options.languages.isEmpty ? 3 : 4 }
    private var rowsBottom: Int { rowsTop + rows * 30 }

    var size: (width: Int, height: Int) { DialogFrame.size(client: Self.width, rowsBottom + 70) }

    private var origin: Area { DialogFrame.client(width: size.width, height: size.height) }

    private func area(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> Area {
        Area(x: origin.x + x, y: origin.y + y, width: width, height: height)
    }

    private func row(_ index: Int) -> Area { area(116, rowsTop + index * 30, 196, Self.rowHeight) }

    private var buttons: [(item: Item, title: String, mnemonic: Int)] {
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
    private var promptWidth: Int { min(96, max(0, (prompt?.count ?? 0) * 8 - 98)) }

    private var focusOrder: [Item] {
        (showsUsers ? [.users] : []) + [.login, .password, .session]
            + (options.languages.isEmpty ? [] : [.language]) + buttons.map(\.item)
    }

    // Потребители

    private var usersPerRow: Int { (frame(of: .users).width - 18) / Self.cell.width }
    private var userRows: Int { (options.users.count + usersPerRow - 1) / max(1, usersPerRow) }

    func frame(ofUser index: Int) -> Area? {
        let line = index / usersPerRow - userOffset
        guard line == 0 else { return nil }
        let list = frame(of: .users)
        return Area(x: list.x + 6 + index % usersPerRow * Self.cell.width, y: list.y + 11,
                    width: Self.cell.width, height: Self.cell.height)
    }

    // Падащ списък

    private var popupTitles: [String] {
        switch popup {
        case .session: return options.sessions.map(\.name)
        case .language: return options.languages
        case nil: return []
        }
    }

    private var popupVisible: Int { min(popupTitles.count, 8) }

    private var popupArea: Area {
        let anchor = frame(of: popup == .language ? .language : .session)
        let height = popupVisible * Self.itemHeight + 4
        let below = anchor.maxY + height <= size.height
        return Area(x: anchor.x, y: below ? anchor.maxY : anchor.y - height, width: anchor.width, height: height)
    }

    private func popupItem(_ line: Int) -> Area {
        let box = popupArea
        return Area(x: box.x + 2, y: box.y + 2 + line * Self.itemHeight, width: box.width - 4, height: Self.itemHeight)
    }

    // Въпросът за спиране

    private static let confirmTitles = ["Turn Off", "Restart", "Cancel"]
    private var confirmArea: Area {
        let size = DialogFrame.size(client: 330, 104)
        return Area(x: (self.size.width - size.width) / 2, y: (self.size.height - size.height) / 2,
                    width: size.width, height: size.height)
    }

    func confirmButton(_ index: Int) -> Area {
        let box = confirmArea
        return Area(x: box.x + 19 + index * 102, y: box.maxY - 46, width: 96, height: 28)
    }

    // MARK: рисуване

    func draw(_ context: OpaquePointer) {
        let p = Painter(context)
        let enabled = !isBusy
        p.window(Area(x: 0, y: 0, width: size.width, height: size.height), title: "Login")

        // Заглавието се смалява, докато се събере.
        let titleArea = area(14, 10, Self.width - 28, 32)
        var titleSize = 22.0
        repeat {
            p.font(titleSize, bold: true, family: "Serif")
            titleSize -= 1
        } while titleSize > 12 && p.width(options.title) > Double(titleArea.width)
        p.label(options.title, in: titleArea, align: .center)

        if showsUsers { drawUsers(p) }

        let labels = [("Login:", 0), (prompt ?? "Password:", 0), ("Session Type:", 8), ("Language:", 1)]
        for (index, item) in [Item.login, .password, .session, .language].prefix(rows).enumerated() {
            p.font()
            let isPrompt = item == .password && prompt != nil
            p.label(labels[index].0, in: area(14, rowsTop + index * 30, item == .password ? 98 + promptWidth : 98, Self.rowHeight),
                    mnemonic: isPrompt ? nil : labels[index].1)
            let field = frame(of: item)
            switch item {
            case .login: drawField(p, login.characters, login.cursor, field, focused: focus == .login)
            case .password:
                let shown = promptEchoes ? password.characters : password.characters.map { _ in Character("•") }
                drawField(p, shown, password.cursor, field, focused: focus == .password)
            case .session: drawCombo(p, session.name, field, item)
            default: drawCombo(p, options.languages[selectedLanguage], field, item)
            }
        }
        p.separator(x: area(320, 0, 0, 0).x, y: origin.y + rowsTop - 2, length: rows * 30 - 2, vertical: true)
        let logoSize = 96
        p.logo(in: area(330, rowsTop + (rows * 30 - 6 - logoSize) / 2, logoSize, logoSize))

        p.font(12, bold: true)
        let line = area(14, rowsBottom + 4, Self.width - 28, 20)
        if isBusy {
            p.label("Checking…", in: line, align: .center)
        } else if !message.isEmpty {
            p.label(message, in: line, align: .center, color: Painter.error)
        } else if capsLock {
            p.label("Caps Lock is on", in: line, align: .center)
        }

        for button in buttons {
            p.button(button.title, in: frame(of: button.item), style: button.item == .go ? .launch : .normal,
                     mnemonic: button.mnemonic, pressed: pressed == button.item && hovered == button.item,
                     hovered: hovered == button.item && popup == nil && !confirmsShutdown,
                     focused: focus == button.item, enabled: enabled || button.item != .go)
        }
        if popup != nil { drawPopup(p) }
        if confirmsShutdown { drawConfirmation(p) }
    }

    private func drawUsers(_ p: Painter) {
        let list = frame(of: .users)
        p.sunken(list, focused: focus == .users)
        for (index, user) in options.users.enumerated() {
            guard let cell = frame(ofUser: index) else { continue }
            let selected = user.name == login.text
            p.face(user.picture, in: Area(x: cell.x + 14, y: cell.y + 2, width: 52, height: 52), isRoot: user.isRoot)
            let name = Area(x: cell.x + 2, y: cell.y + 60, width: cell.width - 4, height: 18)
            p.font(12)
            if selected {
                let width = min(Double(name.width), p.width(user.name) + 12)
                p.selection(Area(x: name.x + Int((Double(name.width) - width) / 2), y: name.y, width: Int(width), height: name.height))
            }
            p.label(user.name, in: Area(x: name.x + 4, y: name.y, width: name.width - 8, height: name.height),
                    align: .center, color: selected ? Painter.white : Painter.text)
        }
        p.scrollBar(Area(x: list.maxX - 12, y: list.y + 2, width: 10, height: list.height - 4),
                    offset: userOffset, visible: 1, total: userRows)
    }

    private func drawField(_ p: Painter, _ characters: [Character], _ cursor: Int, _ area: Area, focused: Bool) {
        p.sunken(area, focused: focused)
        p.font()
        let inside = Area(x: area.x + 5, y: area.y, width: area.width - 10, height: area.height)
        let before = p.width(String(characters[..<cursor]))
        // Дългият текст се измества така, че курсорът да се вижда.
        let shift = max(0, before - Double(inside.width) + 2)
        cairo_save(p.context)
        cairo_rectangle(p.context, Double(inside.x), Double(area.y), Double(inside.width), Double(area.height))
        cairo_clip(p.context)
        CairoDrawing.setSource(p.context, Painter.text)
        CairoDrawing.showText(p.context, String(characters), x: Double(inside.x) - shift, y: p.baseline(in: inside))
        if focused && cursorVisible && !isBusy && popup == nil && !confirmsShutdown {
            cairo_rectangle(p.context, (Double(inside.x) + before - shift).rounded(), Double(area.y + 5), 1, Double(area.height - 10))
            cairo_fill(p.context)
        }
        cairo_restore(p.context)
    }

    private func drawCombo(_ p: Painter, _ title: String, _ area: Area, _ item: Item) {
        p.button("", in: area, pressed: false, hovered: hovered == item && popup == nil, focused: focus == item)
        p.font()
        p.label(title, in: Area(x: area.x + 8, y: area.y, width: area.width - 34, height: area.height))
        p.separator(x: area.maxX - 24, y: area.y + 4, length: area.height - 8, vertical: true)
        p.arrow(in: Area(x: area.maxX - 22, y: area.y, width: 20, height: area.height))
    }

    private func drawPopup(_ p: Painter) {
        let box = popupArea
        CairoDrawing.fill(p.context, box, RGBColor(hex: JDSTheme.panelBorder))
        CairoDrawing.fill(p.context, box.insetBy(1, 1), Painter.white)
        let titles = popupTitles
        for line in 0..<popupVisible {
            let index = popupOffset + line
            let area = popupItem(line)
            if index == popupHover { p.selection(area) }
            p.font()
            p.label(titles[index], in: area.insetBy(6, 0), color: index == popupHover ? Painter.white : Painter.text)
        }
        p.scrollBar(Area(x: box.maxX - 11, y: box.y + 2, width: 9, height: box.height - 4),
                    offset: popupOffset, visible: popupVisible, total: titles.count)
    }

    private func drawConfirmation(_ p: Painter) {
        cairo_set_source_rgba(p.context, 0.2, 0.2, 0.2, 0.35)
        let client = origin
        cairo_rectangle(p.context, Double(client.x), Double(client.y), Double(client.width), Double(client.height))
        cairo_fill(p.context)
        let box = confirmArea
        p.window(box, title: "Shutdown")
        p.font()
        p.label("What should the computer do?", in: Area(x: box.x + 10, y: box.y + 40, width: box.width - 20, height: 24),
                align: .center)
        for (index, title) in Self.confirmTitles.enumerated() {
            p.button(title, in: confirmButton(index), mnemonic: 0, pressed: false, hovered: confirmFocus == index,
                     focused: confirmFocus == index)
        }
    }

    // MARK: действия

    private func activate(_ item: Item) {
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

    private func submit() {
        guard !isBusy else { return }
        message = ""
        perform(.submit(login: login.text, password: password.text))
    }

    private func selectUser(_ index: Int) {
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

    private func revealPopupItem() {
        popupOffset = min(max(popupOffset, popupHover - popupVisible + 1), popupHover)
    }

    private func choosePopupItem() {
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

    private func confirm(_ index: Int) {
        confirmsShutdown = false
        if index == 0 { perform(.shutdown) } else if index == 1 { perform(.reboot) }
    }

    // MARK: клавиатура

    func key(_ key: KeyInput) {
        needsDisplay = true
        cursorVisible = true
        capsLock = key.capsLock
        if confirmsShutdown { return confirmationKey(key) }
        if popup != nil { return popupKey(key) }

        if key.alt, let letter = KeySymbol.character(key.symbol)?.lowercased().first { return mnemonic(letter) }
        switch key.symbol {
        case KeySymbol.tab: return moveFocus(key.shift ? -1 : 1)
        case KeySymbol.leftTab: return moveFocus(-1)
        case KeySymbol.escape: return activate(.clear)
        case KeySymbol.enter, KeySymbol.keypadEnter:
            switch focus {
            case .users: focus = .password
            case .login: if !login.text.isEmpty { focus = .password }
            case .password: submit()
            default: activate(focus)
            }
            return
        default: break
        }

        switch focus {
        case .login where !isBusy: _ = login.handle(key)
        case .password where !isBusy: _ = password.handle(key)
        case .users: usersKey(key)
        case .session, .language:
            switch key.symbol {
            case KeySymbol.down, KeySymbol.up, KeySymbol.space: activate(focus)
            default: break
            }
        case .go, .clear, .restart, .shutdown:
            switch key.symbol {
            case KeySymbol.space: activate(focus)
            case KeySymbol.left: moveFocus(-1)
            case KeySymbol.right: moveFocus(1)
            default: break
            }
        default: break
        }
    }

    private func moveFocus(_ step: Int) {
        let order = focusOrder
        let index = order.firstIndex(of: focus) ?? 0
        focus = order[(index + step + order.count) % order.count]
    }

    private func mnemonic(_ letter: Character) {
        switch letter {
        case "l": focus = .login
        case "p": focus = .password
        case "t": focus = .session; activate(.session)
        case "a" where !options.languages.isEmpty: focus = .language; activate(.language)
        default:
            let found = buttons.first { button in
                let title = button.title
                return title[title.index(title.startIndex, offsetBy: button.mnemonic)].lowercased() == String(letter)
            }
            if let found { focus = found.item; activate(found.item) }
        }
    }

    private func usersKey(_ key: KeyInput) {
        let count = options.users.count
        let current = options.users.firstIndex { $0.name == login.text }
        let step: Int
        switch key.symbol {
        case KeySymbol.right: step = 1
        case KeySymbol.left: step = -1
        case KeySymbol.down: step = usersPerRow
        case KeySymbol.up: step = -usersPerRow
        case KeySymbol.home: return selectUser(0)
        case KeySymbol.end: return selectUser(count - 1)
        default:
            // Буква: следващият потребител с нея.
            guard let letter = KeySymbol.character(key.symbol)?.lowercased() else { return }
            let start = (current ?? -1) + 1
            if let offset = (0..<count).first(where: { options.users[(start + $0) % count].name.lowercased().hasPrefix(letter) }) {
                selectUser((start + offset) % count)
            }
            return
        }
        selectUser(current.map { max(0, min(count - 1, $0 + step)) } ?? 0)
    }

    private func popupKey(_ key: KeyInput) {
        let count = popupTitles.count
        switch key.symbol {
        case KeySymbol.up: popupHover = max(0, popupHover - 1)
        case KeySymbol.down: popupHover = min(count - 1, popupHover + 1)
        case KeySymbol.pageUp: popupHover = max(0, popupHover - popupVisible)
        case KeySymbol.pageDown: popupHover = min(count - 1, popupHover + popupVisible)
        case KeySymbol.home: popupHover = 0
        case KeySymbol.end: popupHover = count - 1
        case KeySymbol.enter, KeySymbol.keypadEnter, KeySymbol.space: return choosePopupItem()
        case KeySymbol.escape, KeySymbol.tab: popup = nil; return
        default: return
        }
        revealPopupItem()
    }

    private func confirmationKey(_ key: KeyInput) {
        switch key.symbol {
        case KeySymbol.right, KeySymbol.down: confirmFocus = (confirmFocus + 1) % 3
        case KeySymbol.tab: confirmFocus = (confirmFocus + (key.shift ? 2 : 1)) % 3
        case KeySymbol.left, KeySymbol.up, KeySymbol.leftTab: confirmFocus = (confirmFocus + 2) % 3
        case KeySymbol.enter, KeySymbol.keypadEnter, KeySymbol.space: confirm(confirmFocus)
        case KeySymbol.escape: confirm(2)
        default:
            let letter = KeySymbol.character(key.symbol)?.lowercased()
            if let index = Self.confirmTitles.firstIndex(where: { $0.prefix(1).lowercased() == letter }) { confirm(index) }
        }
    }

    // MARK: мишка

    private func item(at x: Int, _ y: Int) -> Item? { focusOrder.first { frame(of: $0).contains(x: x, y: y) } }

    func pointer(_ event: PointerEvent, x: Int, y: Int) {
        if confirmsShutdown {
            guard let index = (0..<3).first(where: { confirmButton($0).contains(x: x, y: y) }) else { return }
            if event == .motion && confirmFocus != index { confirmFocus = index; needsDisplay = true }
            if event == .press { confirm(index); needsDisplay = true }
            return
        }
        if popup != nil { return popupPointer(event, x: x, y: y) }

        let target = item(at: x, y)
        switch event {
        case .motion:
            if target != hovered { hovered = target; needsDisplay = true }
        case .scrollUp, .scrollDown:
            guard target == .users else { return }
            userOffset = max(0, min(userRows - 1, userOffset + (event == .scrollUp ? -1 : 1)))
            needsDisplay = true
        case .press:
            hovered = target
            pressed = target
            needsDisplay = true
            guard let target else { return }
            switch target {
            case .users:
                focus = .users
                if let index = options.users.indices.first(where: { frame(ofUser: $0)?.contains(x: x, y: y) == true }) {
                    selectUser(index)
                    focus = .password
                } else if x >= frame(of: .users).maxX - 14 && userRows > 1 {
                    let list = frame(of: .users)
                    userOffset = max(0, min(userRows - 1, (y - list.y) * userRows / list.height))
                }
            case .session, .language:
                focus = target
                activate(target)
            default: focus = target
            }
        case .release:
            let released = pressed
            pressed = nil
            needsDisplay = true
            if let released, released == target, buttons.contains(where: { $0.item == released }) { activate(released) }
        }
    }

    private func popupPointer(_ event: PointerEvent, x: Int, y: Int) {
        let total = popupTitles.count
        switch event {
        case .scrollUp, .scrollDown:
            popupOffset = max(0, min(total - popupVisible, popupOffset + (event == .scrollUp ? -1 : 1)))
        case .motion, .press, .release:
            let line = (0..<popupVisible).first { popupItem($0).contains(x: x, y: y) }
            if let line, popupHover != popupOffset + line { popupHover = popupOffset + line; needsDisplay = true }
            if event == .motion { return }
            if line != nil && event == .release { choosePopupItem() }
            if line == nil && event == .press { popup = nil }
        }
        needsDisplay = true
    }
}
