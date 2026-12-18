// The authority file functions of <Tt/tt_c.h> (lib/mp/mp_auth_functions.C)
// and the string list helpers of the Desktop toolkit (lib/api/c/api_xdr.C).
// Their results are malloc'd, as in the original, not kept by tt_release.

import Foundation
import ToolTalkCore

/// `struct _tt_AuthFileEntry`.
public struct CAuthEntry {
    public var protocolName: UnsafeMutablePointer<CChar>?
    public var protocolDataLength: UInt16
    public var protocolData: UnsafeMutablePointer<CChar>?
    public var networkID: UnsafeMutablePointer<CChar>?
    public var authName: UnsafeMutablePointer<CChar>?
    public var authDataLength: UInt16
    public var authData: UnsafeMutablePointer<CChar>?
}

nonisolated(unsafe) private var authFileName: UnsafeMutablePointer<CChar>?

@_cdecl("tt_AuthFileName") public func tt_AuthFileName() -> UnsafeMutablePointer<CChar>? {
    guard let path = TtAuthority.path else { return nil }
    free(authFileName)
    authFileName = strdup(path)
    return authFileName
}

/// 0 locked, 1 error, 2 timed out (`_tt_AuthLock*`).
@_cdecl("tt_LockAuthFile")
public func tt_LockAuthFile(_ name: UnsafeMutablePointer<CChar>?, _ retries: Int32, _ timeout: Int32, _ dead: Int) -> Int32 {
    guard let name, strlen(name) <= 1022 else { return 1 }
    let file = String(cString: name), create = file + "-c", link = file + "-l"
    var info = stat()
    if stat(create, &info) == 0, dead == 0 || time(nil) - info.st_ctim.tv_sec > dead {
        unlink(create)
        unlink(link)
    }
    var created = false
    var left = retries
    while left > 0 {
        if !created {
            let fd = creat(create, 0o666)
            if fd >= 0 { close(fd); created = true } else if errno != EACCES { return 1 }
        }
        if created {
            if Glibc.link(create, link) == 0 { return 0 }
            if errno == ENOENT { created = false; continue }
            if errno != EEXIST { return 1 }
        }
        sleep(UInt32(max(0, timeout)))
        left -= 1
    }
    return 2
}

@_cdecl("tt_UnlockAuthFile") public func tt_UnlockAuthFile(_ name: UnsafeMutablePointer<CChar>?) {
    guard let name, strlen(name) <= 1022 else { return }
    let file = String(cString: name)
    unlink(file + "-c")
    unlink(file + "-l")
}

private func readCounted(_ file: UnsafeMutablePointer<FILE>, terminated: Bool) -> (UInt16, UnsafeMutablePointer<CChar>?)? {
    var size = [UInt8](repeating: 0, count: 2)
    guard fread(&size, 2, 1, file) == 1 else { return nil }
    let length = Int(size[0]) << 8 | Int(size[1])
    guard length > 0 else { return (0, nil) }
    guard let data = malloc(length + (terminated ? 1 : 0))?.assumingMemoryBound(to: CChar.self) else { return nil }
    guard fread(data, 1, length, file) == length else { free(data); return nil }
    if terminated { data[length] = 0 }
    return (UInt16(length), data)
}

@_cdecl("tt_ReadAuthFileEntry")
public func tt_ReadAuthFileEntry(_ file: UnsafeMutablePointer<FILE>?) -> UnsafeMutableRawPointer? {
    guard let file else { return nil }
    var parts: [(UInt16, UnsafeMutablePointer<CChar>?)] = []
    for terminated in [true, false, true, true, false] {
        guard let part = readCounted(file, terminated: terminated) else {
            parts.forEach { free($0.1) }
            return nil
        }
        parts.append(part)
    }
    let entry = UnsafeMutablePointer<CAuthEntry>.allocate(capacity: 1)
    entry.initialize(to: CAuthEntry(protocolName: parts[0].1, protocolDataLength: parts[1].0, protocolData: parts[1].1,
                                    networkID: parts[2].1, authName: parts[3].1, authDataLength: parts[4].0,
                                    authData: parts[4].1))
    return UnsafeMutableRawPointer(entry)
}

@_cdecl("tt_FreeAuthFileEntry") public func tt_FreeAuthFileEntry(_ raw: UnsafeMutableRawPointer?) {
    guard let entry = raw?.assumingMemoryBound(to: CAuthEntry.self) else { return }
    let e = entry.pointee
    [e.protocolName, e.protocolData, e.networkID, e.authName, e.authData].forEach { free($0) }
    entry.deallocate()
}

private func writeCounted(_ file: UnsafeMutablePointer<FILE>, _ data: UnsafeMutablePointer<CChar>?, _ length: Int) -> Bool {
    var size: [UInt8] = [UInt8(length >> 8 & 0xff), UInt8(length & 0xff)]
    guard fwrite(&size, 2, 1, file) == 1 else { return false }
    return length == 0 || fwrite(data, 1, length, file) == length
}

