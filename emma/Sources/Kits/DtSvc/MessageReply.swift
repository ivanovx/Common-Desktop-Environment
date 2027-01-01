import EDSBus

/// The answer to a request, by the argument of the message.
struct MessageReply {
    var values: [Int: [UInt8]] = [:]
    /// Set when nobody could do it.
    var failure: String?
    /// The user stopped it; there is nothing to report.
    var isCanceled = false
}
