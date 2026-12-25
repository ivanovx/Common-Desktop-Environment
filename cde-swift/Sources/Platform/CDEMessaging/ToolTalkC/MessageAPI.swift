// tt_message_* of <Tt/tt_c.h> (lib/api/c/api_message.C).

import Foundation
import ToolTalkCore
import ToolTalkSwift

// MARK: - life

@_cdecl("tt_message_create") public func tt_message_create() -> CHandle? {
    pointer { handle(try client.createMessage()) }
}
@_cdecl("tt_message_create_super") public func tt_message_create_super(_ m: CHandle?) -> CHandle? {
    pointer { handle(try client.createSuper(of: message(m))) }
}
@_cdecl("tt_pnotice_create") public func tt_pnotice_create(_ scope: Int32, _ op: CText?) -> CHandle? {
    pointer { handle(try client.createMessage(.notice, scope: TtScope(rawValue: scope), op: string(op))) }
}
@_cdecl("tt_prequest_create") public func tt_prequest_create(_ scope: Int32, _ op: CText?) -> CHandle? {
    pointer { handle(try client.createMessage(.request, scope: TtScope(rawValue: scope), op: string(op))) }
}
@_cdecl("tt_onotice_create") public func tt_onotice_create(_ objid: CText?, _ op: CText?) -> CHandle? {
    pointer { handle(try client.createMessage(.notice, object: string(objid), op: string(op))) }
}
@_cdecl("tt_orequest_create") public func tt_orequest_create(_ objid: CText?, _ op: CText?) -> CHandle? {
    pointer { handle(try client.createMessage(.request, object: string(objid), op: string(op))) }
}
@_cdecl("tt_message_destroy") public func tt_message_destroy(_ m: CHandle?) -> Int32 {
    warn {
        let status = try message(m).destroy()
        if status == .ok { Handles.shared.remove(m) }
        return status
    }
}
@_cdecl("tt_message_print") public func tt_message_print(_ m: CHandle?) -> COwnedText? { text { try message(m).printed } }

// MARK: - protocol

@_cdecl("tt_message_send") public func tt_message_send(_ m: CHandle?) -> Int32 { warn { try message(m).send() } }
@_cdecl("tt_message_send_on_exit") public func tt_message_send_on_exit(_ m: CHandle?) -> Int32 {
    warn { try message(m).sendOnExit() }
}
@_cdecl("tt_message_receive") public func tt_message_receive() -> CHandle? { pointer { handle(try client.receive()) } }
@_cdecl("tt_message_reply") public func tt_message_reply(_ m: CHandle?) -> Int32 { warn { try message(m).reply() } }
@_cdecl("tt_message_reject") public func tt_message_reject(_ m: CHandle?) -> Int32 { warn { try message(m).reject() } }
@_cdecl("tt_message_fail") public func tt_message_fail(_ m: CHandle?) -> Int32 { warn { try message(m).fail() } }
@_cdecl("tt_message_accept") public func tt_message_accept(_ m: CHandle?) -> Int32 { warn { try message(m).accept() } }

@_cdecl("tt_message_pattern") public func tt_message_pattern(_ m: CHandle?) -> CHandle? {
    pointer { handle(try message(m).pattern) }
}
@_cdecl("tt_message_callback_add") public func tt_message_callback_add(_ m: CHandle?, _ f: CCallback?) -> Int32 {
    run { try message(m).addCallback(callback(f)) }
}
@_cdecl("tt_message_user") public func tt_message_user(_ m: CHandle?, _ key: Int32) -> CHandle? {
    pointer { userPointer(try message(m).userData(key)) }
}
@_cdecl("tt_message_user_set") public func tt_message_user_set(_ m: CHandle?, _ key: Int32, _ v: CHandle?) -> Int32 {
    run { try message(m).setUserData(key, UInt(bitPattern: v)) }
}

// MARK: - attributes

