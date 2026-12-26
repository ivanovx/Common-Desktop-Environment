import CCairo
import CX11
import Foundation
import MotifGraphics
import MotifX11

/// What the form windows of one program share.
public final class FormContext {
    public let display: OpaquePointer
    public let screen: Int32
    public let root: Window
    public let blitter: XImageBlitter
    public let router: XEventRouter
    /// WM_CLASS: "dtstyle", "Dtstyle".
    public let instance: String, className: String
    let atoms: AtomTable
    /// The open menu, of any window.
    public private(set) lazy var menus = FormMenuHost(self)
    public private(set) lazy var clipboard = FormClipboard(display: display, root: root, router: router)

    public init(blitter: XImageBlitter, router: XEventRouter, instance: String, className: String) {
        self.blitter = blitter
        self.router = router
        self.instance = instance
        self.className = className
        display = blitter.display
        screen = XDefaultScreen(display)
        root = XRootWindow(display, screen)
        atoms = AtomTable(display: display, names: [
            "WM_PROTOCOLS", "WM_DELETE_WINDOW", "UTF8_STRING", "_NET_WM_NAME", "_NET_WM_WINDOW_TYPE",
            "_NET_WM_WINDOW_TYPE_DIALOG", "WM_SAVE_YOURSELF", "_NET_WM_WINDOW_TYPE_NORMAL", "_NET_WM_PID",
        ])
    }

    public var screenWidth: Int { DisplayScale.screenWidth(display, screen) }
    public var screenHeight: Int { DisplayScale.screenHeight(display, screen) }
}

/// A window with controls (XmForm in a dialog shell). It is made once and
/// can be shown and hidden many times. Its size is fixed unless it says
/// otherwise; then `layout` places the controls anew.
///
/// Tab goes between the controls, Return presses the focused button or the
/// default one, Escape and the window menu's Close cancel.
open class FormWindow: XEventTarget {
    public let context: FormContext
    public let surface: ControlWindow
    /// Geometry, state and paint order of the controls (flat arena).
    public private(set) var tree = WidgetTree()
    /// The control object of each tree slot.
    private var objects: ContiguousArray<FormControl?> = []
    /// The controls in paint order.
    public var controls: [FormControl] { tree.paintOrder().compactMap { object($0) } }
    public private(set) var isShown = false
    /// Where Return goes when the focused control does not use it.
    public var defaultAction: () -> Void = {}
    /// Escape, or Close in the window menu.
    public var cancelAction: () -> Void = {}
    /// The session manager asks for the state (WM_SAVE_YOURSELF). It must
    /// set WM_COMMAND.
    public var saveAction: (() -> Void)? { didSet { setProtocols() } }

    private var focused: FormControl?
    private var pressed: FormControl?
    /// A message that must be answered first.
    private weak var modal: FormWindow?
    private weak var owner: FormWindow?
    private var hasPosition = false
    /// The least size of a window that the user can resize; nil for a fixed size.
    private let minimumSize: (width: Int, height: Int)?
    public private(set) var title: String

    public var window: Window { surface.window }

    /// `owner` waits until this window is gone when `modal` is true.
    public init(_ context: FormContext, title: String, width: Int, height: Int, owner: FormWindow? = nil, modal: Bool = false,
                minimumSize: (width: Int, height: Int)? = nil) {
        self.context = context
        self.minimumSize = minimumSize
        self.title = title
        self.owner = modal ? owner : nil
        surface = ControlWindow(
            blitter: context.blitter, parent: context.root, width: width, height: height,
            eventMask: XEventMask.keyPress | XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.buttonMotion
                | XEventMask.structureNotify,
            overrideRedirect: false)
        surface.paint = { [unowned self] in paint($0) }
        setProperties(title: title, owner: owner)
        context.router.register(surface.window, self)
    }

    deinit {
        context.router.unregister(surface.window)
        surface.paint = nil // The RepaintQueue may still hold the surface.
    }

    /// Adds `control` on top of the others, or inside `parent` (a box): a
    /// hidden or disabled parent hides or disables what is inside.
    @discardableResult
    public func add<Control: FormControl>(_ control: Control, in parent: FormControl? = nil) -> Control {
        if control.form === self { remove(control) }
        control.form = self
        control.id = tree.add(frame: control.frame, parent: parent?.form === self ? parent!.id : .none)
        let index = Int(control.id.index)
        if index >= objects.count { objects.append(contentsOf: repeatElement(nil, count: index - objects.count + 1)) }
        objects[index] = control
        syncNode(control)
        return control
    }

