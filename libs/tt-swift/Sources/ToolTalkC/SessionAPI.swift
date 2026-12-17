// Opening, defaults, sessions, otypes, files and object specs
// (lib/api/c/api_mp.C, api_default.C, api_session_prop.C, api_mp_otype.C,
// api_file.C, api_filemap.C, api_spec.C, api_storage.C).

import Foundation
import ToolTalkCore
import ToolTalkSwift

@_cdecl("tt_open") public func tt_open() -> COwnedText? { text { try client.open() } }
@_cdecl("tt_close") public func tt_close() -> Int32 { run { try client.close() } }
@_cdecl("tt_fd") public func tt_fd() -> Int32 { number { try client.fileDescriptor() } }

@_cdecl("tt_feature_enabled") public func tt_feature_enabled(_ feature: Int32) -> Int32 {
    warn {
        guard feature == 1 else { throw TtStatus.errUnimp }
        return client.isMultithreaded ? .ok : .wrnNotEnabled
    }
}
@_cdecl("tt_feature_required") public func tt_feature_required(_ feature: Int32) -> Int32 {
    run {
        guard feature == 1 else { throw TtStatus.errUnimp }
        try client.requireMultithreading()
    }
}

// MARK: - defaults

@_cdecl("tt_default_ptype") public func tt_default_ptype() -> COwnedText? { text { try client.defaultPtype() } }
@_cdecl("tt_default_ptype_set") public func tt_default_ptype_set(_ ptid: CText?) -> Int32 {
    run { try client.setDefaultPtype(string(ptid)) }
}
@_cdecl("tt_default_file") public func tt_default_file() -> COwnedText? { text { try client.defaultFile() } }
@_cdecl("tt_default_file_set") public func tt_default_file_set(_ docid: CText?) -> Int32 {
    run {
        let path = try optional(docid)
        if path == "" { throw TtStatus.errFile }
        try client.setDefaultFile(path)
    }
}
@_cdecl("tt_default_session") public func tt_default_session() -> COwnedText? {
    text { _ = try client.process(); return try client.defaultSession() }
}
@_cdecl("tt_default_session_set") public func tt_default_session_set(_ sessid: CText?) -> Int32 {
    run { try client.setDefaultSession(string(sessid)) }
}
@_cdecl("tt_thread_session") public func tt_thread_session() -> COwnedText? { text { try client.threadSession() } }
@_cdecl("tt_thread_session_set") public func tt_thread_session_set(_ sessid: CText?) -> Int32 {
    run { try client.setThreadSession(string(sessid)) }
}
@_cdecl("tt_default_procid") public func tt_default_procid() -> COwnedText? { text { try client.defaultProcid() } }
@_cdecl("tt_default_procid_set") public func tt_default_procid_set(_ procid: CText?) -> Int32 {
    run { _ = try client.process(); try client.setDefaultProcid(string(procid)) }
}
@_cdecl("tt_thread_procid") public func tt_thread_procid() -> COwnedText? { text { try client.defaultProcid() } }
@_cdecl("tt_thread_procid_set") public func tt_thread_procid_set(_ procid: CText?) -> Int32 {
    run { try client.setThreadProcid(string(procid)) }
}
@_cdecl("tt_procid_session") public func tt_procid_session(_ procid: CText?) -> COwnedText? {
    text { try client.session(ofProcid: string(procid)) }
}

// MARK: - sessions

