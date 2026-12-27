enum SessionRequest {
    case lockDisplay
    /// The reply waits for the outcome: `finish(true)` once the session
    /// ends, `finish(false)` when the logout was cancelled.
    case exitSession(finish: (Bool) -> Void)
    case reloadResources
    case saveSession(SaveRequest)
}
