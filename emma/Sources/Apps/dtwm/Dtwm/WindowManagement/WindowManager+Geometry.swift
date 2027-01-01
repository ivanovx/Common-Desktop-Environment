import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// Frame geometry, ConfigureNotify, maximize, placement and work area.
extension WindowManager {
    func resizeEdges(x: Int, y: Int, width: Int, height: Int, border: Int) -> ResizeEdges {
        let edge = border + 3
        return ResizeEdges(
            left: x < edge,
            right: x >= width - edge,
            top: y < edge,
            bottom: y >= height - edge
        )
    }

    /// Frames are top-level windows only this WM moves, so the last applied
    /// geometry is authoritative. The X query (two round trips) remains as a
    /// fallback before the first applyGeometry; drags call this per motion.
    func currentFrameRect(_ managed: ManagedWindow) -> FrameRect {
        if let applied = managed.lastAppliedGeometry { return applied.frame }
        guard let attributes = windowAttributes(for: managed.frame) else {
            return FrameRect(x: 0, y: 0, width: managed.layout.frameWidth, height: managed.layout.frameHeight)
        }
        var rootX: Int32 = 0
        var rootY: Int32 = 0
        var child: Window = 0
        _ = XTranslateCoordinates(display, managed.frame, root, 0, 0, &rootX, &rootY, &child)
        return FrameRect(
            x: Int(rootX),
            y: Int(rootY),
            width: Int(attributes.width),
            height: Int(attributes.height)
        )
    }

    /// `allowOffscreen`: the frame may reach past the screen edge, as a
    /// maximized client-decorated window does with its invisible shadow.
    @discardableResult
    func applyGeometry(_ managed: ManagedWindow, frame: FrameRect, allowOffscreen: Bool = false) -> Bool {
        let layout = managed.layout
        updateFrameShape(managed)
        let constrainedFrame = resources.positionOnScreen && !allowOffscreen ? forceOnScreen(frame) : frame
        let application = AppliedWindowGeometry(
            frame: FrameRect(x: constrainedFrame.x, y: constrainedFrame.y,
                             width: layout.frameWidth, height: layout.frameHeight),
            clientX: layout.clientX,
            clientY: layout.clientY,
            clientWidth: layout.clientWidth,
            clientHeight: layout.clientHeight
        )
        guard managed.lastAppliedGeometry != application else { return false }
        let old = managed.lastAppliedGeometry
        let isMove = old.map {
            $0.frame.width == application.frame.width && $0.frame.height == application.frame.height
                && $0.clientX == application.clientX && $0.clientY == application.clientY
                && $0.clientWidth == application.clientWidth && $0.clientHeight == application.clientHeight
        } ?? false
        managed.lastAppliedGeometry = application
        if isMove {
            // The client goes along with its frame.
            XMoveWindow(display, managed.frame, Int32(constrainedFrame.x), Int32(constrainedFrame.y))
            sendConfigureNotify(managed, frame: constrainedFrame)
            return true
        }
        XMoveResizeWindow(
            display,
            managed.frame,
            Int32(constrainedFrame.x),
            Int32(constrainedFrame.y),
            UInt32(layout.frameWidth),
            UInt32(layout.frameHeight)
        )
        XMoveResizeWindow(
            display,
            managed.client,
            Int32(layout.clientX),
            Int32(layout.clientY),
            UInt32(layout.clientWidth),
            UInt32(layout.clientHeight)
        )
        sendConfigureNotify(managed, frame: constrainedFrame)
        return true
    }

    func sendConfigureNotify(_ managed: ManagedWindow, frame: FrameRect) {
        let layout = managed.layout
        var event = XEvent()
        event.xconfigure.type = XEventKind.configureNotify
        event.xconfigure.display = display
        event.xconfigure.event = managed.client
        event.xconfigure.window = managed.client
        event.xconfigure.x = Int32(frame.x + layout.clientX)
        event.xconfigure.y = Int32(frame.y + layout.clientY)
        event.xconfigure.width = Int32(layout.clientWidth)
        event.xconfigure.height = Int32(layout.clientHeight)
        event.xconfigure.border_width = 0
        event.xconfigure.above = 0
        event.xconfigure.override_redirect = 0
        XSendEvent(display, managed.client, 0, XEventMask.structureNotify, &event)
    }

