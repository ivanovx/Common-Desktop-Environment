final class PlainSession: LoginSession {
    let userName: String
    private let logger: Logger
    init(userName: String, logger: Logger) { self.userName = userName; self.logger = logger }
    func open(identity: ProcessIdentity, environment: [String]) -> [String]? {
        setGroups(identity, logger: logger) ? environment : nil
    }
    func close() {}
}