    private func object(_ id: WidgetID) -> FormControl? {
        Int(id.index) < objects.count ? objects[Int(id.index)] : nil
    }

    /// Copies what the tree keeps of `control` from the object.
    func syncNode(_ control: FormControl) {
        guard control.form === self, tree.contains(control.id) else { return }
        tree.setFrame(control.id, control.frame)
        tree.setHidden(control.id, control.isHidden)
        tree.setEnabled(control.id, control.isEnabled)
    }

    // MARK: window

    /// Text in the title bar.
    public func rename(_ title: String) {
        self.title = title
        XStoreName(context.display, window, title)
        XProperties(display: context.display, utf8String: context.atoms["UTF8_STRING"])
            .writeUtf8(title, to: window, property: context.atoms["_NET_WM_NAME"])
    }

    /// The window has another size: place the controls.
    open func layout() {}

    /// Another size from the program itself.
    public func resize(width: Int, height: Int) {
        guard width != surface.width || height != surface.height else { return }
        surface.resize(width: width, height: height)
        setSizeHints()
        layout()
        if isShown { surface.setNeedsRepaint() }
    }

    /// Removes `control` and the controls inside it.
    public func remove(_ control: FormControl) {
        guard control.form === self else { return }
        for id in tree.remove(control.id) {
            guard let removed = object(id) else { continue }
            objects[Int(id.index)] = nil
            removed.form = nil
            removed.id = .none
            if focused === removed { focused = nil }
            if pressed === removed { pressed = nil }
        }
        if focused == nil { focused = focusable.first }
        if isShown { surface.setNeedsRepaint() }
    }

    private func setProperties(title: String, owner: FormWindow?) {
        let display = context.display, atoms = context.atoms
        let properties = XProperties(display: display, utf8String: atoms["UTF8_STRING"])
        rename(title)
        properties.writeAtoms([atoms[owner == nil ? "_NET_WM_WINDOW_TYPE_NORMAL" : "_NET_WM_WINDOW_TYPE_DIALOG"]], to: window,
                              property: atoms["_NET_WM_WINDOW_TYPE"])
        properties.writeCardinal(Int(getpid()), to: window, property: atoms["_NET_WM_PID"])
        var hint = XClassHint(res_name: strdup(context.instance), res_class: strdup(context.className))
        XSetClassHint(display, window, &hint)
        free(hint.res_name)
        free(hint.res_class)
        setProtocols()
        var hints = XWMHints()
        hints.flags = 1 // InputHint
        hints.input = 1
        XSetWMHints(display, window, &hints)
        if let owner { XSetTransientForHint(display, window, owner.window) }
        setSizeHints()
    }

    private func setProtocols() {
        var protocols = [context.atoms["WM_DELETE_WINDOW"]]
        if saveAction != nil { protocols.append(context.atoms["WM_SAVE_YOURSELF"]) }
        XSetWMProtocols(context.display, window, &protocols, Int32(protocols.count))
    }

    private func setSizeHints() {
        var size = XSizeHints()
        size.flags = 1 << 4 | 1 << 5 // PMinSize, PMaxSize
        if hasPosition { size.flags |= 1 << 2 } // PPosition
        if let minimumSize {
            size.flags = size.flags & ~(1 << 5) | 1 << 3 // PSize
            (size.min_width, size.min_height) = (Int32(DisplayScale.physical(minimumSize.width)), Int32(DisplayScale.physical(minimumSize.height)))
            (size.width, size.height) = (Int32(DisplayScale.physical(surface.width)), Int32(DisplayScale.physical(surface.height)))
        } else {
            (size.min_width, size.max_width) = (Int32(DisplayScale.physical(surface.width)), Int32(DisplayScale.physical(surface.width)))
            (size.min_height, size.max_height) = (Int32(DisplayScale.physical(surface.height)), Int32(DisplayScale.physical(surface.height)))
        }
        XSetWMNormalHints(context.display, window, &size)
    }

    /// Before the window is shown for the first time.
    public func place(x: Int, y: Int) {
        hasPosition = true
        surface.move(x: min(max(0, x), max(0, context.screenWidth - surface.width)),
                    y: min(max(0, y), max(0, context.screenHeight - surface.height)))
        setSizeHints()
    }

    /// Left upper corner of the content on the screen.
    public var position: (x: Int, y: Int) {
        let place = DisplayScale.translate(context.display, from: window, to: context.root, x: 0, y: 0)
        return (place?.x ?? 0, place?.y ?? 0)
    }

