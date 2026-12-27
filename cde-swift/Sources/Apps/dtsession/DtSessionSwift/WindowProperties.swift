// The session manager's properties (DtSvc SmComm.c).

import CX11
import MotifX11

enum WindowProperty {
    static func atom(_ display: OpaquePointer, _ name: String) -> Atom {
        XInternAtom(display, name, 0)
    }

    private static func properties(_ display: OpaquePointer) -> XProperties {
        XProperties(display: display, utf8String: 0) // The session manager writes no UTF8_STRING.
    }

    /// A format 32 property of type `type` (the property atom itself when
    /// nil, as the _DT_SM_*_INFO properties are). Negative values come as
    /// they were written, sign and all.
    static func cardinals(_ display: OpaquePointer, _ window: Window, _ property: Atom,
                          type: Atom? = nil, count: Int = 1024) -> [UInt]? {
        let type = type ?? property
        guard let value = properties(display).read(from: window, property: property, type: type, limit: count),
              value.type == type else { return nil }
        return value.words?.map { UInt(bitPattern: Int(Int32(bitPattern: $0))) }
    }

    static func setCardinals(_ display: OpaquePointer, _ window: Window, _ property: Atom, _ values: [UInt]) {
        properties(display).writeLongs(values.map { Int(bitPattern: $0) }, to: window, property: property, type: property)
    }

    /// An XA_STRING property.
    static func string(_ display: OpaquePointer, _ window: Window, _ property: Atom) -> String? {
        let value = properties(display).read(from: window, property: property, type: XPredefinedAtom.string, limit: 100_000_000)
        guard let value, value.type == XPredefinedAtom.string else { return nil }
        return value.bytes.map { String(decoding: $0, as: UTF8.self) }
    }

    static func setString(_ display: OpaquePointer, _ window: Window, _ property: Atom, _ value: String) {
        setBytes(display, window, property, Array(value.utf8))
    }

    static func setBytes(_ display: OpaquePointer, _ window: Window, _ property: Atom, _ bytes: [UInt8],
                         appending: Bool = false) {
        properties(display).writeBytes(bytes, to: window, property: property, type: XPredefinedAtom.string,
                                       appending: appending)
    }

    static func answer(_ display: OpaquePointer, _ request: XSelectionRequestEvent, property: Atom) {
        properties(display).sendSelectionNotify(to: request, property: property)
    }

    static func send(_ display: OpaquePointer, to window: Window, type: Atom, _ first: Int, _ second: Int) -> Bool {
        properties(display).sendClientMessage(to: window, window: window, type: type, data: (first, second, 0, 0, 0))
    }
}
