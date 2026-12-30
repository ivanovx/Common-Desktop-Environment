import CDEText
import DtLoginCore
import DtPanelCore
import Foundation
import MotifGraphics
import MotifScreen
import MotifX11
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

final class ChooserDialog: ScreenDialog {
    enum Action: Equatable { case accept(FoundHost), update, cancel }

    private static let titles = [("Accept", 0), ("Update", 0), ("Cancel", 0)]
    private static let lines = 10
    private static let lineHeight = 22

    private(set) var hosts: [FoundHost] = []
    private(set) var selected = 0
    private var offset = 0
    private var hovered: Int?
    private var lastPress: (line: Int, time: Date)?
    var needsDisplay = true
    /// Няма поле за писане.
    var cursorVisible = true
    var message = "" { didSet { needsDisplay = true } }
    var perform: (Action) -> Void = { _ in }

    let size = DialogFrame.size(client: 440, 376)
    private var origin: Area { DialogFrame.client(width: size.width, height: size.height) }
    private var list: Area { Area(x: origin.x + 14, y: origin.y + 50, width: 412, height: Self.lines * Self.lineHeight + 4) }
    private func line(_ i: Int) -> Area {
        Area(x: list.x + 2, y: list.y + 2 + i * Self.lineHeight, width: list.width - 16, height: Self.lineHeight)
    }
    func button(_ i: Int) -> Area { Area(x: origin.x + 14 + i * 100, y: origin.y + 336, width: 94, height: 28) }

    func add(_ host: FoundHost) {
        needsDisplay = true
        if let i = hosts.firstIndex(where: { $0.address == host.address }) { hosts[i] = host; return }
        let current = hosts.indices.contains(selected) ? hosts[selected].address : nil
        hosts.append(host)
        hosts.sort { NameOrder.precedes($0.name, $1.name) }
        selected = hosts.firstIndex { $0.address == current } ?? 0
        reveal()
    }

    private func reveal() { offset = min(max(offset, selected - Self.lines + 1), max(0, selected)) }

    func draw(_ context: OpaquePointer) {
        let p = Painter(context)
        p.window(Area(x: 0, y: 0, width: size.width, height: size.height), title: "Login Host Chooser")
        p.font(20, bold: true, family: "Serif")
        p.label("Choose a host to log in to", in: Area(x: origin.x + 14, y: origin.y + 10, width: 412, height: 32), align: .center)
        p.sunken(list, focused: true)
        for i in 0..<min(Self.lines, hosts.count - offset) {
            let host = hosts[offset + i], area = line(i)
            let isSelected = offset + i == selected
            if isSelected { p.selection(area) }
            p.font()
            p.label(host.name, in: Area(x: area.x + 6, y: area.y, width: 180, height: area.height), color: isSelected ? Painter.white : Painter.text)
            p.label(host.status, in: Area(x: area.x + 194, y: area.y, width: area.width - 200, height: area.height),
                    color: isSelected ? Painter.white : Painter.disabled)
        }
        p.scrollBar(Area(x: list.maxX - 12, y: list.y + 2, width: 10, height: list.height - 4),
                    offset: offset, visible: Self.lines, total: hosts.count)
        p.font(12, bold: true)
        let text = !message.isEmpty ? message : hosts.isEmpty ? "Looking for hosts…" : ""
        p.label(text, in: Area(x: origin.x + 14, y: list.maxY + 8, width: 412, height: 20), align: .center,
                color: message.isEmpty ? Painter.text : Painter.error)
        for (i, (title, mnemonic)) in Self.titles.enumerated() {
            p.button(title, in: button(i), style: i == 0 ? .launch : .normal, mnemonic: mnemonic, pressed: false,
                     hovered: hovered == i, focused: false, enabled: i != 0 || !hosts.isEmpty)
        }
    }

    private func activate(_ i: Int) {
        switch i {
        case 0: if hosts.indices.contains(selected) { perform(.accept(hosts[selected])) }
        case 1:
            hosts = []
            selected = 0
            offset = 0
            message = ""
            perform(.update)
        default: perform(.cancel)
        }
    }

    func key(_ key: KeyInput) {
        needsDisplay = true
        switch key.symbol {
        case XKey.up: selected = max(0, selected - 1)
        case XKey.down: selected = max(0, min(hosts.count - 1, selected + 1))
        case XKey.pageUp: selected = max(0, selected - Self.lines)
        case XKey.pageDown: selected = max(0, min(hosts.count - 1, selected + Self.lines))
        case XKey.enter, XKey.keypadEnter: return activate(0)
        case XKey.escape: return activate(2)
        default:
            let letter = KeySymbolText.character(for: key.symbol)?.lowercased()
            if let i = Self.titles.firstIndex(where: { $0.0.prefix(1).lowercased() == letter }) { activate(i) }
            return
        }
        reveal()
    }

    func pointer(_ event: PointerEvent, x: Int, y: Int) {
        let target = (0..<3).first { button($0).contains(x: x, y: y) }
        switch event {
        case .motion: if target != hovered { hovered = target; needsDisplay = true }
        case .release: if let target { activate(target) }
        case .scrollUp, .scrollDown:
            offset = max(0, min(hosts.count - Self.lines, offset + (event == .scrollUp ? -3 : 3)))
            needsDisplay = true
        case .press:
            guard let i = (0..<Self.lines).first(where: { line($0).contains(x: x, y: y) }), offset + i < hosts.count else { return }
            needsDisplay = true
            let isDouble = lastPress.map { $0.line == offset + i && Date().timeIntervalSince($0.time) < 0.4 } ?? false
            selected = offset + i
            lastPress = (selected, Date())
            if isDouble { activate(0) }
        }
    }
}
