@testable import DtBuildCore
import Foundation
import XCTest

final class SharedLibrariesTests: XCTestCase {
    /// A minimal ELF64 file: one PT_LOAD of the whole file at 0x1000, one PT_DYNAMIC.
    private func elf(needed: [String], runPath: String?) -> Data {
        var strings: [UInt8] = [0], dynamic: [(Int, Int)] = []
        func add(_ s: String) -> Int {
            defer { strings += Array(s.utf8) + [0] }
            return strings.count
        }
        for name in needed { dynamic.append((1, add(name))) }
        if let runPath { dynamic.append((29, add(runPath))) }
        let dynamicAt = 64 + 2 * 56, stringsAt = dynamicAt + (dynamic.count + 2) * 16
        dynamic += [(5, 0x1000 + stringsAt), (0, 0)]
        let total = stringsAt + strings.count

        func le(_ v: Int, _ size: Int) -> [UInt8] { (0..<size).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
        func header(_ type: Int, _ offset: Int, _ size: Int) -> [UInt8] {
            le(type, 4) + le(0, 4) + le(offset, 8) + le(0x1000 + offset, 8) + le(0x1000 + offset, 8)
                + le(size, 8) + le(size, 8) + le(8, 8)
        }
        var out: [UInt8] = [0x7f, 0x45, 0x4c, 0x46, 2, 1] + [UInt8](repeating: 0, count: 58)
        out.replaceSubrange(32..<40, with: le(64, 8))
        out.replaceSubrange(54..<58, with: le(56, 2) + le(2, 2))
        out += header(1, 0, total) + header(2, dynamicAt, dynamic.count * 16)
        for (tag, value) in dynamic { out += le(tag, 8) + le(value, 8) }
        return Data(out + strings)
    }

    func testReadsNeededAndRunPath() throws {
        let file = try XCTUnwrap(ELFDynamic(elf(needed: ["libA.so", "libc.so.6"], runPath: "$ORIGIN/../lib")))
        XCTAssertEqual(file.needed, ["libA.so", "libc.so.6"])
        XCTAssertEqual(file.runPath, "$ORIGIN/../lib")
        XCTAssertNil(ELFDynamic(elf(needed: [], runPath: nil))?.runPath)
    }

    func testRejectsOtherAndCutFiles() {
        XCTAssertNil(ELFDynamic(Data("#!/bin/sh\n".utf8)))
        let whole = elf(needed: ["libA.so"], runPath: "x")
        for length in 0..<whole.count { _ = ELFDynamic(whole.prefix(length)) }  // must not trap
        XCTAssertNil(ELFDynamic(whole.prefix(100)))
    }

    func testFollowsLibrariesAndLeavesOutTheSystems() throws {
        let dir = NSTemporaryDirectory() + "dtbuild-elf-\(getpid())"
        try FileManager.default.createDirectory(atPath: dir + "/lib", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        func put(_ name: String, _ needed: [String]) throws {
            try elf(needed: needed, runPath: nil).write(to: URL(fileURLWithPath: dir + "/" + name))
        }
        try put("program", ["libFoundation.so", "libc.so.6"])
        try put("lib/libFoundation.so", ["libICU.so", "libswiftCore.so"])
        try put("lib/libICU.so", ["libFoundation.so"])  // a circle
        try put("lib/libswiftCore.so", ["libc.so.6"])
        try put("lib/libTesting.so", [])
        XCTAssertEqual(SwiftRuntime.libraries(for: [dir + "/program"], in: dir + "/lib"),
                       ["libFoundation.so", "libICU.so", "libswiftCore.so"])
    }

    func testRuntimeDirectory() {
        let info = Data(#"{"paths": {"runtimeLibraryPaths": ["/opt/swift/usr/lib/swift/linux"]}}"#.utf8)
        XCTAssertEqual(SwiftRuntime.directory(targetInfo: info), "/opt/swift/usr/lib/swift/linux")
        XCTAssertNil(SwiftRuntime.directory(targetInfo: Data("{}".utf8)))
    }
}
