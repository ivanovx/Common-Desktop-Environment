import CX11
import DtSvcCore
import DtwmCore
import MotifX11

/// The resources of the session, as the server has them now. What a settings
/// program adds is seen by the programs that start from now on, and the
/// session manager saves it.
public final class SessionPreferences {
    private let display: OpaquePointer
    private let atoms: AtomTable
    private var root: Window { XRootWindow(display, 0) }
    private var properties: XProperties { XProperties(display: display, utf8String: atoms["UTF8_STRING"]) }

    public init(display: OpaquePointer) {
        self.display = display
        atoms = AtomTable(display: display, names: ["RESOURCE_MANAGER", "_DT_SM_PREFERENCES", "UTF8_STRING"])
    }

    private func text(of name: String) -> String {
        properties.readBytes(from: root, property: atoms[name], limit: 1 << 20)
            .map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? ""
    }

    /// The text of RESOURCE_MANAGER.
    public var resources: String { text(of: "RESOURCE_MANAGER") }

    /// A resource as a program of this name and class gets it.
    public func value(_ names: [String], _ classes: [String]) -> String? {
        ResourceDatabase(resources).value(names: names, classes: classes)
    }

    /// `_DtAddToResource`: lines of "name: value".
    public func add(resources: String) {
        guard !resources.isEmpty else { return }
        let new = ResourceEntries(resources)
        for name in ["RESOURCE_MANAGER", "_DT_SM_PREFERENCES"] {
            let bytes = Array(new.merged(over: ResourceEntries(text(of: name))).utf8) + [0]
            properties.writeBytes(bytes, to: root, property: atoms[name], type: XPredefinedAtom.string)
        }
        XFlush(display)
    }
}
