// Порт на dtlogin/choose.c
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Съдържа: регистър на индиректните клиенти и изборите от chooser
// (RememberIndirectClient, ForgetIndirectClient, IsIndirectClient, IndirectChoice,
// RegisterIndirectChoice), ProcessChooserSocket, FormatChooserArgument и
// сглобяването на командата от RunChooser. Самото execve() и systemEnv() са в
// session.c (още не е портнат): тук се връщат готови argv и среда.
//
// РАЗЛИКИ ОТ C (всички са умишлени):
//  1. ПОПРАВКА НА ГРЕШКА: в CDE RegisterIndirectChoice връща 0, ако клиентът
//     вече не е в списъка с избори, но този списък никога не се пълни. Затова
//     изборът на chooser никога не се записваше и IndirectChoice() винаги
//     връщаше NULL. Тук е поведението на оригиналния XDM: нов запис, ако няма
//     такъв за клиента, иначе обновяване.
//     (Изборът важи 15 секунди и идва от процес на същия хост по TCP;
//     хост, който може да се свърже с chooser порта, може да подмени избора.)
//  2. ProcessChooserSocket чака клиента най-много 5 секунди (poll) вместо
//     да блокира главния цикъл безкрайно при връзка, която не праща нищо.
//  3. Няма буфер от 1024 байта за отговора на chooser: четем най-много 1024
//     със същата граница, но без препълване при ARRAY8.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: помощни

/// FormatBytes: малки шестнадесетични цифри.
public func hexString(_ bytes: [UInt8]) -> String {
    let digits = Array("0123456789abcdef")
    var out = ""
    out.reserveCapacity(bytes.count * 2)
    for b in bytes {
        out.append(digits[Int(b >> 4)])
        out.append(digits[Int(b & 0xF)])
    }
    return out
}

// MARK: регистър

public final class IndirectRegistry {
    private struct User { var client: [UInt8]; var type: UInt16 }
    private struct Choice { var client: [UInt8]; var type: UInt16; var choice: [UInt8]; var time: Int }

    private var users: [User] = []          // най-новият е първи
    private var choices: [Choice] = []
    public var now: () -> Int
    public var logger: Logger
    /// Колко секунди важи изборът на chooser.
    public static let choiceLifetime = 15

    public init(logger: Logger = .shared, now: @escaping () -> Int = { Int(time(nil)) }) {
        self.logger = logger
        self.now = now
    }

    // RememberIndirectClient
    @discardableResult
    public func remember(client: [UInt8], type: UInt16) -> Bool {
        if isIndirect(client: client, type: type) { return true }
        users.insert(User(client: client, type: type), at: 0)
        return true
    }

    // ForgetIndirectClient
    public func forget(client: [UInt8], type: UInt16) {
        if let i = users.firstIndex(where: { $0.client == client && $0.type == type }) {
            users.remove(at: i)
        }
    }

    // IsIndirectClient
    public func isIndirect(client: [UInt8], type: UInt16) -> Bool {
        users.contains { $0.client == client && $0.type == type }
    }

    /// IndirectChoice: изборът за клиента или nil; по пътя изхвърля изтеклите.
    public func indirectChoice(client: [UInt8], type: UInt16) -> [UInt8]? {
        let current = now()
        var i = 0
        while i < choices.count {
            if current - choices[i].time > IndirectRegistry.choiceLifetime {
                logger.debug("Timeout choice\n")
                choices.remove(at: i)
                continue
            }
            if choices[i].client == client && choices[i].type == type { return choices[i].choice }
            i += 1
        }
        return nil
    }

    /// RegisterIndirectChoice (поведението на XDM, виж бележка 1 по-горе).
    @discardableResult
    public func registerChoice(client: [UInt8], type: UInt16, choice: [UInt8]) -> Bool {
        logger.debug("Got indirect choice back (\(client.map(String.init).joined(separator: " ")))\n")
        let stamp = now()
        if let i = choices.firstIndex(where: { $0.client == client && $0.type == type }) {
            choices[i].choice = choice
            choices[i].time = stamp
        } else {
            choices.insert(Choice(client: client, type: type, choice: choice, time: stamp), at: 0)
        }
        logger.debug("choice=(\(choice.map(String.init).joined(separator: " ")))\n")
        return true
    }
}

// MARK: chooser сокет

public final class ChooserService {
    public let registry: IndirectRegistry
    private let logger: Logger
    /// Колко милисекунди чакаме клиента след accept().
    public var readTimeoutMs: Int32 = 5000

    public init(registry: IndirectRegistry, logger: Logger = .shared) {
        self.registry = registry
        self.logger = logger
    }

