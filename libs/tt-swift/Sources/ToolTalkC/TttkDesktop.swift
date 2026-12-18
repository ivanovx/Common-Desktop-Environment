// The Desktop message set of the toolkit (lib/tttk/ttdesktop.C): status
// notices, geometry, iconification, X information, locale, situation and
// the POSIX requests every tool answers.

import Foundation
import TttkConstants

public typealias ContractCB = @convention(c) (CHandle?, CHandle?, CHandle?) -> CHandle?
public typealias GeometryInCB = @convention(c) (CHandle?, CHandle?, CHandle?, Int32, Int32, Int32, Int32) -> CHandle?
public typealias GeometryOutCB = @convention(c) (CHandle?, CHandle?, CHandle?, UnsafeMutablePointer<Int32>?,
                                          UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?,
                                          UnsafeMutablePointer<Int32>?) -> CHandle?
public typealias IconifiedInCB = @convention(c) (CHandle?, CHandle?, CHandle?, Int32) -> CHandle?
public typealias IconifiedOutCB = @convention(c) (CHandle?, CHandle?, CHandle?, UnsafeMutablePointer<Int32>?) -> CHandle?
public typealias XInfoInCB = @convention(c) (CHandle?, CHandle?, CHandle?, COwnedText?, Int32, Int32) -> CHandle?
public typealias XInfoOutCB = @convention(c) (CHandle?, CHandle?, CHandle?, UnsafeMutablePointer<COwnedText?>?,
                                       UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?) -> CHandle?
public typealias LocaleCB = @convention(c) (CHandle?, CHandle?, UnsafeMutablePointer<CText?>?,
                                     UnsafeMutablePointer<CText?>?) -> CHandle?
public typealias SituationCB = @convention(c) (CHandle?, CHandle?, COwnedText?) -> CHandle?

// MARK: - Xt and Xlib, found in the running program

enum Xt {
    private static func find<T>(_ name: String, in library: String, _ type: T.Type) -> T? {
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: 0), name) { return unsafeBitCast(symbol, to: T.self) }
        guard let handle = dlopen(library, RTLD_LAZY | RTLD_GLOBAL), let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }
    private static func xt<T>(_ name: String, _ type: T.Type) -> T? { find(name, in: "libXt.so.6", type) }
    private static func x11<T>(_ name: String, _ type: T.Type) -> T? { find(name, in: "libX11.so.6", type) }

    static let imAll: UInt = 15
    typealias TimerProc = @convention(c) (CHandle?, UnsafeMutablePointer<UInt>?) -> Void

    static let appPending = xt("XtAppPending", (@convention(c) (CHandle?) -> UInt).self)
    static let appAddTimeOut = xt("XtAppAddTimeOut", (@convention(c) (CHandle?, UInt, TimerProc?, CHandle?) -> UInt).self)
    static let appProcessEvent = xt("XtAppProcessEvent", (@convention(c) (CHandle?, UInt) -> Void).self)
    static let removeTimeOut = xt("XtRemoveTimeOut", (@convention(c) (UInt) -> Void).self)
    static let removeInput = xt("XtRemoveInput", (@convention(c) (UInt) -> Void).self)
    static let isRealized = xt("XtIsRealized", (@convention(c) (CHandle?) -> UInt8).self)
    static let getValues = xt("XtGetValues", (@convention(c) (CHandle?, CHandle?, UInt32) -> Void).self)
    static let display = xt("XtDisplay", (@convention(c) (CHandle?) -> CHandle?).self)
    static let window = xt("XtWindow", (@convention(c) (CHandle?) -> UInt).self)
    static let isSensitive = xt("XtIsSensitive", (@convention(c) (CHandle?) -> UInt8).self)
    static let setSensitive = xt("XtSetSensitive", (@convention(c) (CHandle?, UInt8) -> Void).self)

    static let internAtom = x11("XInternAtom", (@convention(c) (CHandle?, CText?, Int32) -> UInt).self)
    static let sendEvent = x11("XSendEvent", (@convention(c) (CHandle?, UInt, Int32, Int, CHandle?) -> Int32).self)
    static let getWindowAttributes = x11("XGetWindowAttributes", (@convention(c) (CHandle?, UInt, CHandle?) -> Int32).self)
    static let translateCoordinates = x11("XTranslateCoordinates", (@convention(c) (CHandle?, UInt, UInt, Int32, Int32,
        UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<UInt>?) -> Int32).self)
    static let moveResizeWindow = x11("XMoveResizeWindow", (@convention(c) (CHandle?, UInt, Int32, Int32, UInt32, UInt32) -> Int32).self)
    static let screenNumberOfScreen = x11("XScreenNumberOfScreen", (@convention(c) (CHandle?) -> Int32).self)
    static let iconifyWindow = x11("XIconifyWindow", (@convention(c) (CHandle?, UInt, Int32) -> Int32).self)
    static let withdrawWindow = x11("XWithdrawWindow", (@convention(c) (CHandle?, UInt, Int32) -> Int32).self)
    static let raiseWindow = x11("XRaiseWindow", (@convention(c) (CHandle?, UInt) -> Int32).self)
    static let lowerWindow = x11("XLowerWindow", (@convention(c) (CHandle?, UInt) -> Int32).self)
    static let mapWindow = x11("XMapWindow", (@convention(c) (CHandle?, UInt) -> Int32).self)
    static let displayString = x11("XDisplayString", (@convention(c) (CHandle?) -> COwnedText?).self)
    static let defaultScreenOfDisplay = x11("XDefaultScreenOfDisplay", (@convention(c) (CHandle?) -> CHandle?).self)
    static let defaultVisualOfScreen = x11("XDefaultVisualOfScreen", (@convention(c) (CHandle?) -> CHandle?).self)
    static let defaultDepthOfScreen = x11("XDefaultDepthOfScreen", (@convention(c) (CHandle?) -> Int32).self)

    /// `XtVaGetValues( widget, name, &boolean, NULL )` through XtGetValues.
    static func boolean(_ widget: CHandle?, _ name: String) -> Bool {
        guard let getValues else { return false }
        var value: UInt8 = 0
        return name.withCString { name in
            withUnsafeMutablePointer(to: &value) { cell in
                var arg: (CText?, Int) = (name, Int(bitPattern: cell))
                withUnsafeMutablePointer(to: &arg) { getValues(widget, UnsafeMutableRawPointer($0), 1) }
            }
            return value != 0
        }
    }

    /// XWindowAttributes of LP64: map_state at 92, screen at 128, 136 bytes.
    struct Attributes {
        var width: Int32 = 0, height: Int32 = 0, border: Int32 = 0
        var root: UInt = 0, mapState: Int32 = 0
        var screen: CHandle?
    }

    static func attributes(_ display: CHandle?, _ window: UInt) -> Attributes? {
        guard let getWindowAttributes else { return nil }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 16)
        defer { buffer.deallocate() }
        guard getWindowAttributes(display, window, buffer) != 0 else { return nil }
        return Attributes(width: buffer.load(fromByteOffset: 8, as: Int32.self),
                          height: buffer.load(fromByteOffset: 12, as: Int32.self),
                          border: buffer.load(fromByteOffset: 16, as: Int32.self),
                          root: buffer.load(fromByteOffset: 32, as: UInt.self),
                          mapState: buffer.load(fromByteOffset: 92, as: Int32.self),
                          screen: buffer.load(fromByteOffset: 128, as: CHandle?.self))
    }
}

