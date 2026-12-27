import CPAM
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Намира модулите от конфигурацията: файл на диска или вграден Swift модул.
///
/// `swift:име` винаги е вграденият. Иначе файлът има предимство, а вграденият
/// замества липсващ файл (например CDE пътищата `.../pam_unix.so.2.1`).
final class PAMModuleLoader: PAMModuleResolving {
    private let requireTrustedOwner: Bool
    private var libraries: [String: PAMNativeModule] = [:]

    init(requireTrustedOwner: Bool) { self.requireTrustedOwner = requireTrustedOwner }

    func module(for entry: PAMConfigEntry) throws -> PAMModule {
        if entry.modulePath.hasPrefix("swift:") {
            if let module = PAMBuiltinModules.named(String(entry.modulePath.dropFirst(6))) { return module }
            logToSystem(LOG_ERR, "no built-in module \(entry.modulePath)")
            throw PAMStatus.moduleUnknown
        }
        if Self.loadsNativeModules, let path = Self.locate(entry.modulePath) {
            if let module = libraries[path] { return module }
            if requireTrustedOwner { try requireTrustedPath(path) }
            if let module = load(path) { return module }
        }
        if let module = PAMBuiltinModules.named(Self.shortName(entry.modulePath)) { return module }
        if !entry.quiet { logToSystem(LOG_ERR, "cannot load module \(entry.modulePath)") }
        throw PAMStatus.moduleUnknown
    }

    private func load(_ path: String) -> PAMNativeModule? {
        guard Self.symbolsAreOurs else {
            logToSystem(LOG_ERR, "the pam_* functions of this program do not come from pam-swift; not loading \(path)")
            return nil
        }
        guard let library = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            logToSystem(LOG_ERR, dlerror().map { String(cString: $0) } ?? "cannot open \(path)")
            return nil
        }
        let module = PAMNativeModule(library: library)
        libraries[path] = module
        return module
    }

    func unload() {
        for module in libraries.values { dlclose(module.library) }
        libraries = [:]
    }

    /// Модулите на Linux-PAM са свързани с libpam.so.0, а pam_handle_t на двете
    /// библиотеки е различен. Безопасни са само ако глобалните pam_* символи
    /// на процеса са нашите.
    static let symbolsAreOurs = cpam_symbols_are_ours() != 0

    /// Модулите на OpenPAM (BSD) имат друг pam_handle_t и други номера на
    /// грешките: там работят само вградените.
    #if os(Linux)
    static let loadsNativeModules = true
    #else
    static let loadsNativeModules = false
    #endif

    private static let directories: [String] = {
        var found: [String] = []
        for root in ["/usr/lib", "/lib"] {
            guard let stream = opendir(root) else { continue }
            defer { closedir(stream) }
            while let entry = readdir(stream) {
                let name = withUnsafePointer(to: &entry.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
                }
                // Само архитектурата на процеса: /usr/lib/x86_64-linux-gnu.
                if name.hasSuffix("-linux-gnu") || name.hasSuffix("-linux-musl") { found.append("\(root)/\(name)/security") }
            }
        }
        found += ["/usr/lib64/security", "/lib64/security", "/usr/lib/security", "/lib/security"]
        return found + cdeInstallationTops.map { $0 + "/lib/security" }
    }()

    static func locate(_ name: String) -> String? {
        if name.hasPrefix("/") { return fileExists(name) ? name : nil }
        guard !name.contains("/") else { return nil }
        return directories.lazy.map { $0 + "/" + name }.first(where: fileExists)
    }

    /// "/usr/dt/lib/security/pam_unix.so.2.1" -> "unix"
    static func shortName(_ path: String) -> String {
        var name = path[...]
        if let slash = name.lastIndex(of: "/") { name = name[name.index(after: slash)...] }
        if name.hasPrefix("pam_") { name = name.dropFirst(4) }
        return String(name.prefix { $0 != "." })
    }
}

final class PAMNativeModule: PAMModule {
    private typealias Function = @convention(c) (
        OpaquePointer, Int32, Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32

    let library: UnsafeMutableRawPointer

    init(library: UnsafeMutableRawPointer) { self.library = library }

    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus {
        let symbol: String
        switch operation {
        case .authenticate: symbol = "pam_sm_authenticate"
        case .setCredentials: symbol = "pam_sm_setcred"
        case .accountManagement: symbol = "pam_sm_acct_mgmt"
        case .openSession: symbol = "pam_sm_open_session"
        case .closeSession: symbol = "pam_sm_close_session"
        case .preliminaryPasswordChange, .updatePassword: symbol = "pam_sm_chauthtok"
        }
        guard let address = dlsym(library, symbol) else {
            transaction.log(LOG_ERR, "module does not define \(symbol)")
            return .moduleUnknown
        }
        let buffers = arguments.map { PAMBuffer($0) }
        var argv: [UnsafeMutablePointer<CChar>?] = buffers.map(\.pointer) + [nil]
        let result = withExtendedLifetime(buffers) {
            unsafeBitCast(address, to: Function.self)(transaction.handle, flags, Int32(arguments.count), &argv)
        }
        return PAMStatus(rawValue: result) ?? .permissionDenied
    }
}
