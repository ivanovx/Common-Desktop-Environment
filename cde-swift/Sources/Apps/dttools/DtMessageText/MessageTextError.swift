// The text of a message as dtdspmsg prints it (dtdspmsg.c). It works on
// bytes: a catalog can be in any encoding.
public enum MessageTextError: Error, Equatable {
    /// `%s` and `%1$s` in the same message.
    case mixedOrder
    /// `%1s`: a number without `$`.
    case missingDollar
    /// An argument that was not given.
    case noArgument
    /// Neither `%s` nor `%ld`.
    case unknownConversion
}