// MARK: - building desktop messages and patterns

/// `_ttDesktopMessageFinish`: adds the commission's id, sends if asked.
func desktopMessageFinish(_ msg: CHandle?, _ commission: CHandle?, send: Bool) -> CHandle? {
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        if commission != nil {
            let id = messageID(commission)
            let status = tt_message_arg_add(msg, TMode.in, Tttk_message_id, id)
            tt_free(id)
            try must(status)
        }
        if send { try must(tt_message_send(msg)) }
        armed = false
        return msg
    }
}

/// `_ttDesktopPatternFinish`.
func desktopPatternFinish(_ pat: CHandle?, _ commission: CHandle?, register: Bool) -> CHandle? {
    var armed = true
    defer { if armed { _ = tt_pattern_destroy(pat) } }
    return guarded {
        if commission != nil {
            let id = messageID(commission)
            let status = tt_pattern_arg_add(pat, TMode.in, Tttk_message_id, id)
            tt_free(id)
            try must(status)
            _ = tt_pattern_user_set(pat, TKey.contract, commission)
        }
        if register { try must(tt_pattern_register(pat)) }
        armed = false
        return pat
    }
}

/// `_ttDesktopMessageCreate`: with no handler a reply goes to the
/// commission's sender (the original computed it and then dropped it).
private func desktopMessageCreate(_ commission: CHandle?, _ theClass: Int32, _ handler: CText?, _ op: Int32,
                                  _ cb: InternalCB?, _ clientCB: CHandle?, _ data: CHandle?) -> CHandle? {
    var sender: COwnedText?
    defer { tt_free(sender) }
    var address = handler
    if handler == nil && commission != nil {
        sender = tt_message_sender(commission)
        if perr(sender) == TS.ok { address = UnsafePointer(sender) }
    }
    return messageCreate(commission, theClass, TScope.session, address, op, cb, clientCB, data)
}

/// `_ttdt_realized_widget`.
func realizedWidget(_ widget: CHandle?, mappedWhenManaged: Bool = true) -> CHandle? {
    guard let widget, let isRealized = Xt.isRealized, Xt.display != nil else { return nil }
    guard isRealized(widget) != 0 else { return nil }
    if !mappedWhenManaged { return widget }
    return Xt.boolean(widget, "mappedWhenManaged") ? widget : nil
}

private func messageOp(_ msg: CHandle?) -> Int32 {
    let text = tt_message_op(msg)
    defer { tt_free(text) }
    return tttk_string_op(text)
}

nonisolated(unsafe) private var wmProtocols: UInt = 0
nonisolated(unsafe) private var wmDeleteWindow: UInt = 0