@_cdecl("tt_message_class") public func tt_message_class(_ m: CHandle?) -> Int32 { number { try message(m).messageClass.rawValue } }
@_cdecl("tt_message_class_set") public func tt_message_class_set(_ m: CHandle?, _ c: Int32) -> Int32 {
    run { try message(m).setClass(TtClass(rawValue: c)) }
}
@_cdecl("tt_message_address") public func tt_message_address(_ m: CHandle?) -> Int32 { number { try message(m).paradigm.rawValue } }
@_cdecl("tt_message_address_set") public func tt_message_address_set(_ m: CHandle?, _ p: Int32) -> Int32 {
    run { try message(m).setAddress(TtAddress(rawValue: p)) }
}
@_cdecl("tt_message_scope") public func tt_message_scope(_ m: CHandle?) -> Int32 { number { try message(m).scope.rawValue } }
@_cdecl("tt_message_scope_set") public func tt_message_scope_set(_ m: CHandle?, _ s: Int32) -> Int32 {
    run { try message(m).setScope(TtScope(rawValue: s)) }
}
@_cdecl("tt_message_disposition") public func tt_message_disposition(_ m: CHandle?) -> Int32 {
    number { try message(m).reliability.rawValue }
}
@_cdecl("tt_message_disposition_set") public func tt_message_disposition_set(_ m: CHandle?, _ r: Int32) -> Int32 {
    run { try message(m).setDisposition(TtDisposition(rawValue: r)) }
}
@_cdecl("tt_message_state") public func tt_message_state(_ m: CHandle?) -> Int32 { number { try message(m).state.rawValue } }
@_cdecl("tt_message_status") public func tt_message_status(_ m: CHandle?) -> Int32 { number { try message(m).status } }
@_cdecl("tt_message_status_set") public func tt_message_status_set(_ m: CHandle?, _ status: Int32) -> Int32 {
    run { try message(m).setStatusCode(status) }
}
@_cdecl("tt_message_status_string") public func tt_message_status_string(_ m: CHandle?) -> COwnedText? {
    text { try message(m).statusString }
}
@_cdecl("tt_message_status_string_set") public func tt_message_status_string_set(_ m: CHandle?, _ s: CText?) -> Int32 {
    run { try message(m).setStatusText(string(s)) }
}
@_cdecl("tt_message_op") public func tt_message_op(_ m: CHandle?) -> COwnedText? { text { try message(m).op } }
@_cdecl("tt_message_op_set") public func tt_message_op_set(_ m: CHandle?, _ op: CText?) -> Int32 {
    run { try message(m).setOp(string(op)) }
}
@_cdecl("tt_message_opnum") public func tt_message_opnum(_ m: CHandle?) -> Int32 { number { try message(m).opnum } }
@_cdecl("tt_message_id") public func tt_message_id(_ m: CHandle?) -> COwnedText? { text { try message(m).apiID } }
@_cdecl("tt_message_uid") public func tt_message_uid(_ m: CHandle?) -> UInt32 { (try? message(m).uid) ?? 65534 }
@_cdecl("tt_message_gid") public func tt_message_gid(_ m: CHandle?) -> UInt32 { (try? message(m).gid) ?? 65534 }

@_cdecl("tt_message_file") public func tt_message_file(_ m: CHandle?) -> COwnedText? { text { try message(m).localFile } }
@_cdecl("tt_message_file_set") public func tt_message_file_set(_ m: CHandle?, _ file: CText?) -> Int32 {
    run {
        let path = try optional(file)
        if path == "" { throw TtStatus.errFile }
        try message(m).setFile(path)
    }
}
@_cdecl("tt_message_object") public func tt_message_object(_ m: CHandle?) -> COwnedText? {
    text {
        let object = try message(m).object
        if object.isEmptyTt { throw TtStatus.errObjid }
        return object
    }
}
@_cdecl("tt_message_object_set") public func tt_message_object_set(_ m: CHandle?, _ objid: CText?) -> Int32 {
    run { try message(m).setObject(string(objid)) }
}
@_cdecl("tt_message_otype") public func tt_message_otype(_ m: CHandle?) -> COwnedText? {
    text { let otype = try message(m).otype; return otype.isEmptyTt ? nil : otype }
}
@_cdecl("tt_message_otype_set") public func tt_message_otype_set(_ m: CHandle?, _ otype: CText?) -> Int32 {
    run { try message(m).setOtype(string(otype)) }
}
@_cdecl("tt_message_handler") public func tt_message_handler(_ m: CHandle?) -> COwnedText? { text { try message(m).handler?.id } }
@_cdecl("tt_message_handler_set") public func tt_message_handler_set(_ m: CHandle?, _ procid: CText?) -> Int32 {
    run { try message(m).setHandler(procid: string(procid, else: .errProcid)) }
}
@_cdecl("tt_message_handler_ptype") public func tt_message_handler_ptype(_ m: CHandle?) -> COwnedText? {
    text { try message(m).handlerPtype }
}
@_cdecl("tt_message_handler_ptype_set") public func tt_message_handler_ptype_set(_ m: CHandle?, _ ptid: CText?) -> Int32 {
    run { try message(m).setHandlerPtypeName(string(ptid)) }
}
@_cdecl("tt_message_sender") public func tt_message_sender(_ m: CHandle?) -> COwnedText? { text { try message(m).sender?.id } }
@_cdecl("tt_message_sender_ptype") public func tt_message_sender_ptype(_ m: CHandle?) -> COwnedText? {
    text { try message(m).senderPtype }
}
@_cdecl("tt_message_sender_ptype_set") public func tt_message_sender_ptype_set(_ m: CHandle?, _ ptid: CText?) -> Int32 {
    run { try message(m).setSenderPtype(string(ptid)) }
}
@_cdecl("tt_message_session") public func tt_message_session(_ m: CHandle?) -> COwnedText? {
    text { try message(m).session.map { $0.id.isEmptyTt ? $0.processTreeID : $0.id.orEmpty } }
}
@_cdecl("tt_message_session_set") public func tt_message_session_set(_ m: CHandle?, _ sessid: CText?) -> Int32 {
    run { try message(m).setSession(string(sessid)) }
}

