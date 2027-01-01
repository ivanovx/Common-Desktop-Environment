/// What a window says about itself, kept until it changes: asking costs a
/// round trip to the X server for each property.
struct ClientProperties {
    /// Not a dock, not the desktop, and does not ask to be left out.
    var showsInTaskbar: Bool
    var isMinimized: Bool
    /// Nil on every workspace.
    var desktop: Int?
    /// Nil when it has to be read again.
    var title: String?
}
