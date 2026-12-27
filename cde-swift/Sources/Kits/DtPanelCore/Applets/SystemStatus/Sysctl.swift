import Foundation

/// sysctl(3) by name, found at run time: the same code builds where the
/// C library has no sysctl (Linux) and answers nil there.
public enum Sysctl {
    private typealias Function = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer?,
                                                 UnsafeMutablePointer<Int>, UnsafeRawPointer?, Int) -> Int32
    nonisolated(unsafe) private static let function: Function? = dlsym(dlopen(nil, RTLD_LAZY), "sysctlbyname")
        .map { unsafeBitCast($0, to: Function.self) }

    public static func data(_ name: String) -> [UInt8]? {
        guard let function else { return nil }
        var size = 0
        guard function(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard bytes.withUnsafeMutableBytes({ function(name, $0.baseAddress, &size, nil, 0) }) == 0 else { return nil }
        return Array(bytes.prefix(size))
    }

    public static func string(_ name: String) -> String? {
        data(name).map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// An int, long or quad value.
    public static func integer(_ name: String) -> Int? {
        guard let bytes = data(name) else { return nil }
        switch bytes.count {
        case 4: return Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        case 8: return Int(bytes.withUnsafeBytes { $0.loadUnaligned(as: Int64.self) })
        default: return nil
        }
    }
}
