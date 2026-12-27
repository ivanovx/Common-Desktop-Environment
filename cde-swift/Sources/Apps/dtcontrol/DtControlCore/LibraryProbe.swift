import DtPanelCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Asks a shared library for its version, by opening it.
public struct LibraryProbe: Sendable {
    public let name: String
    let files: [String]
    let read: @Sendable (UnsafeMutableRawPointer) -> String?

    public func version() -> String? {
        for file in files {
            guard let handle = dlopen(file, RTLD_LAZY | RTLD_LOCAL) else { continue }
            defer { dlclose(handle) }
            if let version = read(handle) { return version }
        }
        return nil
    }

    private static func symbol<T>(_ handle: UnsafeMutableRawPointer, _ name: String, as type: T.Type) -> T? {
        dlsym(handle, name).map { unsafeBitCast($0, to: type) }
    }

    private static func string(_ handle: UnsafeMutableRawPointer, _ function: String) -> String? {
        typealias Function = @convention(c) () -> UnsafePointer<CChar>?
        return symbol(handle, function, as: Function.self).flatMap { $0() }.map { String(cString: $0) }
    }

    private static func integer(_ handle: UnsafeMutableRawPointer, _ variable: String) -> Int? {
        dlsym(handle, variable).map { Int($0.assumingMemoryBound(to: Int32.self).pointee) }
    }

    /// 21400 as "2.14.0", for fontconfig's encoding.
    public static func dotted(_ value: Int, _ divisors: [Int] = [10000, 100]) -> String {
        var parts: [Int] = [], rest = value
        for divisor in divisors {
            parts.append(rest / divisor)
            rest %= divisor
        }
        return (parts + [rest]).map(String.init).joined(separator: ".")
    }

    public static let all: [LibraryProbe] = [
        LibraryProbe(name: "Motif (libXm)", files: ["libXm.so.4", "libXm.so"]) { handle in
            // xmUseVersion is 1000 * major + minor: 2003 for 2.3.
            integer(handle, "xmUseVersion").map { "\($0 / 1000).\($0 % 1000)" }
        },
        LibraryProbe(name: "Xlib (libX11)", files: ["libX11.so.6", "libX11.so"]) { _ in "installed" },
        LibraryProbe(name: "Xpm", files: ["libXpm.so.4", "libXpm.so"]) { handle in
            typealias Function = @convention(c) () -> Int32
            return symbol(handle, "XpmLibraryVersion", as: Function.self).map {
                // 30411 is 3.4k: major * 10000 + minor * 100 + patch letter.
                let value = Int($0()), patch = value % 100
                return "\(value / 10000).\(value / 100 % 100)" + (patch > 0 ? String(UnicodeScalar(UInt8(96 + min(patch, 26)))) : "")
            }
        },
        LibraryProbe(name: "cairo", files: ["libcairo.so.2", "libcairo.so"]) { string($0, "cairo_version_string") },
        LibraryProbe(name: "Pango", files: ["libpango-1.0.so.0", "libpango-1.0.so"]) { string($0, "pango_version_string") },
        LibraryProbe(name: "librsvg", files: ["librsvg-2.so.2", "librsvg-2.so"]) { handle in
            guard let major = integer(handle, "rsvg_major_version"), let minor = integer(handle, "rsvg_minor_version"),
                  let micro = integer(handle, "rsvg_micro_version") else { return nil }
            return "\(major).\(minor).\(micro)"
        },
        LibraryProbe(name: "fontconfig", files: ["libfontconfig.so.1", "libfontconfig.so"]) { handle in
            typealias Function = @convention(c) () -> Int32
            return symbol(handle, "FcGetVersion", as: Function.self).map { dotted(Int($0())) }
        },
        LibraryProbe(name: "FreeType", files: ["libfreetype.so.6", "libfreetype.so"]) { handle in
            typealias Initialize = @convention(c) (UnsafeMutablePointer<OpaquePointer?>) -> Int32
            typealias Done = @convention(c) (OpaquePointer?) -> Int32
            typealias Version = @convention(c) (OpaquePointer?, UnsafeMutablePointer<Int32>,
                                                 UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Void
            guard let initialize = symbol(handle, "FT_Init_FreeType", as: Initialize.self),
                  let done = symbol(handle, "FT_Done_FreeType", as: Done.self),
                  let version = symbol(handle, "FT_Library_Version", as: Version.self) else { return nil }
            var library: OpaquePointer?
            guard initialize(&library) == 0 else { return nil }
            defer { _ = done(library) }
            var major: Int32 = 0, minor: Int32 = 0, patch: Int32 = 0
            version(library, &major, &minor, &patch)
            return "\(major).\(minor).\(patch)"
        },
        LibraryProbe(name: "D-Bus (libdbus)", files: ["libdbus-1.so.3", "libdbus-1.so"]) { handle in
            typealias Function = @convention(c) (UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>,
                                                 UnsafeMutablePointer<Int32>) -> Void
            guard let function = symbol(handle, "dbus_get_version", as: Function.self) else { return nil }
            var major: Int32 = 0, minor: Int32 = 0, micro: Int32 = 0
            function(&major, &minor, &micro)
            return "\(major).\(minor).\(micro)"
        },
        LibraryProbe(name: "PAM", files: ["libpam.so.0", "libpam.so.6", "libpam.so"]) { _ in "installed" },
        LibraryProbe(name: "C library", files: ["libc.so.6", "libc.so.7", "libc.so"]) { handle in
            string(handle, "gnu_get_libc_version").map { "glibc " + $0 }
                ?? Sysctl.string("kern.osrelease").map { "FreeBSD libc " + $0 } ?? "installed"
        },
        LibraryProbe(name: "Swift runtime", files: ["libswiftCore.so"]) { _ in "Swift " + SystemInfo.swiftVersion },
    ]
}
