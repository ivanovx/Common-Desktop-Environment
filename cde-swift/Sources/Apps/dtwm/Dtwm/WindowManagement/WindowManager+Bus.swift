import CDEBus
import CDEWork
import Foundation
import MotifDesktop

// The window manager on the session bus: it tells the other programs when
// the panel applet settings change, takes the changes the Control Panel
// makes, and opens the Control Panel through it.
extension WindowManager {
    /// Connects once; without a session bus the panel works on its own.
    /// In the background: a bus that does not answer must not keep the
    /// windows and the panel waiting at the start.
    func startDesktopBus() {
        guard !desktopBusTried else { return }
        desktopBusTried = true
        let mailbox = mailbox
        BackgroundWork.run { [weak self] in
            do {
                let bus = try DesktopBus()
                try bus.observe([DesktopOperation.panelAppletsChanged]) { _, arguments in
                    guard !DesktopOperation.isOwn(arguments) else { return }
                    mailbox.post { self?.reloadApplets() }
                }
                bus.onLost = { mailbox.post { self?.desktopBus = nil } }
                mailbox.post {
                    self?.desktopBus = bus
                    self?.startNotifications(on: bus)
                }
            } catch {
                mailbox.post { self?.report("no desktop message bus: \(error)") }
            }
        }
    }

    /// The applet settings were written here.
    func announceAppletSettings() {
        desktopBus?.notify(DesktopOperation.panelAppletsChanged, [DesktopOperation.senderArgument])
    }

    /// Asks the running Control Panel to show `page`; starts one when
    /// none runs.
    func openControlPanel(_ page: String) {
        let mailbox = mailbox
        let start: () -> Void = { [weak self] in
            let argv = [LaunchMenuModel.desktopBinary("dtcontrol")] + (page.isEmpty ? [] : ["-page", page])
            if let error = DesktopLauncher.run(argv) {
                self?.report("cannot start the Control Panel: \(error)")
            }
        }
        guard let bus = desktopBus else { return start() }
        bus.request(DesktopOperation.controlPanel, file: page, []) { result in
            if case .failure(let error) = result, error != .canceled { mailbox.post(start) }
        }
    }
}