    /// ProcessChooserSocket: приема връзка и записва избора. false при грешка в accept().
    @discardableResult
    public func processChooserSocket(listenFd fd: Int32) -> Bool {
        logger.debug("Process chooser socket\n")
        let client = accept(fd, nil, nil)
        if client == -1 {
            logger.error("Cannot accept chooser connection\n")
            return false
        }
        defer { close(client) }
        logger.debug("Accepted \(client)\n")

        var pfd = pollfd(fd: client, events: Int16(POLLIN), revents: 0)
        guard poll(&pfd, 1, readTimeoutMs) > 0 else {
            logger.error("Choice response read error: timeout\n")
            return true
        }

        var buffer = [UInt8](repeating: 0, count: 1024)
        let n = buffer.withUnsafeMutableBytes { read(client, $0.baseAddress, $0.count) }
        logger.debug("Read returns \(n)\n")
        guard n > 0 else {
            logger.error("Choice response read error \(String(cString: strerror(errno)))\n")
            return true
        }

        var reader = XdmcpReader(Array(buffer[0..<n]))
        if let address = reader.readArray8(),
           let type = reader.readCard16(),
           let choice = reader.readArray8() {
            logger.debug("Read from chooser successfully\n")
            if !registry.registerChoice(client: address, type: type, choice: choice) {
                logger.debug("Invalid chooser reply\n")
            }
        }
        return true
    }
}

// MARK: команда за chooser (RunChooser)

public struct ChooserCommand: Equatable {
    public var argv: [String]
    public var environment: ProcessEnvironment
}

public enum ChooserLauncher {
    /// FormatChooserArgument: "<семейство 2B><порт 2B><адрес 4B>" в hex.
    public static func formatChooserArgument(chooserAddress: NetAddress?, localAddress: [UInt8],
                                             logger: Logger) -> String? {
        guard let chooser = chooserAddress else {
            logger.error("Cannot get return address for chooser socket\n")
            logger.debug("Cannot get chooser socket address\n")
            return nil
        }
        guard chooser.family == AF_INET else {
            logger.debug("Chooser family \(chooser.family) isn't known\n")
            return nil
        }
        guard chooser.port.count == 2, localAddress.count == 4 else { return nil }
        let family = Int(AF_INET)
        let bytes: [UInt8] = [UInt8(family >> 8), UInt8(family & 0xFF)] + chooser.port + localAddress
        return hexString(bytes)
    }

    /// Всичко от RunChooser() до execute(): аргументи и среда.
    /// `systemEnvironment` е резултатът на systemEnv() от session.c.
    /// nil, ако за дисплея няма зададена chooser програма.
    public static func makeCommand(
        display d: ManagedDisplay,
        access: AccessControl,
        chooserAddress: NetAddress?,
        systemEnvironment: ProcessEnvironment,
        languageList: String,
        logger: Logger = .shared
    ) -> ChooserCommand? {
        logger.debug("RunChooser \(d.name)\n")
        let r = d.resources
        guard let chooser = r.chooser, !chooser.isEmpty else { return nil }

        var args = ProcessEnvironment.parseArgs([], chooser)
        if let xdm = formatChooserArgument(chooserAddress: chooserAddress,
                                           localAddress: access.localAddress, logger: logger) {
            args = ProcessEnvironment.parseArgs(args, "-xdmaddress " + xdm)
        }
        args = ProcessEnvironment.parseArgs(args, "-clientaddress " + hexString(d.clientAddr))
        args = ProcessEnvironment.parseArgs(args, "-connectionType \(d.connectionType)")

        let broadcast = Array("BROADCAST".utf8)
        access.forEachChooserHost(address: d.clientAddr, connectionType: d.connectionType) { _, addr in
            // AddChooserHost
            if addr == broadcast {
                args = ProcessEnvironment.parseArgs(args, "BROADCAST")
            } else if addr.count * 2 + 1 <= 1024 {
                args = ProcessEnvironment.parseArgs(args, hexString(addr))
            }
        }

        var env = systemEnvironment
        if let v = r.authFile { env.set("XAUTHORITY", v) }
        if let v = r.pmSearchPath { env.set("XMICONSEARCHPATH", v) }
        if let v = r.bmSearchPath { env.set("XMICONBMSEARCHPATH", v) }
        if !d.language.isEmpty { env.set("LANG", d.language) }
        if let v = r.langList, !v.isEmpty {
            env.set("LANGLIST", v)
        } else if !languageList.isEmpty {
            env.set("LANGLIST", languageList)
        }
        if let v = r.setup { env.set("XSETUP", v) }
        env.set("DTXSERVERLOCATION", d.displayType.location == .local ? "local" : "remote")

        logger.debug("Running \(args.first ?? "")\n")
        return ChooserCommand(argv: args, environment: env)
    }
}
