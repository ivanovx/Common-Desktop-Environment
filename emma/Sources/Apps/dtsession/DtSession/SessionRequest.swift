import EDSSystemPaths

enum SessionRequest {
    case lockDisplay
    /// The reply waits for the outcome: `finish(true)` once the session
    /// ends, `finish(false)` when the logout was cancelled.
    /// With `power` the computer is turned off or on again after it.
    case exitSession(power: MachinePower?, finish: (Bool) -> Void)
    case reloadResources
    case saveSession(SaveRequest)
}