    func sendClientOffsetMessage(_ managed: ManagedWindow) {
        let layout = managed.layout
        guard resources.positionIsFrame,
              layout.clientX != 0 || layout.clientY != 0,
              props.readLongs(from: managed.client, property: known.motifWmMessages, type: 0, limit: 256)
                .contains(Int(known.motifWmOffset)) else { return }
        let offset = gravityOffset(
            managed.windowGravity, layout: layout, borderWidth: managed.originalBorderWidth
        )
        var event = XEvent()
        event.xclient.type = XEventKind.clientMessage
        event.xclient.display = display
        event.xclient.window = managed.client
        event.xclient.message_type = known.motifWmMessages
        event.xclient.format = 32
        event.xclient.data.l.0 = Int(truncatingIfNeeded: known.motifWmOffset)
        event.xclient.data.l.1 = offset.x
        event.xclient.data.l.2 = managed.windowGravity == 5
            ? (layout.clientY - layout.clientX) / 2 : offset.y
        _ = withUnsafeMutablePointer(to: &event) {
            XSendEvent(display, managed.client, 0, 0, $0)
        }
    }

    func toggleMaximize(_ managed: ManagedWindow) {
        if managed.restoreGeometry == nil { maximize(managed) } else { restore(managed) }
    }

    func maximize(_ managed: ManagedWindow) {
        guard managed.policy.canMaximize else { return }
        if managed.restoreGeometry == nil { managed.restoreGeometry = currentFrameRect(managed) }
        resizeMaximized(managed)
        publishWindowState(managed)
        draw(managed)
    }

    func resizeMaximized(_ managed: ManagedWindow) {
        let shadow = clientShadowExtents(managed)
        let area = shadow.around(workarea())
        let metrics = managed.policy.metrics
        let constrained = managed.sizeConstraints.constrain(
            width: area.width - metrics.border * 2,
            height: area.height - metrics.titleHeight - metrics.border * 2
        )
        managed.clientWidth = constrained.width
        managed.clientHeight = constrained.height
        applyGeometry(managed, frame: area, allowOffscreen: !shadow.isZero)
    }

    /// The invisible shadow (_GTK_FRAME_EXTENTS) around a window that draws
    /// its own frame. Zero for windows dtwm decorates: there the client
    /// drops its shadow, and it would only make the frame too big.
    func clientShadowExtents(_ managed: ManagedWindow) -> ClientShadowExtents {
        guard !managed.policy.hasBorder, !managed.policy.hasTitle else { return .zero }
        let values = props.readLongs(from: managed.client, property: atoms["_GTK_FRAME_EXTENTS"],
                               type: Atom(6), limit: 4)
        // A shadow wider than this is a broken property, not a shadow.
        guard values.count == 4, values.allSatisfy({ (0...256).contains($0) }) else { return .zero }
        return ClientShadowExtents(left: values[0], right: values[1], top: values[2], bottom: values[3])
    }

    func restoreGeometry(_ managed: ManagedWindow) {
        guard let geometry = managed.restoreGeometry else { return }
        managed.restoreGeometry = nil
        let metrics = managed.policy.metrics
        managed.clientWidth = max(1, geometry.width - metrics.border * 2)
        managed.clientHeight = max(1, geometry.height - metrics.titleHeight - metrics.border * 2)
        applyGeometry(managed, frame: geometry)
        publishWindowState(managed)
        draw(managed)
    }

    func workarea() -> FrameRect {
        let screenWidth = Int(XDisplayWidth(display, screen))
        let screenHeight = Int(XDisplayHeight(display, screen))
        var left = 0
        var right = 0
        var top = 0
        var bottom = 0

        for window in desktopWindows.all {
            var strut = props.readLongs(from: window, property: known.netWmStrutPartial, type: Atom(6), limit: 12)
            let partial = strut.count == 12
            if !partial {
                strut = props.readLongs(from: window, property: known.netWmStrut, type: Atom(6), limit: 4)
            }
            guard strut.count >= 4 else { continue }
            if !partial || (strut[4] <= screenHeight - 1 && strut[5] >= 0 && strut[4] <= strut[5]) {
                left = max(left, min(strut[0], screenWidth))
            }
            if !partial || (strut[6] <= screenHeight - 1 && strut[7] >= 0 && strut[6] <= strut[7]) {
                right = max(right, min(strut[1], screenWidth))
            }
            if !partial || (strut[8] <= screenWidth - 1 && strut[9] >= 0 && strut[8] <= strut[9]) {
                top = max(top, min(strut[2], screenHeight))
            }
            if !partial || (strut[10] <= screenWidth - 1 && strut[11] >= 0 && strut[10] <= strut[11]) {
                bottom = max(bottom, min(strut[3], screenHeight))
            }
        }

        left = min(left, max(screenWidth - 1, 0))
        top = min(top, max(screenHeight - 1, 0))
        right = min(right, max(screenWidth - left - 1, 0))
        bottom = min(bottom, max(screenHeight - top - 1, 0))
        return FrameRect(
            x: left,
            y: top,
            width: screenWidth - left - right,
            height: screenHeight - top - bottom
        )
    }

