// The ToolTalk toolkit of <Tt/tttk.h> (lib/tttk: tttk.C, tttkmessage.C,
// tttkpattern.C, tttkutils.C, ttdtprocid.C, ttdtfile.C, ttmedia.C). It is
// built on the tt_* functions of this library, called directly, and keeps
// the original's behaviour; the desktop messages are in TttkDesktop.swift.
// Xt and Xlib are looked up at run time in the calling program, so the
// library does not depend on them.

import Foundation
import ToolTalkCore
import TttkConstants

// MARK: - values of <Tt/tt_c.h> and <Tt/tttk.h>

enum TS {
    static let ok: Int32 = 0, wrnStopped: Int32 = 3, wrnStartMessage: Int32 = 5
    static let errAccess: Int32 = 1032, errNoMP: Int32 = 1033, errNum: Int32 = 1035
    static let errPointer: Int32 = 1041, errInternal: Int32 = 1051, errNoMem: Int32 = 1062
    static let eperm: Int32 = 1101, enoent: Int32 = 1102, eintr: Int32 = 1104, eio: Int32 = 1105
    static let eagain: Int32 = 1111, enomem: Int32 = 1112, eacces: Int32 = 1113, efault: Int32 = 1114
    static let eexist: Int32 = 1117, enodev: Int32 = 1119, enotdir: Int32 = 1120, eisdir: Int32 = 1121
    static let einval: Int32 = 1122, enfile: Int32 = 1123, emfile: Int32 = 1124, etxtbsy: Int32 = 1126
    static let efbig: Int32 = 1127, enospc: Int32 = 1128, erofs: Int32 = 1130, emlink: Int32 = 1131
    static let epipe: Int32 = 1132, enomsg: Int32 = 1135, edeadlk: Int32 = 1145, ecanceled: Int32 = 1147
    static let enotsup: Int32 = 1148, enodata: Int32 = 1161, eproto: Int32 = 1171, enotempty: Int32 = 1193
    static let etimedout: Int32 = 1245, ealready: Int32 = 1249
}

enum TC { static let notice: Int32 = 1, request: Int32 = 2, offer: Int32 = 3 }
enum TScope { static let none: Int32 = 0, session: Int32 = 1, file: Int32 = 2, both: Int32 = 3, fileInSession: Int32 = 4 }
enum TCat { static let observe: Int32 = 1, handle: Int32 = 2 }
enum TMode { static let `in`: Int32 = 1, out: Int32 = 2, `inout`: Int32 = 3 }
enum TState { static let sent: Int32 = 1, handled: Int32 = 2, failed: Int32 = 3, queued: Int32 = 4, started: Int32 = 5, returned: Int32 = 7 }
enum TAddr { static let procedure: Int32 = 0, handler: Int32 = 2 }
let callbackContinue: Int32 = 0, callbackProcessed: Int32 = 1

/// `Tttk_op`.
enum Op {
    static let none: Int32 = 0, created: Int32 = 1, deleted: Int32 = 2, doCommand: Int32 = 3
    static let setEnvironment: Int32 = 4, getEnvironment: Int32 = 5, setGeometry: Int32 = 6, getGeometry: Int32 = 7
    static let setIconified: Int32 = 8, getIconified: Int32 = 9, setLocale: Int32 = 10, getLocale: Int32 = 11
    static let setMapped: Int32 = 12, getMapped: Int32 = 13, modified: Int32 = 14, reverted: Int32 = 15
    static let getModified: Int32 = 16, moved: Int32 = 17, pause: Int32 = 18, resume: Int32 = 19, quit: Int32 = 20
    static let raise: Int32 = 21, lower: Int32 = 22, save: Int32 = 23, revert: Int32 = 24, saved: Int32 = 25
    static let setSituation: Int32 = 26, getSituation: Int32 = 27, signal: Int32 = 28, started: Int32 = 29
    static let stopped: Int32 = 30, status: Int32 = 31, getStatus: Int32 = 32, getSysinfo: Int32 = 33
    static let setXInfo: Int32 = 34, getXInfo: Int32 = 35, abstract: Int32 = 36, deposit: Int32 = 37
    static let display: Int32 = 38, edit: Int32 = 39, compose: Int32 = 40, interpret: Int32 = 41, print: Int32 = 42
    static let translate: Int32 = 43, mail: Int32 = 44, mailCompose: Int32 = 45, mailEdit: Int32 = 46
    static let instantiate: Int32 = 47, last: Int32 = 48

    static let names = ["TtDtOpNone", "Created", "Deleted", "Do_Command", "Set_Environment", "Get_Environment",
                        "Set_Geometry", "Get_Geometry", "Set_Iconified", "Get_Iconified", "Set_Locale", "Get_Locale",
                        "Set_Mapped", "Get_Mapped", "Modified", "Reverted", "Get_Modified", "Moved", "Pause", "Resume",
                        "Quit", "Raise", "Lower", "Save", "Revert", "Saved", "Set_Situation", "Get_Situation", "Signal",
                        "Started", "Stopped", "Status", "Get_Status", "Get_Sysinfo", "Set_XInfo", "Get_XInfo",
                        "Abstract", "Deposit", "Display", "Edit", "Edit", "Interpret", "Print", "Translate", "Mail",
                        "Mail", "Mail", "Instantiate"]
    /// Lasting C strings, as the original's static table.
    static let strings: [UnsafeMutablePointer<CChar>] = names.map { strdup($0)! }
}

/// `_ttDtOp`.
func opString(_ op: Int32) -> CText? {
    op > Op.none && op < Op.last ? UnsafePointer(Op.strings[Int(op)]) : nil
}

// MARK: - helpers

/// `_TttkKeys`: user data keys that are addresses, so no application key clashes.
private let keyStorage = UnsafeMutablePointer<CChar>.allocate(capacity: 7)
enum TKey {
    static func at(_ i: Int) -> Int32 { Int32(truncatingIfNeeded: Int(bitPattern: keyStorage + i)) }
    static var cb: Int32 { at(0) }
    static var clientCB: Int32 { at(1) }
    static var clientData: Int32 { at(2) }
    static var depositPat: Int32 { at(3) }
    static var joinInfo: Int32 { at(4) }
    static var contract: Int32 { at(5) }
    static var subContract: Int32 { at(6) }
}

func perr(_ p: UnsafeRawPointer?) -> Int32 { tt_pointer_error(UnsafeMutableRawPointer(mutating: p)) }
func errp(_ status: Int32) -> CHandle? { tt_error_pointer(status) }

struct TttkFailure: Error { let status: Int32 }
func must(_ status: Int32) throws { if status != TS.ok { throw TttkFailure(status: status) } }

/// Runs `body`; a failed step answers its status as an error pointer.
func guarded(_ body: () throws -> CHandle?) -> CHandle? {
    do { return try body() } catch let failure as TttkFailure { return errp(failure.status) } catch { return errp(TS.errInternal) }
}

func raw<T>(_ function: T?) -> CHandle? { function.map { unsafeBitCast($0, to: CHandle.self) } }
func function<T>(_ pointer: CHandle?, _ type: T.Type) -> T? { pointer.map { unsafeBitCast($0, to: T.self) } }

func withCString<R>(_ text: String?, _ body: (CText?) -> R) -> R {
    guard let text else { return body(nil) }
    return text.withCString { body($0) }
}

func syslogLine(_ text: String) { withVaList([text]) { vsyslog(LOG_ERR, "%s", $0) } }
func printStatus(_ whence: String, _ expr: String, _ status: Int32) {
    let message = tt_status_message(status).map { String(cString: $0) } ?? "\(status)"
    syslogLine("\(whence): \(expr): \(message)")
}