// MARK: - votes on an offer

private func voter(_ list: [TtProcID], _ n: Int32) throws -> String? {
    guard list.indices.contains(Int(n)) else { throw TtStatus.errNum }
    return list[Int(n)].id
}
@_cdecl("tt_message_accepters_count") public func tt_message_accepters_count(_ m: CHandle?) -> Int32 {
    number { Int32(try message(m).accepters.count) }
}
@_cdecl("tt_message_accepter") public func tt_message_accepter(_ m: CHandle?, _ n: Int32) -> COwnedText? {
    text { try voter(message(m).accepters, n) }
}
@_cdecl("tt_message_rejecters_count") public func tt_message_rejecters_count(_ m: CHandle?) -> Int32 {
    number { Int32(try message(m).rejecters.count) }
}
@_cdecl("tt_message_rejecter") public func tt_message_rejecter(_ m: CHandle?, _ n: Int32) -> COwnedText? {
    text { try voter(message(m).rejecters, n) }
}
@_cdecl("tt_message_abstainers_count") public func tt_message_abstainers_count(_ m: CHandle?) -> Int32 {
    number { Int32(try message(m).abstainers.count) }
}
@_cdecl("tt_message_abstainer") public func tt_message_abstainer(_ m: CHandle?, _ n: Int32) -> COwnedText? {
    text { try voter(message(m).abstainers, n) }
}

// MARK: - arguments

@_cdecl("tt_message_args_count") public func tt_message_args_count(_ m: CHandle?) -> Int32 {
    number { Int32(try message(m).args.count) }
}
@_cdecl("tt_message_arg_add")
public func tt_message_arg_add(_ m: CHandle?, _ mode: Int32, _ vtype: CText?, _ v: CText?) -> Int32 {
    run { try message(m).addArg(TtMode(rawValue: mode), string(vtype), value: value(v)) }
}
@_cdecl("tt_message_barg_add")
public func tt_message_barg_add(_ m: CHandle?, _ mode: Int32, _ vtype: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    run { try message(m).addArg(TtMode(rawValue: mode), string(vtype), value: value(v, len)) }
}
@_cdecl("tt_message_iarg_add")
public func tt_message_iarg_add(_ m: CHandle?, _ mode: Int32, _ vtype: CText?, _ v: Int32) -> Int32 {
    run { try message(m).addArg(TtMode(rawValue: mode), string(vtype), value: .int(v)) }
}
@_cdecl("tt_message_xarg_add")
public func tt_message_xarg_add(_ m: CHandle?, _ mode: Int32, _ vtype: CText?, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    run { try message(m).addArg(TtMode(rawValue: mode), string(vtype), value: ApplicationXDR.encode(xdr, v)) }
}
@_cdecl("tt_message_arg_mode") public func tt_message_arg_mode(_ m: CHandle?, _ n: Int32) -> Int32 {
    number { try message(m).arg(Int(n)).mode.rawValue }
}
@_cdecl("tt_message_arg_type") public func tt_message_arg_type(_ m: CHandle?, _ n: Int32) -> COwnedText? {
    text { try message(m).arg(Int(n)).type }
}
@_cdecl("tt_message_arg_val") public func tt_message_arg_val(_ m: CHandle?, _ n: Int32) -> COwnedText? {
    do { return try data(of: message(m).arg(Int(n))).flatMap { copy($0) } } catch {
        return ErrorPage.pointer(status(of: error)).assumingMemoryBound(to: CChar.self)
    }
}
@_cdecl("tt_message_arg_val_set") public func tt_message_arg_val_set(_ m: CHandle?, _ n: Int32, _ v: CText?) -> Int32 {
    run { _ = try valid(v); try message(m).setArg(Int(n), value(v)) }
}
@_cdecl("tt_message_arg_bval")
public func tt_message_arg_bval(_ m: CHandle?, _ n: Int32, _ v: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                                _ len: UnsafeMutablePointer<Int32>?) -> Int32 {
    run { try store(data(of: message(m).arg(Int(n))) ?? [], v, len) }
}
@_cdecl("tt_message_arg_bval_set")
public func tt_message_arg_bval_set(_ m: CHandle?, _ n: Int32, _ v: CBytes?, _ len: Int32) -> Int32 {
    run { try message(m).setArg(Int(n), value(v, len)) }
}
@_cdecl("tt_message_arg_ival")
public func tt_message_arg_ival(_ m: CHandle?, _ n: Int32, _ v: UnsafeMutablePointer<Int32>?) -> Int32 {
    run {
        let found = try integer(of: message(m).arg(Int(n)))
        guard let v else { throw TtStatus.errPointer }
        v.pointee = found
    }
}
@_cdecl("tt_message_arg_ival_set") public func tt_message_arg_ival_set(_ m: CHandle?, _ n: Int32, _ v: Int32) -> Int32 {
    run { try message(m).setArg(Int(n), .int(v)) }
}
@_cdecl("tt_message_arg_xval")
public func tt_message_arg_xval(_ m: CHandle?, _ n: Int32, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    run { try ApplicationXDR.decode(data(of: message(m).arg(Int(n))) ?? [], xdr, v) }
}
@_cdecl("tt_message_arg_xval_set")
public func tt_message_arg_xval_set(_ m: CHandle?, _ n: Int32, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    run { try message(m).setArg(Int(n), ApplicationXDR.encode(xdr, v)) }
}

