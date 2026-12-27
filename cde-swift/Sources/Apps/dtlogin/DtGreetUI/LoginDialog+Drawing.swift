import CCairo
import DtLoginCore
import DtPanelCore
import MotifGraphics
import MotifTheme

extension LoginDialog {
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
}