/// `_tt_putenv`: nil removes the variable.
func putEnvironment(_ name: String, _ value: CText?) {
    if let value { setenv(name, value, 1) } else { unsetenv(name) }
}

/// `_ttDtCallbackAction`.
func callbackAction(_ msg: CHandle?) -> Int32 {
    perr(msg) != TS.ok || msg == nil ? callbackProcessed : callbackContinue
}

/// `_tt_errno_status`.
@_cdecl("_tt_errno_status")
public func _tt_errno_status(_ err: Int32) -> Int32 {
    switch err {
    case EPERM: return TS.eperm
    case ENOENT: return TS.enoent
    case EINTR: return TS.eintr
    case EIO: return TS.eio
    case EAGAIN: return TS.eagain
    case ENOMEM: return TS.enomem
    case EACCES: return TS.eacces
    case EFAULT: return TS.efault
    case EEXIST: return TS.eexist
    case ENODEV: return TS.enodev
    case ENOTDIR: return TS.enotdir
    case EISDIR: return TS.eisdir
    case EINVAL: return TS.einval
    case ENFILE: return TS.enfile
    case EMFILE: return TS.emfile
    case ETXTBSY: return TS.etxtbsy
    case EFBIG: return TS.efbig
    case ENOSPC: return TS.enospc
    case EROFS: return TS.erofs
    case EMLINK: return TS.emlink
    case EPIPE: return TS.epipe
    case ENOMSG: return TS.enomsg
    case EDEADLK: return TS.edeadlk
    case ENODATA: return TS.enodata
    case EPROTO: return TS.eproto
    case ENOTEMPTY: return TS.enotempty
    case ETIMEDOUT: return TS.etimedout
    case EALREADY: return TS.ealready
    case ECANCELED: return TS.ecanceled
    case ENOTSUP: return TS.enotsup
    default: return TS.errInternal
    }
}

// MARK: - operations by name

@_cdecl("tttk_string_op")
public func tttk_string_op(_ s: CText?) -> Int32 {
    guard let s else { return Op.none }
    let name = String(cString: s)
    for op in (Op.none + 1)..<Op.last where Op.names[Int(op)] == name { return op }
    return Op.none
}

@_cdecl("tttk_op_string")
public func tttk_op_string(_ op: Int32) -> COwnedText? {
    guard let text = opString(op) else { return nil }
    return copy(String(cString: text))
}

// MARK: - messages (tttkmessage.C)

public typealias InternalCB = @convention(c) (CHandle?, CHandle?, CHandle?, CHandle?) -> CHandle?

@_cdecl("tttk_message_create")
public func tttk_message_create(_ context: CHandle?, _ theClass: Int32, _ scope: Int32, _ handler: CText?,
                                _ op: CText?, _ callback: CCallback?) -> CHandle? {
    let msg = tt_message_create()
    if perr(msg) != TS.ok { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        try must(tt_message_class_set(msg, theClass))
        try must(tt_message_scope_set(msg, scope))
        var address = TAddr.procedure
        if let handler {
            try must(tt_message_handler_set(msg, handler))
            address = TAddr.handler
        }
        try must(tt_message_address_set(msg, address))
        if let op { try must(tt_message_op_set(msg, op)) }
        if let callback { try must(tt_message_callback_add(msg, callback)) }
        armed = false
        return msg
    }
}

@_cdecl("tttk_message_destroy")
public func tttk_message_destroy(_ msg: CHandle?) -> Int32 {
    let pats1 = tt_message_user(msg, TKey.contract)
    let pats2 = tt_message_user(msg, TKey.subContract)
    let status = tt_message_destroy(msg)
    if status != TS.wrnStopped {
        _ = patternsDestroy(pats1)
        _ = patternsDestroy(pats2)
    }
    return status
}

/// `_ttDtMessageCB`: the toolkit callback a message carries in its user data.
private let messageCallback: CCallback = { msg, pat in
    let cb = tt_message_user(msg, TKey.cb)
    if perr(cb) != TS.ok { return callbackProcessed }
    guard let toolkit = function(cb, InternalCB.self) else { return callbackContinue }
    let clientCB = tt_message_user(msg, TKey.clientCB)
    if perr(clientCB) != TS.ok { return callbackProcessed }
    let clientData = tt_message_user(msg, TKey.clientData)
    if perr(clientData) != TS.ok { return callbackProcessed }
    return callbackAction(toolkit(msg, pat, clientCB, clientData))
}

/// `_ttDtPMessageCreate`.
func messageCreate(_ context: CHandle?, _ theClass: Int32, _ scope: Int32, _ handler: CText?, _ op: Int32,
                   _ cb: InternalCB?, _ clientCB: CHandle?, _ clientData: CHandle?) -> CHandle? {
    let msg = tttk_message_create(context, theClass, scope, handler, opString(op), messageCallback)
    if perr(msg) != TS.ok { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        try must(tt_message_user_set(msg, TKey.cb, raw(cb)))
        try must(tt_message_user_set(msg, TKey.clientCB, clientCB))
        try must(tt_message_user_set(msg, TKey.clientData, clientData))
        armed = false
        return msg
    }
}

private func gong(_ msg: CHandle?, _ status: Int32, _ text: CText?, reject: Bool, destroy: Bool) -> Int32 {
    _ = tt_message_status_set(msg, status)
    if let text { _ = tt_message_status_string_set(msg, text) }
    let result = reject ? tt_message_reject(msg) : tt_message_fail(msg)
    if destroy { _ = tttk_message_destroy(msg) }
    return result
}

@_cdecl("tttk_message_reject")
public func tttk_message_reject(_ msg: CHandle?, _ status: Int32, _ text: CText?, _ destroy: Int32) -> Int32 {
    gong(msg, status, text, reject: true, destroy: destroy != 0)
}

@_cdecl("tttk_message_fail")
public func tttk_message_fail(_ msg: CHandle?, _ status: Int32, _ text: CText?, _ destroy: Int32) -> Int32 {
    if tt_message_class(msg) == TC.request { return gong(msg, status, text, reject: false, destroy: destroy != 0) }
    if destroy != 0 { return tttk_message_destroy(msg) }
    return TS.ok
}

func messageReceive(_ procid: CText?) -> CHandle? {
    if let procid {
        let status = tt_default_procid_set(procid)
        if status != TS.ok { return errp(status) }
    }
    return tt_message_receive()
}

/// `_tttk_message_reply`: only requests get replies.
@discardableResult
func messageReply(_ msg: CHandle?) -> Int32 {
    tt_message_class(msg) == TC.request ? tt_message_reply(msg) : TS.ok
}

@_cdecl("tttk_message_abandon")
public func tttk_message_abandon(_ msg: CHandle?) -> Int32 {
    guard amHandling(msg) else { return tttk_message_destroy(msg) }
    let fail = tt_message_address(msg) == TAddr.handler || tt_message_status(msg) == TS.wrnStartMessage
    return fail ? tttk_message_fail(msg, TS.enotsup, nil, 1) : tttk_message_reject(msg, TS.enotsup, nil, 1)
}

