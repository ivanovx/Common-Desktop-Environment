import CDBus
import Foundation

/// A method call this program answers.
public final class BusRequest: @unchecked Sendable {
    public let member: String
    /// The file the request is about, if any.
    public let file: String?
    public let arguments: [BusArgument]
    let message: OpaquePointer
    let bus: DesktopBus
    let desktopCall: Bool
    private var answered = false

    init(message: OpaquePointer, member: String, file: String?, arguments: [BusArgument],
         desktopCall: Bool, bus: DesktopBus) {
        dbus_message_ref(message)
        self.message = message
        self.member = member
        self.file = file
        self.arguments = arguments
        self.desktopCall = desktopCall
        self.bus = bus
    }

    deinit {
        if !answered { bus.answer(message, with: nil, error: (Self.failedName, "No answer")) }
        dbus_message_unref(message)
    }

    static let failedName = "org.cde.Error.Failed"
    static let canceledName = "org.cde.Error.Canceled"

    /// Answers the request; `results` are its output arguments. Any thread.
    public func reply(_ results: [BusArgument] = []) {
        guard !answered else { return }
        answered = true
        bus.answer(message, with: desktopCall ? results : nil, error: nil)
    }

    func finish(_ values: [BusValue]) {
        guard !answered else { return }
        answered = true
        bus.answer(message, with: nil, values: values, error: nil)
    }

    public func fail(_ reason: String = "Failed", canceled: Bool = false) {
        guard !answered else { return }
        answered = true
        bus.answer(message, with: nil, error: (canceled ? Self.canceledName : Self.failedName, reason))
    }
}
