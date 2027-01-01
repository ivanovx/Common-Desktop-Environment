import CX11

/// The properties `_DtAddResString` merges into, both on screen 0's root.
struct ResourceProperties: OptionSet {
    let rawValue: Int
    /// RESOURCE_MANAGER.
    static let resourceManager = ResourceProperties(rawValue: 1)
    /// _DT_SM_PREFERENCES: what the session itself has added (dtstyle,
    /// the colour server); it is saved and merged again on reload.
    static let preferences = ResourceProperties(rawValue: 2)
}