@_cdecl("tt_X_session") public func tt_X_session(_ display: CText?) -> COwnedText? {
    text { try client.xSession(display: string(display)) }
}
@_cdecl("tt_initial_session") public func tt_initial_session() -> COwnedText? { text { try client.initialSession() } }
@_cdecl("tt_session_join") public func tt_session_join(_ sessid: CText?) -> Int32 {
    warn { try client.joinSession(string(sessid)) }
}
@_cdecl("tt_session_quit") public func tt_session_quit(_ sessid: CText?) -> Int32 {
    warn { try client.quitSession(string(sessid)) }
}
@_cdecl("tt_session_types_load") public func tt_session_types_load(_ sessid: CText?, _ file: CText?) -> Int32 {
    warn {
        _ = try string(sessid, else: .errSession)
        return try client.loadTypes(file: string(file, else: .errFile))
    }
}
@_cdecl("tt_session_propname") public func tt_session_propname(_ sessid: CText?, _ n: Int32) -> COwnedText? {
    text { try client.sessionPropertyName(string(sessid), at: n) }
}
@_cdecl("tt_session_propnames_count") public func tt_session_propnames_count(_ sessid: CText?) -> Int32 {
    number { try client.sessionPropertyNamesCount(string(sessid)) }
}
@_cdecl("tt_session_prop_count") public func tt_session_prop_count(_ sessid: CText?, _ name: CText?) -> Int32 {
    number { try client.sessionPropertyCount(string(sessid), property(name)) }
}
@_cdecl("tt_session_prop") public func tt_session_prop(_ sessid: CText?, _ name: CText?, _ i: Int32) -> COwnedText? {
    do { return copy(try client.sessionProperty(string(sessid), property(name), at: Int(i))) } catch {
        return ErrorPage.pointer(status(of: error)).assumingMemoryBound(to: CChar.self)
    }
}
@_cdecl("tt_session_prop_add") public func tt_session_prop_add(_ sessid: CText?, _ name: CText?, _ v: CText?) -> Int32 {
    warn { try client.addSessionProperty(string(sessid), property(name), bytes(value(v))) }
}
@_cdecl("tt_session_prop_set") public func tt_session_prop_set(_ sessid: CText?, _ name: CText?, _ v: CText?) -> Int32 {
    warn { try client.setSessionProperty(string(sessid), property(name), bytes(value(v))) }
}
@_cdecl("tt_session_bprop")
public func tt_session_bprop(_ sessid: CText?, _ name: CText?, _ i: Int32,
                             _ v: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                             _ len: UnsafeMutablePointer<Int32>?) -> Int32 {
    run { try store(client.sessionProperty(string(sessid), property(name), at: Int(i)), v, len) }
}
@_cdecl("tt_session_bprop_add")
public func tt_session_bprop_add(_ sessid: CText?, _ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    warn { try client.addSessionProperty(string(sessid), property(name), bytes(value(v, len))) }
}
@_cdecl("tt_session_bprop_set")
public func tt_session_bprop_set(_ sessid: CText?, _ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    warn { try client.setSessionProperty(string(sessid), property(name), bytes(value(v, len))) }
}

// MARK: - otypes

@_cdecl("tt_otype_deriveds_count") public func tt_otype_deriveds_count(_ otype: CText?) -> Int32 {
    number { try client.derivedOtypesCount(of: string(otype)) }
}
@_cdecl("tt_otype_derived") public func tt_otype_derived(_ otype: CText?, _ i: Int32) -> COwnedText? {
    text { try client.derivedOtype(of: string(otype), at: i) }
}
@_cdecl("tt_otype_base") public func tt_otype_base(_ otype: CText?) -> COwnedText? {
    text { try client.baseOtype(of: string(otype)) }
}
@_cdecl("tt_otype_is_derived") public func tt_otype_is_derived(_ derived: CText?, _ base: CText?) -> Int32 {
    number { try client.isOtype(string(derived), derivedFrom: string(base)) ? 1 : 0 }
}
@_cdecl("tt_otype_osig_count") public func tt_otype_osig_count(_ otype: CText?) -> Int32 {
    number { try client.signatureCount(.observe, of: string(otype)) }
}
@_cdecl("tt_otype_hsig_count") public func tt_otype_hsig_count(_ otype: CText?) -> Int32 {
    number { try client.signatureCount(.handle, of: string(otype)) }
}
@_cdecl("tt_otype_osig_op") public func tt_otype_osig_op(_ otype: CText?, _ sig: Int32) -> COwnedText? {
    text { try client.signatureOp(.observe, of: string(otype), sig) }
}
@_cdecl("tt_otype_hsig_op") public func tt_otype_hsig_op(_ otype: CText?, _ sig: Int32) -> COwnedText? {
    text { try client.signatureOp(.handle, of: string(otype), sig) }
}
@_cdecl("tt_otype_osig_args_count") public func tt_otype_osig_args_count(_ otype: CText?, _ sig: Int32) -> Int32 {
    number { try client.signatureArgsCount(.observe, of: string(otype), sig) }
}
@_cdecl("tt_otype_hsig_args_count") public func tt_otype_hsig_args_count(_ otype: CText?, _ sig: Int32) -> Int32 {
    number { try client.signatureArgsCount(.handle, of: string(otype), sig) }
}
@_cdecl("tt_otype_osig_arg_mode") public func tt_otype_osig_arg_mode(_ otype: CText?, _ sig: Int32, _ arg: Int32) -> Int32 {
    number { try client.signatureArgMode(.observe, of: string(otype), sig, arg).rawValue }
}
@_cdecl("tt_otype_hsig_arg_mode") public func tt_otype_hsig_arg_mode(_ otype: CText?, _ sig: Int32, _ arg: Int32) -> Int32 {
    number { try client.signatureArgMode(.handle, of: string(otype), sig, arg).rawValue }
}
@_cdecl("tt_otype_osig_arg_type")
public func tt_otype_osig_arg_type(_ otype: CText?, _ sig: Int32, _ arg: Int32) -> COwnedText? {
    text { try client.signatureArgType(.observe, of: string(otype), sig, arg) }
}
@_cdecl("tt_otype_hsig_arg_type")
public func tt_otype_hsig_arg_type(_ otype: CText?, _ sig: Int32, _ arg: Int32) -> COwnedText? {
    text { try client.signatureArgType(.handle, of: string(otype), sig, arg) }
}

