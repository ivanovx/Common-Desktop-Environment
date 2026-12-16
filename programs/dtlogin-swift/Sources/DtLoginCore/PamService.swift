// Порт на dtlogin/pam_svc.c и PAM клона на Authenticate() от sysauth.c
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).
//
// ЗАБЕЛЕЖКА: твоята Linux сборка НЕ дефинира PAM (в Makefile няма -DPAM), затова
// този код не се ползва там. Портнат е 1:1 (с особеностите му) зад протоколи,
// за да може да се включи с истинска libpam. Самата връзка с libpam (C interop)
// не е включена.
//
// Особености, запазени от C:
//  - pam_acct_mgmt() НЕ се вика (изтекли/заключени акаунти не се отхвърлят тук)
//  - след грешка: sleep(4); при повече от 5 опита още sleep(20); броячът не се нулира
//  - PamSetCred: приоритетът на операторите в условието за initgroups() е
//    (status==OK && !user) || initgroups(...)==-1, т.е. initgroups се вика и след грешка
//  - login_conv: непознат вид съобщение не придвижва указателя (и всички следващи
//    съобщения се обработват като първото)
// Махнато: solaris_setutmp_mgmt/solaris_reset_utmp_mgmt (Solaris), виж UtmpManagement.
// Константите на PAM са тези на Linux-PAM.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum PamStatus {
    public static let success: Int32 = 0
    public static let convErr: Int32 = 19
    public static let authErr: Int32 = 7
    public static let newAuthTokReqd: Int32 = 12
    public static let abort: Int32 = 26
    // solaris.h
    public static let badGID: Int32 = 29
    public static let initGroupFail: Int32 = 30
    public static let badUID: Int32 = 31
}

public enum PamItem: Int32 { case service = 1, user = 2, tty = 3, rhost = 4 }

public enum PamMessageStyle: Int32 {
    case promptEchoOff = 1, promptEchoOn = 2, errorMsg = 3, textInfo = 4
}

public struct PamMessage: Equatable {
    public var style: Int32
    public var text: String?
    public init(style: Int32, text: String?) { self.style = style; self.text = text }
}

public typealias PamConversation = (_ messages: [PamMessage]) -> (status: Int32, responses: [String?])

public protocol PamHandle: AnyObject {
    func setItem(_ item: PamItem, _ value: String) -> Int32
    func authenticate(flags: Int32) -> Int32
    func setCred(establish: Bool) -> Int32
    func openSession(flags: Int32) -> Int32
    func closeSession(flags: Int32) -> Int32
    func end(status: Int32)
}

public protocol PamLibrary {
    func start(service: String, user: String?, conversation: @escaping PamConversation)
        -> (status: Int32, handle: PamHandle?)
}

/// Замества solaris_setutmp_mgmt/solaris_reset_utmp_mgmt.
public protocol UtmpManagement {
    func setUtmp(user: String?, tty: String, host: String?, sessionType: Int, entryType: Int,
                 entryID: [UInt8]) -> Int32
    func resetUtmp(user: String?, tty: String, host: String?, entryType: Int,
                   entryID: [UInt8]) -> Int32
}

/// Видове записи от utmpx.h (Linux)
public enum UtmpEntryType {
    public static let loginProcess = 6
    public static let userProcess = 7
    public static let deadProcess = 8
    public static let accounting = 9
}

public final class PamService {
    public static let maxTries = 5            // PAM_LOGIN_MAXTRIES
    public static let sleepTime = 4           // PAM_LOGIN_SLEEPTIME
    public static let disableTime = 20        // PAM_LOGIN_DISABLETIME

    private let library: PamLibrary
    private let credentials: ProcessCredentials
    private let utmp: UtmpManagement?
    private let logger: Logger
    public var sleeper: (Int) -> Void = { s in if s > 0 { _ = sleep(UInt32(s)) } }

    private var pamh: PamHandle?
    private var savedUserPassword: String?
    private var authTries = 0

    public init(library: PamLibrary, credentials: ProcessCredentials = SystemProcessCredentials(),
                utmp: UtmpManagement? = nil, logger: Logger = .shared) {
        self.library = library
        self.credentials = credentials
        self.utmp = utmp
        self.logger = logger
    }

