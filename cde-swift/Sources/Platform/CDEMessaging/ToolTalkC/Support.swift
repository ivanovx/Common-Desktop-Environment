// What every function of the C interface needs: handles, storage, error
// values and the checks of `_Tt_audit` (lib/util/tt_audit.C, lib/api/c).

import Foundation
import ToolTalkCore
import ToolTalkSwift

public typealias CText = UnsafePointer<CChar>
public typealias COwnedText = UnsafeMutablePointer<CChar>
public typealias CBytes = UnsafePointer<UInt8>
/// `Tt_message`, `Tt_pattern` and `void *`.
public typealias CHandle = UnsafeMutableRawPointer
public typealias CCallback = @convention(c) (CHandle?, CHandle?) -> Int32

var client: ToolTalkClient { .shared }

// MARK: - storage returned to the application

/// `_Tt_api_stg_stack`: `tt_release` frees what was handed out since the
/// matching `tt_mark`, `tt_free` a single piece.
final class ResultStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var live: [CHandle: Int] = [:]
    private var order: [(serial: Int, address: CHandle)] = []
    private var marks: [(id: Int32, serial: Int)] = []
    private var serial = 0
    private var lastMark: Int32 = 0

    private static let common = ResultStorage()
    private static let key = "ToolTalk.storage"

    /// One per thread once the application has asked for threads.
    static var current: ResultStorage {
        guard client.isMultithreaded else { return common }
        if let mine = Thread.current.threadDictionary[key] as? ResultStorage { return mine }
        let new = ResultStorage()
        Thread.current.threadDictionary[key] = new
        return new
    }

    func take(_ address: CHandle) {
        lock.lock()
        defer { lock.unlock() }
        serial += 1
        live[address] = serial
        order.append((serial, address))
        // Pieces freed one by one leave holes behind.
        if order.count > 2 * live.count + 1024 { order.removeAll { live[$0.address] != $0.serial } }
    }

    func allocate(_ size: Int) -> CHandle? {
        guard let address = malloc(max(size, 1)) else { return nil }
        take(address)
        return address
    }

    func release(_ address: CHandle) {
        lock.lock()
        defer { lock.unlock() }
        if live.removeValue(forKey: address) != nil { free(address) }
    }

    func mark() -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        lastMark += 1
        marks.append((lastMark, serial))
        return lastMark
    }

    func release(mark id: Int32) {
        lock.lock()
        defer { lock.unlock() }
        guard let index = marks.lastIndex(where: { $0.id == id }) else { return }
        let limit = marks[index].serial
        marks.removeSubrange(index...)
        while let last = order.last, last.serial > limit {
            order.removeLast()
            if live[last.address] == last.serial { live[last.address] = nil; free(last.address) }
        }
    }
}

/// A NUL-terminated copy for the application.
func copy(_ bytes: [UInt8]) -> COwnedText? {
    guard let address = ResultStorage.current.allocate(bytes.count + 1) else { return nil }
    bytes.withUnsafeBytes { if let base = $0.baseAddress { address.copyMemory(from: base, byteCount: $0.count) } }
    address.storeBytes(of: 0, toByteOffset: bytes.count, as: UInt8.self)
    return address.assumingMemoryBound(to: CChar.self)
}

func copy(_ text: String?) -> COwnedText? { text.flatMap { copy(Array($0.utf8)) } }

// MARK: - errors as pointers and integers

/// An error pointer is an address in this page; its offset is the status.
enum ErrorPage {
    nonisolated(unsafe) static let base = UnsafeMutableRawPointer.allocate(byteCount: 2048, alignment: 16)

    static func pointer(_ status: TtStatus) -> CHandle { base + Int(max(0, min(status.rawValue, 2047))) }

    static func status(of pointer: UnsafeRawPointer?) -> TtStatus {
        guard let pointer, pointer >= UnsafeRawPointer(base), pointer < UnsafeRawPointer(base) + 2048 else { return .ok }
        return TtStatus(Int32(UnsafeRawPointer(base).distance(to: pointer)))
    }
}