    /// Once the current workspace has four ordinary windows, arrange them in
    /// a 2x2 grid inside the workarea (which already excludes the bottom dock).
    /// Respect each client's move/resize policy and ICCCM size constraints; if
    /// any client cannot fit, leave the current layout untouched.
    @discardableResult
    func tileFourWindowsIfReady() -> Bool {
        let candidates = clientListOrder.compactMap { windows[$0] }.filter {
            $0.transientFor == nil
                && isVisible($0)
                && !$0.minimized
                && $0.restoreGeometry == nil
                && $0.fullscreenGeometry == nil
        }
        guard candidates.count == 4,
              candidates.allSatisfy({ $0.policy.canMove && $0.policy.canResize }) else {
            return false
        }

        let area = workarea()
        let gap = 8
        let slotWidth = (area.width - gap) / 2
        let slotHeight = (area.height - gap) / 2
        guard slotWidth > 0, slotHeight > 0 else { return false }

        var placements: [(window: ManagedWindow, width: Int, height: Int, frame: FrameRect)] = []
        for (index, managed) in candidates.enumerated() {
            let metrics = managed.policy.metrics
            let availableWidth = slotWidth - metrics.border * 2
            let availableHeight = slotHeight - metrics.titleHeight - metrics.border * 2
            guard availableWidth > 0, availableHeight > 0 else { return false }
            let size = managed.sizeConstraints.constrain(width: availableWidth, height: availableHeight)
            guard size.width <= availableWidth, size.height <= availableHeight else { return false }

            let layout = FrameLayout(clientWidth: size.width, clientHeight: size.height, metrics: metrics)
            let column = index % 2
            let row = index / 2
            let slotX = area.x + column * (slotWidth + gap)
            let slotY = area.y + row * (slotHeight + gap)
            let x = slotX + (slotWidth - layout.frameWidth) / 2
            let y = slotY + (slotHeight - layout.frameHeight) / 2
            placements.append((managed, size.width, size.height,
                               FrameRect(x: x, y: y, width: layout.frameWidth, height: layout.frameHeight)))
        }

        for placement in placements {
            placement.window.clientWidth = placement.width
            placement.window.clientHeight = placement.height
            _ = applyGeometry(placement.window, frame: placement.frame)
            draw(placement.window)
        }
        return true
    }

    func updateWorkarea() {
        let area = workarea()
        let values = Array(repeating: [area.x, area.y, area.width, area.height], count: workspaces.count)
            .flatMap { $0 }
        props.writeCardinals(values, to: root, property: known.netWorkarea)
        for managed in windows.values where managed.restoreGeometry != nil {
            resizeMaximized(managed)
            draw(managed)
        }
    }

    func constrainedRestoreGeometry(
        _ geometry: FrameRect,
        metrics: FrameMetrics,
        constraints: ClientSizeConstraints,
        gravity: Int
    ) -> FrameRect {
        let clientWidth = max(1, geometry.width - metrics.border * 2)
        let clientHeight = max(1, geometry.height - metrics.titleHeight - metrics.border * 2)
        let constrained = constraints.constrain(width: clientWidth, height: clientHeight)
        let frameWidth = constrained.width + metrics.border * 2
        let frameHeight = constrained.height + metrics.titleHeight + metrics.border * 2
        return gravityAnchoredFrame(geometry, width: frameWidth, height: frameHeight, gravity: gravity)
    }

