/// The names that %LocalHost% and the others stand for.
public struct ActionHosts: Equatable, Sendable {
    public var local: String
    public var database: String
    public var display: String
    public var session: String

    public init(
        local: String = HostNames.local,
        database: String? = nil, 
        display: String? = nil, 
        session: String? = nil
    ) {
        self.local = local
        self.database = database ?? local
        self.display = display ?? local
        self.session = session ?? local
    }

    public init(environment: Environment) {
        self.init(display: HostNames.display(environment["DISPLAY"]), session: environment.nonEmpty("SESSION_SVR"))
    }
}
