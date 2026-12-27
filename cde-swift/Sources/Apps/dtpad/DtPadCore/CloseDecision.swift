import Foundation

public enum CloseDecision: Equatable, Sendable {
    case close
    /// Има незаписани промени – потребителят трябва да реши (Save / Don't save / Cancel).
    case askUser
    /// Автоматичният запис (saveOnClose) е неуспешен – прозорецът остава отворен.
    case stay(String)
}
