// Порт на dtlogin/choose.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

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