// MARK: - files

@_cdecl("tt_file_join") public func tt_file_join(_ path: CText?) -> Int32 { warn { try client.joinFile(string(path)) } }
@_cdecl("tt_file_quit") public func tt_file_quit(_ path: CText?) -> Int32 { warn { try client.quitFile(string(path)) } }
@_cdecl("tt_file_move") public func tt_file_move(_ old: CText?, _ new: CText?) -> Int32 {
    run { try client.moveFile(string(old), to: string(new)) }
}
@_cdecl("tt_file_copy") public func tt_file_copy(_ old: CText?, _ new: CText?) -> Int32 {
    run { try client.copyFile(string(old), to: string(new)) }
}
@_cdecl("tt_file_destroy") public func tt_file_destroy(_ path: CText?) -> Int32 {
    run { try client.destroyFile(string(path)) }
}

public typealias CFilter = @convention(c) (CText?, CHandle?, CHandle?) -> Int32

@_cdecl("tt_file_objects_query")
public func tt_file_objects_query(_ path: CText?, _ filter: CFilter?, _ context: CHandle?, _ accumulator: CHandle?) -> Int32 {
    warn {
        guard let filter else { throw TtStatus.errPointer }
        for object in try client.objects(inFile: string(path)) where object.withCString({ filter($0, context, accumulator) }) == 1 {
            return .wrnStopped
        }
        return .ok
    }
}
@_cdecl("tt_file_netfile") public func tt_file_netfile(_ file: CText?) -> COwnedText? {
    text { try NetworkFileName.make(string(file)) }
}
@_cdecl("tt_netfile_file") public func tt_netfile_file(_ name: CText?) -> COwnedText? {
    text { try NetworkFileName.path(string(name)) }
}
@_cdecl("tt_host_file_netfile") public func tt_host_file_netfile(_ host: CText?, _ file: CText?) -> COwnedText? {
    text { try NetworkFileName.make(string(file), host: string(host)) }
}
@_cdecl("tt_host_netfile_file") public func tt_host_netfile_file(_ host: CText?, _ name: CText?) -> COwnedText? {
    text { try NetworkFileName.path(string(name), host: string(host)) }
}
@_cdecl("_ttds_file_server")
public func _ttds_file_server(_ file: CText?, _ host: UnsafeMutablePointer<COwnedText?>?) -> Int32 {
    run {
        guard let host else { throw TtStatus.errPointer }
        host.pointee = copy(try client.databaseHost(ofFile: string(file)))
    }
}

// MARK: - object specs

private func spec(_ objid: CText?) throws -> ObjectSpec { try client.spec(string(objid)) }

@_cdecl("tt_spec_create") public func tt_spec_create(_ path: CText?) -> COwnedText? {
    text { try client.createSpec(inFile: string(path, else: .errPath)).id }
}
@_cdecl("tt_spec_write") public func tt_spec_write(_ objid: CText?) -> Int32 { run { try spec(objid).write() } }
@_cdecl("tt_spec_destroy") public func tt_spec_destroy(_ objid: CText?) -> Int32 { run { try spec(objid).destroy() } }
@_cdecl("tt_spec_file") public func tt_spec_file(_ objid: CText?) -> COwnedText? { text { try spec(objid).localFile() } }
@_cdecl("tt_spec_type") public func tt_spec_type(_ objid: CText?) -> COwnedText? { text { try spec(objid).type() } }
@_cdecl("tt_spec_type_set") public func tt_spec_type_set(_ objid: CText?, _ otid: CText?) -> Int32 {
    run { try spec(objid).setType(string(otid)) }
}
@_cdecl("tt_spec_move") public func tt_spec_move(_ objid: CText?, _ path: CText?) -> COwnedText? {
    text { try spec(objid).move(to: string(path)) }
}
@_cdecl("tt_spec_propname") public func tt_spec_propname(_ objid: CText?, _ n: Int32) -> COwnedText? {
    text {
        let names = try spec(objid).propertyNames
        guard names.indices.contains(Int(n)) else { throw TtStatus.errNum }
        return names[Int(n)]
    }
}
@_cdecl("tt_spec_propnames_count") public func tt_spec_propnames_count(_ objid: CText?) -> Int32 {
    number { Int32(try spec(objid).propertyNames.count) }
}
@_cdecl("tt_spec_prop_count") public func tt_spec_prop_count(_ objid: CText?, _ name: CText?) -> Int32 {
    number {
        do { return Int32(try spec(objid).values(of: property(name)).count) } catch TtStatus.errPropName { return 0 }
    }
}

