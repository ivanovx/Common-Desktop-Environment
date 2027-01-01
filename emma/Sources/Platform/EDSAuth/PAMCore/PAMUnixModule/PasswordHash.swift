// Модулът `unix`: парола, срок на акаунта и смяна на парола по /etc/shadow.
// Пренесен от libs/pam/pam_modules/unix за Linux. Няма NIS и NIS+: такива
// потребители се виждат през NSS, но паролата им не се сменя оттук.

import CLogin
import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

enum PasswordHash {
    private typealias Crypt = @convention(c) (PAMCString, PAMCString) -> UnsafeMutablePointer<CChar>?
    private typealias Gensalt = @convention(c) (PAMCString?, UInt, PAMCString?, Int32) -> UnsafeMutablePointer<CChar>?

    /// libcrypt се отваря при нужда, за да не иска пакета си при компилация.
    private static func symbol<T>(_ name: String) -> T? {
        for library in ["libcrypt.so.1", "libcrypt.so.2", "libcrypt.so.5", "libcrypt.so"] {
            if let handle = dlopen(library, RTLD_NOW), let address = dlsym(handle, name) {
                return unsafeBitCast(address, to: T.self)
            }
        }
        return dlsym(nil, name).map { unsafeBitCast($0, to: T.self) }
    }
    private static let crypt: Crypt? = symbol("crypt")
    private static let gensalt: Gensalt? = symbol("crypt_gensalt")

    static func matches(_ password: String, hash: String) -> Bool {
        // Заключените пароли започват с '!' или '*' и не са хеш на нищо.
        guard !hash.isEmpty, hash.first != "!", hash.first != "*",
              let crypt, let result = crypt(password, hash) else { return false }
        let computed = UnsafeBufferPointer(start: result, count: strlen(result))
        let expected = Array(hash.utf8)
        guard computed.count == expected.count else { return false }
        var difference: UInt8 = 0
        for index in expected.indices { difference |= UInt8(bitPattern: computed[index]) ^ expected[index] }
        return difference == 0
    }

    /// Нов хеш по подразбиращия се метод на libcrypt (yescrypt), иначе SHA-512.
    static func make(_ password: String) -> String? {
        guard let crypt else { return nil }
        let salt: String
        if let gensalt, let made = gensalt(nil, 0, nil, 0) {
            salt = String(cString: made)
        } else {
            let alphabet = Array("./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
            var random = SystemRandomNumberGenerator()
            salt = "$6$" + String((0..<16).map { _ in alphabet.randomElement(using: &random)! }) + "$"
        }
        guard let result = crypt(password, salt) else { return nil }
        let hash = String(cString: result)
        return hash.hasPrefix("*") ? nil : hash
    }
}
