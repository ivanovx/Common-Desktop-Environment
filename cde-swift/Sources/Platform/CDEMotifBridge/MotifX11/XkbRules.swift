import CX11

/// The keyboard that the X server was set up with.
public enum XkbRules {
    /// `_XKB_RULES_NAMES` of the root window: rules, model, layout, variant,
    /// options. Empty when the server does not tell.
    public static func names(display: OpaquePointer, root: Window) -> [String] {
        XProperties(display: display, utf8String: 0)
            .readFields(from: root, property: XInternAtom(display, "_XKB_RULES_NAMES", 0))
    }
}
