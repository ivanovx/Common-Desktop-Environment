// tt_pattern_*, ptypes, contexts and callbacks by type (lib/api/c/api_pattern.C,
// api_mp.C).

import Foundation
import ToolTalkCore
import ToolTalkSwift

@_cdecl("tt_pattern_create") public func tt_pattern_create() -> CHandle? { pointer { handle(try client.createPattern()) } }
@_cdecl("tt_pattern_destroy") public func tt_pattern_destroy(_ p: CHandle?) -> Int32 {
    warn {
        _ = try client.process()
        let found = try pattern(p)
        defer { Handles.shared.remove(p) }
        return try found.destroy()
    }
}
@_cdecl("tt_pattern_register") public func tt_pattern_register(_ p: CHandle?) -> Int32 {
    warn { _ = try client.process(); return try pattern(p).register() }
}
@_cdecl("tt_pattern_unregister") public func tt_pattern_unregister(_ p: CHandle?) -> Int32 {
    warn { _ = try client.process(); return try pattern(p).unregister() }
}
@_cdecl("tt_pattern_print") public func tt_pattern_print(_ p: CHandle?) -> COwnedText? {
    text { _ = try client.process(); return try pattern(p).printed }
}
@_cdecl("tt_pattern_callback_add") public func tt_pattern_callback_add(_ p: CHandle?, _ f: CCallback?) -> Int32 {
    run { try pattern(p).addCallback(callback(f)) }
}
@_cdecl("tt_pattern_user") public func tt_pattern_user(_ p: CHandle?, _ key: Int32) -> CHandle? {
    pointer { userPointer(try pattern(p).userData(key)) }
}
@_cdecl("tt_pattern_user_set") public func tt_pattern_user_set(_ p: CHandle?, _ key: Int32, _ v: CHandle?) -> Int32 {
    run { try pattern(p).setUserData(key, UInt(bitPattern: v)) }
}
@_cdecl("tt_pattern_category") public func tt_pattern_category(_ p: CHandle?) -> Int32 {
    number { try pattern(p).category.rawValue }
}
@_cdecl("tt_pattern_category_set") public func tt_pattern_category_set(_ p: CHandle?, _ c: Int32) -> Int32 {
    run { try pattern(p).setCategory(TtCategory(rawValue: c)) }
}

// MARK: - arguments

@_cdecl("tt_pattern_arg_add")
public func tt_pattern_arg_add(_ p: CHandle?, _ mode: Int32, _ vtype: CText?, _ v: CText?) -> Int32 {
    run { try pattern(p).addArg(TtMode(rawValue: mode), string(vtype), value: v == nil ? .unset : value(v)) }
}
@_cdecl("tt_pattern_barg_add")
public func tt_pattern_barg_add(_ p: CHandle?, _ mode: Int32, _ vtype: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    run { try pattern(p).addArg(TtMode(rawValue: mode), string(vtype), value: v == nil ? .unset : value(v, len)) }
}
@_cdecl("tt_pattern_iarg_add")
public func tt_pattern_iarg_add(_ p: CHandle?, _ mode: Int32, _ vtype: CText?, _ v: Int32) -> Int32 {
    run { try pattern(p).addArg(TtMode(rawValue: mode), string(vtype), value: .int(v)) }
}
@_cdecl("tt_pattern_xarg_add")
public func tt_pattern_xarg_add(_ p: CHandle?, _ mode: Int32, _ vtype: CText?, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    run { try pattern(p).addArg(TtMode(rawValue: mode), string(vtype), value: ApplicationXDR.encode(xdr, v)) }
}

// MARK: - attributes

@_cdecl("tt_pattern_class_add") public func tt_pattern_class_add(_ p: CHandle?, _ c: Int32) -> Int32 {
    run { try pattern(p).add(class: TtClass(rawValue: c)) }
}
@_cdecl("tt_pattern_state_add") public func tt_pattern_state_add(_ p: CHandle?, _ s: Int32) -> Int32 {
    run { try pattern(p).add(state: TtState(rawValue: s)) }
}
@_cdecl("tt_pattern_address_add") public func tt_pattern_address_add(_ p: CHandle?, _ d: Int32) -> Int32 {
    run { try pattern(p).add(address: TtAddress(rawValue: d)) }
}
@_cdecl("tt_pattern_disposition_add") public func tt_pattern_disposition_add(_ p: CHandle?, _ r: Int32) -> Int32 {
    run { try pattern(p).add(disposition: TtDisposition(rawValue: r)) }
}
@_cdecl("tt_pattern_scope_add") public func tt_pattern_scope_add(_ p: CHandle?, _ s: Int32) -> Int32 {
    run { try pattern(p).add(scope: TtScope(rawValue: s)) }
}
@_cdecl("tt_pattern_file_add") public func tt_pattern_file_add(_ p: CHandle?, _ file: CText?) -> Int32 {
    run { try pattern(p).add(file: string(file)) }
}
@_cdecl("tt_pattern_object_add") public func tt_pattern_object_add(_ p: CHandle?, _ objid: CText?) -> Int32 {
    warn { try pattern(p).add(object: string(objid)) }
}
@_cdecl("tt_pattern_op_add") public func tt_pattern_op_add(_ p: CHandle?, _ op: CText?) -> Int32 {
    run { try pattern(p).add(op: string(op)) }
}
@_cdecl("tt_pattern_opnum_add") public func tt_pattern_opnum_add(_ p: CHandle?, _ opnum: Int32) -> Int32 {
    run { try pattern(p).add(opnum: opnum) }
}
@_cdecl("tt_pattern_otype_add") public func tt_pattern_otype_add(_ p: CHandle?, _ otype: CText?) -> Int32 {
    run { try pattern(p).add(otype: string(otype)) }
}
@_cdecl("tt_pattern_sender_add") public func tt_pattern_sender_add(_ p: CHandle?, _ procid: CText?) -> Int32 {
    run { try pattern(p).add(sender: string(procid)) }
}
@_cdecl("tt_pattern_sender_ptype_add") public func tt_pattern_sender_ptype_add(_ p: CHandle?, _ ptid: CText?) -> Int32 {
    run { try pattern(p).add(senderPtype: string(ptid)) }
}
@_cdecl("tt_pattern_session_add") public func tt_pattern_session_add(_ p: CHandle?, _ sessid: CText?) -> Int32 {
    run { try pattern(p).add(session: string(sessid)) }
}

