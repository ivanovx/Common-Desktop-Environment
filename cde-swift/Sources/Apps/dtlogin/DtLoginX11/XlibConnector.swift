import CX11
import DtLoginCore

public struct XlibConnector: XConnector {
    /// Вика се преди всичко друго от Xlib: проверката на сървъра е в друга нишка.
    public init() { XInitThreads() }

    public func open(displayName: String) -> XConnection? {
        XOpenDisplay(displayName).map { XlibConnection($0) }
    }

    /// Ключовете за следващите XOpenDisplay.
    public static func setAuthorization(name: [UInt8], data: [UInt8]) {
        var name = name.map { CChar(bitPattern: $0) }
        var data = data.map { CChar(bitPattern: $0) }
        XSetAuthorization(&name, Int32(name.count), &data, Int32(data.count))
    }
}