    // MARK: login_conv

    func loginConv(_ messages: [PamMessage]) -> (status: Int32, responses: [String?]) {
        if messages.isEmpty { return (PamStatus.convErr, []) }
        var responses = [String?](repeating: nil, count: messages.count)
        var m = 0, r = 0
        for _ in 0..<messages.count {
            let msg = messages[m]
            switch msg.style {
            case PamMessageStyle.promptEchoOff.rawValue:
                if let password = savedUserPassword { responses[r] = password }
                m += 1; r += 1
            case PamMessageStyle.errorMsg.rawValue:
                if let t = msg.text { logger.debug("login_conv ERROR: \(t)\n") }
                m += 1; r += 1
            case PamMessageStyle.textInfo.rawValue:
                if let t = msg.text { logger.debug("login_conv INFO: \(t)\n") }
                m += 1; r += 1
            default:
                logger.debug("login_conv: Unexpected case \(msg.style)\n")
            }
        }
        return (PamStatus.success, responses)
    }

    // MARK: PamInit

    func pamInit(prog: String?, user: String?, lineDev: String?, displayName: String?) -> Int32 {
        var status = PamStatus.success
        if let handle = pamh {
            if let p = prog { _ = handle.setItem(.service, p) }
            if let u = user { _ = handle.setItem(.user, u) }
        } else {
            let (s, handle) = library.start(service: prog ?? "", user: user) { [unowned self] in
                self.loginConv($0)
            }
            status = s
            if s != PamStatus.success {
                logger.debug("PamInit: pam_start error=\(s)\n")
                pamh = nil
            } else {
                logger.debug("PamInit: pam_start success\n")
                pamh = handle
            }
        }
        if status == PamStatus.success, let handle = pamh {
            if let l = lineDev { _ = handle.setItem(.tty, l) }
            if let d = displayName { _ = handle.setItem(.rhost, d) }
        }
        return status
    }

    private static func deviceName(_ shortName: String?) -> String { "/dev/" + (shortName ?? "") }

    // MARK: PamAuthenticate

    public func authenticate(prog: String, display: String, password: String?, user: String?,
                             line: String?) -> Int32 {
        let userStr = user ?? "NULL"
        let lineStr = line ?? "NULL"
        let lineDev = Self.deviceName(lineStr)
        logger.debug("PamAuthenticate: prog_name=\(prog)\n")
        logger.debug("PamAuthenticate: display_name=\(display)\n")
        logger.debug("PamAuthenticate: user=\(userStr)\n")
        logger.debug("PamAuthenticate: line=\(lineStr)\n")
        logger.debug("PamAuthenticate: line_dev=\(lineDev)\n")

        guard let password = password else {
            logger.debug("PamAuthenticate: user passwd NULL\n")
            return PamStatus.authErr
        }
        logger.debug(password.isEmpty ? "PamAuthenticate: user passwd empty\n"
                                      : "PamAuthenticate: user passwd present\n")

        var status = pamInit(prog: prog, user: user, lineDev: lineDev, displayName: display)
        if status == PamStatus.success {
            savedUserPassword = password
            status = pamh?.authenticate(flags: 0) ?? PamStatus.authErr
            authTries += 1
            if status != PamStatus.success {
                sleeper(Self.sleepTime)
                if authTries > Self.maxTries { sleeper(Self.disableTime) }
            }
        }
        if status != PamStatus.success {
            logger.debug("PamAuthenticate: PAM error=\(status)\n")
            if let handle = pamh {
                logger.debug("PamAuthenticate: calling pam_end\n")
                handle.end(status: PamStatus.abort)
                pamh = nil
            }
        }
        return status
    }

    // MARK: PamAccounting

