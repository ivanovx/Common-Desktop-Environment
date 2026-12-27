/// How the date is written next to the clock (clock.dateStyle).
public enum ClockDateStyle: String, CaseIterable, Sendable {
    case long, short, numeric, iso

    public var title: String {
        switch self {
        case .long: "Fri 25 Dec 2026"
        case .short: "25 Dec"
        case .numeric: "25.12.2026"
        case .iso: "2026-12-25"
        }
    }
}