func status(of error: Error) -> TtStatus { error as? TtStatus ?? (error as? TtDatabaseResult)?.specStatus ?? .errInternal }

// MARK: - the shapes of function bodies

/// A `Tt_status` function that can only fail or succeed.
func run(_ body: () throws -> Void) -> Int32 {
    do { try body(); return 0 } catch { return status(of: error).rawValue }
}

/// One that may also succeed with a warning.
func warn(_ body: () throws -> TtStatus) -> Int32 {
    do { return try body().rawValue } catch { return status(of: error).rawValue }
}

/// An integer or enumeration; errors are negative.
func number(_ body: () throws -> Int32) -> Int32 {
    do { return try body() } catch { return -status(of: error).rawValue }
}

func text(_ body: () throws -> String?) -> COwnedText? {
    do { return copy(try body()) } catch { return ErrorPage.pointer(status(of: error)).assumingMemoryBound(to: CChar.self) }
}

func pointer(_ body: () throws -> CHandle?) -> CHandle? {
    do { return try body() } catch { return ErrorPage.pointer(status(of: error)) }
}

// MARK: - arguments

/// A pointer that is neither null nor an error value returned earlier.
func valid(_ pointer: UnsafeRawPointer?, else missing: TtStatus = .errPointer) throws -> UnsafeRawPointer {
    guard let pointer else { throw missing }
    guard ErrorPage.status(of: pointer) == .ok else { throw TtStatus.errPointer }
    return pointer
}

func string(_ pointer: CText?, else missing: TtStatus = .errPointer) throws -> String {
    String(cString: try valid(pointer, else: missing).assumingMemoryBound(to: CChar.self))
}

/// For arguments that may be null.
func optional(_ pointer: CText?) throws -> String? { pointer == nil ? nil : try string(pointer) }

func property(_ pointer: CText?) throws -> String {
    let name = try string(pointer)
    guard name.utf8.count <= 64 else { throw TtStatus.errPropName }
    return name
}

func slot(_ pointer: CText?) throws -> String { try string(pointer, else: .errSlotName) }

/// The bytes of a C string, as they are.
func value(_ pointer: CText?) -> TtArg.Value {
    guard let pointer else { return .bytes(nil) }
    return .bytes(UnsafeRawBufferPointer(start: pointer, count: strlen(pointer)).map { $0 })
}

func value(_ pointer: CBytes?, _ length: Int32) -> TtArg.Value {
    guard let pointer else { return .bytes(nil) }
    return .bytes(Array(UnsafeBufferPointer(start: pointer, count: Int(max(0, length)))))
}

func bytes(_ value: TtArg.Value) -> [UInt8] {
    if case .bytes(let data) = value { return data ?? [] }
    return []
}

/// The data of a string argument; an integer has none.
func data(of arg: TtArg) throws -> [UInt8]? {
    guard case .bytes(let data) = arg.value else { throw TtStatus.errPointer }
    return data
}

func integer(of arg: TtArg) throws -> Int32 {
    guard let value = arg.intValue else { throw TtStatus.errNum }
    return value
}

/// Hands out a counted copy through two result pointers.
func store(_ data: [UInt8], _ result: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
           _ length: UnsafeMutablePointer<Int32>?) throws {
    guard let result, let length else { throw TtStatus.errPointer }
    guard let copied = copy(data) else { throw TtStatus.errNoMem }
    result.pointee = UnsafeMutableRawPointer(copied).assumingMemoryBound(to: UInt8.self)
    length.pointee = Int32(data.count)
}

// MARK: - handles

/// Handles are the addresses of the objects. Only addresses in this table
/// are followed, so a stale or invented one gives TT_ERR_POINTER.
final class Handles: @unchecked Sendable {
    static let shared = Handles()
    private let lock = NSLock()
    private var objects: [CHandle: AnyObject] = [:]

    private init() { client.onShutdown = { [unowned self] in self.lock.withLock { self.objects = [:] } } }