/// `_ttdt_contract_cb`: Get_Status, and Quit/Pause/Resume on a shell.
let contractCallback: InternalCB = { msg, pat, clientCB, clientData in
    let cb = function(clientCB, ContractCB.self)
    let op = messageOp(msg)
    switch op {
    case Op.getStatus:
        _ = tt_message_arg_val_set(msg, 1, toolVendor)
        _ = tt_message_arg_val_set(msg, 2, toolName)
        _ = tt_message_arg_val_set(msg, 3, toolVersion)
    case Op.quit, Op.pause, Op.resume:
        if cb != nil { break }
        guard let widget = realizedWidget(clientData), let display = Xt.display?(widget),
              let window = Xt.window?(widget) else {
            _ = tttk_message_fail(msg, TS.enotsup, nil, 0)
            return nil
        }
        if op == Op.quit {
            // As the original, both flags are read from the first argument.
            let silent = argInt(msg, 0, 0), force = argInt(msg, 0, 0)
            guard silent == 0 && force == 0, let internAtom = Xt.internAtom, let sendEvent = Xt.sendEvent else {
                _ = tttk_message_fail(msg, TS.enotsup, nil, 0)
                return nil
            }
            if wmProtocols == 0 {
                wmProtocols = internAtom(display, "WM_PROTOCOLS", 0)
                wmDeleteWindow = internAtom(display, "WM_DELETE_WINDOW", 0)
            }
            // XClientMessageEvent of LP64 inside a 192 byte XEvent.
            let event = UnsafeMutableRawPointer.allocate(byteCount: 192, alignment: 16)
            defer { event.deallocate() }
            event.initializeMemory(as: UInt8.self, repeating: 0, count: 192)
            event.storeBytes(of: Int32(33), toByteOffset: 0, as: Int32.self)
            event.storeBytes(of: window, toByteOffset: 32, as: UInt.self)
            event.storeBytes(of: wmProtocols, toByteOffset: 40, as: UInt.self)
            event.storeBytes(of: Int32(32), toByteOffset: 48, as: Int32.self)
            event.storeBytes(of: Int(bitPattern: wmDeleteWindow), toByteOffset: 56, as: Int.self)
            _ = sendEvent(display, window, 0, 0, event)
            _ = tt_message_reply(msg)
            _ = tt_message_destroy(msg)
            return nil
        }
        let sensitive: UInt8 = op == Op.pause ? 0 : 1
        if (Xt.isSensitive?(widget) ?? 0) == sensitive {
            _ = tt_message_status_set(msg, TS.ealready)
        } else {
            Xt.setSensitive?(widget, sensitive)
        }
        _ = tt_message_reply(msg)
        _ = tt_message_destroy(msg)
        return nil
    default:
        break
    }
    guard let cb else { return msg }
    return cb(msg, clientData, patternContract(pat))
}

/// `_ttdt_pat`.
func desktopPattern(_ op: Int32, _ internalCB: InternalCB, _ category: Int32, _ commission: CHandle?,
                    _ clientCB: CHandle?, _ clientData: CHandle?, register: Bool) -> CHandle? {
    let pat = patternCreate(category, TScope.session, addDefaultSession: register, nil, op, internalCB, clientCB,
                            clientData, register: false)
    if perr(pat) != TS.ok { return pat }
    let built: CHandle? = guarded {
        var armed = true
        defer { if armed { _ = tt_pattern_destroy(pat) } }
        func args(_ mode: Int32, _ types: CText?...) throws {
            for type in types { try must(tt_pattern_arg_add(pat, mode, type, nil)) }
        }
        switch op {
        case Op.setXInfo: try args(TMode.in, Tttk_string, Tttk_string, Tttk_integer)
        case Op.getXInfo: try args(TMode.out, Tttk_string, Tttk_string, Tttk_integer)
        case Op.setGeometry: try args(TMode.inout, Tttk_width, Tttk_height, Tttk_xoffset, Tttk_yoffset)
        case Op.getGeometry: try args(TMode.out, Tttk_width, Tttk_height, Tttk_xoffset, Tttk_yoffset)
        case Op.setIconified: try args(TMode.in, Tttk_boolean)
        case Op.getIconified: try args(TMode.out, Tttk_boolean)
        case Op.quit: try args(TMode.in, Tttk_boolean, Tttk_boolean)
        case Op.status: try args(TMode.in, Tttk_string, Tttk_string, Tttk_string, Tttk_string)
        case Op.getStatus: try args(TMode.out, Tttk_string, Tttk_string, Tttk_string, Tttk_string)
        case Op.doCommand:
            try args(TMode.in, Tttk_string)
            try args(TMode.out, Tttk_string)
        default: break
        }
        armed = false
        return pat
    }
    if perr(built) != TS.ok { return built }
    return desktopPatternFinish(pat, commission, register: register)
}

// MARK: - Started, Stopped, Status

private func startedNotice(_ op: Int32, _ context: CHandle?, _ name: CText?, _ vendor: CText?, _ version: CText?,
                           _ sendAndDestroy: Int32) -> CHandle? {
    let msg = tttk_message_create(context, TC.notice, TScope.session, nil, opString(op), nil)
    let status = perr(msg)
    if status != TS.ok { return msg }
    _ = tt_message_arg_add(msg, TMode.in, Tttk_string, name)
    _ = tt_message_arg_add(msg, TMode.in, Tttk_string, vendor)
    _ = tt_message_arg_add(msg, TMode.in, Tttk_string, version)
    if sendAndDestroy == 0 { return msg }
    let sent = tt_message_send(msg)
    _ = tttk_message_destroy(msg)
    return sent != TS.ok ? errp(sent) : nil
}

@_cdecl("ttdt_Started")
public func ttdt_Started(_ context: CHandle?, _ name: CText?, _ vendor: CText?, _ version: CText?,
                         _ sendAndDestroy: Int32) -> CHandle? {
    startedNotice(Op.started, context, name, vendor, version, sendAndDestroy)
}

@_cdecl("ttdt_Stopped")
public func ttdt_Stopped(_ context: CHandle?, _ name: CText?, _ vendor: CText?, _ version: CText?,
                         _ sendAndDestroy: Int32) -> CHandle? {
    startedNotice(Op.stopped, context, name, vendor, version, sendAndDestroy)
}

