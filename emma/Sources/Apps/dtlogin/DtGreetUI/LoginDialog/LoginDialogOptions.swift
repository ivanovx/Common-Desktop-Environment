import DtLoginCore
import DtPanelCore

struct LoginDialogOptions {
    var title = "Emma Desktop System"
    var users: [LoginUser] = []
    var sessions = [SessionChoice(code: Notify.dt, name: "EDS Desktop")]
    /// Празно: без ред за езика.
    var languages: [String] = []
    var language = ""
    var isLocal = true
    var allowShutdown = true
}