/// `_tttk_message_id`: the commission's id, or the one it carries for its own commissioner.
func messageID(_ msg: CHandle?, from first: Int32 = 0) -> COwnedText? {
    let count = tt_message_args_count(msg)
    if tt_int_error(count) != TS.ok { return nil }
    var i = first
    while i < count {
        defer { i += 1 }
        let type = tt_message_arg_type(msg, i)
        if perr(type) != TS.ok { return nil }
        guard let type else { continue }
        let miss = strcmp(type, Tttk_message_id) != 0
        tt_free(type)
        if miss { continue }
        let id = tt_message_arg_val(msg, i)
        return perr(id) == TS.ok ? id : nil
    }
    return tt_message_id(msg)
}

func inFinalState(_ msg: CHandle?) -> Bool {
    let state = tt_message_state(msg)
    switch tt_message_class(msg) {
    case TC.notice: return state == TState.sent
    case TC.request: return state == TState.handled || state == TState.failed
    case TC.offer: return state == TState.returned
    default: return false
    }
}

func amHandling(_ msg: CHandle?) -> Bool {
    guard tt_message_class(msg) == TC.request, tt_message_state(msg) == TState.sent else { return false }
    let handler = tt_message_handler(msg)
    defer { tt_free(handler) }
    return perr(handler) == TS.ok && handler != nil
}

func argIsSet(_ msg: CHandle?, _ n: Int32) -> Bool {
    var value: Int32 = 0
    let status = tt_message_arg_ival(msg, n, &value)
    if status == TS.ok { return true }
    if status != TS.errNum { return false }
    var bytes: UnsafeMutablePointer<UInt8>?
    var length: Int32 = 0
    return tt_message_arg_bval(msg, n, &bytes, &length) == TS.ok && bytes != nil
}

func argInt(_ msg: CHandle?, _ n: Int32, _ fallback: Int32) -> Int32 {
    guard argIsSet(msg, n) else { return fallback }
    var value: Int32 = 0
    return tt_message_arg_ival(msg, n, &value) == TS.ok ? value : fallback
}

func argText(_ msg: CHandle?, _ n: Int32) -> COwnedText? {
    guard argIsSet(msg, n) else { return nil }
    let value = tt_message_arg_val(msg, n)
    return perr(value) == TS.ok ? value : nil
}

/// `_ttTkNoteReplyStatus`: stores minus the final status in `clientData`.
let noteReplyStatus: InternalCB = { msg, _, _, clientData in
    guard inFinalState(msg) else { return msg }
    let result = clientData!.assumingMemoryBound(to: Int32.self)
    result.pointee = -TS.etimedout
    switch tt_message_state(msg) {
    case TState.handled: result.pointee = -TS.ok
    case TState.failed:
        result.pointee = -tt_message_status(msg)
        if result.pointee == -TS.ok { result.pointee = -TS.eproto }
    default: break
    }
    _ = tttk_message_destroy(msg)
    if result.pointee > 0 { result.pointee = -result.pointee }
    return nil
}

// MARK: - patterns (tttkpattern.C)

/// `_tttk_patterns_destroy`: a null-terminated malloc'd array.
@discardableResult
func patternsDestroy(_ pats: CHandle?) -> Int32 {
    guard let pats else { return TS.ok }
    var worst = perr(pats)
    if worst != TS.ok { return worst }
    let list = pats.assumingMemoryBound(to: CHandle?.self)
    var i = 0
    while let pat = list[i] {
        if perr(pat) == TS.ok {
            let status = tt_pattern_destroy(pat)
            if status != TS.ok { worst = status }
        }
        i += 1
    }
    free(pats)
    return worst
}

private let patternCallback: CCallback = { msg, pat in
    let cb = tt_pattern_user(pat, TKey.cb)
    if perr(cb) != TS.ok { return callbackProcessed }
    guard let toolkit = function(cb, InternalCB.self) else { return callbackContinue }
    let clientCB = tt_pattern_user(pat, TKey.clientCB)
    if perr(clientCB) != TS.ok { return callbackProcessed }
    let clientData = tt_pattern_user(pat, TKey.clientData)
    if perr(clientData) != TS.ok { return callbackProcessed }
    return callbackAction(toolkit(msg, pat, clientCB, clientData))
}

/// `_ttDtPatternCreate`.
func patternCreate(_ category: Int32, _ scope: Int32, addDefaultSession: Bool, _ file: CText?, _ op: Int32,
                   _ cb: InternalCB?, _ clientCB: CHandle?, _ clientData: CHandle?, register: Bool) -> CHandle? {
    let pat = tt_pattern_create()
    if perr(pat) != TS.ok { return pat }
    var armed = true
    defer { if armed { _ = tt_pattern_destroy(pat) } }
    return guarded {
        try must(tt_pattern_category_set(pat, category))
        if category == TCat.handle { try must(tt_pattern_class_add(pat, TC.request)) }
        if category == TCat.observe { try must(tt_pattern_class_add(pat, TC.notice)) }
        try must(tt_pattern_scope_add(pat, scope))
        if addDefaultSession {
            let session = tt_default_session()
            let status = tt_pattern_session_add(pat, session)
            tt_free(session)
            try must(status)
        }
        if let file { try must(tt_pattern_file_add(pat, file)) }
        if op != Op.none { try must(tt_pattern_op_add(pat, opString(op))) }
        try must(tt_pattern_callback_add(pat, patternCallback))
        try must(tt_pattern_user_set(pat, TKey.cb, raw(cb)))
        try must(tt_pattern_user_set(pat, TKey.clientCB, clientCB))
        try must(tt_pattern_user_set(pat, TKey.clientData, clientData))
        if register { try must(tt_pattern_register(pat)) }
        armed = false
        return pat
    }
}

/// `_tttk_pattern_contract`.
func patternContract(_ pat: CHandle?) -> CHandle? {
    let contract = tt_pattern_user(pat, TKey.contract)
    return perr(contract) == TS.ok ? contract : nil
}

// MARK: - the process (tttk.C, ttdtprocid.C)

/// `_ttdtme`: who ttdt_open said we are.
nonisolated(unsafe) var toolName: UnsafeMutablePointer<CChar>?
nonisolated(unsafe) var toolVendor: UnsafeMutablePointer<CChar>?
nonisolated(unsafe) var toolVersion: UnsafeMutablePointer<CChar>?

@_cdecl("ttdt_open")
public func ttdt_open(_ fd: UnsafeMutablePointer<Int32>?, _ name: CText?, _ vendor: CText?, _ version: CText?,
                      _ sendStarted: Int32) -> COwnedText? {
    free(toolName); free(toolVendor); free(toolVersion)
    toolName = name.flatMap { strdup($0) }
    toolVendor = vendor.flatMap { strdup($0) }
    toolVersion = version.flatMap { strdup($0) }
    let procid = tt_open()
    let status = perr(procid)
    if status != TS.ok { return procid }
    let descriptor = tt_fd()
    fd?.pointee = descriptor
    let fdStatus = tt_int_error(descriptor)
    if fdStatus != TS.ok {
        tt_free(procid)
        _ = tt_close()
        return errp(fdStatus)?.assumingMemoryBound(to: CChar.self)
    }
    if sendStarted != 0 { _ = ttdt_Started(nil, name, vendor, version, 1) }
    return procid
}

@_cdecl("ttdt_close")
public func ttdt_close(_ procid: CText?, _ newProcid: CText?, _ sendStopped: Int32) -> Int32 {
    if let procid { let status = tt_default_procid_set(procid); if status != TS.ok { return status } }
    if sendStopped != 0 { _ = ttdt_Stopped(nil, toolName, toolVendor, toolVersion, 1) }
    let status = tt_close()
    if status != TS.ok { return status }
    if let newProcid { let status = tt_default_procid_set(newProcid); if status != TS.ok { return status } }
    return TS.ok
}

