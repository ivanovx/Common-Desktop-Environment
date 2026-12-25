// Small typed wrappers around XGetWindowProperty/XChangeProperty for the
// session manager's properties (DtSvc SmComm.c).

import DtsessionX11
import Foundation

enum WindowProperty {
    static func atom(_ display: OpaquePointer, _ name: String) -> Atom {
        XInternAtom(display, name, 0)
    }

    /// A format 32 property of type `type` (the property atom itself when
    /// nil, as the _DT_SM_*_INFO properties are). Xlib hands format 32 data
    /// over as longs.
    static func cardinals(_ display: OpaquePointer, _ window: Window, _ property: Atom,
                          type: Atom? = nil, count: Int = 1024) -> [UInt]? {
        var actualType = Atom(0), format: Int32 = 0, items: UInt = 0, after: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        guard XGetWindowProperty(display, window, property, 0, count, 0, type ?? property,
                                 &actualType, &format, &items, &after, &data) == Success else { return nil }
        defer { if let data { XFree(data) } }
        guard let data, actualType == (type ?? property), format == 32 else { return nil }
        return data.withMemoryRebound(to: UInt.self, capacity: Int(items)) {
            Array(UnsafeBufferPointer(start: $0, count: Int(items)))
        }
    }

    static func setCardinals(_ display: OpaquePointer, _ window: Window, _ property: Atom,
                             _ values: [UInt], type: Atom? = nil) {
        var values = values
        let count = Int32(values.count)
        values.withUnsafeMutableBytes { buffer in
            _ = XChangeProperty(display, window, property, type ?? property, 32, PropModeReplace,
                                buffer.baseAddress?.assumingMemoryBound(to: UInt8.self), count)
        }
    }

    /// An 8 bit string property (XA_STRING unless `type` says otherwise).
    static func string(_ display: OpaquePointer, _ window: Window, _ property: Atom,
                       type: Atom = Atom(XA_STRING)) -> String? {
        var actualType = Atom(0), format: Int32 = 0, items: UInt = 0, after: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        guard XGetWindowProperty(display, window, property, 0, 100_000_000, 0, type,
                                 &actualType, &format, &items, &after, &data) == Success else { return nil }
        defer { if let data { XFree(data) } }
        guard let data, actualType == type, format == 8 else { return nil }
        return String(decoding: UnsafeBufferPointer(start: data, count: Int(items)), as: UTF8.self)
    }

    static func setString(_ display: OpaquePointer, _ window: Window, _ property: Atom,
                          _ value: String, type: Atom = Atom(XA_STRING)) {
        setBytes(display, window, property, Array(value.utf8), type: type)
    }

    static func setBytes(_ display: OpaquePointer, _ window: Window, _ property: Atom,
                         _ bytes: [UInt8], type: Atom = Atom(XA_STRING)) {
        var bytes = bytes
        _ = XChangeProperty(display, window, property, type, 8, PropModeReplace, &bytes, Int32(bytes.count))
    }
}
