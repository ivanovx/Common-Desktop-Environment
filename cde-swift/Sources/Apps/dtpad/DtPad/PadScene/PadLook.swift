/// How one part of the editor window looks: everything that its painting
/// depends on. See `PaintedScene`.
enum PadLook: Hashable {
    case paper
    /// The visible characters of a line, and the selected ones among them
    /// (from -1, a selection that starts further left, to one past the last).
    case row([UInt16], selected: Range<Int>?)
    case caret
    /// The caret when typing replaces: a block with the character in it.
    case blockCaret(UInt16?)
    case scrollTrack
    case scrollThumb
    case bar
    case barText(String, isError: Bool)
    case barCaret
    case menuBar
    case menuTitle(String, isOpen: Bool)
    case menuBox
    case menuItem(ItemLook)
}
