import CX11
import MotifGraphics
import MotifX11
import DtwmCore

final class ManagedWindow {
    let client: Window
    let frame: Window
    let gc: GC
    var originalBorderWidth: Int
    var title: String
    var clientWidth: Int
    var clientHeight: Int
    var policy: MotifWindowPolicy
    var sizeConstraints = ClientSizeConstraints()
    /// Rasterized decoration strips; rendered off the X thread, uploaded on it.
    let decoration = DecorationRaster()
    /// Set when the frame must be repainted at the end of the event batch.
    var decorationDirty = false
    /// Frame control drawn in its pressed state.
    var pressedControl: FrameControl?
    /// Active state the frame background (pixel/pixmap) was configured for.
    var configuredBackgroundActive: Bool?
    var active = false
    var lifecycle = WindowLifecycle(state: .withdrawn)
    var minimized: Bool {
        get { lifecycle.isIconic }
        set {
            if newValue {
                if lifecycle.state == .withdrawn { _ = lifecycle.manage(initialState: .iconic) }
                else { _ = lifecycle.minimize() }
            } else if lifecycle.state == .withdrawn {
                _ = lifecycle.manage(initialState: .normal)
            } else {
                _ = lifecycle.restore()
            }
        }
    }
    var workspace: Int?
    var hasExplicitWorkspace = false
    var occupiedWorkspaces: Set<Int>?
    var transientFor: Window?
    var restoreGeometry: FrameRect?
    var icon: IconWindow?
    var colormapWindows: [Window] = []
    var colormapIndex = 0
    var observedColormapWindows: Set<Window> = []
    var iconPixmap: Pixmap = 0
    var iconMask: Pixmap = 0
    var focusPriority: UInt64 = 0
    var fullscreenGeometry: FrameRect?
    var alwaysOnTop = false
    var alwaysBelow = false
    var demandsAttention = false
    var modal = false
    var clientResources = MwmResources()
    var windowGravity = 1
    var iconX: Int?
    var iconY: Int?
    var restoredFromSession = false
    var lastAppliedGeometry: AppliedWindowGeometry?
    /// Workspace state last written to _NET_WM_DESKTOP/_DT_WORKSPACE_PRESENCE.
    /// The WM receives PropertyNotify for its own writes; comparing against
    /// this value stops the write -> notify -> write feedback loop.
    var publishedWorkspace: PublishedWorkspace?
    /// WM_PROTOCOLS and WM_HINTS input caches; reset on PropertyNotify so
    /// focus changes do not need X round trips.
    var cachedProtocols: [Atom]?
    var cachedAcceptsInput: Bool?
    /// Session identity (SM_CLIENT_ID / WM_CLIENT_ID / WM_COMMAND) cache.
    var cachedSessionIdentity: (identifier: String, command: [String])?

    // EWMH state.
    /// _NET_WM_WINDOW_TYPE resolved at manage time.
    var windowType: EwmhWindowType = .normal
    var skipTaskbar = false
    var skipPager = false
    /// Client's bounding region is non-rectangular (SHAPE extension).
    var shaped = false
    /// Frame size and corner style the bounding shape was last set for.
    var appliedFrameShape: FrameShape?
    /// Application icon of the title bar, when the client provides one.
    var titleIcon: TitleIcon?

    /// _NET_WM_SYNC_REQUEST: XSync counter the client increments after it
    /// has repainted for a ConfigureNotify; 0 when unsupported.
    var syncCounter: UInt = 0
    var syncValue: Int64 = 0
    var syncAlarm: UInt = 0
    /// A resize was sent and the client has not finished painting it yet.
    var awaitingSync = false

    /// Listed in the front panel task list.
    var showsInTaskbar: Bool { !skipTaskbar && windowType.showsInTaskbar && transientFor == nil }

    init(
        client: Window,
        frame: Window,
        gc: GC,
        title: String,
        width: Int,
        height: Int,
        policy: MotifWindowPolicy,
        originalBorderWidth: Int
    ) {
        self.client = client
        self.frame = frame
        self.gc = gc
        self.originalBorderWidth = originalBorderWidth
        self.title = title
        self.policy = policy
        clientWidth = max(width, 1)
        clientHeight = max(height, 1)
    }

    var isMaximized: Bool { restoreGeometry != nil }
    /// Maximized and undecorated windows keep square corners.
    var roundedCorners: Bool { policy.hasTitle && policy.hasBorder && !isMaximized }

    var layout: FrameLayout {
        FrameLayout(clientWidth: clientWidth, clientHeight: clientHeight, metrics: policy.metrics)
    }

    var frameGeometry: FrameRect {
        FrameRect(x: 0, y: 0, width: layout.frameWidth, height: layout.frameHeight)
    }
}

struct FrameShape: Equatable {
    let width: Int
    let height: Int
    let rounded: Bool
}

struct PublishedWorkspace: Equatable {
    let desktop: Int?
    let presence: Set<Int>?
}

struct AppliedWindowGeometry: Equatable {
    let frame: FrameRect
    let clientX: Int
    let clientY: Int
    let clientWidth: Int
    let clientHeight: Int
}