/// `_TtDtProcid::pats_create`: the patterns every desktop tool handles.
func procidPatterns(_ contract: CHandle?, _ cb: CHandle?, _ shell: CHandle?, _ clientData: CHandle?) -> CHandle? {
    let count = contract == nil ? 13 : 11
    guard let memory = malloc(count * MemoryLayout<CHandle?>.stride) else { return errp(TS.errNoMem) }
    let pats = memory.bindMemory(to: CHandle?.self, capacity: count)
    var i = -1
    let session = tt_default_session()
    func add(_ pat: CHandle?) { i += 1; pats[i] = pat }
    func also(_ op: Int32) { _ = tt_pattern_op_add(pats[i], opString(op)) }
    func finish() { _ = tt_pattern_session_add(pats[i], session); _ = tt_pattern_register(pats[i]) }
    if let shell {
        add(ttdt_Get_Geometry_pat(TCat.handle, contract, doGSetGeometry, shell, 1))
        add(ttdt_Set_Geometry_pat(TCat.handle, contract, doGSetGeometry, shell, 1))
        add(ttdt_Get_Iconified_pat(TCat.handle, contract, doWMState, shell, 0)); also(Op.getMapped); finish()
        add(ttdt_Set_Iconified_pat(TCat.handle, contract, doWMState, shell, 0)); also(Op.setMapped); finish()
        add(ttdt_Get_XInfo_pat(TCat.handle, contract, doGetXInfo, shell, 1))
        add(ttdt_Set_XInfo_pat(TCat.handle, contract, doSetXInfo, shell, 1))
        add(desktopPattern(Op.raise, contractCallback, TCat.handle, contract, raw(doRaiseLower), shell, register: false))
        also(Op.lower); finish()
    } else {
        add(ttdt_Get_Geometry_pat(TCat.handle, contract, function(cb, GeometryOutCB.self), clientData, 1))
        add(ttdt_Set_Geometry_pat(TCat.handle, contract, function(cb, GeometryOutCB.self), clientData, 1))
        add(ttdt_Get_Iconified_pat(TCat.handle, contract, function(cb, IconifiedOutCB.self), clientData, 0))
        also(Op.getMapped); finish()
        add(ttdt_Set_Iconified_pat(TCat.handle, contract, function(cb, IconifiedOutCB.self), clientData, 0))
        also(Op.setMapped); finish()
        add(ttdt_Get_XInfo_pat(TCat.handle, contract, function(cb, XInfoOutCB.self), clientData, 1))
        add(ttdt_Set_XInfo_pat(TCat.handle, contract, function(cb, XInfoInCB.self), clientData, 1))
        add(desktopPattern(Op.raise, contractCallback, TCat.handle, contract, cb, clientData, register: false))
        also(Op.lower); finish()
    }
    var quitData = clientData
    if cb == nil { quitData = contract == nil ? shell : nil }
    add(desktopPattern(Op.quit, contractCallback, TCat.handle, contract, cb, quitData, register: true))
    add(desktopPattern(Op.pause, contractCallback, TCat.handle, contract, cb, cb != nil ? clientData : shell, register: false))
    also(Op.resume); finish()
    add(desktopPattern(Op.getStatus, contractCallback, TCat.handle, contract, cb, clientData, register: true))
    if contract == nil {
        add(desktopPattern(Op.doCommand, contractCallback, TCat.handle, contract, cb, clientData, register: true))
        add(desktopPattern(Op.setLocale, posixCallback, TCat.handle, contract, nil, nil, register: false))
        for op in [Op.getLocale, Op.setEnvironment, Op.getEnvironment, Op.setSituation, Op.getSituation,
                   Op.signal, Op.getSysinfo] { also(op) }
        finish()
    }
    i += 1
    pats[i] = nil
    tt_free(session)
    var j = 0
    while let pat = pats[j] {
        let status = perr(pat)
        if status != TS.ok {
            patternsDestroy(memory)
            return errp(status)
        }
        j += 1
    }
    return memory
}

@_cdecl("ttdt_session_join")
public func ttdt_session_join(_ sessid: CText?, _ cb: CHandle?, _ shell: CHandle?, _ clientData: CHandle?,
                              _ join: Int32) -> CHandle? {
    var owned: COwnedText?
    defer { tt_free(owned) }
    var session = sessid
    if session == nil {
        owned = tt_default_session()
        let status = perr(owned)
        if status != TS.ok { return errp(status) }
        session = UnsafePointer(owned)
    }
    let pats = procidPatterns(nil, cb, shell, clientData)
    if join != 0 {
        let status = tt_session_join(session)
        if status != TS.ok {
            if perr(pats) == TS.ok { free(pats) }
            return errp(status)
        }
    }
    return pats
}

@_cdecl("ttdt_session_quit")
public func ttdt_session_quit(_ sessid: CText?, _ pats: CHandle?, _ quit: Int32) -> Int32 {
    var owned: COwnedText?
    defer { tt_free(owned) }
    var session = sessid
    if session == nil {
        owned = tt_default_session()
        let status = perr(owned)
        if status != TS.ok { return status }
        session = UnsafePointer(owned)
    }
    let status = patternsDestroy(pats)
    if status != TS.ok { return status }
    return quit != 0 ? tt_session_quit(session) : status
}

@_cdecl("ttdt_message_accept")
public func ttdt_message_accept(_ contract: CHandle?, _ cb: CHandle?, _ shell: CHandle?, _ clientData: CHandle?,
                                _ accept: Int32, _ sendStatus: Int32) -> CHandle? {
    if accept != 0 { _ = tt_message_accept(contract) }
    let pats = procidPatterns(contract, cb, shell, clientData)
    if perr(pats) == TS.ok { _ = tt_message_user_set(contract, TKey.contract, pats) }
    if sendStatus != 0 {
        _ = ttdt_Status(contract, contract, "Accepting request", toolName, toolVendor, toolVersion, 1)
    }
    return pats
}

@_cdecl("ttdt_subcontract_manage")
public func ttdt_subcontract_manage(_ subcontract: CHandle?, _ cb: CHandle?, _ shell: CHandle?,
                                    _ clientData: CHandle?) -> CHandle? {
    let count = 4
    guard let memory = malloc(count * MemoryLayout<CHandle?>.stride) else { return errp(TS.errNoMem) }
    let pats = memory.bindMemory(to: CHandle?.self, capacity: count)
    if let shell {
        pats[0] = ttdt_Get_Geometry_pat(TCat.handle, subcontract, doGSetGeometry, shell, 1)
        pats[1] = ttdt_Get_XInfo_pat(TCat.handle, subcontract, doGetXInfo, shell, 1)
    } else {
        pats[0] = ttdt_Get_Geometry_pat(TCat.handle, subcontract, function(cb, GeometryOutCB.self), clientData, 1)
        pats[1] = ttdt_Get_XInfo_pat(TCat.handle, subcontract, function(cb, XInfoOutCB.self), clientData, 1)
    }
    pats[2] = desktopPattern(Op.status, contractCallback, TCat.observe, subcontract, cb, clientData, register: true)
    pats[3] = nil
    for i in 0..<count {
        let status = perr(pats[i])
        if status != TS.ok {
            patternsDestroy(memory)
            return errp(status)
        }
    }
    _ = tt_message_user_set(subcontract, TKey.subContract, memory)
    return memory
}

// MARK: - waiting (tttk.C)

