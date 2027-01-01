import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation

// Frame decoration invalidation, presentation and move/resize feedback.
//
// Rendering pipeline:
//   draw()/invalidateDecoration()  -> marks a frame dirty (any number of times)
//   commitDecorations() at batch end
//     1. builds a DecorationKey per dirty frame (X thread, cached colors)
//     2. rasterizes changed keys in parallel (worker threads, pure Cairo)
//     3. uploads strips with XPutImage (X thread)
//   present() on Expose re-uploads cached strips without rasterizing.
extension WindowManager {
    /// Request a repaint of `managed` with `pressed` drawn pressed. Cheap:
    /// the actual work happens once per event batch in commitDecorations().
    func draw(_ managed: ManagedWindow, pressed: FrameControl? = nil) {
        managed.pressedControl = pressed
        invalidateDecoration(managed)
    }

    func invalidateDecoration(_ managed: ManagedWindow) {
        guard !managed.decorationDirty else { return }
        managed.decorationDirty = true
        decorationQueue.append(managed.client)
    }

    /// Expose handler: repaint from the cached strips.
    func present(_ managed: ManagedWindow) {
        guard !managed.decorationDirty, managed.decoration.renderedKey != nil else {
            managed.decoration.contentsLost()
            invalidateDecoration(managed)
            return
        }
        renderer.present(managed.decoration, frame: managed.frame, resources: managed.clientResources,
                         bitmapCache: iconBitmapCache, all: true)
    }

    /// Reads the client's _NET_WM_ICON for the title bar.
    func loadTitleIcon(_ managed: ManagedWindow) {
        managed.titleIcon = TitleIcon(netWmIcon: props.readCardinalArray(
            from: managed.client, property: atoms["_NET_WM_ICON"], limit: TitleIcon.propertyLimit
        ))
    }

    func commitDecorations() {
        guard !decorationQueue.isEmpty else { return }
        let dirty = decorationQueue.compactMap { windows[$0] }.filter { managed in
            guard managed.decorationDirty else { return false }
            // Not on the screen: painted when it is shown (see present()).
            guard managed.minimized || !isVisible(managed) else { return true }
            managed.decorationDirty = false
            return false
        }
        decorationQueue.removeAll(keepingCapacity: true)
        var jobs: [(raster: DecorationRaster, key: DecorationKey)] = []
        for managed in dirty {
            let key = renderer.key(
                layout: managed.layout, title: managed.title, active: managed.active,
                pressed: managed.pressedControl,
                icon: managed.titleIcon, maximized: managed.isMaximized, roundedCorners: managed.roundedCorners,
                policy: managed.policy, resources: managed.clientResources
            )
            if managed.decoration.needsRender(key) { jobs.append((managed.decoration, key)) }
            if managed.configuredBackgroundActive != managed.active {
                managed.configuredBackgroundActive = managed.active
                renderer.configureBackground(of: managed.frame, resources: managed.clientResources,
                                             active: managed.active, bitmapCache: iconBitmapCache,
                                             colormap: XDefaultColormap(display, screen))
            }
        }
        renderer.rasterize(jobs)
        for managed in dirty {
            managed.decorationDirty = false
            renderer.present(managed.decoration, frame: managed.frame, resources: managed.clientResources,
                             bitmapCache: iconBitmapCache)
        }
    }

    func feedbackOption(for mode: DragOperation.Mode) -> MwmFeedbackOptions {
        if case .resize = mode { return .resize }
        return .move
    }

    func showFeedback(
        for managed: ManagedWindow,
        geometry: FrameRect,
        option: MwmFeedbackOptions = .all
    ) {
        guard resources.showFeedbackOptions.contains(option) else { return }
        let metrics = managed.policy.metrics
        feedback.show(
            x: geometry.x,
            y: geometry.y,
            width: geometry.width - metrics.border * 2,
            height: geometry.height - metrics.titleHeight - metrics.border * 2,
            screenWidth: Int(XDisplayWidth(display, screen)),
            screenHeight: Int(XDisplayHeight(display, screen))
        )
    }

    /// Mark the built-in front panel for a refresh at the end of the batch.
    func invalidateFrontPanel() {
        frontPanelDirty = true
    }
}