// MARK: - contexts

@_cdecl("tt_message_contexts_count") public func tt_message_contexts_count(_ m: CHandle?) -> Int32 {
    number { Int32(try message(m).contexts.count) }
}
@_cdecl("tt_message_context_slotname") public func tt_message_context_slotname(_ m: CHandle?, _ i: Int32) -> COwnedText? {
    text {
        let contexts = try message(m).contexts
        guard contexts.indices.contains(Int(i)) else { throw TtStatus.errNum }
        return contexts[Int(i)].slotName
    }
}
@_cdecl("tt_message_context_val") public func tt_message_context_val(_ m: CHandle?, _ name: CText?) -> COwnedText? {
    do { return try data(of: message(m).contextValue(slot(name))).flatMap { copy($0) } } catch {
        return ErrorPage.pointer(status(of: error)).assumingMemoryBound(to: CChar.self)
    }
}
@_cdecl("tt_message_context_ival")
public func tt_message_context_ival(_ m: CHandle?, _ name: CText?, _ v: UnsafeMutablePointer<Int32>?) -> Int32 {
    run {
        let found = try integer(of: message(m).contextValue(slot(name)))
        guard let v else { throw TtStatus.errPointer }
        v.pointee = found
    }
}
@_cdecl("tt_message_context_bval")
public func tt_message_context_bval(_ m: CHandle?, _ name: CText?, _ v: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                                    _ len: UnsafeMutablePointer<Int32>?) -> Int32 {
    run { try store(data(of: message(m).contextValue(slot(name))) ?? [], v, len) }
}
@_cdecl("tt_message_context_xval")
public func tt_message_context_xval(_ m: CHandle?, _ name: CText?, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    run { try ApplicationXDR.decode(data(of: message(m).contextValue(slot(name))) ?? [], xdr, v) }
}
@_cdecl("tt_message_context_set")
public func tt_message_context_set(_ m: CHandle?, _ name: CText?, _ v: CText?) -> Int32 {
    run { _ = try valid(v); try message(m).setContext(slot(name), value(v)) }
}
@_cdecl("tt_message_icontext_set")
public func tt_message_icontext_set(_ m: CHandle?, _ name: CText?, _ v: Int32) -> Int32 {
    run { try message(m).setContext(slot(name), .int(v)) }
}
@_cdecl("tt_message_bcontext_set")
public func tt_message_bcontext_set(_ m: CHandle?, _ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    run { try message(m).setContext(slot(name), value(v, len)) }
}
@_cdecl("tt_message_xcontext_set")
public func tt_message_xcontext_set(_ m: CHandle?, _ name: CText?, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    run { try message(m).setContext(slot(name), ApplicationXDR.encode(xdr, v)) }
}