@_cdecl("tttk_Xt_input_handler")
public func tttk_Xt_input_handler(_ procid: CHandle?, _ source: UnsafeMutablePointer<Int32>?,
                                  _ id: UnsafeMutablePointer<UInt>?) {
    let here = "ttdt_Xt_input_handler()"
    let procidText = procid.map { UnsafePointer($0.assumingMemoryBound(to: CChar.self)) }
    let msg = messageReceive(procidText)
    let status = perr(msg)
    if status != TS.ok {
        printStatus(here, "tttk_message_receive()", status)
        if status == TS.errNoMP {
            _ = ttdt_close(procidText, nil, 0)
            if let id, let remove = Xt.removeInput { remove(id.pointee) }
        }
        return
    }
    guard let msg else { return }
    let abandoned = tttk_message_abandon(msg)
    if abandoned != TS.ok { printStatus(here, "tttk_message_abandon()", abandoned) }
}

private func blockProcidWhile(_ blocked: UnsafePointer<Int32>?, _ timeout: Int32) -> Int32 {
    let fd = tt_fd()
    let status = tt_int_error(fd)
    if status != TS.ok { return status }
    while blocked == nil || blocked!.pointee > 0 {
        var poller = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let active = poll(&poller, 1, timeout)
        if active == 0 { return TS.etimedout }
        if active < 0, let blocked, blocked.pointee != 0 {
            let err = errno
            syslogLine("_tttk_block_procid_while(): poll(): \(String(cString: strerror(err)))")
            return _tt_errno_status(err)
        }
        if poller.revents != 0 {
            var source = fd
            tttk_Xt_input_handler(nil, &source, nil)
        }
        if timeout == 0 { return TS.ok }
    }
    return TS.ok
}

private let timedOut: @convention(c) (CHandle?, UnsafeMutablePointer<UInt>?) -> Void = { flag, _ in
    flag?.assumingMemoryBound(to: Int32.self).pointee = 1
}

private func blockAppWhile(_ app: CHandle, _ blocked: UnsafePointer<Int32>?, _ timeout: Int32) -> Int32 {
    if let blocked, blocked.pointee <= 0 { return TS.ok }
    guard let pending = Xt.appPending, let addTimeOut = Xt.appAddTimeOut, let process = Xt.appProcessEvent,
          let removeTimeOut = Xt.removeTimeOut else { return TS.errAccess }
    let flag = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    defer { flag.deallocate() }
    flag.pointee = timeout == 0 ? 1 : 0
    if flag.pointee != 0 && pending(app) == 0 { return TS.etimedout }
    var alarm: UInt = 0
    if timeout > 0 { alarm = addTimeOut(app, UInt(timeout), timedOut, UnsafeMutableRawPointer(flag)) }
    repeat {
        process(app, Xt.imAll)
    } while flag.pointee == 0 && (blocked == nil || blocked!.pointee > 0)
    if alarm != 0 { removeTimeOut(alarm) }
    if flag.pointee != 0 && timeout > 0 { return TS.etimedout }
    return TS.ok
}

@_cdecl("tttk_block_while")
public func tttk_block_while(_ app: CHandle?, _ blocked: UnsafePointer<Int32>?, _ timeout: Int32) -> Int32 {
    guard let app else { return blockProcidWhile(blocked, timeout) }
    return blockAppWhile(app, blocked, timeout)
}

// MARK: - imprinting on the sender (tttk.C)

/// `DisplayInfo`: what the replies to ttdt_sender_imprint_on bring.
struct DisplayInfo {
    var outstanding: Int32 = 0
    var width: Int32 = -1, height: Int32 = -1
    var xOffset = Int32.max, yOffset = Int32.max
    var display: COwnedText?
}

private func displayInfo(_ data: CHandle?) -> UnsafeMutablePointer<DisplayInfo>? {
    data?.assumingMemoryBound(to: DisplayInfo.self)
}

private let applyGeometry: GeometryInCB = { msg, data, _, width, height, x, y in
    if let info = displayInfo(data) {
        info.pointee.outstanding -= 1
        info.pointee.width = width
        info.pointee.height = height
        info.pointee.xOffset = x
        info.pointee.yOffset = y
    }
    _ = tttk_message_destroy(msg)
    return nil
}

private let applyXInfo: XInfoInCB = { msg, data, _, display, _, _ in
    if let info = displayInfo(data) {
        info.pointee.outstanding -= 1
        info.pointee.display = display
    }
    _ = tttk_message_destroy(msg)
    return nil
}

@_cdecl("ttdt_sender_imprint_on")
public func ttdt_sender_imprint_on(_ handler: CText?, _ commission: CHandle?,
                                   _ display: UnsafeMutablePointer<COwnedText?>?,
                                   _ width: UnsafeMutablePointer<Int32>?, _ height: UnsafeMutablePointer<Int32>?,
                                   _ xOffset: UnsafeMutablePointer<Int32>?, _ yOffset: UnsafeMutablePointer<Int32>?,
                                   _ app: CHandle?, _ timeout: Int32) -> Int32 {
    let info = UnsafeMutablePointer<DisplayInfo>.allocate(capacity: 1)
    info.initialize(to: DisplayInfo())
    var lateReplies = false
    // Replies that come after a time-out still write here: keep it then.
    defer { if !lateReplies { info.deallocate() } }
    let data = UnsafeMutableRawPointer(info)
    var status = TS.ok
    if width != nil || height != nil || xOffset != nil || yOffset != nil {
        status = perr(ttdt_Get_Geometry(handler, commission, applyGeometry, data, 1))
        if status == TS.ok { info.pointee.outstanding += 1 }
    }
    status = perr(ttdt_Get_XInfo(handler, commission, applyXInfo, data, 1))
    if status == TS.ok { info.pointee.outstanding += 1 }
    status = perr(ttdt_Get_Locale(handler, commission, nil, data, nil, 1))
    if status == TS.ok { info.pointee.outstanding += 1 }
    status = perr(ttdt_Get_Situation(handler, commission, nil, data, 1))
    if status == TS.ok { info.pointee.outstanding += 1 }
    if info.pointee.outstanding == 0 { return status }
    let offset = MemoryLayout<DisplayInfo>.offset(of: \DisplayInfo.outstanding)!
    status = tttk_block_while(app, UnsafePointer((data + offset).assumingMemoryBound(to: Int32.self)), timeout)
    lateReplies = info.pointee.outstanding > 0
    if let display {
        display.pointee = info.pointee.display
    } else {
        if let text = info.pointee.display { setenv("DISPLAY", text, 1) }
        tt_free(info.pointee.display)
    }
    width?.pointee = info.pointee.width
    height?.pointee = info.pointee.height
    xOffset?.pointee = info.pointee.xOffset
    yOffset?.pointee = info.pointee.yOffset
    return status
}

// MARK: - files (ttdtfile.C)

public typealias FileCB = @convention(c) (CHandle?, Int32, COwnedText?, CHandle?, Int32, Int32) -> CHandle?

/// `TtDtFileJoinInfo`, kept with the join pattern.
final class FileJoinInfo {
    let scope: Int32
    let path: String
    let cb: CHandle?
    let clientData: CHandle?
    init(scope: Int32, path: String, cb: CHandle?, clientData: CHandle?) {
        self.scope = scope; self.path = path; self.cb = cb; self.clientData = clientData
    }
}

