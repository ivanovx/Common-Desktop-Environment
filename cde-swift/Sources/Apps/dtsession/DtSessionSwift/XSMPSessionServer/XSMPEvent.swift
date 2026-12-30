/// What the XSMP server reports to the session manager.
enum XSMPEvent: Equatable {
    case registered(clientID: String)
    /// A client asks for a save: of itself, or of the whole session.
    case saveRequest(shutdown: Bool, isGlobal: Bool)
    /// Every client has saved, or failed to.
    case saved(success: Bool, shutdown: Bool)
    case propertiesChanged
    case interactionGranted
    case shutdownCancelled
    case closed
}
