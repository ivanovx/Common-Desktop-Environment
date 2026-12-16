// Порт на dtlogin/policy.c
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// ARRAY8 от XDMCP е тук просто [UInt8]. Зависимостите към други модули
// (auth.c, access.c, xdmauth.c) се подават като closure, докато и те не са портнати.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public typealias Array8 = [UInt8]

public struct XdmcpPolicy {
    private struct AuthPair {
        let authentication: Array8
        let authorization: Array8
    }

    private static let xdmAuthentication = Array("XDM-AUTHENTICATION-1".utf8) // 20 байта
    private static let xdmAuthorization  = Array("XDM-AUTHORIZATION-1".utf8)  // 19 байта

    private let table: [AuthPair]

    /// Заменя ValidAuthorization() от auth.c
    private let isValidAuthorization: (Array8) -> Bool
    /// Заменя AcceptableDisplayAddress() от access.c
    private let acceptableDisplayAddress: (_ addr: Array8, _ connectionType: UInt16, _ opcode: Int) -> Bool
    /// Заменя XdmCheckAuthentication() от xdmauth.c
    private let xdmCheckAuthentication: (_ pdpy: ProtoDisplay, _ displayID: Array8, _ name: Array8, _ data: Array8) -> Bool

    /// Адресът 127.0.0.1, който избор на връзка пропуска.
    private let loopback: Array8 = [127, 0, 0, 1]

    public init(
        supportsXdmAuth: Bool,
        isValidAuthorization: @escaping (Array8) -> Bool,
        acceptableDisplayAddress: @escaping (Array8, UInt16, Int) -> Bool,
        xdmCheckAuthentication: @escaping (ProtoDisplay, Array8, Array8, Array8) -> Bool = { _, _, _, _ in true }
    ) {
        self.table = supportsXdmAuth
            ? [AuthPair(authentication: Self.xdmAuthentication,
                        authorization: Self.xdmAuthorization)]
            : []
        self.isValidAuthorization = isValidAuthorization
        self.acceptableDisplayAddress = acceptableDisplayAddress
        self.xdmCheckAuthentication = xdmCheckAuthentication
    }

    /// ChooseAuthentication: първото предложено име, което поддържаме.
    /// Празен масив значи "без автентикация".
    public func chooseAuthentication(_ names: [Array8]) -> Array8 {
        for name in names where table.contains(where: { $0.authentication == name }) {
            return name
        }
        return []
    }

    /// CheckAuthentication
    public func checkAuthentication(pdpy: ProtoDisplay, displayID: Array8, name: Array8, data: Array8) -> Bool {
        if !table.isEmpty, !name.isEmpty, name.starts(with: Self.xdmAuthentication) {
            return xdmCheckAuthentication(pdpy, displayID, name, data)
        }
        return true
    }

    /// SelectAuthorizationTypeIndex: -1 ако нищо не става.
    public func selectAuthorizationTypeIndex(
        authenticationName: Array8,
        authorizationNames: [Array8]
    ) -> Int {
        if let pair = table.first(where: { $0.authentication == authenticationName }),
           let i = authorizationNames.firstIndex(of: pair.authorization) {
            return i
        }
        return authorizationNames.firstIndex(where: isValidAuthorization) ?? -1
    }

    /// Willing: (разрешено, статус текст). Статусът е най-много 255 байта, както в C.
    public func willing(
        addr: Array8,
        connectionType: UInt16,
        opcode: Int
    ) -> (accepted: Bool, status: String) {
        let ok = acceptableDisplayAddress(addr, connectionType, opcode)
        let text = ok ? Self.willingMessage() : "Display not authorized to connect"
        return (ok, String(text.prefix(255)))
    }

    /// Accept: политиката не връща нищо (nil), както в C.
    public func accept(displayNumber: UInt16) -> Array8? { nil }

    /// SelectConnectionTypeIndex: първият адрес, различен от 127.0.0.1.
    /// Ако всички са loopback, връща броя им (както C версията).
    public func selectConnectionTypeIndex(connectionAddresses: [Array8]) -> Int {
        connectionAddresses.firstIndex(where: { $0 != loopback }) ?? connectionAddresses.count
    }

    /// WillingMsg: вместо system("uptime | awk ... > /tmp/...") чете load average
    /// директно с getloadavg(). Няма shell, няма временен файл.
    static func willingMessage() -> String {
        var load = [Double](repeating: 0, count: 3)
        guard getloadavg(&load, 3) == 3 else { return "Willing to Manage" }
        func f(_ d: Double) -> String {
            let hundredths = Int((d * 100).rounded())
            let frac = hundredths % 100
            return "\(hundredths / 100)." + (frac < 10 ? "0" : "") + "\(frac)"
        }
        return "Willing to Manage  load: \(f(load[0])), \(f(load[1])), \(f(load[2]))"
    }
}
