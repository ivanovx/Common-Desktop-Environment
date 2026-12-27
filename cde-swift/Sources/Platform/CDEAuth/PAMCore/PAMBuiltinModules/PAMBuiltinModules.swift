import CPAM

/// Модулите, написани на Swift. `unix`, `dial_auth` и `rhosts_auth` са
/// пренесени от libs/pam/pam_modules; другите са кратките модули, без които
/// обичайните стекове не се записват.
enum PAMBuiltinModules {
    static func named(_ name: String) -> PAMModule? {
        switch name {
        case "unix": return UnixModule()
        case "dial_auth": return DialAuthModule()
        case "rhosts_auth", "rhosts": return RhostsModule()
        case "permit": return ConstantModule(.success)
        case "deny": return ConstantModule(.authenticationError)
        case "nologin": return NologinModule()
        case "rootok": return RootOKModule()
        default: return nil
        }
    }
}
