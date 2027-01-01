/// XOpenDisplay
public protocol XConnector {
    func open(displayName: String) -> XConnection?
}
