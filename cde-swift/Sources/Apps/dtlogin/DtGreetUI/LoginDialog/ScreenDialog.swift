/// Диалог, който ScreenWindow показва в средата на екрана.
protocol ScreenDialog: AnyObject {
    /// С рамката, в логически пиксели.
    var size: (width: Int, height: Int) { get }
    /// Рисува от (0, 0).
    func draw(_ context: OpaquePointer)
    func key(_ key: KeyInput)
    func pointer(_ event: PointerEvent, x: Int, y: Int)
    /// Вдига се при промяна и се сваля от прозореца след рисуване.
    var needsDisplay: Bool { get set }
}