@_cdecl("ttdt_Status")
public func ttdt_Status(_ context: CHandle?, _ commission: CHandle?, _ text: CText?, _ name: CText?, _ vendor: CText?,
                        _ version: CText?, _ sendAndDestroy: Int32) -> CHandle? {
    var handler: COwnedText?
    if commission != nil { handler = tt_message_sender(commission) }
    let msg = messageCreate(context, TC.notice, TScope.session, UnsafePointer(handler), Op.status, nil, nil, nil)
    tt_free(handler)
    if perr(msg) != TS.ok { return msg }
    for value in [text, name, vendor, version] { _ = tt_message_arg_add(msg, TMode.in, Tttk_string, value) }
    let finished = desktopMessageFinish(msg, commission, send: sendAndDestroy != 0)
    if sendAndDestroy != 0 && perr(finished) == TS.ok {
        _ = tttk_message_destroy(finished)
        return nil
    }
    return finished
}

// MARK: - geometry

private func windowGeometry(_ widget: CHandle?) -> (w: Int32, h: Int32, x: Int32, y: Int32)? {
    guard let display = Xt.display?(widget), let window = Xt.window?(widget),
          let attributes = Xt.attributes(display, window), let translate = Xt.translateCoordinates else { return nil }
    var x: Int32 = 0, y: Int32 = 0
    var child: UInt = 0
    _ = translate(display, window, attributes.root, -attributes.border, -attributes.border, &x, &y, &child)
    return (attributes.width, attributes.height, x, y)
}

/// `_ttdt_do_GSet_Geometry`: the shell's geometry, set first if asked.
let doGSetGeometry: GeometryOutCB = { msg, data, _, width, height, xOffset, yOffset in
    guard let widget = realizedWidget(data), var geometry = windowGeometry(widget) else {
        _ = tttk_message_fail(msg, TS.enotsup, nil, 0)
        _ = tttk_message_destroy(msg)
        return nil
    }
    if messageOp(msg) == Op.setGeometry {
        if let width, width.pointee > 0 { geometry.w = width.pointee }
        if let height, height.pointee > 0 { geometry.h = height.pointee }
        if let xOffset, xOffset.pointee != Int32.max { geometry.x = xOffset.pointee }
        if let yOffset, yOffset.pointee != Int32.max { geometry.y = yOffset.pointee }
        _ = Xt.moveResizeWindow?(Xt.display?(widget), Xt.window?(widget) ?? 0, geometry.x, geometry.y,
                                 UInt32(max(1, geometry.w)), UInt32(max(1, geometry.h)))
        guard let now = windowGeometry(widget) else {
            _ = tttk_message_fail(msg, TS.enotsup, nil, 0)
            _ = tttk_message_destroy(msg)
            return nil
        }
        geometry = now
    }
    width?.pointee = geometry.w
    height?.pointee = geometry.h
    xOffset?.pointee = geometry.x
    yOffset?.pointee = geometry.y
    return msg
}

private let geometryInCallback: InternalCB = { msg, _, clientCB, data in
    guard inFinalState(msg) else { return msg }
    guard let cb = function(clientCB, GeometryInCB.self) else { return msg }
    return cb(msg, data, nil, argInt(msg, 0, -1), argInt(msg, 1, -1), argInt(msg, 2, Int32.max), argInt(msg, 3, Int32.max))
}

private func geometryMessage(_ op: Int32, _ handler: CText?, _ commission: CHandle?, _ theClass: Int32,
                             _ cb: GeometryInCB?, _ data: CHandle?, _ values: [Int32], _ send: Int32) -> CHandle? {
    let msg = desktopMessageCreate(commission, theClass, handler, op, geometryInCallback, raw(cb), data)
    if perr(msg) != TS.ok { return msg }
    let built: CHandle? = guarded {
        var armed = true
        defer { if armed { _ = tttk_message_destroy(msg) } }
        let types = [Tttk_width, Tttk_height, Tttk_xoffset, Tttk_yoffset]
        for (i, type) in types.enumerated() {
            if op == Op.getGeometry {
                try must(tt_message_arg_add(msg, TMode.out, type, nil))
            } else {
                try must(tt_message_iarg_add(msg, TMode.inout, type, values[i]))
            }
        }
        armed = false
        return msg
    }
    if perr(built) != TS.ok { return built }
    return desktopMessageFinish(msg, commission, send: send != 0)
}

@_cdecl("ttdt_Get_Geometry")
public func ttdt_Get_Geometry(_ handler: CText?, _ commission: CHandle?, _ cb: GeometryInCB?, _ data: CHandle?,
                              _ send: Int32) -> CHandle? {
    geometryMessage(Op.getGeometry, handler, commission, TC.request, cb, data, [0, 0, 0, 0], send)
}

@_cdecl("ttdt_Set_Geometry")
public func ttdt_Set_Geometry(_ handler: CText?, _ commission: CHandle?, _ theClass: Int32, _ cb: GeometryInCB?,
                              _ data: CHandle?, _ width: Int32, _ height: Int32, _ x: Int32, _ y: Int32,
                              _ send: Int32) -> CHandle? {
    geometryMessage(Op.setGeometry, handler, commission, theClass, cb, data, [width, height, x, y], send)
}

private let geometryOutCallback: InternalCB = { msg, pat, clientCB, data in
    var width = argInt(msg, 0, -1), height = argInt(msg, 1, -1)
    var x = argInt(msg, 2, Int32.max), y = argInt(msg, 3, Int32.max)
    guard let cb = function(clientCB, GeometryOutCB.self) else { return msg }
    let answer = cb(msg, data, patternContract(pat), &width, &height, &x, &y)
    if perr(answer) != TS.ok || answer == nil { return answer }
    if width != -1 { _ = tt_message_arg_ival_set(answer, 0, width) }
    if height != -1 { _ = tt_message_arg_ival_set(answer, 1, height) }
    if x != Int32.max { _ = tt_message_arg_ival_set(answer, 2, x) }
    if y != Int32.max { _ = tt_message_arg_ival_set(answer, 3, y) }
    let status = messageReply(answer)
    return status != TS.ok ? errp(status) : nil
}

