// Порт на dtlogin/access.c: файл за контрол на достъпа до XDMCP
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Формат на файла (както в xdm):
//   дисплей  [хост ...]       дисплей: име, шаблон с * и ?, !отрицание или %псевдоним
//   %псевдоним  хост ...      хост: име, %псевдоним, CHOOSER или BROADCAST
// Редът свършва с нов ред; "\" в края (след интервал) го продължава; '#' е коментар.
//
// РАЗЛИКИ ОТ C:
//  - ПОПРАВКА: нерезолвиращо се име на дисплей в C прекъсваше четенето на
//    ЦЕЛИЯ файл (ReadDisplayEntry връщаше NULL). Тук редът се пропуска
//    (хостовете му се прочитат и изхвърлят) и четенето продължава.
//  - ПОПРАВКА: думите нямат граница от 256 байта (в C: препълване на буфер).
//  - getLocalAddress() се помни (в C никога не вдигаше флага и течеше памет);
//    ако локалното име не се резолвира, адресът е празен.
//  - Съобщението "display unknown" е поправено (в каталога и двете %1$2s бяха
//    името на файла).
//  - gethostbyname -> getaddrinfo (само IPv4); BYPASSLOGIN, DECnet и FamilyLocal
//    за непознат тип адрес не са портнати. NameToNetworkAddress/HostnameToNetworkAddress
//    бяха нужни само на BYPASSLOGIN.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: резолвър

public protocol HostAddressResolver {
    func ipv4Address(ofHost name: String) -> [UInt8]?
}

public struct SystemHostAddressResolver: HostAddressResolver {
    public init() {}
    public func ipv4Address(ofHost name: String) -> [UInt8]? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = xdmSockStream
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(name, nil, &hints, &result) == 0, let first = result else { return nil }
        defer { freeaddrinfo(result) }
        guard let sa = first.pointee.ai_addr else { return nil }
        let sin = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        return withUnsafeBytes(of: sin.sin_addr) { Array($0) }
    }
}

// MARK: данни

public enum AccessHost: Equatable {
    case alias(String)        // "%име"
    case address([UInt8])
    case broadcast
}

public struct AccessEntry: Equatable {
    public enum Matcher: Equatable {
        case alias(String)                       // "%име"
        case pattern(String)                     // съдържа * или ?
        case address(type: UInt16, address: [UInt8])
    }
    public var matcher: Matcher
    public var notAllowed = false
    public var chooser = false
    public var hosts: [AccessHost] = []
}

// MARK: лексер (ReadWord)

struct AccessLexer {
    private let bytes: [UInt8]
    private var pos = 0
    private var nextIsEOF = false

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    private mutating func getc() -> Int {
        guard pos < bytes.count else { return -1 }
        defer { pos += 1 }
        return Int(bytes[pos])
    }
    private mutating func ungetc(_ c: Int) { if c != -1 { pos -= 1 } }

    private static let hash = Int(UInt8(ascii: "#")), newline = 10
    private static let space = 32, tab = 9, backslash = Int(UInt8(ascii: "\\"))

    /// ReadWord. С eofAtEOL краят на реда завършва списъка (nil).
    mutating func readWord(eofAtEOL: Bool) -> String? {
        if nextIsEOF { nextIsEOF = false; return nil }
        var word: [UInt8] = []
        var quoted = false

        while true {
            var c = getc()
            var atLineEnd = (c == Self.newline || c == -1)

            if c == Self.hash {
                if quoted {
                    word.append(UInt8(c)); quoted = false; continue
                }
                repeat { c = getc() } while c != -1 && c != Self.newline
                atLineEnd = true
            }

            if atLineEnd {
                if c == -1 || (eofAtEOL && !quoted) {
                    ungetc(c)
                    if word.isEmpty { return nil }
                    nextIsEOF = true
                    return String(decoding: word, as: UTF8.self)
                }
            }
            if atLineEnd || c == Self.space || c == Self.tab {
                if !word.isEmpty {
                    ungetc(c)
                    return String(decoding: word, as: UTF8.self)
                }
                quoted = false
                continue
            }
            if c == Self.backslash && !quoted { quoted = true; continue }

            word.append(UInt8(c))
            quoted = false
        }
    }
}

// MARK: шаблони

public enum PatternMatcher {
    /// patternMatch: * (всеки низ), ? (един знак), \ (екраниране).
    /// Точен превод на C функцията, включително особеността, че след '*'
    /// търсенето започва от текущия знак и не успява в края на низа
    /// ("ab" не съвпада с "ab**").
    public static func match(_ string: String?, _ pattern: String) -> Bool {
        match(Array((string ?? "").utf8), 0, Array(pattern.utf8), 0)
    }

    private static func at(_ a: [UInt8], _ i: Int) -> UInt8 { i >= 0 && i < a.count ? a[i] : 0 }