    /// Shows the window, or brings it to the front.
    open func show() {
        owner?.modal = self
        if !hasPosition {
            place(x: (context.screenWidth - surface.width) / 2, y: (context.screenHeight - surface.height) * 2 / 5)
        }
        if focused == nil { focused = focusable.first }
        isShown = true
        surface.show()
        surface.setNeedsRepaint()
    }

    open func hide() {
        guard isShown else { return }
        isShown = false
        if owner?.modal === self { owner?.modal = nil }
        // Withdrawn, not only unmapped, so the window manager lets it go.
        XWithdrawWindow(context.display, window, context.screen)
        surface.releasePixels()
        ProcessMemory.trim()
    }

    // MARK: painting

    /// Paints what the clip of `cairo` lets through: on a damage repaint
    /// only the controls that meet the damaged area are drawn.
    private func paint(_ cairo: OpaquePointer) {
        let area = CairoDrawing.clipBounds(cairo)
        CairoDrawing.fill(cairo, area, ControlStyle.standard.windowBackground)
        // Focus rings reach a little outside the frames.
        let damaged = area.insetBy(-4, -4)
        // The walk reads a copy (one retain), so drawing may touch the tree.
        let nodes = tree
        nodes.forEach { id, node in
            if node.frame.touches(damaged), let control = object(id) { control.draw(cairo, focused: control === focused) }
            return true
        }
    }

    func redraw(_ control: FormControl) {
        // The focus ring may be a little outside.
        if isShown { surface.setNeedsRepaint(control.frame.insetBy(-4, -4)) }
    }

    func controlChanged(_ control: FormControl) {
        if control === focused, !isFocusable(control) { focused = focusable.first }
        if control === pressed { pressed = nil }
        if isShown { surface.setNeedsRepaint() }
    }

    // MARK: focus

    private func isFocusable(_ control: FormControl) -> Bool {
        control.form === self && control.acceptsFocus && tree.isInteractive(control.id)
    }
    /// Tab order: paint order, skipping disabled subtrees.
    private var focusable: [FormControl] {
        var result: [FormControl] = []
        tree.forEach { id, node in
            guard node.isEnabled else { return false }
            if let control = object(id), control.acceptsFocus { result.append(control) }
            return true
        }
        return result
    }

    public func focus(on control: FormControl) {
        guard isFocusable(control), control !== focused else { return }
        let old = focused
        focused = control
        old?.redraw()
        control.redraw()
    }

    private func moveFocus(_ step: Int) {
        let all = focusable
        guard !all.isEmpty else { return }
        let current = all.firstIndex { $0 === focused } ?? (step > 0 ? -1 : 0)
        focus(on: all[(current + step + all.count) % all.count])
    }

    // MARK: input

    /// For events that the form does not use itself.
    open func unhandled(_ event: inout XEvent) -> Bool { false }

    open func handle(_ event: inout XEvent) -> Bool {
        if context.menus.handle(&event) { return true }
        if let modal, [XEventKind.keyPress, XEventKind.buttonPress, XEventKind.clientMessage].contains(event.type),
           event.type != XEventKind.clientMessage || isDeleteRequest(event) {
            modal.surface.show()
            return true
        }
        switch event.type {
        case XEventKind.expose: return surface.handle(&event)
        case XEventKind.configureNotify:
            guard minimumSize != nil else { return unhandled(&event) }
            let width = Int(event.xconfigure.width), height = Int(event.xconfigure.height)
            guard width != surface.width || height != surface.height else { return unhandled(&event) }
            surface.sizeChanged(width: width, height: height)
            layout()
            surface.setNeedsRepaint()
        case XEventKind.keyPress: key(&event.xkey)
        case XEventKind.buttonPress: buttonPress(event.xbutton)
        case XEventKind.motionNotify: pressed?.pointerMoved(x: Int(event.xmotion.x), y: Int(event.xmotion.y))
        case XEventKind.buttonRelease where event.xbutton.button == 1:
            let control = pressed
            pressed = nil
            control?.pointerUp(x: Int(event.xbutton.x), y: Int(event.xbutton.y))
        case XEventKind.clientMessage where isDeleteRequest(event): cancelAction()
        case XEventKind.clientMessage where isProtocol("WM_SAVE_YOURSELF", event): saveAction?()
        default: return unhandled(&event)
        }
        return true
    }

    private func isDeleteRequest(_ event: XEvent) -> Bool { isProtocol("WM_DELETE_WINDOW", event) }