@_cdecl("ttdt_Set_Geometry_pat")
public func ttdt_Set_Geometry_pat(_ category: Int32, _ commission: CHandle?, _ cb: GeometryOutCB?, _ data: CHandle?,
                                  _ register: Int32) -> CHandle? {
    desktopPattern(Op.setGeometry, geometryOutCallback, category, commission, raw(cb), data, register: register != 0)
}

@_cdecl("ttdt_Get_Geometry_pat")
public func ttdt_Get_Geometry_pat(_ category: Int32, _ commission: CHandle?, _ cb: GeometryOutCB?, _ data: CHandle?,
                                  _ register: Int32) -> CHandle? {
    desktopPattern(Op.getGeometry, geometryOutCallback, category, commission, raw(cb), data, register: register != 0)
}

// MARK: - iconified and mapped

/// `_ttdt_do_wm_state`.
let doWMState: IconifiedOutCB = { msg, data, _, value in
    guard let widget = realizedWidget(data), let display = Xt.display?(widget), let window = Xt.window?(widget),
          let value else {
        _ = tttk_message_fail(msg, TS.enotsup, nil, 0)
        return nil
    }
    let op = messageOp(msg)
    switch op {
    case Op.setIconified, Op.getIconified:
        if op == Op.setIconified {
            if value.pointee != 0 {
                let screen = Xt.attributes(display, window)?.screen
                _ = Xt.iconifyWindow?(display, window, Xt.screenNumberOfScreen?(screen) ?? 0)
            } else {
                _ = Xt.raiseWindow?(display, window)
            }
        }
        let iconic: Int32 = Xt.boolean(widget, "iconic") ? 1 : 0
        if op == Op.setIconified && value.pointee != iconic {
            _ = tttk_message_fail(msg, TS.errAccess, nil, 0)
            return nil
        }
        value.pointee = iconic
    case Op.setMapped, Op.getMapped:
        if op == Op.setMapped {
            if value.pointee != 0 {
                _ = Xt.mapWindow?(display, window)
            } else {
                let screen = Xt.attributes(display, window)?.screen
                _ = Xt.withdrawWindow?(display, window, Xt.screenNumberOfScreen?(screen) ?? 0)
            }
        }
        let mapped: Int32 = (Xt.attributes(display, window)?.mapState ?? 0) != 0 ? 1 : 0
        if op == Op.setMapped && value.pointee != mapped {
            _ = tttk_message_fail(msg, TS.errAccess, nil, 0)
            return nil
        }
        value.pointee = mapped
    default:
        break
    }
    return msg
}

private let iconifiedInCallback: InternalCB = { msg, pat, clientCB, data in
    guard inFinalState(msg) else { return msg }
    guard let cb = function(clientCB, IconifiedInCB.self) else { return msg }
    return cb(msg, data, patternContract(pat), argInt(msg, 0, 0))
}

private func iconifiedMessage(_ op: Int32, _ handler: CText?, _ commission: CHandle?, _ theClass: Int32,
                              _ cb: IconifiedInCB?, _ data: CHandle?, _ iconified: Int32, _ send: Int32) -> CHandle? {
    let msg = desktopMessageCreate(commission, theClass, handler, op, iconifiedInCallback, raw(cb), data)
    if perr(msg) != TS.ok { return msg }
    let status = op == Op.getIconified ? tt_message_arg_add(msg, TMode.out, Tttk_boolean, nil)
                                       : tt_message_iarg_add(msg, TMode.in, Tttk_boolean, iconified)
    if status != TS.ok { _ = tttk_message_destroy(msg); return errp(status) }
    return desktopMessageFinish(msg, commission, send: send != 0)
}

@_cdecl("ttdt_Get_Iconified")
public func ttdt_Get_Iconified(_ handler: CText?, _ commission: CHandle?, _ cb: IconifiedInCB?, _ data: CHandle?,
                               _ send: Int32) -> CHandle? {
    iconifiedMessage(Op.getIconified, handler, commission, TC.request, cb, data, 0, send)
}

@_cdecl("ttdt_Set_Iconified")
public func ttdt_Set_Iconified(_ handler: CText?, _ commission: CHandle?, _ theClass: Int32, _ cb: IconifiedInCB?,
                               _ data: CHandle?, _ iconified: Int32, _ send: Int32) -> CHandle? {
    iconifiedMessage(Op.setIconified, handler, commission, theClass, cb, data, iconified, send)
}

private let iconifiedOutCallback: InternalCB = { msg, pat, clientCB, data in
    var iconified = argInt(msg, 0, 0)
    guard let cb = function(clientCB, IconifiedOutCB.self) else { return msg }
    let answer = cb(msg, data, patternContract(pat), &iconified)
    if perr(answer) != TS.ok || answer == nil { return answer }
    _ = tt_message_arg_ival_set(answer, 0, iconified)
    let status = messageReply(answer)
    return status != TS.ok ? errp(status) : nil
}

@_cdecl("ttdt_Set_Iconified_pat")
public func ttdt_Set_Iconified_pat(_ category: Int32, _ commission: CHandle?, _ cb: IconifiedOutCB?, _ data: CHandle?,
                                   _ register: Int32) -> CHandle? {
    desktopPattern(Op.setIconified, iconifiedOutCallback, category, commission, raw(cb), data, register: register != 0)
}

