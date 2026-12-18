// The old ToolTalk drag and drop transfer (lib/api/dnd/ttdnd.c): the
// source answers "oldd_get_contents" requests chunk by chunk.

import Foundation

public typealias DndSendCB = @convention(c) (Int32, Int32, CText?, CHandle?, UnsafeMutablePointer<Int32>?,
                                             UnsafeMutablePointer<Int32>?) -> Int32
public typealias DndReceiveCB = @convention(c) (Int32, CText?, CHandle?, Int32, Int32) -> Int32
public typealias DndInputCB = @convention(c) () -> Void

private let dndUserKey: Int32 = 1
private let dndMaxChunk: Int32 = 32768
private let dndOp = "oldd_get_contents"

private let dndGetContents: CCallback = { m, p in
    let mark = tt_mark()
    defer { tt_release(mark) }
    let type = tt_message_arg_type(m, 1)
    var chunk: Int32 = 0, maximum: Int32 = 0
    _ = tt_message_arg_ival(m, 2, &chunk)
    _ = tt_message_arg_ival(m, 3, &maximum)
    guard let send = function(tt_pattern_user(p, dndUserKey), DndSendCB.self), maximum > 0,
          let buffer = malloc(Int(maximum)) else {
        _ = tt_message_fail(m)
        return callbackProcessed
    }
    defer { free(buffer) }
    var size: Int32 = 0, last: Int32 = 0
    if send(chunk, maximum, UnsafePointer(type), buffer, &size, &last) != 0 {
        _ = tt_message_fail(m)
    } else {
        _ = tt_message_arg_bval_set(m, 1, UnsafePointer(buffer.assumingMemoryBound(to: UInt8.self)), size)
        _ = tt_message_arg_ival_set(m, 4, last)
        _ = tt_message_reply(m)
    }
    return callbackProcessed
}

private let dndReceive: DndInputCB = {
    if let m = tt_message_receive(), perr(m) == TS.ok { _ = tt_message_destroy(m) }
}

@_cdecl("_ttdnd_receive")
public func _ttdnd_receive() { dndReceive() }

@_cdecl("ttdnd_init")
public func ttdnd_init(_ xid: Int32, _ validTypes: UnsafePointer<CText?>?, _ send: DndSendCB?,
                       _ input: UnsafeMutablePointer<DndInputCB?>?, _ fd: UnsafeMutablePointer<Int32>?) -> Int32 {
    let mark = tt_mark()
    defer { tt_release(mark) }
    if perr(tt_open()) > 1023 { return 0 }
    input?.pointee = dndReceive
    fd?.pointee = tt_fd()
    guard let validTypes else { return 1 }
    var i = 0
    while let type = validTypes[i] {
        let p = tt_pattern_create()
        _ = tt_pattern_category_set(p, TCat.handle)
        _ = tt_pattern_scope_add(p, TScope.session)
        _ = tt_pattern_op_add(p, dndOp)
        _ = tt_pattern_state_add(p, TState.sent)
        _ = tt_pattern_iarg_add(p, TMode.in, "int", xid)
        _ = tt_pattern_arg_add(p, TMode.out, type, nil)
        _ = tt_pattern_callback_add(p, dndGetContents)
        _ = tt_pattern_user_set(p, dndUserKey, raw(send))
        _ = tt_pattern_register(p)
        i += 1
    }
    return 1
}

@_cdecl("ttdnd_negotiate_types")
public func ttdnd_negotiate_types(_ sourceTypes: UnsafePointer<CText?>?,
                                  _ targetTypes: UnsafePointer<CText?>?) -> UnsafeMutablePointer<CChar>? {
    guard let targetTypes else { return nil }
    var t = 0
    while let target = targetTypes[t] {
        var s = 0
        while let source = sourceTypes?[s] {
            if strcmp(source, target) == 0 { return UnsafeMutablePointer(mutating: target) }
            s += 1
        }
        t += 1
    }
    return targetTypes[0].map { UnsafeMutablePointer(mutating: $0) }
}

private func dndRequest(_ xid: Int32, _ type: CText?, _ receive: DndReceiveCB?, _ chunk: Int32) {
    let m = tt_message_create()
    _ = tt_message_address_set(m, TAddr.procedure)
    _ = tt_message_class_set(m, TC.request)
    _ = tt_message_scope_set(m, TScope.session)
    _ = tt_message_op_set(m, dndOp)
    _ = tt_message_iarg_add(m, TMode.in, "int", xid)
    _ = tt_message_arg_add(m, TMode.out, type, nil)
    _ = tt_message_iarg_add(m, TMode.in, "int", chunk)
    _ = tt_message_iarg_add(m, TMode.in, "int", dndMaxChunk)
    _ = tt_message_arg_add(m, TMode.out, "int", nil)
    _ = tt_message_user_set(m, dndUserKey, raw(receive))
    _ = tt_message_callback_add(m, dndContinue)
    _ = tt_message_send(m)
}

private let dndContinue: CCallback = { m, _ in
    let mark = tt_mark()
    defer { tt_release(mark) }
    let receive = function(tt_message_user(m, dndUserKey), DndReceiveCB.self)
    let type = tt_message_arg_type(m, 1)
    switch tt_message_state(m) {
    case TState.handled:
        var xid: Int32 = 0, chunk: Int32 = 0, size: Int32 = 0, last: Int32 = 0
        var data: UnsafeMutablePointer<UInt8>?
        _ = tt_message_arg_ival(m, 0, &xid)
        _ = tt_message_arg_bval(m, 1, &data, &size)
        _ = tt_message_arg_ival(m, 2, &chunk)
        _ = tt_message_arg_ival(m, 4, &last)
        let quits = receive?(chunk, UnsafePointer(type), UnsafeMutableRawPointer(data), size, last) ?? 1
        if quits == 0 && last == 0 { dndRequest(xid, UnsafePointer(type), receive, chunk + 1) }
    case TState.failed:
        _ = receive?(-1, UnsafePointer(type), nil, 0, 1)
    case 6: // TT_REJECTED
        _ = receive?(-1, UnsafePointer(type), nil, 0, 1)
        return callbackContinue
    case TState.sent:
        return callbackContinue
    default:
        break
    }
    return callbackProcessed
}

@_cdecl("ttdnd_start_transfer")
public func ttdnd_start_transfer(_ xid: Int32, _ type: CText?, _ receive: DndReceiveCB?) {
    dndRequest(xid, type, receive, 0)
}
