// Порт на dtlogin/dpylist.c и на struct display / enum-ите от dm.h
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Свързаният списък с глобален указател `displays` е клас DisplayList.
// Ръчното free() на десетките полета отпада: освобождава ги ARC.
// Остава само това, което има странични ефекти: unlink на authFile и
// munmap на езиковия буфер.
//
// ВАЖНО: езикът на дисплея е в споделена памет (MAP_SHARED|MAP_ANONYMOUS), както
// в C. Дъщерният процес, който показва екрана за вход, записва избрания език
// там, а родителят го чете след fork(). Обикновен String това не може.
// Не го заменяй с поле от структура.
// BYPASSLOGIN не е портнат (не е включен в сборката).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum DisplayStatus: Equatable { case running, notRunning, zombie, phoenix, suspended }
public enum FileState: Equatable { case newEntry, oldEntry, missingEntry }
public enum GettyState: Int { case none = 0, login = 1, user = 2 }

/// Буфер за езика (до 50 байта + NUL) в памет, споделена между процесите.
final class SharedLanguage {
    static let capacity = ResourceLoader.languageSize + 1
    private let base: UnsafeMutableRawPointer

    init?() {
        guard let p = mmap(nil, SharedLanguage.capacity, PROT_READ | PROT_WRITE,
                           MAP_SHARED | MAP_ANONYMOUS, -1, 0),
              p != UnsafeMutableRawPointer(bitPattern: -1) else { return nil }
        memset(p, 0, SharedLanguage.capacity)
        base = p
    }

    var value: String {
        get { String(cString: base.assumingMemoryBound(to: CChar.self)) }
        set {
            let bytes = Array(newValue.utf8.prefix(ResourceLoader.languageSize))
            let dst = base.assumingMemoryBound(to: UInt8.self)
            for (i, b) in bytes.enumerated() { dst[i] = b }
            dst[bytes.count] = 0
        }
    }

    deinit { munmap(base, SharedLanguage.capacity) }
}

public final class ManagedDisplay {
    // Xservers / XDMCP
    public var name: String
    public var displayClass: String?
    public var displayType = DisplayType(location: .local)
    public var argv: [String] = []

    // състояние
    public var status: DisplayStatus = .notRunning
    public var pid = -1
    public var serverPid = -1
    public var state: FileState = .newEntry
    public var startTries = 0
    public var gettyState: GettyState = .none

    // XDMCP
    public var sessionID: UInt32 = 0
    public var peer: NetAddress?
    public var from: NetAddress?
    public var displayNumber: UInt16 = 0
    public var useChooser = false
    public var clientAddr: [UInt8] = []
    public var connectionType: UInt16 = 0

    // автентикация и сесия
    public var clientAuthFile: String?
    public var authorizations: [XAuth] = []
    public var utmpId: String?
    public var gettyLine: String?
    public var gettySpeed: String?
    public var sessionType = 0

    private let sharedLanguage: SharedLanguage
    private var stored = DisplayResources()

    init?(name: String, displayClass: String?) {
        guard let lang = SharedLanguage() else { return nil }
        self.sharedLanguage = lang
        self.name = name
        self.displayClass = displayClass
    }

    /// Езикът (LANG) в споделената памет.
    public var language: String {
        get { sharedLanguage.value }
        set { sharedLanguage.value = newValue }
    }

    /// Ресурсите на дисплея; `language` винаги идва от споделената памет.
    public var resources: DisplayResources {
        get {
            var r = stored
            r.language = language
            return r
        }
        set {
            stored = newValue
            language = newValue.language
        }
    }
}

public final class DisplayList {
    public private(set) var displays: [ManagedDisplay] = []
    public let logger: Logger

    /// В C: wakeupTime = -1 при махане на спрян (suspended) дисплей; wakeupTime е в dm.c.
    public var onSuspendedDisplayRemoved: () -> Void = {}

    public init(logger: Logger = .shared) {
        self.logger = logger
    }

    /// AnyDisplaysLeft
    public var anyDisplaysLeft: Bool { !displays.isEmpty }

    /// ForEachDisplay: безопасно е да се маха текущият дисплей в `body`.
    public func forEach(_ body: (ManagedDisplay) -> Void) {
        for d in displays { body(d) }
    }

    public func find(name: String) -> ManagedDisplay? { displays.first { $0.name == name } }
    public func find(pid: Int) -> ManagedDisplay? { displays.first { $0.pid == pid } }
    public func find(serverPid: Int) -> ManagedDisplay? { displays.first { $0.serverPid == serverPid } }
    public func find(sessionID: UInt32) -> ManagedDisplay? { displays.first { $0.sessionID == sessionID } }

    /// FindDisplayByAddress: само дисплеи, дошли по XDMCP.
    public func find(address: NetAddress, displayNumber: UInt16) -> ManagedDisplay? {
        displays.first {
            $0.displayType.origin == .fromXDMCP && $0.displayNumber == displayNumber
                && $0.from == address
        }
    }

    /// NewDisplay: най-новият е първи в списъка (както в C).
    @discardableResult
    public func new(name: String, displayClass: String?) -> ManagedDisplay? {
        guard let d = ManagedDisplay(name: name, displayClass: displayClass) else {
            logger.outOfMemory(logger.messages.message(set: 4, number: 16, default: "NewDisplay"))
            return nil
        }
        displays.insert(d, at: 0)
        return d
    }

    /// RemoveDisplay: маха от списъка и трие файла с автентикация, ако има такъв.
    public func remove(_ old: ManagedDisplay) {
        logger.debug("Removing display \(old.name) from display list.\n")
        guard let i = displays.firstIndex(where: { $0 === old }) else { return }
        displays.remove(at: i)

        if let authFile = old.resources.authFile { _ = unlink(authFile) }
        if old.status == .suspended { onSuspendedDisplayRemoved() }
    }
}