@_cdecl("ttdt_Get_Iconified_pat")
public func ttdt_Get_Iconified_pat(_ category: Int32, _ commission: CHandle?, _ cb: IconifiedOutCB?, _ data: CHandle?,
                                   _ register: Int32) -> CHandle? {
    desktopPattern(Op.getIconified, iconifiedOutCallback, category, commission, raw(cb), data, register: register != 0)
}

// MARK: - X information

private let visuals = ["StaticGray", "GrayScale", "StaticColor", "PseudoColor", "TrueColor", "DirectColor"]
private let visualStrings: [UnsafeMutablePointer<CChar>] = visuals.map { strdup($0)! }

private func visualNumber(_ name: CText?) -> Int32 {
    guard let name else { return -1 }
    return visuals.firstIndex(of: String(cString: name)).map(Int32.init) ?? -1
}

private func visualString(_ visual: Int32) -> CText? {
    visual >= 0 && visual < 6 ? UnsafePointer(visualStrings[Int(visual)]) : nil
}

/// `_ttdt_do_Set_XInfo`.
let doSetXInfo: XInfoInCB = { msg, _, _, display, _, _ in
    guard let display else {
        _ = tttk_message_fail(msg, TS.errPointer, nil, 0)
        _ = tttk_message_destroy(msg)
        return nil
    }
    setenv("DISPLAY", display, 1)
    return msg
}

/// `_ttdt_do_Get_XInfo`: a local display is named with this host.
let doGetXInfo: XInfoOutCB = { msg, data, _, display, visual, depth in
    guard let widget = realizedWidget(data, mappedWhenManaged: false), let dpy = Xt.display?(widget) else {
        _ = tttk_message_fail(msg, TS.enotsup, nil, 0)
        _ = tttk_message_destroy(msg)
        return nil
    }
    guard let name = Xt.displayString?(dpy) else {
        _ = tttk_message_fail(msg, TS.errInternal, "DisplayString() == 0", 0)
        _ = tttk_message_destroy(msg)
        return nil
    }
    var text = String(cString: name)
    if text.hasPrefix(":") {
        text = ProcessInfo.processInfo.hostName + text
    } else if text.hasPrefix("unix:") {
        text = ProcessInfo.processInfo.hostName + text.dropFirst(4)
    }
    display?.pointee = copy(text)
    let screen = Xt.defaultScreenOfDisplay?(dpy)
    if let visualPointer = Xt.defaultVisualOfScreen?(screen) {
        visual?.pointee = visualPointer.load(fromByteOffset: 16, as: Int32.self) // Visual.c_class
    }
    depth?.pointee = Xt.defaultDepthOfScreen?(screen) ?? 0
    return msg
}

private let xinfoInCallback: InternalCB = { msg, pat, clientCB, data in
    guard inFinalState(msg) else { return msg }
    let display = argText(msg, 0)
    let visualName = argText(msg, 1)
    let visual = visualNumber(UnsafePointer(visualName))
    tt_free(visualName)
    let depth = argInt(msg, 2, 0)
    guard let cb = function(clientCB, XInfoInCB.self) else { return msg }
    return cb(msg, data, patternContract(pat), display, visual, depth)
}

private func xinfoMessage(_ op: Int32, _ handler: CText?, _ commission: CHandle?, _ theClass: Int32, _ cb: XInfoInCB?,
                          _ data: CHandle?, _ display: CText?, _ visual: Int32, _ depth: Int32, _ send: Int32) -> CHandle? {
    let msg = desktopMessageCreate(commission, theClass, handler, op, xinfoInCallback, raw(cb), data)
    if perr(msg) != TS.ok { return msg }
    let built: CHandle? = guarded {
        var armed = true
        defer { if armed { _ = tttk_message_destroy(msg) } }
        if op == Op.getXInfo {
            try must(tt_message_arg_add(msg, TMode.out, Tttk_string, nil))
            try must(tt_message_arg_add(msg, TMode.out, Tttk_string, nil))
            try must(tt_message_arg_add(msg, TMode.out, Tttk_integer, nil))
        } else {
            try must(tt_message_arg_add(msg, TMode.in, Tttk_string, display))
            try must(tt_message_arg_add(msg, TMode.in, Tttk_string, visualString(visual)))
            try must(tt_message_iarg_add(msg, TMode.inout, Tttk_integer, depth))
        }
        armed = false
        return msg
    }
    if perr(built) != TS.ok { return built }
    return desktopMessageFinish(msg, commission, send: send != 0)
}

@_cdecl("ttdt_Get_XInfo")
public func ttdt_Get_XInfo(_ handler: CText?, _ commission: CHandle?, _ cb: XInfoInCB?, _ data: CHandle?,
                           _ send: Int32) -> CHandle? {
    xinfoMessage(Op.getXInfo, handler, commission, TC.request, cb, data, nil, 0, 0, send)
}

@_cdecl("ttdt_Set_XInfo")
public func ttdt_Set_XInfo(_ handler: CText?, _ commission: CHandle?, _ theClass: Int32, _ cb: XInfoInCB?,
                           _ data: CHandle?, _ display: CText?, _ visual: Int32, _ depth: Int32, _ send: Int32) -> CHandle? {
    xinfoMessage(Op.setXInfo, handler, commission, theClass, cb, data, display, visual, depth, send)
}

