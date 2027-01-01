import Foundation

public struct MessagePlan: Equatable, Sendable {
    public enum Value: Equatable, Sendable { case none, text(String), bytes([UInt8]), integer(Int32) }
    public struct Argument: Equatable, Sendable {
        public var mode: MessageArgumentMode
        public var type: String
        public var value: Value
        /// The argument of the action that the value comes from.
        public var source: Int?
    }
    public var messageClass: MessageClass
    public var scope: MessageScope
    public var operation: String
    public var file: String?
    public var arguments: [Argument]
}
