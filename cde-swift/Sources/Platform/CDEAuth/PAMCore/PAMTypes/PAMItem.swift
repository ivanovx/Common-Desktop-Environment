/// Текстовите елементи. Разговорът, fail_delay и xauthdata не са текст и имат
/// отделни методи.
public enum PAMItem: Int32, CaseIterable, Sendable {
    case service = 1, user = 2, tty = 3, remoteHost = 4
    case authToken = 6, oldAuthToken = 7, remoteUser = 8, userPrompt = 9
    case xDisplay = 11, authTokenType = 13

    var isSecret: Bool { self == .authToken || self == .oldAuthToken }
}