private let xinfoOutCallback: InternalCB = { msg, pat, clientCB, data in
    var display = argText(msg, 0)
    let visualName = argText(msg, 1)
    var visual = visualNumber(UnsafePointer(visualName))
    tt_free(visualName)
    var depth = argInt(msg, 2, 1)
    guard let cb = function(clientCB, XInfoOutCB.self) else { return msg }
    let answer = cb(msg, data, patternContract(pat), &display, &visual, &depth)
    if perr(answer) != TS.ok || answer == nil { return answer }
    _ = tt_message_arg_val_set(answer, 0, display)
    _ = tt_message_arg_val_set(answer, 1, visualString(visual))
    _ = tt_message_arg_ival_set(answer, 2, depth)
    let status = messageReply(answer)
    return status != TS.ok ? errp(status) : nil
}

@_cdecl("ttdt_Set_XInfo_pat")
public func ttdt_Set_XInfo_pat(_ category: Int32, _ commission: CHandle?, _ cb: XInfoInCB?, _ data: CHandle?,
                               _ register: Int32) -> CHandle? {
    desktopPattern(Op.setXInfo, xinfoOutCallback, category, commission, raw(cb), data, register: register != 0)
}

@_cdecl("ttdt_Get_XInfo_pat")
public func ttdt_Get_XInfo_pat(_ category: Int32, _ commission: CHandle?, _ cb: XInfoOutCB?, _ data: CHandle?,
                               _ register: Int32) -> CHandle? {
    desktopPattern(Op.getXInfo, xinfoOutCallback, category, commission, raw(cb), data, register: register != 0)
}

/// `_ttdt_do_RaiseLower`.
let doRaiseLower: ContractCB = { msg, data, _ in
    guard let widget = realizedWidget(data, mappedWhenManaged: false), let display = Xt.display?(widget),
          let window = Xt.window?(widget) else {
        _ = tttk_message_fail(msg, TS.enotsup, nil, 1)
        return nil
    }
    switch messageOp(msg) {
    case Op.raise: _ = Xt.raiseWindow?(display, window)
    case Op.lower: _ = Xt.lowerWindow?(display, window)
    default:
        _ = tttk_message_fail(msg, TS.enotsup, nil, 1)
        return nil
    }
    messageReply(msg)
    _ = tttk_message_destroy(msg)
    return nil
}

// MARK: - locale

private let categoryNames = ["LC_CTYPE", "LC_NUMERIC", "LC_TIME", "LC_COLLATE", "LC_MESSAGES", "LC_MONETARY", "LC_ALL"]
private let categoryStrings: [UnsafeMutablePointer<CChar>] = categoryNames.map { strdup($0)! }

private func category(_ name: CText?) -> Int32 {
    guard let name else { return -1 }
    switch String(cString: name) {
    case "LC_CTYPE": return LC_CTYPE
    case "LC_NUMERIC": return LC_NUMERIC
    case "LC_TIME": return LC_TIME
    case "LC_COLLATE": return LC_COLLATE
    case "LC_MONETARY": return LC_MONETARY
    case "LC_MESSAGES": return LC_MESSAGES
    case "LC_ALL": return LC_ALL
    default: return -1
    }
}

/// `_ttDtGetLocaleCB`: pairs of category and locale, as two arrays.
private let getLocaleCallback: InternalCB = { msg, _, clientCB, data in
    let count = tt_message_args_count(msg)
    let status = tt_int_error(count)
    if status != TS.ok { _ = tttk_message_destroy(msg); return errp(status) }
    let n = Int(count / 2)
    guard let categories = tt_malloc((n + 1) * MemoryLayout<CText?>.stride)?.bindMemory(to: CText?.self, capacity: n + 1),
          let locales = tt_malloc((n + 1) * MemoryLayout<CText?>.stride)?.bindMemory(to: CText?.self, capacity: n + 1) else {
        _ = tttk_message_destroy(msg)
        return errp(TS.errNoMem)
    }
    categories[n] = nil
    locales[n] = nil
    for i in 0..<n {
        let name = tt_message_arg_val(msg, Int32(2 * i)), value = tt_message_arg_val(msg, Int32(2 * i + 1))
        let failure = perr(name) != TS.ok ? perr(name) : perr(value)
        if failure != TS.ok {
            for j in 0..<i { tt_free(UnsafeMutableRawPointer(mutating: categories[j])); tt_free(UnsafeMutableRawPointer(mutating: locales[j])) }
            tt_free(categories); tt_free(locales)
            _ = tttk_message_destroy(msg)
            return errp(failure)
        }
        categories[i] = UnsafePointer(name)
        locales[i] = UnsafePointer(value)
    }
    guard let cb = function(clientCB, LocaleCB.self) else { return msg }
    return cb(msg, data, categories, locales)
}

private let applyLocale: LocaleCB = { msg, data, categories, locales in
    data?.assumingMemoryBound(to: DisplayInfo.self).pointee.outstanding -= 1
    if let categories, let locales {
        var i = 0
        while let name = categories[i] {
            let number = category(name)
            if number != -1 { setlocale(number, locales[i]) }
            tt_free(UnsafeMutableRawPointer(mutating: name))
            tt_free(UnsafeMutableRawPointer(mutating: locales[i]))
            i += 1
        }
        tt_free(categories)
        tt_free(locales)
    }
    if amHandling(msg) { _ = tt_message_reply(msg) }
    _ = tttk_message_destroy(msg)
    return nil
}

