import CCairo
import CX11
import DtSvc
import DtSvcCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

/// The windows of an action: its questions, "too many arguments" and errors
/// (DtSvc Prompt.c, ActionErr.c). Belongs to the X11 thread; events reach the
/// windows through the router. Use `MainThreadMailbox.post` as the delivery
/// of the ActionInvoker.
public final class ActionDialogs: ActionInterface {
    private let blitter: XImageBlitter
    private let root: Window
    private let router: XEventRouter
    private var open: [ActionDialog] = []

    public init(blitter: XImageBlitter, root: Window, router: XEventRouter) {
        self.blitter = blitter
        self.root = root
        self.router = router
    }

    /// Windows still waiting for the user.
    public var isEmpty: Bool { open.isEmpty }

    public func ask(_ questions: [ActionQuestion], action: String, summary: String?, completion: @escaping ([String]?) -> Void) {
        show("Action: \(action)", summary ?? "", questions.map(\.prompt), ["OK", "Cancel"]) { completion($0) }
    }

    public func confirmExtraArguments(_ count: Int, action: String, completion: @escaping (Bool) -> Void) {
        let text = count == 1 ? "One of the arguments will not be used." : "\(count) of the arguments will not be used."
        show("Action: \(action)", "\(action) was given more arguments than it can use. \(text) Continue?", [],
             ["Continue", "Cancel"]) { completion($0 != nil) }
    }

    public func report(_ error: String, action: String) {
        show("Action Error: \(action)", error, [], ["OK"]) { _ in }
    }

    private func show(_ title: String, _ text: String, _ prompts: [String], _ buttons: [String],
                      _ completion: @escaping ([String]?) -> Void) {
        let dialog = ActionDialog(blitter: blitter, root: root, router: router, title: title, text: text,
                                  prompts: prompts, buttons: buttons)
        guard let dialog else { return completion(nil) }
        open.append(dialog)
        dialog.completion = { [weak self, unowned dialog] answers in
            self?.open.removeAll { $0 === dialog }
            completion(answers)
        }
    }
}

/// One window, managed by the window manager. Return goes to the next field
/// and accepts from the last one; Escape and closing the window cancel.
final class ActionDialog: XEventTarget {
    private static let margin = 14, lineHeight = 16, fieldHeight = 30, buttonWidth = 84, buttonHeight = 25
    private static let width = 460

    var completion: (([String]?) -> Void)?

    private let blitter: XImageBlitter
    private let surface: ControlWindow
    private let router: XEventRouter
    private let lines: [String]
    private let prompts: [String]
    private let buttons: [String]
    private let deleteWindow: Atom
    private var values: [String]
    private var focus = 0
    private var pressed: Int?

    var window: Window { surface.window }

    init?(blitter: XImageBlitter, root: Window, router: XEventRouter, title: String, text: String,
          prompts: [String], buttons: [String]) {
        self.blitter = blitter
        self.router = router
        self.prompts = prompts
        self.buttons = buttons
        lines = Self.wrap(text)
        values = prompts.map { _ in "" }
        let display = blitter.display
        let height = Self.margin * 2 + lines.count * Self.lineHeight + prompts.count * (Self.lineHeight + Self.fieldHeight + 8)
            + 12 + Self.buttonHeight
        let screen = XDefaultScreen(display)
        surface = ControlWindow(
            blitter: blitter, parent: root,
            x: (Int(XDisplayWidth(display, screen)) - Self.width) / 2, y: (Int(XDisplayHeight(display, screen)) - height) / 3,
            width: Self.width, height: height,
            eventMask: XEventMask.keyPress | XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.structureNotify,
            overrideRedirect: false)
        deleteWindow = XInternAtom(display, "WM_DELETE_WINDOW", 0)
        guard surface.isAlive else { return nil }
        surface.paint = { [unowned self] in paint($0) }
        router.register(surface.window, self)
        setProperties(title: title)
        surface.show()
        XFlush(display)
    }

    deinit { close() }

    private func close() {
        router.unregister(surface.window)
        surface.destroy()
    }

    private func setProperties(title: String) {
        let display = blitter.display
        XStoreName(display, window, title)
        let utf8 = XInternAtom(display, "UTF8_STRING", 0)
        XProperties(display: display, utf8String: utf8).writeUtf8(title, to: window, property: XInternAtom(display, "_NET_WM_NAME", 0))
        var protocols = [deleteWindow]
        XSetWMProtocols(display, window, &protocols, 1)
        var hints = XWMHints()
        hints.flags = 1 // InputHint
        hints.input = 1
        XSetWMHints(display, window, &hints)
        var size = XSizeHints()
        size.flags = 1 << 2 | 1 << 4 | 1 << 5 // PPosition, PMinSize, PMaxSize
        (size.min_width, size.max_width) = (Int32(surface.width), Int32(surface.width))
        (size.min_height, size.max_height) = (Int32(surface.height), Int32(surface.height))
        XSetWMNormalHints(display, window, &size)
    }

