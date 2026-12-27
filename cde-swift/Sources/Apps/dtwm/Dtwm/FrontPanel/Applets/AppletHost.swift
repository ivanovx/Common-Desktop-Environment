import DtPanelCore
import Foundation
import MotifDesktop

/// What the applets may ask of the window manager.
struct AppletHost {
    let settings: AppletSettings
    /// Runs a command in the background; `completion` gets its standard
    /// output on the main thread.
    let execute: (_ argv: [String], _ completion: ((String) -> Void)?) -> Void
    /// Starts a program and does not wait for it.
    let spawn: (_ argv: [String]) -> Void
    /// The applet's look changed: repaint the panel.
    let changed: () -> Void
    let report: (String) -> Void
    /// Opens the Control Panel at a page (its id; "" for the first).
    let openControlPanel: (String) -> Void

    /// `argv` in a terminal window.
    func inTerminal(_ argv: [String]) -> [String] {
        [LaunchMenuModel.desktopBinary("dtterm"), "-e"] + argv
    }

    /// Opens the first installed of `programs` (each an argv); the
    /// terminal ones (`terminal: true`) run in dtterm.
    func open(_ programs: [(argv: [String], terminal: Bool)], what: String) {
        guard let choice = programs.first(where: { CommandFinder.find($0.argv[0]) != nil }) else {
            report("no program to open the \(what) is installed")
            return
        }
        spawn(choice.terminal ? inTerminal(choice.argv) : choice.argv)
    }
}