    public func accounting(prog: String, display: String?, entryID: [UInt8], user: String?,
                           line: String?, pid: Int32, entryType: Int, exitCode: Int) -> Int32 {
        let userStr = user ?? "NULL"
        let lineStr = line ?? "NULL"
        let lineDev = Self.deviceName(lineStr)
        logger.debug("PamAccounting: prog_name=\(prog) user=\(userStr) line=\(lineStr) "
            + "line_dev=\(lineDev) pid=\(pid) entry_type=\(entryType) exitcode=\(exitCode)\n")

        var entryType = entryType
        let ttyLine = entryType == UtmpEntryType.accounting ? (line ?? "") : lineDev
        var status = pamInit(prog: prog, user: user, lineDev: ttyLine, displayName: display)
        guard status == PamStatus.success, let handle = pamh else { return status }

        func closeAndReset() {
            status = handle.closeSession(flags: 0)
            if status != PamStatus.success {
                logger.debug("PamAccounting: DEAD_PROCES close_session error=\(status)\n")
            }
            status = utmp?.resetUtmp(user: user, tty: ttyLine, host: display,
                                     entryType: entryType, entryID: entryID) ?? PamStatus.success
            if status != PamStatus.success {
                logger.debug("PamAccounting: DEAD_PROCESS reset_utmp error=\(status)\n")
            }
        }
        func open(sessionType: Int, label: String) {
            status = handle.openSession(flags: 0)
            if status != PamStatus.success {
                logger.debug("PamAccounting: \(label) open_session error=\(status)\n")
            }
            status = utmp?.setUtmp(user: user, tty: ttyLine, host: display,
                                   sessionType: sessionType, entryType: entryType,
                                   entryID: entryID) ?? PamStatus.success
            if status != PamStatus.success {
                logger.debug("PamAccounting: \(label) set_utmp error=\(status)\n")
            }
        }

        switch entryType {
        case UtmpEntryType.userProcess:
            open(sessionType: 4, label: "USER_PROCESS")             // SOLARIS_LOGIN
        case UtmpEntryType.accounting:
            entryType = UtmpEntryType.deadProcess
            open(sessionType: 2, label: "ACCOUNTING")                // SOLARIS_NOLOG
            closeAndReset()                                          // пада в DEAD_PROCESS
        case UtmpEntryType.deadProcess:
            closeAndReset()
        default:                                                     // LOGIN_PROCESS и други
            open(sessionType: 0, label: "LOGIN_PROCESS")
        }
        return status
    }

    // MARK: PamSetCred

    public func setCredentials(prog: String, user: String?, uid: uid_t, gid: gid_t) -> Int32 {
        logger.debug("PamSetCred: prog_name=\(prog) user=\(user ?? "NULL") uid=\(uid) gid=\(gid)\n")
        var status = pamInit(prog: prog, user: user, lineDev: nil, displayName: nil)

        if status == PamStatus.success && !credentials.setGroup(gid) { status = PamStatus.badGID }

        // (status == OK && !user) || initgroups(user, gid) == -1   (особеност на C)
        let noUser = status == PamStatus.success && user == nil
        if noUser || !(user.map { credentials.initGroups(user: $0, gid: gid) } ?? false) {
            status = PamStatus.initGroupFail
        }
        if status == PamStatus.success { status = pamh?.setCred(establish: true) ?? PamStatus.authErr }
        if status == PamStatus.success && !credentials.setUser(uid) { status = PamStatus.badUID }

        if status != PamStatus.success {
            logger.debug("PamSetCred: user=\(user ?? "NULL"), err=\(status))\n")
        }
        return status
    }
}

// MARK: Authenticate (PAM клонът)

public final class PamAuthenticator: Authenticator {
    private let pam: PamService
    /// networkDev от ресурсите (подразбиране /dev/dtremote)
    public var networkDevice: String?

    public init(pam: PamService, networkDevice: String? = nil) {
        self.pam = pam
        self.networkDevice = networkDevice
    }

    public func authenticate(display d: ManagedDisplay, name: String?, password: String?)
        -> LoginResult
    {
        guard let name = name else { return .invalid }

        var ttyLine = d.gettyLine
        if d.displayType.location != .local, let dev = networkDevice, dev.hasPrefix("/dev/") {
            ttyLine = String(dev.dropFirst(5))
        }

        let status = pam.authenticate(prog: "dtlogin", display: d.name, password: password,
                                      user: name, line: ttyLine)
        switch status {
        case PamStatus.success: return .ok
        case PamStatus.newAuthTokReqd: return .passwdAged
        default: return password != nil ? .invalid : .challenge
        }
    }
}