@_cdecl("ttdt_Get_Locale")
public func ttdt_Get_Locale(_ handler: CText?, _ commission: CHandle?, _ cb: LocaleCB?, _ data: CHandle?,
                            _ categories: UnsafePointer<CText?>?, _ send: Int32) -> CHandle? {
    let msg = desktopMessageCreate(commission, TC.request, handler, Op.getLocale, getLocaleCallback,
                                   raw(cb ?? applyLocale), data)
    if perr(msg) != TS.ok { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        var names: [CText?] = []
        if let categories {
            var i = 0
            while let name = categories[i] { names.append(name); i += 1 }
        } else {
            names = categoryStrings.map { UnsafePointer($0) }
        }
        for name in names {
            try must(tt_message_arg_add(msg, TMode.in, Tttk_string, name))
            try must(tt_message_arg_add(msg, TMode.out, Tttk_string, nil))
        }
        if send != 0 { try must(tt_message_send(msg)) }
        armed = false
        return msg
    }
}

// MARK: - situation (the working directory)

private let applySituation: SituationCB = { msg, data, cwd in
    data?.assumingMemoryBound(to: DisplayInfo.self).pointee.outstanding -= 1
    if let cwd, chdir(cwd) != 0 {
        syslogLine("_ttDtApplySituation(): chdir( \(String(cString: cwd)) ): \(String(cString: strerror(errno)))")
    }
    tt_free(cwd)
    if amHandling(msg) { _ = tt_message_reply(msg) }
    _ = tttk_message_destroy(msg)
    return nil
}

private let getSituationCallback: InternalCB = { msg, _, clientCB, data in
    guard inFinalState(msg) else { return msg }
    let cwd = tt_message_arg_val(msg, 0)
    let status = perr(cwd)
    if status != TS.ok { _ = tttk_message_destroy(msg); return errp(status) }
    guard let cb = function(clientCB, SituationCB.self) else { return msg }
    return cb(msg, data, cwd)
}

@_cdecl("ttdt_Get_Situation")
public func ttdt_Get_Situation(_ handler: CText?, _ commission: CHandle?, _ cb: SituationCB?, _ data: CHandle?,
                               _ send: Int32) -> CHandle? {
    let msg = desktopMessageCreate(commission, TC.request, handler, Op.getSituation, getSituationCallback,
                                   raw(cb ?? applySituation), data)
    if perr(msg) != TS.ok { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        try must(tt_message_arg_add(msg, TMode.out, Tttk_string, nil))
        if send != 0 { try must(tt_message_send(msg)) }
        armed = false
        return msg
    }
}

// MARK: - POSIX requests (`_ttdt_posix_cb`)

private func done(_ msg: CHandle?) -> CHandle? {
    _ = tt_message_reply(msg)
    _ = tttk_message_destroy(msg)
    return nil
}

private func failed(_ msg: CHandle?, _ status: Int32) -> CHandle? {
    _ = tttk_message_fail(msg, status, nil, 1)
    return nil
}

/// A fixed C character array of `utsname` as text.
private func field<T>(_ value: inout T) -> String {
    withUnsafeBytes(of: &value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

let posixCallback: InternalCB = { msg, pat, _, _ in
    let op = messageOp(msg)
    let count = tt_message_args_count(msg)
    let status = tt_int_error(count)
    if status != TS.ok { return errp(status) }
    switch op {
    case Op.setLocale:
        return getLocaleCallback(msg, pat, raw(applyLocale), nil)
    case Op.getLocale:
        for i in 0..<(count / 2) {
            guard let name = argText(msg, 2 * i) else { continue }
            let number = category(UnsafePointer(name))
            if number > 0 { _ = tt_message_arg_val_set(msg, 2 * i + 1, setlocale(number, nil)) }
            tt_free(name)
        }
        return done(msg)
    case Op.setEnvironment, Op.getEnvironment:
        for i in 0..<(count / 2) {
            guard let variable = argText(msg, 2 * i) else { continue }
            let name = String(cString: variable)
            if op == Op.getEnvironment {
                _ = tt_message_arg_val_set(msg, 2 * i + 1, getenv(name))
            } else if argIsSet(msg, 2 * i + 1) {
                let value = argText(msg, 2 * i + 1)
                putEnvironment(name, UnsafePointer(value))
                tt_free(value)
            } else {
                putEnvironment(name, nil)
            }
            tt_free(variable)
        }
        return done(msg)
    case Op.setSituation:
        var value = argText(msg, 0)
        if value == nil {
            value = tt_message_file(msg)
            if perr(value) != TS.ok { value = nil }
        }
        guard let directory = value else { return failed(msg, TS.eproto) }
        defer { tt_free(directory) }
        if chdir(directory) != 0 { return failed(msg, _tt_errno_status(errno)) }
        return done(msg)
    case Op.getSituation:
        guard let cwd = getcwd(nil, 0) else { return failed(msg, _tt_errno_status(errno)) }
        let set = tt_message_arg_val_set(msg, 0, cwd)
        free(cwd)
        if set != TS.ok { return failed(msg, set) }
        return done(msg)
    case Op.signal:
        let number = argInt(msg, 0, 0)
        if number <= 0 { return failed(msg, TS.einval) }
        _ = done(msg)
        kill(getpid(), number)
        return nil
    case Op.getSysinfo:
        var names = utsname()
        if uname(&names) < 0 { return failed(msg, _tt_errno_status(errno)) }
        let values = [field(&names.sysname), field(&names.nodename), field(&names.release), field(&names.version),
                      field(&names.machine)]
        for (i, value) in values.enumerated() { _ = tt_message_arg_val_set(msg, Int32(i), value) }
        return done(msg)
    default:
        return msg
    }
}
