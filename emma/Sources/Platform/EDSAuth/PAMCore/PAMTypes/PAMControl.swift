public struct PAMControl: Equatable, Sendable {
    public var actions: [PAMStatus: PAMControlAction]
    public var fallback: PAMControlAction

    public init(_ actions: [PAMStatus: PAMControlAction], default fallback: PAMControlAction) {
        self.actions = actions
        self.fallback = fallback
    }

    public func action(for status: PAMStatus) -> PAMControlAction { actions[status] ?? fallback }

    public static let required = PAMControl(
        [.success: .ok, .newAuthTokenRequired: .ok, .ignore: .ignore], default: .bad)
    public static let requisite = PAMControl(
        [.success: .ok, .newAuthTokenRequired: .ok, .ignore: .ignore], default: .die)
    public static let sufficient = PAMControl(
        [.success: .done, .newAuthTokenRequired: .done], default: .ignore)
    public static let optional = PAMControl(
        [.success: .ok, .newAuthTokenRequired: .ok], default: .ignore)
}
