/// `MSG_ARGn_MODE`, `_VTYPE`, `_REP_TYPE` and `_VALUE`.
public struct MessageArgument: Equatable, Sendable {
    public var mode: MessageArgumentMode
    public var type: ActionTemplate
    public var representation: MessageValueType?
    public var value: ActionTemplate?
}
