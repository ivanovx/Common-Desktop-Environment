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
        case version
        case applet(String)
        case workspace(Int)
        case window(Window)
        case launch(String)
        case subpanel([ControlSpec])
        case none
    }

    struct Button {
        let x: Int
        let y: Int
        let width: Int
        let height: Int
        let title: String
        let control: Control
        let active: Bool
        let iconPath: String?
        let subpanel: [ControlSpec]?
        let controlSpec: ControlSpec?
        let identity: String

        init(x: Int, width: Int, title: String, control: Control, active: Bool,
             iconPath: String? = nil, subpanel: [ControlSpec]? = nil,
             controlSpec: ControlSpec? = nil, identity: String,
             y: Int = 7, height: Int = 32) {
            self.x = x; self.y = y; self.width = width; self.height = height
            self.title = title; self.control = control; self.active = active
            self.iconPath = iconPath; self.subpanel = subpanel
            self.controlSpec = controlSpec; self.identity = identity
        }
    }

    /// What a button looks like, to find those that changed.
    struct Face: Equatable {
        let rect: PixelRect
        let title: String
        let active: Bool
        let iconPath: String?
        let hasArrow: Bool
        let identity: String

        init(_ button: Button) {
            rect = PixelRect(x: button.x, y: button.y, width: button.width, height: button.height)
            title = button.title
            active = button.active
            iconPath = button.iconPath
            hasArrow = button.subpanel != nil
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
    let root: Window
    let visual: UnsafeMutablePointer<Visual>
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
    private(set) lazy var launchContent = DesktopLogo.launchButton(launchFace, directories: iconLocator.directories)
    private(set) lazy var launchWidth = measureLaunchButton()
    var launchFace = LaunchButtonFace.both {
        didSet {
            guard launchFace != oldValue else { return }
            launchContent = DesktopLogo.launchButton(launchFace, directories: iconLocator.directories)
            launchWidth = measureLaunchButton()
        }
    }
    /// Drawn pressed while the Launch menu is open.
    var launchPressed = false
    let controller: FrontPanelController
    let iconLocator: IconLocator
    /// Decoded icons (SVG, PNG, XPM) by "path@size", painted into the rasters.
    var iconSurfaces: [String: OpaquePointer] = [:]
    let blitter: XImageBlitter
    let props: XProperties
    /// Back buffers: the panel is composed off-screen and uploaded in one
    /// request, so it no longer flickers through gradient -> text -> icons.
    private let panelRaster = RasterSurface()
    let subpanelRaster = RasterSurface()
    /// IconLocator walks several directories and extensions per lookup;
    /// the panel used to repeat that for every launcher on every repaint.
    var iconPaths: [String: String?] = [:]
    let xdndEnter: Atom
    let xdndPosition: Atom
    let xdndStatus: Atom
    let xdndLeave: Atom
    let xdndDrop: Atom
    let xdndFinished: Atom
    let xdndSelection: Atom
    let xdndTypeList: Atom
    let uriList: Atom
    let actionCopy: Atom
    var popupWindow: Window = 0
    var popupButtons: [Button] = []
    var popupWidth = 0
    var popupHeight = 0
    private var isVisible = false
    var dropSource: Window = 0
    var dropTarget: ControlSpec?
    var dropAccepted = false

    init(display: OpaquePointer, root: Window, visual: UnsafeMutablePointer<Visual>, screen: Int32,
         blitter: XImageBlitter, props: XProperties, controller: FrontPanelController) {
        self.display = display
        self.props = props
        self.blitter = blitter
        blitter.share(panelRaster)
        blitter.share(subpanelRaster)
        self.root = root
        self.visual = visual
        self.screen = screen
        self.controller = controller
        iconLocator = IconLocator(directories: controller.loader.iconDirectories())
        let width = DisplayScale.screenWidth(display, screen)
        let y = max(0, DisplayScale.screenHeight(display, screen) - Self.height)
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        window = XCreateWindow(
            display, root, 0, Int32(DisplayScale.physical(y)), UInt32(DisplayScale.physical(width)),
            UInt32(DisplayScale.physical(Self.height)), 0, 0, X11WindowClass.inputOutput,
            visual, 1 << 9, &attributes
        )
        xdndEnter = XInternAtom(display, "XdndEnter", 0)
        xdndPosition = XInternAtom(display, "XdndPosition", 0)
        xdndStatus = XInternAtom(display, "XdndStatus", 0)
        xdndLeave = XInternAtom(display, "XdndLeave", 0)
        xdndDrop = XInternAtom(display, "XdndDrop", 0)
        xdndFinished = XInternAtom(display, "XdndFinished", 0)
        xdndSelection = XInternAtom(display, "XdndSelection", 0)
        xdndTypeList = XInternAtom(display, "XdndTypeList", 0)
        uriList = XInternAtom(display, "text/uri-list", 0)
        actionCopy = XInternAtom(display, "XdndActionCopy", 0)
        if window != 0 {
            props.writeAtoms([5], to: window, property: XInternAtom(display, "XdndAware", 0)) // The version.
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
        guard y >= 0, y < height else { return nil }
        guard let button = buttons.first(where: {
            x >= $0.x && x < $0.x + $0.width && y >= $0.y && y < $0.y + $0.height
        }) else {
            return nil
        }
        if let subpanel = button.subpanel, x >= button.x + button.width - 16 {
            return .subpanel(subpanel)
        }
        if let controlSpec = button.controlSpec {
            guard let command = controller.pushCommand(
                for: controlSpec, identity: button.identity
            ) else { return FrontPanel.Control.none }
            return .launch(command)
        }
        return button.control
    }

    func containsWindow(_ candidate: Window) -> Bool {
        candidate == window || candidate == popupWindow
    }

    func control(at x: Int, y: Int, in candidate: Window) -> Control? {
        if candidate == window {
            let result = control(at: x, y: y)
            if let result, case .subpanel(_) = result { return result }
            closeSubpanel()
            return result
        }
        guard candidate == popupWindow, y >= 0, y < popupHeight,
              let button = popupButtons.first(where: { y >= $0.x && y < $0.x + $0.width }) else {
            return nil
        }
        if let controlSpec = button.controlSpec {
            guard let command = controller.pushCommand(
                for: controlSpec, identity: button.identity
            ) else { return FrontPanel.Control.none }
            closeSubpanel()
            return .launch(command)
        }
        closeSubpanel()
        return button.control
    }

    /// Expose: re-upload the retained raster and re-copy the icons. Windows
    /// dragged across the panel used to trigger a full Cairo redraw (text,
    /// gradients, task buttons) for every motion step.
    func render(_ candidate: Window) -> Bool {
        if candidate == window {
            let width = DisplayScale.screenWidth(display, screen)
            if panelRaster.width == width, panelRaster.height == height {
                blitter.put(panelRaster, to: window)
            } else {
                render()
            }
            return true
        }
        if candidate == popupWindow {
            if subpanelRaster.width == popupWidth, subpanelRaster.height == popupHeight {
                blitter.put(subpanelRaster, to: popupWindow)
            } else {
                renderSubpanel()
            }
            return true
        }
        return false
    }

    /// The screen was resized (RandR): span the new width at the bottom.
    func relayout() {
        guard window != 0 else { return }
        let width = DisplayScale.screenWidth(display, screen)
        let y = max(0, DisplayScale.screenHeight(display, screen) - height)
        closeSubpanel()
        XMoveResizeWindow(display, window, 0, Int32(DisplayScale.physical(y)), UInt32(DisplayScale.physical(width)),
                          UInt32(DisplayScale.physical(height)))
        render()
    }

    func close() {
        guard window != 0 else { return }
        closeSubpanel()
        for surface in iconSurfaces.values { cairo_surface_destroy(surface) }
        iconSurfaces.removeAll()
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
