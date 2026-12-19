// Страната на екрана в разговора с демона (vgcallback.c: ProcessRequest,
// RespondChallengeCB, RespondClearCB...), без никакъв X код.
//
// Екранът показва име и парола заедно, а протоколът ги иска една след друга:
// паролата се пази, докато демонът я поиска.

public struct GreeterConversation {
    public enum Effect: Equatable {
        case send(GreeterResponse)
        case focusLogin, focusPassword
        case clearPassword
        case setLogin(String)
        case showMessage(String)
        /// Въпрос на PAM модул вместо паролата (нова парола, код); nil връща
        /// обичайния надпис.
        case prompt(String?, echo: Bool)
        case passwordExpired
        case badHostname
        /// Езикът е пратен: екранът тръгва наново с него.
        case reload
        /// Входът е успешен: излез с кода на избраната сесия.
        case finish
    }

    enum Phase: Equatable { case idle, login, password, checking }

    private(set) var phase = Phase.idle
    private var sentLogin: String?
    private var heldPassword: String?
    private var queued: (login: String, password: String)?
    private var queuedLanguage: String?
    /// Въведеното вече е пратено за проверка и полето за парола е остаряло:
    /// иначе следващата парола се дописва към отхвърлената.
    private var passwordIsStale = false

    public init() {}

    /// Демонът проверява нещо и екранът само чака.
    public var isBusy: Bool { phase == .checking || (phase == .idle && queued != nil) }

    /// Go!
    public mutating func submit(login: String, password: String) -> [Effect] {
        guard !login.isEmpty else { return [.focusLogin] }
        switch phase {
        case .checking: return []
        case .idle:
            queued = (login, password)
            return []
        case .login:
            sentLogin = login
            heldPassword = password.isEmpty ? nil : password
            passwordIsStale = true
            phase = .checking
            return [.send(.challenge(login))]
        case .password:
            guard login == sentLogin else {
                // Името е сменено, докато демонът чака парола за старото.
                queued = (login, password)
                phase = .idle
                return [.send(.clear)]
            }
            phase = .checking
            passwordIsStale = true
            return [.send(.challenge(password))]
        }
    }

    private mutating func discardStalePassword() -> [Effect] {
        guard passwordIsStale else { return [] }
        passwordIsStale = false
        return [.clearPassword, .focusPassword]
    }

    /// Нов език. Демонът го приема само като отговор на въпроса за име.
    public mutating func choose(language: String) -> [Effect] {
        switch phase {
        case .login: return [.send(.language(language)), .reload]
        case .password:
            queuedLanguage = language
            phase = .idle
            return [.send(.clear)]
        case .idle, .checking:
            queuedLanguage = language
            return []
        }
    }

    /// Бутонът Clear.
    public mutating func clear() -> [Effect] {
        guard phase != .checking else { return [] }
        var effects: [Effect] = [.setLogin(""), .clearPassword, .showMessage(""), .focusLogin]
        if phase == .password {
            phase = .idle
            effects.append(.send(.clear))
        }
        queued = nil
        heldPassword = nil
        passwordIsStale = false
        return effects
    }

    public mutating func receive(_ request: GreeterRequest) -> [Effect] {
        switch request {
        case .challenge(_, GreeterPrompt.login, _, let userName):
            phase = .login
            heldPassword = nil
            if let language = queuedLanguage { return choose(language: language) }
            if let next = queued {
                queued = nil
                return submit(login: next.login, password: next.password)
            }
            return [.prompt(nil, echo: false)] + (userName.map { [.setLogin($0)] } ?? []) + discardStalePassword()
        case .challenge(let echo, let id, let text, _):
            queued = nil
            if id != GreeterPrompt.password {
                phase = .password
                heldPassword = nil
                return [.prompt(text, echo: echo), .clearPassword, .focusPassword]
            }
            if let password = heldPassword {
                heldPassword = nil
                phase = .checking
                return [.send(.challenge(password))]
            }
            phase = .password
            return [.prompt(nil, echo: false), .clearPassword, .focusPassword]
        case .message(_, let text):
            // Не знаем какво следва; въпросът за име или парола ще каже.
            phase = .idle
            return [.showMessage(text)] + discardStalePassword() + [.send(.message)]
        case .expiredPassword:
            phase = .idle
            return [.clearPassword, .passwordExpired]
        case .hostname:
            phase = .idle
            return [.badHostname]
        case .exit:
            return [.send(.exit), .finish]
        }
    }
}