    private static func match(_ s: [UInt8], _ start: Int, _ p: [UInt8], _ patStart: Int) -> Bool {
        var si = start, pi = patStart
        let star = UInt8(ascii: "*"), question = UInt8(ascii: "?"), backslash = UInt8(ascii: "\\")
        while true {
            let sc = at(s, si); si += 1
            var pc = at(p, pi); pi += 1
            switch pc {
            case star:
                if at(p, pi) == 0 { return true }
                si -= 1
                while at(s, si) != 0 {
                    if match(s, si, p, pi) { return true }
                    si += 1
                }
                return false
            case question:
                if sc == 0 { return false }
            case 0:
                return sc == 0
            default:
                if pc == backslash { pc = at(p, pi); pi += 1 }
                if pc != sc { return false }
            }
        }
    }
}

// MARK: базата

public final class AccessControl: XdmcpAccess {
    public var accessFile: String?
    public private(set) var database: [AccessEntry] = []
    public let registry: IndirectRegistry
    /// NetworkAddressToHostname (XdmcpService) за шаблоните
    public var clientHostname: (UInt16, [UInt8]) -> String? = { _, _ in nil }

    private let addressResolver: HostAddressResolver
    private let localHostname: String
    private let logger: Logger
    private var cachedLocalAddress: [UInt8]?

    public static let maxDepth = 32
    private static let broadcastBytes = Array("BROADCAST".utf8)

    public init(accessFile: String?, addressResolver: HostAddressResolver = SystemHostAddressResolver(),
                localHostname: String = LocalHost.name, registry: IndirectRegistry? = nil,
                logger: Logger = .shared) {
        self.accessFile = accessFile
        self.addressResolver = addressResolver
        self.localHostname = localHostname
        self.logger = logger
        self.registry = registry ?? IndirectRegistry(logger: logger)
    }

    /// getLocalAddress
    public var localAddress: [UInt8] {
        if let a = cachedLocalAddress { return a }
        if let a = addressResolver.ipv4Address(ofHost: localHostname) {
            cachedLocalAddress = a
            return a
        }
        return []
    }

    // MARK: четене

    private var accessFileName: String { accessFile ?? "" }

    private enum DisplayRead { case entry(AccessEntry), skipped }

    private func readDisplayEntry(_ lex: inout AccessLexer) -> DisplayRead? {
        guard var word = lex.readWord(eofAtEOL: false) else { return nil }

        var entry: AccessEntry
        var skipped = false
        if word.hasPrefix("%") {
            entry = AccessEntry(matcher: .alias(word))
        } else {
            var notAllowed = false
            if word.hasPrefix("!") { notAllowed = true; word.removeFirst() }

            if word.contains("?") || word.contains("*") {
                entry = AccessEntry(matcher: .pattern(word))
            } else if let address = addressResolver.ipv4Address(ofHost: word) {
                entry = AccessEntry(matcher: .address(type: UInt16(XFamily.internet), address: address))
            } else {
                logger.error(MessageFormat.format(
                    logger.messages.message(set: 4, number: 3,
                        default: "Access file %1$s, display %2$s unknown\n"),
                    [accessFileName, word]))
                entry = AccessEntry(matcher: .pattern(word))
                skipped = true
            }
            entry.notAllowed = notAllowed
        }

        while let host = readHostToken(&lex) {
            switch host {
            case .chooser: entry.chooser = true
            case .host(let h): entry.hosts.append(h)
            }
        }
        return skipped ? .skipped : .entry(entry)
    }

    private enum HostToken { case chooser, host(AccessHost) }

    /// ReadHostEntry с различаване на CHOOSER (в C: HOST_CHOOSER)
    private func readHostToken(_ lex: inout AccessLexer) -> HostToken? {
        while true {
            guard let word = lex.readWord(eofAtEOL: true) else { return nil }
            if word.hasPrefix("%") { return .host(.alias(word)) }
            if word == "CHOOSER" { return .chooser }
            if word == "BROADCAST" { return .host(.broadcast) }
            guard let address = addressResolver.ipv4Address(ofHost: word) else {
                logger.debug("No such host \(word)\n")
                logger.error(MessageFormat.format(
                    logger.messages.message(set: 4, number: 1,
                        default: "Access file \"%1$s\", host \"%2$s\" not found\n"),
                    [accessFileName, word]))
                continue
            }
            return .host(.address(address))
        }
    }

    /// ScanAccessDatabase: false, ако файлът е зададен, но не може да се отвори.
    @discardableResult
    public func scan() -> Bool {
        database = []
        guard let path = accessFile, !path.isEmpty else { return true }
        guard let bytes = readFileBytes(path) else {
            logger.error(MessageFormat.format(
                logger.messages.message(set: 4, number: 4,
                    default: "Cannot open access control file %1$s, no XDMCP requests will be granted\n"),
                [path]))
            return false
        }
        load(bytes)
        return true
    }