// MARK: - contexts of patterns

@_cdecl("tt_pattern_context_add")
public func tt_pattern_context_add(_ p: CHandle?, _ name: CText?, _ v: CText?) -> Int32 {
    run { _ = try client.process(); try pattern(p).addContext(slot(name), v == nil ? nil : value(v)) }
}
@_cdecl("tt_pattern_bcontext_add")
public func tt_pattern_bcontext_add(_ p: CHandle?, _ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    run { _ = try client.process(); try pattern(p).addContext(slot(name), v == nil ? nil : value(v, len)) }
}
@_cdecl("tt_pattern_icontext_add")
public func tt_pattern_icontext_add(_ p: CHandle?, _ name: CText?, _ v: Int32) -> Int32 {
    run { _ = try client.process(); try pattern(p).addContext(slot(name), .int(v)) }
}
@_cdecl("tt_pattern_xcontext_add")
public func tt_pattern_xcontext_add(_ p: CHandle?, _ name: CText?, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    run { _ = try client.process(); try pattern(p).addContext(slot(name), ApplicationXDR.encode(xdr, v)) }
}

// MARK: - contexts of the process

@_cdecl("tt_context_join") public func tt_context_join(_ name: CText?, _ v: CText?) -> Int32 {
    warn { try client.joinContext(slot(name), value(v)) }
}
@_cdecl("tt_context_quit") public func tt_context_quit(_ name: CText?, _ v: CText?) -> Int32 {
    warn { try client.quitContext(slot(name), value(v)) }
}
@_cdecl("tt_bcontext_join") public func tt_bcontext_join(_ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    warn { try client.joinContext(slot(name), value(v, len)) }
}
@_cdecl("tt_bcontext_quit") public func tt_bcontext_quit(_ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    warn { try client.quitContext(slot(name), value(v, len)) }
}
@_cdecl("tt_icontext_join") public func tt_icontext_join(_ name: CText?, _ v: Int32) -> Int32 {
    warn { try client.joinContext(slot(name), .int(v)) }
}
@_cdecl("tt_icontext_quit") public func tt_icontext_quit(_ name: CText?, _ v: Int32) -> Int32 {
    warn { try client.quitContext(slot(name), .int(v)) }
}
@_cdecl("tt_xcontext_join") public func tt_xcontext_join(_ name: CText?, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    warn { try client.joinContext(slot(name), ApplicationXDR.encode(xdr, v)) }
}
@_cdecl("tt_xcontext_quit") public func tt_xcontext_quit(_ name: CText?, _ xdr: CXDRProcedure?, _ v: CHandle?) -> Int32 {
    warn { try client.quitContext(slot(name), ApplicationXDR.encode(xdr, v)) }
}

// MARK: - ptypes

@_cdecl("tt_ptype_declare") public func tt_ptype_declare(_ ptid: CText?) -> Int32 {
    warn { try client.declarePtype(string(ptid)) }
}
@_cdecl("tt_ptype_undeclare") public func tt_ptype_undeclare(_ ptid: CText?) -> Int32 {
    warn { try client.undeclarePtype(string(ptid)) }
}
@_cdecl("tt_ptype_exists") public func tt_ptype_exists(_ ptid: CText?) -> Int32 {
    warn { try client.ptypeExists(string(ptid)) }
}
@_cdecl("tt_ptype_opnum_callback_add")
public func tt_ptype_opnum_callback_add(_ ptid: CText?, _ opnum: Int32, _ f: CCallback?) -> Int32 {
    run { try client.addCallback(.ptype, string(ptid, else: .errPtype), opnum: opnum, callback(f)) }
}
@_cdecl("tt_otype_opnum_callback_add")
public func tt_otype_opnum_callback_add(_ otid: CText?, _ opnum: Int32, _ f: CCallback?) -> Int32 {
    run { try client.addCallback(.otype, string(otid, else: .errOtype), opnum: opnum, callback(f)) }
}

// Used by the Desktop toolkit layer.
@_cdecl("_tt_ptype_opnum_user_set")
public func _tt_ptype_opnum_user_set(_ ptype: CText?, _ opnum: Int32, _ data: CHandle?) -> Int32 {
    run { try client.setPtypeUserData(string(ptype), opnum: opnum, UInt(bitPattern: data)) }
}
@_cdecl("_tt_ptype_opnum_user") public func _tt_ptype_opnum_user(_ ptype: CText?, _ opnum: Int32) -> CHandle? {
    pointer { userPointer(try client.ptypeUserData(string(ptype), opnum: opnum)) }
}
