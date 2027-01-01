/// Рамката: същите размери като на прозорците в dtwm.
public enum DialogFrame {
    public static let border = 4
    public static let title = 26
    public static let radius = 6.0
    public static let shadow = 14

    /// Мястото за съдържанието в диалог `width` x `height`.
    public static func client(width: Int, height: Int) -> Area {
        Area(x: border, y: border + title, width: width - 2 * border, height: height - 2 * border - title)
    }
    public static func size(client width: Int, _ height: Int) -> (width: Int, height: Int) {
        (width + 2 * border, height + 2 * border + title)
    }
}
