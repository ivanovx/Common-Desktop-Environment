/// `host:/path`. The local host is always "localhost".
struct Place: Hashable {
    static let localHost = "localhost"
    var host: String
    var path: String
    var isLocal: Bool { host == Self.localHost }
}
