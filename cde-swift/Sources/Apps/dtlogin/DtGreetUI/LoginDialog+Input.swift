import CCairo
import DtLoginCore
import DtPanelCore
import MotifGraphics
import MotifTheme

extension LoginDialog {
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

    func mnemonic(_ letter: Character) {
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

    func item(at x: Int, _ y: Int) -> Item? { focusOrder.first { frame(of: $0).contains(x: x, y: y) } }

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