    static func wrap(_ text: String, columns: Int = 66) -> [String] {
        guard !text.isEmpty else { return [] }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).flatMap { paragraph -> [String] in
            var lines = [""]
            for word in paragraph.split(separator: " ") {
                var word = Substring(word)
                if !lines[lines.count - 1].isEmpty {
                    if lines[lines.count - 1].count + 1 + word.count <= columns {
                        lines[lines.count - 1] += " " + word
                        continue
                    }
                    lines.append("")
                }
                // A long path has no blanks.
                while word.count > columns {
                    lines[lines.count - 1] = String(word.prefix(columns))
                    lines.append("")
                    word = word.dropFirst(columns)
                }
                lines[lines.count - 1] = String(word)
            }
            return lines
        }
    }

    // MARK: layout and painting

    private func field(_ index: Int) -> PixelRect {
        PixelRect(x: Self.margin, y: Self.margin + lines.count * Self.lineHeight + index * (Self.lineHeight + Self.fieldHeight + 8) + Self.lineHeight + 4,
                  width: Self.width - 2 * Self.margin, height: Self.fieldHeight)
    }

    private func button(_ index: Int) -> PixelRect {
        let fromEnd = buttons.count - index
        return PixelRect(x: Self.width - Self.margin - fromEnd * Self.buttonWidth - (fromEnd - 1) * 10,
                         y: surface.height - Self.margin - Self.buttonHeight, width: Self.buttonWidth, height: Self.buttonHeight)
    }

    private func paint(_ context: OpaquePointer) {
        Controls.popupBackground(context, width: surface.width, height: surface.height)
        for (index, line) in lines.enumerated() {
            Controls.label(context, line, x: Double(Self.margin), y: Double(Self.margin + 11 + index * Self.lineHeight))
        }
        for (index, prompt) in prompts.enumerated() {
            let rect = field(index)
            Controls.label(context, prompt, x: Double(rect.x), y: Double(rect.y - 5))
            // The end of a long text is what is being typed.
            var text = values[index]
            while !text.isEmpty, CairoDrawing.extents(context, text).x_advance > Double(rect.width - 16) { text.removeFirst() }
            Controls.textField(context, rect, text: text, showsCaret: index == focus)
        }
        for (index, label) in buttons.enumerated() {
            Controls.pushButton(context, button(index), label: label, pressed: pressed == index)
        }
    }

    // MARK: input

    func handle(_ event: inout XEvent) -> Bool {
        switch event.type {
        case XEventKind.expose: return surface.handle(&event)
        case XEventKind.keyPress: key(&event.xkey)
        case XEventKind.buttonPress where event.xbutton.button == 1:
            let x = Int(event.xbutton.x), y = Int(event.xbutton.y)
            if let index = prompts.indices.first(where: { field($0).holds(x, y) }) {
                focus = index
                surface.redraw()
            }
            pressed = buttons.indices.first { button($0).holds(x, y) }
            if let pressed { surface.redraw(button(pressed)) }
        case XEventKind.buttonRelease where event.xbutton.button == 1:
            guard let index = pressed else { break }
            pressed = nil
            surface.redraw(button(index))
            if button(index).holds(Int(event.xbutton.x), Int(event.xbutton.y)) { finish(index == 0) }
        case XEventKind.clientMessage where Atom(bitPattern: event.xclient.data.l.0) == deleteWindow:
            finish(false)
        default: return false
        }
        return true
    }

    private func finish(_ accepted: Bool) {
        guard let completion else { return }
        self.completion = nil
        let answers = accepted ? values : nil
        close()
        XFlush(blitter.display)
        completion(answers)
    }

    private func key(_ event: inout XKeyEvent) {
        var symbol: KeySym = 0
        var bytes = [CChar](repeating: 0, count: 32)
        XLookupString(&event, &bytes, 32, &symbol, nil)
        let shift = event.state & 1 != 0, command = event.state & (4 | 8) != 0
        switch symbol {
        case 0xff1b: finish(false) // Escape
        case 0xff0d, 0xff8d: // Return, KP_Enter
            if focus + 1 < prompts.count { focus(on: focus + 1) } else { finish(true) }
        case 0xfe20: focus(on: focus - 1) // ISO_Left_Tab
        case 0xff09: focus(on: focus + (shift ? -1 : 1))
        case 0xff54: focus(on: focus + 1) // Down
        case 0xff52: focus(on: focus - 1) // Up
        case 0xff08, 0xffff:
            if values.indices.contains(focus), !values[focus].isEmpty { values[focus].removeLast() }
            redrawField()
        default:
            guard !command, values.indices.contains(focus), let text = KeyText.text(for: symbol) else { return }
            values[focus] += text
            redrawField()
        }
    }

    private func focus(on index: Int) {
        guard !prompts.isEmpty else { return }
        focus = (index + prompts.count) % prompts.count
        surface.redraw()
    }

    private func redrawField() { if values.indices.contains(focus) { surface.redraw(field(focus)) } }
}

private extension PixelRect {
    func holds(_ px: Int, _ py: Int) -> Bool { px >= x && px < x + width && py >= y && py < y + height }
}

/// The character of a key. XLookupString knows Latin-1 only.
enum KeyText {
    /// Keysyms 0x6c0 and on have the order of KOI8.
    private static let cyrillic = Array("юабцдефгхийклмнопярстужвьызшэщчъЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧЪ")

    static func text(for symbol: KeySym) -> String? {
        switch symbol {
        case 0x20...0x7e, 0xa0...0xff: return Unicode.Scalar(UInt32(symbol)).map { String($0) }
        case 0x6c0...0x6ff: return String(cyrillic[Int(symbol) - 0x6c0])
        case 0x0100_0100...0x0110_ffff: return Unicode.Scalar(UInt32(symbol - 0x0100_0000)).map { String($0) }
        case 0xffaa...0xffb9: return String(Character(Unicode.Scalar(UInt8(symbol - 0xff80)))) // keypad
        case 0xff80: return " "
        default: return nil
        }
    }
}
