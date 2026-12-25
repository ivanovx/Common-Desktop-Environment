import DtPanelCore
import Foundation
import MotifDesktop
import MotifGraphics

/// One row of an applet's settings menu (right mouse button).
struct AppletMenuItem {
    var label: String
    var checked = false
    var enabled = true
    var children: [AppletMenuItem]?
    var action: (() -> Void)?
    var isSeparator = false

    init(_ label: String, checked: Bool = false, enabled: Bool = true, action: (() -> Void)? = nil) {
        self.label = label
        self.checked = checked
        self.enabled = enabled
        self.action = action
    }

    init(_ label: String, children: [AppletMenuItem]) {
        self.label = label
        self.children = children
    }

    /// A row that only tells something.
    static func info(_ label: String) -> AppletMenuItem { AppletMenuItem(label, enabled: false) }

    static let separator: AppletMenuItem = {
        var item = AppletMenuItem("")
        item.isSeparator = true
        return item
    }()
}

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

/// A part of the panel that shows the state of something and changes it:
/// the clock, the keyboard language, the network, ...
protocol PanelApplet: AnyObject {
    /// Stable name: settings keys, the order in the panel.
    var id: String { get }
    /// Its name in the menus.
    var title: String { get }
    /// False when the computer has nothing for it to show (no Wi-Fi card).
    var isAvailable: Bool { get }
    /// How often `refresh` must run; nil when something else tells it.
    var refreshInterval: TimeInterval? { get }

    /// Width in the panel, measured with `context`.
    func width(_ context: OpaquePointer) -> Int
    func draw(_ context: OpaquePointer, _ rect: PixelRect)
    /// Reads the state again; true when it looks different.
    func refresh() -> Bool
    /// The left mouse button.
    func activate()
    /// The wheel; true when handled.
    func scroll(up: Bool) -> Bool
    /// Its own rows of the settings menu.
    func menu() -> [AppletMenuItem]
}

extension PanelApplet {
    var refreshInterval: TimeInterval? { nil }
    func scroll(up: Bool) -> Bool { false }
}