    /// ReadAccessDatabase (отделно за тестове)
    func load(_ bytes: [UInt8]) {
        var lex = AccessLexer(bytes)
        var result: [AccessEntry] = []
        while let read = readDisplayEntry(&lex) {
            if case .entry(let entry) = read { result.append(entry) }
        }
        database = result
    }

    // MARK: съвпадение

    /// Първият запис, който пасва на клиента и чийто списък с хостове е
    /// празен (hostsWanted == false) или не е (true).
    private func firstMatching(address: [UInt8], type: UInt16, hostsWanted: Bool) -> AccessEntry? {
        var name: String??
        func clientName() -> String? {
            if let cached = name { return cached }
            let n = clientHostname(type, address)
            name = .some(n)
            return n
        }

        for e in database {
            if e.hosts.isEmpty == hostsWanted { continue }
            switch e.matcher {
            case .alias:
                continue
            case .pattern(let pattern):
                if !PatternMatcher.match(clientName(), pattern) { continue }
            case .address(let t, let a):
                if t != type || a != address { continue }
            }
            return e
        }
        return nil
    }

    // MARK: списъци с хостове

    private func scanHostList(_ hosts: [AccessHost], address: [UInt8], type: UInt16,
                              depth: Int, broadcast: Bool,
                              _ body: (UInt16, [UInt8]) -> Void) -> Bool {
        var haveLocalhost = false
        for h in hosts {
            switch h {
            case .alias(let alias):
                if indirectAlias(alias, address: address, type: type, depth: depth,
                                 broadcast: broadcast, body) {
                    haveLocalhost = true
                }
            case .address(let a):
                if a == localAddress { haveLocalhost = true } else { body(type, a) }
            case .broadcast:
                if broadcast { body(type, Self.broadcastBytes) }
            }
        }
        return haveLocalhost
    }

    private func indirectAlias(_ alias: String, address: [UInt8], type: UInt16, depth: Int,
                               broadcast: Bool, _ body: (UInt16, [UInt8]) -> Void) -> Bool {
        if depth == Self.maxDepth { return false }
        var haveLocalhost = false
        for e in database {
            guard case .alias(let name) = e.matcher, PatternMatcher.match(alias, name) else { continue }
            if scanHostList(e.hosts, address: address, type: type, depth: depth + 1,
                            broadcast: broadcast, body) {
                haveLocalhost = true
            }
        }
        return haveLocalhost
    }

    // MARK: XdmcpAccess

    public func rememberIndirectClient(address: [UInt8], connectionType: UInt16) {
        registry.remember(client: address, type: connectionType)
    }
    public func forgetIndirectClient(address: [UInt8], connectionType: UInt16) {
        registry.forget(client: address, type: connectionType)
    }
    public func isIndirectClient(address: [UInt8], connectionType: UInt16) -> Bool {
        registry.isIndirect(client: address, type: connectionType)
    }

    /// ForEachMatchingIndirectHost
    public func forEachMatchingIndirectHost(address: [UInt8], connectionType: UInt16,
                                            _ body: (UInt16, [UInt8]) -> Void) -> Bool {
        guard let d = firstMatching(address: address, type: connectionType, hostsWanted: true),
              !d.notAllowed else { return false }

        if d.chooser {
            let choice = registry.indirectChoice(client: address, type: connectionType)
            if let c = choice, c != localAddress {
                body(connectionType, c)
                return false
            }
            return true
        }
        return scanHostList(d.hosts, address: address, type: connectionType, depth: 0,
                            broadcast: false, body)
    }

    /// UseChooser
    public func useChooser(address: [UInt8], connectionType: UInt16) -> Bool {
        guard let d = firstMatching(address: address, type: connectionType, hostsWanted: true),
              !d.notAllowed else { return false }
        return d.chooser && registry.indirectChoice(client: address, type: connectionType) == nil
    }

    /// ForEachChooserHost
    public func forEachChooserHost(address: [UInt8], connectionType: UInt16,
                                   _ body: (UInt16, [UInt8]) -> Void) {
        guard let d = firstMatching(address: address, type: connectionType, hostsWanted: true),
              !d.notAllowed, d.chooser else { return }
        if scanHostList(d.hosts, address: address, type: connectionType, depth: 0,
                        broadcast: true, body) {
            body(connectionType, localAddress)
        }
    }

    /// AcceptableDisplayAddress. `opcode` е XdmcpOpcode.rawValue.
    public func acceptableDisplayAddress(address: [UInt8], connectionType: UInt16,
                                         opcode: Int) -> Bool {
        guard let file = accessFile, !file.isEmpty else { return true }
        if opcode == Int(XdmcpOpcode.indirectQuery.rawValue) { return true }
        guard let d = firstMatching(address: address, type: connectionType, hostsWanted: false)
        else { return false }
        return !d.notAllowed
    }
}