/// One past the last value is no error: it ends a loop over the values.
private func specValue(_ objid: CText?, _ name: CText?, _ i: Int32) throws -> ([UInt8]?, TtStatus) {
    let spec = try spec(objid), values = try spec.values(of: property(name))
    guard i >= 0, i <= values.count else { throw TtStatus.errNum }
    return (Int(i) == values.count ? nil : values[Int(i)], spec.lookupStatus)
}
@_cdecl("tt_spec_prop") public func tt_spec_prop(_ objid: CText?, _ name: CText?, _ i: Int32) -> COwnedText? {
    do { return try specValue(objid, name, i).0.flatMap { copy($0) } } catch {
        return ErrorPage.pointer(status(of: error)).assumingMemoryBound(to: CChar.self)
    }
}
@_cdecl("tt_spec_bprop")
public func tt_spec_bprop(_ objid: CText?, _ name: CText?, _ i: Int32,
                          _ v: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                          _ len: UnsafeMutablePointer<Int32>?) -> Int32 {
    warn {
        guard let v, let len else { throw TtStatus.errPointer }
        v.pointee = nil
        let (found, status) = try specValue(objid, name, i)
        if let found { try store(found, v, len) }
        return status
    }
}
@_cdecl("tt_spec_prop_add") public func tt_spec_prop_add(_ objid: CText?, _ name: CText?, _ v: CText?) -> Int32 {
    run { try spec(objid).addValue(bytes(value(v)), to: property(name)) }
}
@_cdecl("tt_spec_bprop_add")
public func tt_spec_bprop_add(_ objid: CText?, _ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    run { try spec(objid).addValue(bytes(value(v, len)), to: property(name)) }
}
@_cdecl("tt_spec_prop_set") public func tt_spec_prop_set(_ objid: CText?, _ name: CText?, _ v: CText?) -> Int32 {
    run { try spec(objid).setValue(v == nil ? nil : bytes(value(v)), of: property(name)) }
}
@_cdecl("tt_spec_bprop_set")
public func tt_spec_bprop_set(_ objid: CText?, _ name: CText?, _ v: CBytes?, _ len: Int32) -> Int32 {
    run { try spec(objid).setValue(v == nil ? nil : bytes(value(v, len)), of: property(name)) }
}
@_cdecl("tt_objid_equal") public func tt_objid_equal(_ first: CText?, _ second: CText?) -> Int32 {
    number { try spec(first).key == spec(second).key ? 1 : 0 }
}
@_cdecl("tt_objid_objkey") public func tt_objid_objkey(_ objid: CText?) -> COwnedText? {
    text { do { return try spec(objid).key } catch { throw status(of: error) == .errPointer ? TtStatus.errPointer : .errObjid } }
}

// MARK: - storage and errors

@_cdecl("tt_mark") public func tt_mark() -> Int32 { ResultStorage.current.mark() }
@_cdecl("tt_release") public func tt_release(_ mark: Int32) { ResultStorage.current.release(mark: mark) }
@_cdecl("tt_malloc") public func tt_malloc(_ size: Int) -> CHandle? { ResultStorage.current.allocate(size) }
@_cdecl("tt_free") public func tt_free(_ p: CHandle?) { if let p { ResultStorage.current.release(p) } }

@_cdecl("tt_pointer_error") public func tt_pointer_error(_ p: CHandle?) -> Int32 { ErrorPage.status(of: p).rawValue }
@_cdecl("tt_int_error") public func tt_int_error(_ n: Int32) -> Int32 { n >= 0 ? 0 : -n }
@_cdecl("tt_error_pointer") public func tt_error_pointer(_ status: Int32) -> CHandle? { ErrorPage.pointer(TtStatus(status)) }
@_cdecl("tt_error_int") public func tt_error_int(_ status: Int32) -> Int32 { -status }
/// A place for a debugger's breakpoint.
@_cdecl("tt_error") public func tt_error(_ function: CText?, _ status: Int32) {}
@_cdecl("tt_status_message") public func tt_status_message(_ status: Int32) -> COwnedText? {
    copy(TtStatus(status).message)
}

nonisolated(unsafe) private var tracing: Int32 = 0
/// Client side tracing is done by the session (`tttrace`); the switch only
/// remembers its position.
@_cdecl("tt_trace_control") public func tt_trace_control(_ on: Int32) -> Int32 {
    let was = tracing
    tracing = on == -1 ? 1 - tracing : (on == 0 ? 0 : 1)
    return was
}
