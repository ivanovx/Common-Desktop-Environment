import PAMCore

final class PamSession: LoginSession {
    private let pam: PAMTransaction
    private let logger: Logger
    let userName: String
    private var isOpen = false

    init(pam: PAMTransaction, userName: String, logger: Logger) {
        self.pam = pam; self.userName = userName; self.logger = logger
        // Нататък никой не чака въпроси; съобщенията отиват в журнала.
        pam.setConversation { messages in
            messages.map { message in
                logger.info("PAM: \(message.text)\n")
                return PAMResponse()
            }
        }
    }

    func open(identity: ProcessIdentity, environment: [String]) -> [String]? {
        for entry in environment { _ = pam.putEnvironment(entry) }
        guard setGroups(identity, logger: logger) else { return nil }
        var status = pam.setCredentials()
        if status == .success {
            status = pam.openSession()
            if status == .success {
                isOpen = true
                return pam.environmentList
            }
            _ = pam.setCredentials(flags: PAMFlags.deleteCredentials)
        }
        logger.error("Opening the PAM session of \(userName): \(status)\n")
        return nil
    }

    func close() {
        guard !pam.isEnded else { return }
        var status = PAMStatus.success
        if isOpen {
            isOpen = false
            status = pam.closeSession()
            if status != .success { logger.error("Closing the PAM session of \(userName): \(status)\n") }
            _ = pam.setCredentials(flags: PAMFlags.deleteCredentials)
        }
        pam.end(status: status)
    }
}