private let fileCallback: InternalCB = { msg, _, clientCB, clientData in
    guard let cb = function(clientCB, FileCB.self) else { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    let file = tt_message_file(msg)
    var status = perr(file)
    if status != TS.ok { return errp(status) }
    let opname = tt_message_op(msg)
    status = perr(opname)
    if status != TS.ok { return errp(status) }
    let op = tttk_string_op(opname)
    tt_free(opname)
    let trust: Int32 = geteuid() == tt_message_uid(msg) && getegid() == tt_message_gid(msg) ? 1 : 0
    var fromMe: Int32 = 0
    let sender = tt_message_sender(msg), me = tt_default_procid()
    if perr(sender) == TS.ok, perr(me) == TS.ok, let sender, let me { fromMe = strcmp(sender, me) == 0 ? 1 : 0 }
    tt_free(sender)
    tt_free(me)
    if op == Op.getModified && amHandling(msg) {
        _ = tt_message_arg_ival_set(msg, 1, 1)
        _ = tt_message_reply(msg)
        armed = false
        return nil
    }
    armed = false
    return cb(msg, op, file, clientData, trust, fromMe)
}

private func fileJoinPattern(_ path: CText?, _ scope: Int32, _ cb: FileCB?, _ data: CHandle?) -> CHandle? {
    let pat = patternCreate(TCat.observe, scope, addDefaultSession: scope != TScope.file, path, Op.deleted,
                            fileCallback, raw(cb), data, register: false)
    if perr(pat) != TS.ok { return pat }
    var armed = true
    defer { if armed { _ = tt_pattern_destroy(pat) } }
    return guarded {
        for op in [Op.modified, Op.reverted, Op.moved, Op.saved] { _ = tt_pattern_op_add(pat, opString(op)) }
        try must(tt_pattern_class_add(pat, TC.notice))
        try must(tt_pattern_arg_add(pat, TMode.in, Tttk_file, nil))
        try must(tt_pattern_register(pat))
        armed = false
        return pat
    }
}

@_cdecl("ttdt_file_join")
public func ttdt_file_join(_ path: CText?, _ scope: Int32, _ join: Int32, _ cb: FileCB?, _ data: CHandle?) -> CHandle? {
    guard let memory = malloc(3 * MemoryLayout<CHandle?>.stride) else { return errp(TS.errNoMem) }
    let pats = memory.bindMemory(to: CHandle?.self, capacity: 3)
    pats[1] = nil
    pats[2] = nil
    var toTry = scope == TScope.none ? TScope.both : scope
    pats[0] = fileJoinPattern(path, toTry, cb, data)
    var status = perr(pats[0])
    if status != TS.ok && scope == TScope.none {
        toTry = TScope.fileInSession
        pats[0] = fileJoinPattern(path, toTry, cb, data)
        status = perr(pats[0])
    }
    if status != TS.ok { free(memory); return errp(status) }
    let info = FileJoinInfo(scope: toTry, path: path.map { String(cString: $0) } ?? "", cb: raw(cb), clientData: data)
    let infoPointer = Unmanaged.passRetained(info).toOpaque()
    status = tt_pattern_user_set(pats[0], TKey.joinInfo, infoPointer)
    if status == TS.ok, join != 0 { status = tt_file_join(path) }
    if status != TS.ok {
        Unmanaged<FileJoinInfo>.fromOpaque(infoPointer).release()
        _ = tt_pattern_destroy(pats[0])
        free(memory)
        return errp(status)
    }
    return memory
}

@_cdecl("ttdt_file_notice")
public func ttdt_file_notice(_ context: CHandle?, _ op: Int32, _ scope: Int32, _ file: CText?,
                             _ sendAndDestroy: Int32) -> CHandle? {
    if op == Op.moved && sendAndDestroy != 0 { return errp(TS.einval) }
    let msg = tttk_message_create(context, TC.notice, scope, nil, opString(op), nil)
    if perr(msg) != TS.ok { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        try must(tt_message_file_set(msg, file))
        try must(tt_message_arg_add(msg, TMode.in, Tttk_file, nil))
        if sendAndDestroy != 0 {
            try must(tt_message_send(msg))
            return nil
        }
        armed = false
        return msg
    }
}

@_cdecl("ttdt_file_request")
public func ttdt_file_request(_ context: CHandle?, _ op: Int32, _ scope: Int32, _ file: CText?, _ cb: FileCB?,
                              _ data: CHandle?, _ send: Int32) -> CHandle? {
    let msg = messageCreate(context, TC.request, scope, nil, op, fileCallback, raw(cb), data)
    if perr(msg) != TS.ok { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        try must(tt_message_file_set(msg, file))
        try must(tt_message_arg_add(msg, TMode.in, Tttk_file, nil))
        if op == Op.getModified { try must(tt_message_arg_add(msg, TMode.out, Tttk_boolean, nil)) }
        if send != 0 { try must(tt_message_send(msg)) }
        armed = false
        return msg
    }
}

private func fileEventPattern(_ path: CText?, _ scope: Int32, _ cb: CHandle?, _ data: CHandle?) -> CHandle? {
    let pat = patternCreate(TCat.handle, scope, addDefaultSession: scope != TScope.file, path, Op.save,
                            fileCallback, cb, data, register: false)
    if perr(pat) != TS.ok { return pat }
    var armed = true
    defer { if armed { _ = tt_pattern_destroy(pat) } }
    return guarded {
        _ = tt_pattern_op_add(pat, opString(Op.getModified))
        _ = tt_pattern_op_add(pat, opString(Op.revert))
        try must(tt_pattern_class_add(pat, TC.request))
        try must(tt_pattern_arg_add(pat, TMode.in, Tttk_file, nil))
        try must(tt_pattern_register(pat))
        armed = false
        return pat
    }
}

private func joinInfo(_ pats: CHandle?) -> (FileJoinInfo?, Int32) {
    let list = pats!.assumingMemoryBound(to: CHandle?.self)
    let stored = tt_pattern_user(list[0], TKey.joinInfo)
    let status = perr(stored)
    guard status == TS.ok, let stored else { return (nil, status) }
    return (Unmanaged<FileJoinInfo>.fromOpaque(stored).takeUnretainedValue(), TS.ok)
}

@_cdecl("ttdt_file_event")
public func ttdt_file_event(_ context: CHandle?, _ event: Int32, _ pats: CHandle?, _ send: Int32) -> Int32 {
    guard pats != nil, perr(pats) == TS.ok else { return TS.errPointer }
    let (found, status) = joinInfo(pats)
    guard let info = found else { return status }
    let list = pats!.assumingMemoryBound(to: CHandle?.self)
    if event == Op.modified {
        list[1] = info.path.withCString { fileEventPattern($0, info.scope, info.cb, info.clientData) }
        let status = perr(list[1])
        if status != TS.ok { return status }
    }
    if send != 0 {
        let msg = info.path.withCString { ttdt_file_notice(context, event, info.scope, $0, 1) }
        let status = perr(msg)
        if status != TS.ok { return status }
    }
    if event == Op.saved || event == Op.reverted {
        let status = tt_pattern_unregister(list[1])
        if status != TS.ok { return status }
    }
    return TS.ok
}

@_cdecl("ttdt_file_quit")
public func ttdt_file_quit(_ pats: CHandle?, _ quit: Int32) -> Int32 {
    guard pats != nil, perr(pats) == TS.ok else { return TS.errPointer }
    let list = pats!.assumingMemoryBound(to: CHandle?.self)
    let stored = tt_pattern_user(list[0], TKey.joinInfo)
    let lookup = perr(stored)
    guard lookup == TS.ok, let stored else { return lookup }
    var status = patternsDestroy(pats)
    if quit != 0 {
        let info = Unmanaged<FileJoinInfo>.fromOpaque(stored)
        status = info.takeUnretainedValue().path.withCString { tt_file_quit($0) }
        info.release()
    }
    return status
}

private let getModifiedCallback: FileCB = { msg, _, path, data, _, _ in
    tt_free(path)
    guard inFinalState(msg) else { return msg }
    let waiting = data!.assumingMemoryBound(to: Int32.self)
    waiting.pointee = 0
    if tt_message_state(msg) == TState.handled {
        var modified: Int32 = 0
        if tt_message_arg_ival(msg, 1, &modified) == TS.ok, modified != 0 { waiting.pointee = -1 }
    }
    _ = tttk_message_destroy(msg)
    return nil
}

@_cdecl("ttdt_Get_Modified")
public func ttdt_Get_Modified(_ context: CHandle?, _ path: CText?, _ scope: Int32, _ app: CHandle?,
                              _ timeout: Int32) -> Int32 {
    let waiting = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    defer { waiting.deallocate() }
    waiting.pointee = 1
    let msg = ttdt_file_request(context, Op.getModified, scope, path, getModifiedCallback, UnsafeMutableRawPointer(waiting), 1)
    if perr(msg) != TS.ok { return 0 }
    if tttk_block_while(app, waiting, timeout) == TS.etimedout { _ = tttk_message_destroy(msg) }
    return waiting.pointee < 0 ? 1 : 0
}

private let fileRequestCallback: FileCB = { msg, _, path, data, _, _ in
    tt_free(path)
    return noteReplyStatus(msg, nil, nil, data)
}

private func fileRequest(_ op: Int32, _ context: CHandle?, _ path: CText?, _ scope: Int32, _ app: CHandle?,
                         _ timeout: Int32) -> Int32 {
    let result = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    result.pointee = 1
    let msg = ttdt_file_request(context, op, scope, path, fileRequestCallback, UnsafeMutableRawPointer(result), 1)
    let status = perr(msg)
    if status != TS.ok { result.deallocate(); return status }
    let waited = tttk_block_while(app, result, timeout)
    if waited == TS.etimedout {
        _ = tttk_message_destroy(msg)
        result.deallocate()
        return waited
    }
    defer { result.deallocate() }
    return -result.pointee
}

@_cdecl("ttdt_Save")
public func ttdt_Save(_ context: CHandle?, _ path: CText?, _ scope: Int32, _ app: CHandle?, _ timeout: Int32) -> Int32 {
    fileRequest(Op.save, context, path, scope, app, timeout)
}

@_cdecl("ttdt_Revert")
public func ttdt_Revert(_ context: CHandle?, _ path: CText?, _ scope: Int32, _ app: CHandle?, _ timeout: Int32) -> Int32 {
    fileRequest(Op.revert, context, path, scope, app, timeout)
}

// MARK: - media exchange (ttmedia.C)

public typealias LoadPatCB = @convention(c) (CHandle?, CHandle?, Int32, Int32, UnsafeMutablePointer<UInt8>?, Int32,
                                      COwnedText?, COwnedText?) -> CHandle?
public typealias LoadMsgCB = @convention(c) (CHandle?, CHandle?, Int32, UnsafeMutablePointer<UInt8>?, Int32, COwnedText?) -> CHandle?

final class MediaPtypeInfo {
    let load: LoadPatCB?
    let clientData: CHandle?
    init(load: LoadPatCB?, clientData: CHandle?) { self.load = load; self.clientData = clientData }
}

private func mediaLoadPattern(_ msg: CHandle?, _ callback: LoadPatCB?, _ data: CHandle?, _ op: Int32,
                              counterfoil counterfoilArg: Int32 = -1, docName docNameArg: Int32 = -1) -> CHandle? {
    let here = "ttMediaLoadPatCB()"
    guard let callback else { return msg }
    var contents: UnsafeMutablePointer<UInt8>?
    var length: Int32 = 0
    var file: COwnedText?
    var diagnosis = TS.ok
    var diagnosisText: String?
    var status = tt_message_arg_bval(msg, 0, &contents, &length)
    if status != TS.ok {
        diagnosis = status
        diagnosisText = "tt_message_arg_bval( msg, 0 )"
    } else if length == 0 {
        file = tt_message_file(msg)
        status = perr(file)
        if status != TS.ok {
            file = nil
            diagnosis = status
            diagnosisText = "tt_message_file()"
        } else if file == nil && tt_message_arg_mode(msg, 0) != TMode.out && op != Op.instantiate {
            diagnosis = TS.enodata
            diagnosisText = "empty document and no file"
        }
    }
    if counterfoilArg >= 0 {
        let counterfoil = tt_message_arg_val(msg, counterfoilArg)
        status = perr(counterfoil)
        if status != TS.ok {
            printStatus(here, "cannot get messageID; operation may not be cancel-able, because tt_message_arg_val()", status)
        }
    }
    var docName: COwnedText?
    if docNameArg > 0 {
        docName = tt_message_arg_val(msg, docNameArg)
        status = perr(docName)
        if status != TS.ok {
            printStatus(here, "cannot get title; document will be untitled because tt_message_arg_val()", status)
            docName = nil
        }
    }
    let answer = callback(msg, data, op, diagnosis, contents, length, file, docName)
    if perr(answer) == TS.ok, answer != nil, diagnosis != TS.ok {
        _ = withCString(diagnosisText) { tttk_message_fail(answer, diagnosis, $0, 1) }
        return errp(diagnosis)
    }
    return answer
}

/// `_ttMeOpnumCB`: the media requests by opnum offset.
private let mediaOpnumCallback: CCallback = { msg, pat in
    guard tt_message_state(msg) == TState.sent, tt_message_class(msg) == TC.request, amHandling(msg) else {
        return callbackContinue
    }
    let opnum = tt_message_opnum(msg)
    if tt_int_error(opnum) != TS.ok && opnum != -1 { return callbackProcessed }
    let base = opnum - opnum % 1000, offset = opnum - base
    let ptype = tt_message_handler_ptype(msg)
    let stored = _tt_ptype_opnum_user(UnsafePointer(ptype), base)
    tt_free(ptype)
    guard perr(stored) == TS.ok, let stored else { return callbackProcessed }
    let info = Unmanaged<MediaPtypeInfo>.fromOpaque(stored).takeUnretainedValue()
    let load = info.load, data = info.clientData
    let answer: CHandle?
    switch offset {
    case 1: answer = mediaLoadPattern(msg, load, data, Op.display)
    case 2: answer = mediaLoadPattern(msg, load, data, Op.display, counterfoil: 1)
    case 3: answer = mediaLoadPattern(msg, load, data, Op.display, docName: 1)
    case 4: answer = mediaLoadPattern(msg, load, data, Op.display, counterfoil: 1, docName: 2)
    case 101: answer = mediaLoadPattern(msg, load, data, Op.edit)
    case 102: answer = mediaLoadPattern(msg, load, data, Op.edit, counterfoil: 1)
    case 103: answer = mediaLoadPattern(msg, load, data, Op.edit, docName: 1)
    case 104: answer = mediaLoadPattern(msg, load, data, Op.edit, counterfoil: 1, docName: 2)
    case 201: answer = mediaLoadPattern(msg, load, data, Op.compose)
    case 202: answer = mediaLoadPattern(msg, load, data, Op.compose, counterfoil: 1)
    case 203: answer = mediaLoadPattern(msg, load, data, Op.compose, docName: 1)
    case 204: answer = mediaLoadPattern(msg, load, data, Op.compose, counterfoil: 1, docName: 2)
    case 301: answer = mediaLoadPattern(msg, load, data, Op.mail)
    case 311: answer = mediaLoadPattern(msg, load, data, Op.mailEdit)
    case 313: answer = mediaLoadPattern(msg, load, data, Op.mailEdit, docName: 1)
    case 321: answer = mediaLoadPattern(msg, load, data, Op.mailCompose)
    case 323: answer = mediaLoadPattern(msg, load, data, Op.mailCompose, docName: 1)
    case 401: answer = mediaLoadPattern(msg, load, data, Op.instantiate)
    default:
        syslogLine("_ttMeOpnumCB(): unknown opnum offset: \(offset)")
        return callbackContinue
    }
    return callbackAction(answer)
}

@_cdecl("ttmedia_ptype_declare")
public func ttmedia_ptype_declare(_ ptype: CText?, _ baseOpnum: Int32, _ load: LoadPatCB?, _ data: CHandle?,
                                  _ declare: Int32) -> Int32 {
    for i in stride(from: Int32(0), through: 200, by: 100) {
        for j in Int32(1)...4 {
            let status = tt_ptype_opnum_callback_add(ptype, i + j + baseOpnum, mediaOpnumCallback)
            if status != TS.ok { return status }
        }
    }
    // As the original: these opnums are not offset by the base.
    for opnum: Int32 in [301, 311, 313, 321, 323, 401] {
        let status = tt_ptype_opnum_callback_add(ptype, opnum, mediaOpnumCallback)
        if status != TS.ok { return status }
    }
    let info = Unmanaged.passRetained(MediaPtypeInfo(load: load, clientData: data)).toOpaque()
    var status = _tt_ptype_opnum_user_set(ptype, baseOpnum, info)
    if status != TS.ok { return status }
    if declare != 0 {
        status = tt_ptype_declare(ptype)
        if status != TS.ok { return status }
    }
    return TS.ok
}

private let mediaLoadMessageCallback: InternalCB = { msg, _, clientCB, data in
    let opname = tt_message_op(msg)
    let op = tttk_string_op(opname)
    tt_free(opname)
    let final = inFinalState(msg)
    switch tt_message_state(msg) {
    case TState.started, TState.queued: return nil
    case TState.sent: if op != Op.deposit { return msg }
    default: break
    }
    var depositPattern: CHandle?
    if final { depositPattern = tt_message_user(msg, TKey.depositPat) }
    var answer = msg
    if let cb = function(clientCB, LoadMsgCB.self) {
        var contents: UnsafeMutablePointer<UInt8>?
        var length: Int32 = 0
        let status = tt_message_arg_bval(msg, 0, &contents, &length)
        if status != TS.ok {
            _ = tttk_message_destroy(msg)
            return errp(status)
        }
        var file = tt_message_file(msg)
        if perr(file) != TS.ok { file = nil }
        answer = cb(msg, data, op, contents, length, file)
    }
    if final { _ = tt_pattern_destroy(depositPattern) }
    return answer
}

private func mediaDepositPattern(_ category: Int32, _ mediaType: CText?, _ commission: CHandle?, _ bufferID: CText?,
                                 _ cb: LoadMsgCB?, _ data: CHandle?, register: Bool) -> CHandle? {
    let pat = patternCreate(category, TScope.session, addDefaultSession: register, nil, Op.deposit,
                            mediaLoadMessageCallback, raw(cb), data, register: false)
    if perr(pat) != TS.ok { return pat }
    let built: CHandle? = guarded {
        var armed = true
        defer { if armed { _ = tt_pattern_destroy(pat) } }
        try must(tt_pattern_arg_add(pat, TMode.in, mediaType, nil))
        if let bufferID { try must(tt_pattern_arg_add(pat, TMode.in, "bufferID", bufferID)) }
        armed = false
        return pat
    }
    if perr(built) != TS.ok { return built }
    return desktopPatternFinish(pat, commission, register: register)
}

@_cdecl("ttmedia_load")
public func ttmedia_load(_ context: CHandle?, _ cb: LoadMsgCB?, _ data: CHandle?, _ op: Int32, _ mediaType: CText?,
                         _ contents: CBytes?, _ length: Int32, _ file: CText?, _ docName: CText?,
                         _ send: Int32) -> CHandle? {
    let msg = messageCreate(context, TC.request, TScope.session, nil, op, mediaLoadMessageCallback, raw(cb), data)
    if perr(msg) != TS.ok { return msg }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    return guarded {
        let mode: Int32
        switch op {
        case Op.display, Op.mail, Op.instantiate: mode = TMode.in
        case Op.compose, Op.mailCompose: mode = TMode.out
        default: mode = TMode.inout
        }
        try must(tt_message_barg_add(msg, mode, mediaType, contents, length))
        if let file { try must(tt_message_file_set(msg, file)) }
        if let docName { try must(tt_message_arg_add(msg, TMode.in, Tttk_title, docName)) }
        let pat = mediaDepositPattern(TCat.handle, mediaType, msg, nil, cb, data, register: true)
        if perr(pat) == TS.ok { _ = tt_message_user_set(msg, TKey.depositPat, pat) }
        if send != 0 { try must(tt_message_send(msg)) }
        armed = false
        return msg
    }
}

@_cdecl("ttmedia_load_reply")
public func ttmedia_load_reply(_ contract: CHandle?, _ contents: CBytes?, _ length: Int32, _ replyAndDestroy: Int32) -> Int32 {
    var status = tt_message_arg_bval_set(contract, 0, contents, length)
    if status != TS.ok { return status }
    if replyAndDestroy != 0 {
        status = tt_message_reply(contract)
        if status != TS.ok { return status }
        _ = tttk_message_destroy(contract)
    }
    return status
}

@_cdecl("ttmedia_Deposit")
public func ttmedia_Deposit(_ contract: CHandle?, _ bufferID: CText?, _ mediaType: CText?, _ contents: CBytes?,
                            _ length: Int32, _ file: CText?, _ app: CHandle?, _ timeout: Int32) -> Int32 {
    var handler: COwnedText?
    if bufferID == nil {
        handler = tt_message_sender(contract)
        let status = perr(handler)
        if status != TS.ok { return status }
    }
    let replyStatus = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    replyStatus.pointee = 1
    let msg = messageCreate(contract, TC.request, TScope.session, UnsafePointer(handler), Op.deposit,
                            noteReplyStatus, nil, UnsafeMutableRawPointer(replyStatus))
    tt_free(handler)
    var status = perr(msg)
    if status != TS.ok { replyStatus.deallocate(); return status }
    var armed = true
    defer { if armed { _ = tttk_message_destroy(msg) } }
    var ownType: COwnedText?
    var type = mediaType
    if mediaType == nil {
        ownType = tt_message_arg_type(contract, 0)
        type = UnsafePointer(ownType)
    }
    status = tt_message_barg_add(msg, TMode.in, type, contents, length)
    tt_free(ownType)
    if status != TS.ok { replyStatus.deallocate(); return status }
    if let file {
        status = tt_message_file_set(msg, file)
        if status != TS.ok { replyStatus.deallocate(); return status }
    }
    armed = false
    let sent = desktopMessageFinish(msg, contract, send: true)
    status = perr(sent)
    if status != TS.ok { replyStatus.deallocate(); return status }
    status = tttk_block_while(app, replyStatus, timeout)
    if status == TS.etimedout {
        _ = tttk_message_destroy(sent)
        return status // the callback may still write: the cell stays
    }
    defer { replyStatus.deallocate() }
    return -replyStatus.pointee
}
