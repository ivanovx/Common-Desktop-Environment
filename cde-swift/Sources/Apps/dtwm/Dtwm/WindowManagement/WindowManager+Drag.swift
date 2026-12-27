import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
    func handleMotion(_ event: XMotionEvent) {
        guard var drag, let managed = windows[drag.client] else { return }
        let dx = Int(event.x_root) - drag.startRootX
        let dy = Int(event.y_root) - drag.startRootY
        var resizing = false
        if case .resize = drag.mode { resizing = true }
        guard abs(dx) + abs(dy) >= resources.moveThreshold || resizing else {
            return
        }
        switch drag.mode {
        case .move:
            let position = FrameRect(
                x: drag.initial.x + dx,
                y: drag.initial.y + dy,
                width: drag.initial.width,
                height: drag.initial.height
            )
            if resources.moveOpaque {
                applyGeometry(managed, frame: position)
            }
            drag.latest = position
            self.drag = drag
            showFeedback(for: managed, geometry: position, option: .move)
        case .resize(let edges):
            let metrics = managed.policy.metrics
            let newFrame = FrameGeometry.resized(
                from: drag.initial,
                deltaX: dx,
                deltaY: dy,
                edges: edges,
                minimumWidth: managed.sizeConstraints.minimumWidth + metrics.border * 2,
                minimumHeight: managed.sizeConstraints.minimumHeight + metrics.titleHeight + metrics.border * 2
            )
            let constrained = managed.sizeConstraints.constrain(
                width: newFrame.width - metrics.border * 2,
                height: newFrame.height - metrics.titleHeight - metrics.border * 2
            )
            let width = constrained.width + metrics.border * 2
            let height = constrained.height + metrics.titleHeight + metrics.border * 2
            let x = edges.left ? drag.initial.maxX - width : newFrame.x
            let y = edges.top ? drag.initial.maxY - height : newFrame.y
            let target = FrameRect(x: x, y: y, width: width, height: height)
            if resources.moveOpaque {
                requestOpaqueResize(managed, frame: target, width: constrained.width, height: constrained.height)
            }
            drag.latest = target
            self.drag = drag
            showFeedback(for: managed, geometry: target, option: .resize)
        }
    }

    /// Opaque resize makes the client repaint at every step, which is far
    /// more expensive than the WM's own work. Apply at most ~60 steps per
    /// second; the newest target always wins and the last one is applied on
    /// the timer or on button release.
    func requestOpaqueResize(_ managed: ManagedWindow, frame: FrameRect, width: Int, height: Int) {
        pendingResize = (managed.client, frame, width, height)
        let interval = 1.0 / 60.0
        let elapsed = Date().timeIntervalSince(lastResizeApplied)
        if elapsed >= interval {
            flushPendingResize()
        } else {
            scheduler.scheduleIfIdle("opaque-resize", after: interval - elapsed) { [unowned self] in
                flushPendingResize()
            }
        }
    }

    func flushPendingResize() {
        scheduler.cancel("opaque-resize")
        guard let pending = pendingResize else { return }
        pendingResize = nil
        guard let managed = windows[pending.client] else { return }
        // Back-pressure: while the client is still painting the previous
        // size, keep only the newest target; syncCompleted() applies it.
        guard beginSyncedResize(managed) else {
            pendingResize = pending
            return
        }
        lastResizeApplied = Date()
        managed.clientWidth = pending.width
        managed.clientHeight = pending.height
        applyGeometry(managed, frame: pending.frame)
        draw(managed)
    }

    func commitDragGeometry(_ operation: DragOperation, managed: ManagedWindow) {
        guard !resources.moveOpaque else { return }
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, operation.latest.width - metrics.border * 2)
        managed.clientHeight = max(
            1,
            operation.latest.height - metrics.titleHeight - metrics.border * 2
        )
        applyGeometry(managed, frame: operation.latest)
        draw(managed)
    }

    func reanchorInteractivePlacement(_ operation: inout DragOperation) {
        guard operation.interactivePlacement else { return }
        switch operation.mode {
        case .move:
            operation.startRootX = operation.latest.x
            operation.startRootY = operation.latest.y
        case .resize:
            operation.startRootX = operation.latest.maxX - 1
            operation.startRootY = operation.latest.maxY - 1
        }
        operation.initial = operation.latest
        if resources.enableWarp {
            XWarpPointer(
                display, 0, root, 0, 0, 0, 0,
                Int32(operation.startRootX), Int32(operation.startRootY)
            )
        }
    }

    func restoreDragGeometry(_ operation: DragOperation, managed: ManagedWindow) {
        pendingResize = nil
        scheduler.cancel("opaque-resize")
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, operation.origin.width - metrics.border * 2)
        managed.clientHeight = max(
            1,
            operation.origin.height - metrics.titleHeight - metrics.border * 2
        )
        applyGeometry(managed, frame: operation.origin)
        draw(managed)
    }

    func beginInteractiveConfiguration(_ managed: ManagedWindow, resize: Bool) {
        guard resize ? managed.policy.canResize : managed.policy.canMove else { return }
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        guard XQueryPointer(
            display,
            root,
            &rootWindow,
            &child,
            &rootX,
            &rootY,
            &childX,
            &childY,
            &mask
        ) != 0,
              XGrabPointer(
                display,
                root,
                0,
                UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
                1,
                1,
                0,
                0,
                0
              ) == 0 else {
            report("cannot start interactive \(resize ? "resize" : "move")")
            return
        }
        let geometry = currentFrameRect(managed)
        drag = DragOperation(
            client: managed.client,
            mode: resize
                ? .resize(ResizeEdges(left: false, right: true, top: false, bottom: true))
                : .move,
            startRootX: Int(rootX),
            startRootY: Int(rootY),
            origin: geometry,
            initial: geometry,
            latest: geometry
        )
        showFeedback(for: managed, geometry: geometry, option: resize ? .resize : .move)
    }

    func beginInteractivePlacement(_ managed: ManagedWindow) {
        var rootWindow: Window = 0
        var child: Window = 0
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var childX: Int32 = 0
        var childY: Int32 = 0
        var mask: UInt32 = 0
        guard XQueryPointer(
            display, root, &rootWindow, &child, &rootX, &rootY, &childX, &childY, &mask
        ) != 0,
              XGrabPointer(
                display,
                root,
                0,
                UInt32(XEventMask.pointerMotion | XEventMask.buttonRelease),
                1,
                1,
                0,
                0,
                0
              ) == 0 else {
            report("cannot start interactive window placement")
            return
        }
        guard XGrabKeyboard(display, root, 0, 1, 1, 0) == 0 else {
            XUngrabPointer(display, 0)
            report("cannot grab keyboard for interactive window placement")
            return
        }
        let current = currentFrameRect(managed)
        let proposed = FrameRect(
            x: Int(rootX), y: Int(rootY), width: current.width, height: current.height
        )
        let initial = resources.positionOnScreen ? forceOnScreen(proposed) : proposed
        if resources.moveOpaque { applyGeometry(managed, frame: initial) }
        drag = DragOperation(
            client: managed.client,
            mode: .move,
            startRootX: Int(rootX),
            startRootY: Int(rootY),
            origin: current,
            initial: initial,
            latest: initial,
            interactivePlacement: true
        )
        showFeedback(for: managed, geometry: initial, option: .placement)
    }
}
