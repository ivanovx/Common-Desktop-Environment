import CDESystemPaths
import CDEWork
import CX11
import Foundation
import MotifScreen
import PAMCore

/// Covers the screen until the user has given the password. The session
/// manager starts it, and again when it fails.
final class LockApp {
    /// A password that nobody finishes is forgotten.
    private static let forgetsAfter = 30.0

    private let checker: PasswordChecker
    private let dialog: LockDialog
    private let window: ScreenWindow
    private let keyboard: KeyboardGroups?
    private var isLocked = true

    init(display: OpaquePointer, checker: PasswordChecker, dialog: LockDialog, background: Background) {
        self.checker = checker
        self.dialog = dialog
        window = ScreenWindow(display: display, name: ScreenLock.program, over: .session, dialog: dialog, background: background)
        keyboard = KeyboardGroups(display)
        showLayout()
        dialog.perform = { [unowned self] in perform($0) }
        window.otherEvent = { [unowned self] event in
            if keyboard?.isChange(event) == true { showLayout() }
        }
    }

    func run() {
        window.holdInput()
        window.run { isLocked }
        window.close()
    }

    private func showLayout() {
        guard let keyboard, keyboard.names.count > 1 else { return }
        let current = keyboard.current
        dialog.layout = keyboard.names.indices.contains(current) ? keyboard.names[current] : "?"
    }

    private func perform(_ action: LockDialog.Action) {
        switch action {
        case .typed: window.scheduler.schedule("forget", after: Self.forgetsAfter) { [dialog] in dialog.clear() }
        case .nextLayout:
            guard let keyboard else { return }
            keyboard.current = (keyboard.current + 1) % keyboard.names.count
            showLayout()
        case .unlock(let password): unlock(password)
        }
    }

    private func unlock(_ password: String) {
        dialog.message = ""
        dialog.isBusy = true
        dialog.clear()
        BackgroundWork.dedicated { [checker, window, dialog] in
            let status = checker.check(password) { text in window.mailbox.post { dialog.message = text } }
            window.mailbox.post { [self] in
                dialog.isBusy = false
                if status == .success { isLocked = false } else { dialog.message = PasswordChecker.message(for: status) }
            }
        }
    }
}
