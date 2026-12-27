import CX11
import DtSvc
import DtSvcCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11

/// The windows of an action: its questions, "too many arguments" and errors
/// (DtSvc Prompt.c, ActionErr.c). Belongs to the X11 thread; events reach the
/// windows through the router. Use `MainThreadMailbox.post` as the delivery
/// of the ActionInvoker.
public final class ActionDialogs: ActionInterface {
    private let blitter: XImageBlitter
    private let root: Window
    private let router: XEventRouter
    private var open: [ActionDialog] = []

    public init(blitter: XImageBlitter, root: Window, router: XEventRouter) {
        self.blitter = blitter
        self.root = root
        self.router = router
    }

    /// Windows still waiting for the user.
    public var isEmpty: Bool { open.isEmpty }

    public func ask(_ questions: [ActionQuestion], action: String, summary: String?, completion: @escaping ([String]?) -> Void) {
        show("Action: \(action)", summary ?? "", questions.map(\.prompt), ["OK", "Cancel"]) { completion($0) }
    }

    public func confirmExtraArguments(_ count: Int, action: String, completion: @escaping (Bool) -> Void) {
        let text = count == 1 ? "One of the arguments will not be used." : "\(count) of the arguments will not be used."
        show("Action: \(action)", "\(action) was given more arguments than it can use. \(text) Continue?", [],
             ["Continue", "Cancel"]) { completion($0 != nil) }
    }

    public func report(_ error: String, action: String) {
        show("Action Error: \(action)", error, [], ["OK"]) { _ in }
    }

    private func show(_ title: String, _ text: String, _ prompts: [String], _ buttons: [String],
                      _ completion: @escaping ([String]?) -> Void) {
        let dialog = ActionDialog(blitter: blitter, root: root, router: router, title: title, text: text,
                                  prompts: prompts, buttons: buttons)
        guard let dialog else { return completion(nil) }
        open.append(dialog)
        dialog.completion = { [weak self, unowned dialog] answers in
            self?.open.removeAll { $0 === dialog }
            completion(answers)
        }
    }
}
