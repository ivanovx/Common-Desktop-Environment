import DtLoginCore
import DtPanelCore

struct LoginDialogOptions {
    var title = "Common Desktop Environment"
    var users: [LoginUser] = []
    var sessions = [SessionChoice(code: Notify.dt, name: "CDE Desktop")]
    /// Празно: без ред за езика.
    var languages: [String] = []
    var language = ""
    var isLocal = true
    var allowShutdown = true
}
