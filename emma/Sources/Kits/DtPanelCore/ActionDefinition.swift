/// Дефиниция на ACTION от `.dt` файл (напр. `ACTION Dtterm { TYPE COMMAND  EXEC_STRING ... }`).
public struct ActionDefinition: Equatable, Sendable {
    public var name: String
    public var label: String?
    public var type: String
    public var execString: String?
    public var mapAction: String?
}