    func gravityAnchoredFrame(_ rect: FrameRect, width: Int, height: Int, gravity: Int) -> FrameRect {
        let deltaX = width - rect.width
        let deltaY = height - rect.height
        let horizontalAnchor: Int
        let verticalAnchor: Int
        switch gravity {
        case 2: horizontalAnchor = 1; verticalAnchor = 0       // North
        case 3: horizontalAnchor = 2; verticalAnchor = 0       // NorthEast
        case 4: horizontalAnchor = 0; verticalAnchor = 1       // West
        case 5: horizontalAnchor = 1; verticalAnchor = 1       // Center
        case 6: horizontalAnchor = 2; verticalAnchor = 1       // East
        case 7: horizontalAnchor = 0; verticalAnchor = 2       // SouthWest
        case 8: horizontalAnchor = 1; verticalAnchor = 2       // South
        case 9: horizontalAnchor = 2; verticalAnchor = 2       // SouthEast
        default: horizontalAnchor = 0; verticalAnchor = 0     // Unmap/NorthWest/Static
        }
        return FrameRect(
            x: rect.x - deltaX * horizontalAnchor / 2,
            y: rect.y - deltaY * verticalAnchor / 2,
            width: width,
            height: height
        )
    }

    func initialFramePosition(
        client: Window,
        attributes: XWindowAttributes,
        layout: FrameLayout
    ) -> (x: Int32, y: Int32, interactive: Bool) {
        var hints = XSizeHints()
        var supplied: Int = 0
        let hasHints = props.mayHave(XPredefinedAtom.wmNormalHints, on: client)
            && XGetWMNormalHints(display, client, &hints, &supplied) != 0
        let userPositioned = hasHints && Int(hints.flags) & (1 << 0 | 1 << 2) != 0
        if userPositioned || !resources.clientAutoPlace {
            let gravity = hasHints && Int(hints.flags) & (1 << 9) != 0 ? Int(hints.win_gravity) : 1
            let offset = gravityOffset(gravity, layout: layout, borderWidth: Int(attributes.border_width))
            let x = Int(attributes.x) + (resources.positionIsFrame ? offset.x : 0) - layout.clientX
            let y = Int(attributes.y) + (resources.positionIsFrame ? offset.y : 0) - layout.clientY
            let constrained = resources.positionOnScreen
                ? forceOnScreen(FrameRect(x: x, y: y, width: layout.frameWidth, height: layout.frameHeight))
                : FrameRect(x: x, y: y, width: layout.frameWidth, height: layout.frameHeight)
            return (Int32(constrained.x), Int32(constrained.y), false)
        }

        let occupied = windows.values.compactMap { window -> FrameRect? in
            guard isVisible(window), !window.minimized else { return nil }
            return currentFrameRect(window)
        }
        let placement = WindowPlacement(
            screenWidth: Int(XDisplayWidth(display, screen)),
            screenHeight: Int(XDisplayHeight(display, screen))
        ).cascade(
            width: layout.frameWidth,
            height: layout.frameHeight,
            occupied: occupied
        )
        let constrained = resources.positionOnScreen
            ? forceOnScreen(placement)
            : placement
        return (Int32(constrained.x), Int32(constrained.y), resources.interactivePlacement)
    }

    func forceOnScreen(_ rect: FrameRect) -> FrameRect {
        let screenWidth = Int(XDisplayWidth(display, screen))
        let screenHeight = Int(XDisplayHeight(display, screen))
        return FrameRect(
            x: min(max(0, rect.x), max(0, screenWidth - rect.width)),
            y: min(max(0, rect.y), max(0, screenHeight - rect.height)),
            width: rect.width,
            height: rect.height
        )
    }

    func gravityOffset(
        _ gravity: Int, layout: FrameLayout, borderWidth: Int
    ) -> (x: Int, y: Int) {
        guard (0...10).contains(gravity) else { return (0, 0) }
        let right = -layout.clientX + 2 * borderWidth
        let middleY = borderWidth + (layout.clientY - layout.clientX) / 2
        switch gravity {
        case 2: return (borderWidth, layout.clientY)
        case 3: return (right, layout.clientY)
        case 4: return (layout.clientX, middleY)
        case 5: return (0, 0)
        case 6: return (right, middleY)
        case 7: return (layout.clientX, right)
        case 8: return (borderWidth, right)
        case 9: return (right, right)
        default: return (layout.clientX, layout.clientY)
        }
    }
}
