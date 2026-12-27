import DtSvcCore
import CX11

/// What the supervisor needs to start a restored client.
struct ClientLaunch {
    var arguments: [String]
    var workingDirectory: String?
    var environment: [String]
    var clientID: String?
    var screen: Int
    var host: String?
}
