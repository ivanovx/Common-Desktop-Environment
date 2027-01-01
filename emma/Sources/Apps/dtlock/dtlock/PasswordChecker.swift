import EDSWork
import PAMCore
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Asks PAM whether a password is that of the user who has locked the screen.
struct PasswordChecker {
    /// /etc/pam.d/dtsession
    static let service = "dtsession"

    let user: String
    var loader = PAMConfigurationLoader.system()

    /// Whether a password can be checked here at all. Nobody could unlock
    /// a screen that is locked without that.
    var isAvailable: Bool {
        #if !os(Linux)
        // Only the modules of this desktop work there, and they need it.
        guard geteuid() == 0 || PasswordHelper.path != nil else { return false }
        #endif
        return (try? PAMTransaction(service: Self.service, user: user, loader: loader)) != nil
    }

    /// Takes seconds when the password is wrong. `show` gets what the
    /// modules want to tell the user.
    func check(_ password: String, show: @escaping (String) -> Void) -> PAMStatus {
        let conversation: PAMConversation = { messages in
            messages.map { message in
                switch PAMMessageStyle(rawValue: message.style) {
                case .promptEchoOff, .promptEchoOn: return PAMResponse(text: password)
                default:
                    show(message.text)
                    return PAMResponse()
                }
            }
        }
        let transaction: PAMTransaction
        do {
            transaction = try PAMTransaction(service: Self.service, user: user, loader: loader, conversation: conversation)
        } catch {
            return (error as? PAMStatus) ?? .systemError
        }
        if let display = getenv("DISPLAY") {
            transaction.set(.tty, String(cString: display))
            transaction.set(.xDisplay, String(cString: display))
        }
        let status = transaction.authenticate()
        // Tickets that end while nobody is there are renewed.
        if status == .success { transaction.setCredentials(flags: PAMFlags.refreshCredentials) }
        transaction.end(status: status)
        return status
    }

    /// What the dialog says about a password that was not accepted.
    static func message(for status: PAMStatus) -> String {
        switch status {
        case .authenticationError, .userUnknown: return "The password is not correct."
        case .maxTries, .permissionDenied: return "Too many wrong passwords. Wait a little."
        default: return "The password cannot be checked: \(status.message)."
        }
    }
}