    private func isProtocol(_ name: String, _ event: XEvent) -> Bool {
        event.type == XEventKind.clientMessage && event.xclient.message_type == context.atoms["WM_PROTOCOLS"]
            && Atom(bitPattern: event.xclient.data.l.0) == context.atoms[name]
    }

    private func buttonPress(_ event: XButtonEvent) {
        let x = Int(event.x), y = Int(event.y)
        // Boxes lie under the controls inside them.
        guard let control = tree.hitTest(x: x, y: y).flatMap(object) else {
            if event.button == 3 { menuRequest(x: x, y: y, time: event.time) }
            return
        }
        switch event.button {
        case 1:
            pressed = control
            focus(on: control)
            control.pointerDown(x: x, y: y, time: event.time)
        case 2:
            focus(on: control)
            control.pasteRequest(x: x, y: y, time: event.time)
        case 3:
            focus(on: control)
            if !control.menuRequest(x: x, y: y, time: event.time) { menuRequest(x: x, y: y, time: event.time) }
        case 4: control.wheel(-3)
        case 5: control.wheel(3)
        default: break
        }
    }

    /// The right button where no control has a menu.
    open func menuRequest(x: Int, y: Int, time: Time) {}

    /// A key before the focused control gets it. True when it was used.
    open func preview(_ key: FormKey) -> Bool { false }

    private func key(_ event: inout XKeyEvent) {
        var symbol: KeySym = 0
        // The typed text is not needed here, only the keysym: a stack
        // buffer instead of an array per key press.
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: 32) {
            _ = XLookupString(&event, $0.baseAddress, 32, &symbol, nil)
        }
        let shift = event.state & 1 != 0, control = event.state & 4 != 0, alt = event.state & 8 != 0
        let pressed = FormKey(keysym: symbol, isControl: control, isAlt: alt, isShift: shift)
        if control || alt || symbol >= 0xff00,
           controls.contains(where: { ($0 as? FormMenuBar)?.key(symbol, control: control, alt: alt, shift: shift, time: event.time) == true }) { return }
        if preview(pressed) { return }
        switch symbol {
        case 0xff1b: cancelAction()
        case 0xff0d, 0xff8d: if focused?.activate() != true { defaultAction() }
        case 0xfe20: moveFocus(-1)
        case 0xff09: moveFocus(shift ? -1 : 1)
        default: _ = focused?.key(pressed)
        }
    }
}

/// A message or a question over another window, which waits for the answer
/// (XmMessageBox).
public final class MessageForm: FormWindow {
    private static let margin = 16, minimumWidth = 360, buttonWidth = 92

    /// The answer is the number of the button; Escape and Close give the
    /// last one. The message keeps itself alive until then.
    @discardableResult
    public init(_ context: FormContext, owner: FormWindow?, title: String, text: String, buttons: [String] = ["OK"],
                answer: @escaping (Int) -> Void = { _ in }) {
        let buttonsWidth = buttons.count * (Self.buttonWidth + 10) + 2 * Self.margin
        let width = max(Self.minimumWidth, buttonsWidth), textWidth = width - 2 * Self.margin
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .flatMap { TextLayout.wrap(String($0), width: textWidth, size: 12, lines: 12) }
        let height = Self.margin + lines.count * 17 + 16 + 25 + Self.margin
        super.init(context, title: title, width: width, height: height, owner: owner, modal: true)
        for (index, line) in lines.enumerated() {
            add(FormLabel(PixelRect(x: Self.margin, y: Self.margin + index * 17, width: textWidth + 4, height: 17), line))
        }
        let finish = { [self] (index: Int) in // Keeps the message alive.
            guard isShown else { return }
            hide()
            (defaultAction, cancelAction, answered) = ({}, {}, { _ in })
            surface.destroy()
            answer(index)
        }
        let left = (width - buttons.count * Self.buttonWidth - (buttons.count - 1) * 10) / 2
        for (index, label) in buttons.enumerated() {
            add(FormButton(PixelRect(x: left + index * (Self.buttonWidth + 10), y: height - Self.margin - 25,
                                     width: Self.buttonWidth, height: 25), label) { [weak self] in self?.answered(index) })
        }
        answered = finish
        defaultAction = { finish(0) }
        cancelAction = { finish(buttons.count - 1) }
        if let owner, owner.isShown {
            let place = owner.position
            self.place(x: place.x + (owner.surface.width - width) / 2, y: place.y + (owner.surface.height - height) / 2)
        }
        show()
    }

    private var answered: (Int) -> Void = { _ in }
}
