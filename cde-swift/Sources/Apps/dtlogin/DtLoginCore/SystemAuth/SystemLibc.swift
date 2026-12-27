// Порт на dtlogin/sysauth.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

enum SystemLibc {
    typealias GetSpnam = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
    typealias Crypt = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>)
        -> UnsafeMutablePointer<CChar>?

    static let getspnam: GetSpnam? = lookup("getspnam", libraries: [])
    static let crypt: Crypt? = lookup("crypt", libraries: ["libcrypt.so.1", "libcrypt.so.2", "libcrypt.so.5", "libcrypt.so"])

    private static func lookup<T>(_ symbol: String, libraries: [String]) -> T? {
        var handles: [UnsafeMutableRawPointer?] = [dlopen(nil, RTLD_NOW)]
        for lib in libraries { handles.append(dlopen(lib, RTLD_NOW)) }
        for case let handle? in handles {
            if let sym = dlsym(handle, symbol) { return unsafeBitCast(sym, to: T.self) }
        }
        return nil
    }

    /// sp_pwdp е вторият указател в struct spwd (след sp_namp).
    static func shadowPassword(_ name: String) -> String? {
        guard let f = getspnam, let raw = f(name) else { return nil }
        let offset = MemoryLayout<UnsafeMutablePointer<CChar>?>.stride
        guard let p = raw.load(fromByteOffset: offset, as: UnsafeMutablePointer<CChar>?.self)
        else { return nil }
        return String(cString: p)
    }
}