@_cdecl("tt_WriteAuthFileEntry")
public func tt_WriteAuthFileEntry(_ file: UnsafeMutablePointer<FILE>?, _ raw: UnsafeMutableRawPointer?) -> Int32 {
    guard let file, let e = raw?.assumingMemoryBound(to: CAuthEntry.self).pointee else { return 0 }
    func text(_ p: UnsafeMutablePointer<CChar>?) -> Int { p.map { strlen($0) } ?? 0 }
    let ok = writeCounted(file, e.protocolName, text(e.protocolName))
        && writeCounted(file, e.protocolData, Int(e.protocolDataLength))
        && writeCounted(file, e.networkID, text(e.networkID))
        && writeCounted(file, e.authName, text(e.authName))
        && writeCounted(file, e.authData, Int(e.authDataLength))
    return ok ? 1 : 0
}

@_cdecl("tt_GetAuthFileEntry")
public func tt_GetAuthFileEntry(_ protocolName: UnsafeMutablePointer<CChar>?, _ networkID: UnsafeMutablePointer<CChar>?,
                                _ authName: UnsafeMutablePointer<CChar>?) -> UnsafeMutableRawPointer? {
    guard let protocolName, let networkID, let authName, let name = tt_AuthFileName(),
          access(name, R_OK) == 0, let file = fopen(name, "rb") else { return nil }
    defer { fclose(file) }
    func same(_ a: UnsafeMutablePointer<CChar>?, _ b: UnsafeMutablePointer<CChar>) -> Bool { a.map { strcmp($0, b) == 0 } ?? false }
    while let entry = tt_ReadAuthFileEntry(file) {
        let e = entry.assumingMemoryBound(to: CAuthEntry.self).pointee
        if same(e.protocolName, protocolName), same(e.networkID, networkID), same(e.authName, authName) { return entry }
        tt_FreeAuthFileEntry(entry)
    }
    return nil
}

@_cdecl("tt_GenerateMagicCookie") public func tt_GenerateMagicCookie(_ length: Int32) -> UnsafeMutablePointer<CChar>? {
    let count = Int(max(0, length))
    guard let cookie = malloc(count + 1)?.assumingMemoryBound(to: UInt8.self) else { return nil }
    var generator = SystemRandomNumberGenerator()
    for i in 0..<count { cookie[i] = UInt8.random(in: 0...255, using: &generator) }
    cookie[count] = 0
    return UnsafeMutableRawPointer(cookie).assumingMemoryBound(to: CChar.self)
}

// MARK: - string lists as opaque data

/// `_tt_string_list_encode`: the count with the terminating null, then
/// each string as an int length and an XDR string; the null as length 0.
@_cdecl("_tt_string_list_encode")
public func _tt_string_list_encode(_ list: UnsafeMutablePointer<UnsafePointer<CChar>?>?,
                                   _ result: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?) -> Int32 {
    guard let list, let result else { return 0 }
    var strings: [[UInt8]] = []
    var cursor = list
    while let item = cursor.pointee {
        strings.append(Array(UnsafeBufferPointer(start: UnsafeRawPointer(item).assumingMemoryBound(to: UInt8.self),
                                                 count: strlen(item))))
        cursor += 1
    }
    var w = XDRWriter()
    w.int(Int32(strings.count + 1))
    for s in strings + [[]] {
        w.int(Int32(s.count))
        if !s.isEmpty { w.opaque(s) }
    }
    guard let copied = copy(w.bytes) else { return 0 }
    result.pointee = UnsafeMutableRawPointer(copied).assumingMemoryBound(to: UInt8.self)
    return Int32(w.bytes.count)
}

@_cdecl("_tt_string_list_decode")
public func _tt_string_list_decode(_ data: UnsafePointer<UInt8>?, _ length: Int32,
                                   _ result: UnsafeMutablePointer<UnsafeMutablePointer<COwnedText?>?>?) -> Int32 {
    guard let data, let result else { return 0 }
    var r = XDRReader(Array(UnsafeBufferPointer(start: data, count: Int(max(0, length)))))
    var strings: [[UInt8]] = []
    do {
        let count = try r.count()
        for _ in 0..<count {
            let size = try r.int()
            guard size > 0 else { break }
            strings.append(try r.opaque())
        }
    } catch { return 0 }
    guard let list = ResultStorage.current.allocate((strings.count + 1) * MemoryLayout<COwnedText?>.stride)?
        .bindMemory(to: COwnedText?.self, capacity: strings.count + 1) else { return 0 }
    for (i, s) in strings.enumerated() { list[i] = copy(s) }
    list[strings.count] = nil
    result.pointee = list
    return Int32(strings.count)
}
