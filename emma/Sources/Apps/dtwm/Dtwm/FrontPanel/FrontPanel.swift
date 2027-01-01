import CCairo
import EDSGeometry
import CX11
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
import DtPanelCore
import DtwmCore
import Foundation
import MotifTheme

final class FrontPanel {
    enum Control {
        case rootMenu
        case applet(String)
        case workspace(Int)
        case window(Window)
    }

    struct Button {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
        let title: String
        let control: Control
        let active: Bool
        let identity: String

        init(x: Int, width: Int, title: String, control: Control, active: Bool,
             identity: String, y: Int, height: Int) {
            self.x = x; self.y = y; self.width = width; self.height = height
            self.title = title; self.control = control; self.active = active
            self.identity = identity
        }
    }

    /// What a button looks like, to find those that changed.
    struct Face: Equatable {
        let rect: PixelRect
        let title: String
        let active: Bool
        let identity: String

        init(_ button: Button) {
            rect = PixelRect(x: button.x, y: button.y, width: button.width, height: button.height)
            title = button.title
            active = button.active
            identity = button.identity
        }
    }

    struct WindowTask: Equatable {
        let window: Window
        let title: String
        let active: Bool
        let minimized: Bool
    }

    var window: Window
    /// Logical pixels, like everything the panel lays out.
    static let height = 45
    var height: Int { Self.height }
    let display: OpaquePointer
    let screen: Int32
    /// The applets at the right end: keyboard, network, sound, clock, ...
    var tray: AppletTray?
    /// The icons of other programs, left of the applets.
    var systemTray: SystemTray?
    var workspaceNames: [String] = []
    var currentWorkspace = 0
    var windowTasks: [WindowTask] = []
    var buttons: [Button] = []
    /// The buttons as last painted.
    var faces: [Face] = []
    /// What the Launch button shows, and the width that takes.
    private(set) lazy var launchContent = DesktopLogo.launchButton(launchFace, directories: iconDirectories)
    private(set) lazy var launchWidth = measureLaunchButton()
    var launchFace = LaunchButtonFace.both {
        didSet {
            guard launchFace != oldValue else { return }
            launchContent = DesktopLogo.launchButton(launchFace, directories: iconDirectories)
            launchWidth = measureLaunchButton()
        }
    }
    /// Drawn pressed while the Launch menu is open.
    var launchPressed = false
    let iconDirectories: [String]
    let blitter: XImageBlitter
    /// Back buffers: the panel is composed off-screen and uploaded in one
    /// request, so it no longer flickers through gradient -> text -> icons.
    private let panelRaster = RasterSurface()
    private var isVisible = false

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, screen: Int32,
         blitter: XImageBlitter, iconDirectories: [String]) {
        self.display = display
        self.blitter = blitter
        blitter.share(panelRaster)
        self.screen = screen
        self.iconDirectories = iconDirectories
        let width = DisplayScale.screenWidth(display, screen)
        let y = max(0, DisplayScale.screenHeight(display, screen) - Self.height)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display, root, 0, Int32(DisplayScale.physical(y)), UInt32(DisplayScale.physical(width)),
            UInt32(DisplayScale.physical(Self.height)), 0, 0, X11WindowClass.inputOutput,
            visual, 1 << 9, &attributes
        )
        if window != 0 {
            XSelectInput(display, window, (1 << 2) | (1 << 15) | (1 << 17))
        }
    }

    func show(workspaces: [String], current: Int) {
        guard window != 0 else { return }
        workspaceNames = workspaces
        currentWorkspace = current
        XMapRaised(display, window)
        isVisible = true
        render()
    }

    func toggleVisibility() {
        guard window != 0 else { return }
        // This desktop keeps its front panel fixed and visible. Legacy action
        // bindings may request a toggle, but they cannot hide the panel.
        XMapRaised(display, window)
        isVisible = true
        render()
    }

    func update(workspaces: [String], current: Int, windows: [WindowTask] = []) {
        guard workspaceNames != workspaces || currentWorkspace != current || windowTasks != windows else {
            return
        }
        workspaceNames = workspaces
        currentWorkspace = current
        windowTasks = windows
        render(applets: .none)
    }

    private func measureLaunchButton() -> Int {
        measure { PanelControls.launchButtonWidth($0, launchContent) } ?? 96
    }

    func setLaunchPressed(_ pressed: Bool) {
        guard pressed != launchPressed else { return }
        launchPressed = pressed
        render()
    }

    /// The clock's timer.
    func tick() {
        if tray?.clock.refresh() == true { render(applets: .clock) }
    }

    /// Where applet `id` is on the screen, for its menu.
    func appletFrame(_ id: String) -> (x: Int, top: Int)? {
        guard let button = buttons.first(where: { $0.identity == "applet:" + id }) else { return nil }
        return (button.x, DisplayScale.screenHeight(display, screen) - height)
    }

    func control(at x: Int, y: Int) -> Control? {
        buttons.first { PixelRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height).contains(x: x, y: y) }?.control
    }

    /// Expose: re-upload the retained raster. Windows dragged across the panel
    /// used to trigger a full Cairo redraw (text, gradients, task buttons)
    /// for every motion step.
    func render(_ candidate: Window) -> Bool {
        guard candidate == window else { return false }
        if panelRaster.width == DisplayScale.screenWidth(display, screen), panelRaster.height == height {
            blitter.put(panelRaster, to: window)
        } else {
            render()
        }
        return true
    }

    /// The screen was resized (RandR): span the new width at the bottom.
    func relayout() {
        guard window != 0 else { return }
        let width = DisplayScale.screenWidth(display, screen)
        let y = max(0, DisplayScale.screenHeight(display, screen) - height)
        XMoveResizeWindow(display, window, 0, Int32(DisplayScale.physical(y)), UInt32(DisplayScale.physical(width)),
                          UInt32(DisplayScale.physical(height)))
        render()
    }

    func close() {
        guard window != 0 else { return }
        XDestroyWindow(display, window)
        window = 0
    }

    /// The applets that can look different although their buttons are the same.
    enum ChangedApplets { case none, clock, all }

    func render(applets: ChangedApplets = .all) {
        guard window != 0 else { return }
        let width = DisplayScale.screenWidth(display, screen)
        let isRetained = panelRaster.width == width && panelRaster.height == height
        guard panelRaster.prepare(width: width, height: height) else { return }
        buttons = makeButtons(availableWidth: width)
        let old = faces
        faces = buttons.map(Face.init)
        // The same buttons at the same places: only the changed ones are
        // painted and sent. The state of an applet is not in its button.
        guard isRetained, old.count == faces.count,
              zip(old, faces).allSatisfy({ $0.rect == $1.rect && $0.identity == $1.identity }) else {
            panelRaster.draw { context in drawPanel(context, width: width) }
            blitter.put(panelRaster, to: window)
            return
        }
        var damage = DamageRegion(limit: 8)
        for (before, now) in zip(old, faces) where before != now || hasChanged(now, applets) {
            damage.add(now.rect.insetBy(-1, -1))
        }
        for rect in damage.rects {
            panelRaster.draw(clip: rect) { context in drawPanel(context, width: width, in: rect) }
        }
        for rect in damage.rects { blitter.put(panelRaster, rect: rect, to: window) }
    }

    private func hasChanged(_ face: Face, _ applets: ChangedApplets) -> Bool {
        switch applets {
        case .none: false
        case .clock: face.identity == "applet:clock"
        case .all: face.identity.hasPrefix("applet:")
        }
    }

}