    func handle(_ object: AnyObject) -> CHandle {
        let address = Unmanaged.passUnretained(object).toOpaque()
        lock.withLock { objects[address] = object }
        return address
    }

    func object<T: AnyObject>(_ handle: CHandle?) throws -> T {
        guard let handle, let found = lock.withLock({ objects[handle] }) as? T else { throw TtStatus.errPointer }
        return found
    }

    func remove(_ handle: CHandle?) { if let handle { lock.withLock { objects[handle] = nil } } }
}

func handle(_ object: AnyObject?) -> CHandle? { object.map { Handles.shared.handle($0) } }

/// With the checks every call starts with: a client, and a procid.
func message(_ handle: CHandle?) throws -> TtClientMessage {
    _ = try client.process()
    return try Handles.shared.object(handle)
}

/// Patterns can be filled in without a procid.
func pattern(_ handle: CHandle?) throws -> TtClientPattern {
    guard client.isInitialized else { throw TtStatus.errNoMP }
    return try Handles.shared.object(handle)
}

func callback(_ function: CCallback?) throws -> TtMessageCallback {
    guard let function else { throw TtStatus.errPointer }
    return { message, pattern in
        function(handle(message), handle(pattern)) == TtCallbackAction.processed.rawValue ? .processed : .proceed
    }
}

func userPointer(_ stored: Any?) -> CHandle? { (stored as? UInt).flatMap { CHandle(bitPattern: $0) } }

// MARK: - XDR procedures of the application

/// `xdrproc_t` with the stream functions of the RPC library the
/// application itself uses.
public typealias CXDRProcedure = @convention(c) (CHandle, CHandle?, UInt32) -> Int32

enum ApplicationXDR {
    private typealias Create = @convention(c) (CHandle, CHandle?, UInt32, Int32) -> Void
    private typealias SizeOf = @convention(c) (CXDRProcedure, CHandle?) -> UInt

    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        let library = dlopen("libtirpc.so.3", RTLD_LAZY)
        guard let address = library.flatMap({ dlsym($0, name) }) ?? dlsym(nil, name) else { return nil }
        return unsafeBitCast(address, to: type)
    }
    nonisolated(unsafe) private static let create = symbol("xdrmem_create", Create.self)
    nonisolated(unsafe) private static let size = symbol("xdr_sizeof", SizeOf.self)

    private static func withStream<T>(_ buffer: CHandle?, _ count: Int, decode: Bool, _ body: (CHandle) -> T) throws -> T {
        guard let create else { throw TtStatus.errXDR }
        // Larger than `struct __rpc_xdr` on any platform.
        let stream = CHandle.allocate(byteCount: 256, alignment: 16)
        defer { stream.deallocate() }
        stream.initializeMemory(as: UInt8.self, repeating: 0, count: 256)
        create(stream, buffer, UInt32(count), decode ? 1 : 0)
        return body(stream)
    }

    static func encode(_ procedure: CXDRProcedure?, _ value: CHandle?) throws -> TtArg.Value {
        guard let procedure else { throw TtStatus.errPointer }
        guard let count = size.map({ Int($0(procedure, value)) }), count > 0 else { throw TtStatus.errXDR }
        let buffer = CHandle.allocate(byteCount: count, alignment: 16)
        defer { buffer.deallocate() }
        guard try withStream(buffer, count, decode: false, { procedure($0, value, 0) }) != 0 else { throw TtStatus.errXDR }
        return .bytes(Array(UnsafeRawBufferPointer(start: buffer, count: count)))
    }

    static func decode(_ data: [UInt8], _ procedure: CXDRProcedure?, _ value: CHandle?) throws {
        guard let procedure, value != nil else { throw TtStatus.errPointer }
        let buffer = CHandle.allocate(byteCount: max(data.count, 1), alignment: 16)
        defer { buffer.deallocate() }
        data.withUnsafeBytes { if let base = $0.baseAddress { buffer.copyMemory(from: base, byteCount: $0.count) } }
        guard try withStream(buffer, data.count, decode: true, { procedure($0, value, 0) }) != 0 else { throw TtStatus.errXDR }
    }
}
