/// Разбиване на текста на визуални редове (Wrap to Fit) и движение на курсора по тях.
public struct VisualLine: Equatable, Sendable {
    public var start: Int
    /// Край (изключен); за логическите редове е позицията на '\n' (или края на текста).
    public var end: Int
    /// true, ако редът е прекъснат от пренасяне (мек нов ред), а не от '\n'.
    public var soft: Bool
}
