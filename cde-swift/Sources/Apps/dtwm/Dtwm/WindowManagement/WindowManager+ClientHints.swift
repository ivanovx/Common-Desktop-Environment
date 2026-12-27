import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

extension WindowManager {
    func readTitle(_ client: Window) -> String {
        var type: Atom = 0
        var format: Int32 = 0
        var count: UInt = 0
        var remaining: UInt = 0
        var data: UnsafeMutablePointer<UInt8>?
        let status = XGetWindowProperty(
            display, client, known.netWmName, 0, 1024, 0, known.utf8String,
            &type, &format, &count, &remaining, &data
        )
        if status == 0, format == 8, count > 0, let data {
            defer { XFree(data) }
            return String(decoding: UnsafeBufferPointer(start: data, count: Int(count)), as: UTF8.self)
        }
        if let data { XFree(data) }

        var legacyName: UnsafeMutablePointer<CChar>?
        guard XFetchName(display, client, &legacyName) != 0, let legacyName else { return "" }
        defer { XFree(legacyName) }
        return String(cString: legacyName)
    }

    func loadSizeHints(for managed: ManagedWindow) {
        var hints = XSizeHints()
        var supplied: Int = 0
        guard XGetWMNormalHints(display, managed.client, &hints, &supplied) != 0 else {
            managed.sizeConstraints = ClientSizeConstraints()
            managed.windowGravity = 1
            return
        }

        let flags = Int(hints.flags)
        managed.windowGravity = flags & (1 << 9) != 0 ? Int(hints.win_gravity) : 1
        let minimumWidth = flags & (1 << 4) != 0 ? Int(hints.min_width) : 1
        let minimumHeight = flags & (1 << 4) != 0 ? Int(hints.min_height) : 1
        let hasBaseSize = flags & (1 << 8) != 0
        managed.sizeConstraints = ClientSizeConstraints(
            minimumWidth: minimumWidth,
            minimumHeight: minimumHeight,
            maximumWidth: flags & (1 << 5) != 0 ? Int(hints.max_width) : nil,
            maximumHeight: flags & (1 << 5) != 0 ? Int(hints.max_height) : nil,
            baseWidth: hasBaseSize ? Int(hints.base_width) : (flags & (1 << 4) != 0 ? minimumWidth : 0),
            baseHeight: hasBaseSize ? Int(hints.base_height) : (flags & (1 << 4) != 0 ? minimumHeight : 0),
            widthIncrement: flags & (1 << 6) != 0 ? Int(hints.width_inc) : 1,
            heightIncrement: flags & (1 << 6) != 0 ? Int(hints.height_inc) : 1,
            minimumAspect: flags & (1 << 7) != 0
                ? AspectRatio(Int(hints.min_aspect.x), Int(hints.min_aspect.y))
                : nil,
            maximumAspect: flags & (1 << 7) != 0
                ? AspectRatio(Int(hints.max_aspect.x), Int(hints.max_aspect.y))
                : nil
        )
        if let maximum = managed.clientResources.maximumClientSize {
            managed.sizeConstraints.maximumWidth = managed.sizeConstraints.maximumWidth.map {
                min($0, max(managed.sizeConstraints.minimumWidth, maximum.width))
            } ?? max(managed.sizeConstraints.minimumWidth, maximum.width)
            managed.sizeConstraints.maximumHeight = managed.sizeConstraints.maximumHeight.map {
                min($0, max(managed.sizeConstraints.minimumHeight, maximum.height))
            } ?? max(managed.sizeConstraints.minimumHeight, maximum.height)
        }
    }

    func loadWMHints(for managed: ManagedWindow, applyInitialState: Bool = false) {
        let namedImage = managed.clientResources.clientIconImage
        let previousPixmap = managed.iconPixmap
        let previousMask = managed.iconMask
        managed.iconPixmap = 0
        managed.iconMask = 0
        if let hints = XGetWMHints(display, managed.client) {
            defer { XFree(hints) }
            let flags = Int(hints.pointee.flags)
            if applyInitialState, flags & (1 << 1) != 0 {
                let initialState = Int(hints.pointee.initial_state)
                if initialState == 3 {
                    managed.minimized = true
                } else if initialState == 1 && managed.minimized && windows[managed.client] != nil {
                    activate(managed)
                }
            }

            if managed.clientResources.useClientIcon || namedImage == nil {
                managed.iconPixmap = flags & (1 << 2) != 0 ? hints.pointee.icon_pixmap : 0
                managed.iconMask = flags & (1 << 5) != 0 ? hints.pointee.icon_mask : 0
            }
            // XUrgencyHint (ICCCM 4.1.2.4) maps to EWMH demands-attention.
            let urgent = flags & (1 << 8) != 0
            if urgent != managed.demandsAttention, windows[managed.client] != nil, !managed.active {
                managed.demandsAttention = urgent
                publishWindowState(managed)
                draw(managed)
            }
            if flags & (1 << 4) != 0 {
                managed.iconX = Int(hints.pointee.icon_x)
                managed.iconY = Int(hints.pointee.icon_y)
            }
        }
        if managed.iconPixmap != 0 && !validClientIcon(managed.iconPixmap) {
            report("invalid or unsupported client icon pixmap for window \(managed.client)")
            managed.iconPixmap = 0
            managed.iconMask = 0
        }
        if managed.iconPixmap == 0, let namedImage {
            if let bitmap = iconBitmapCache?.bitmap(named: namedImage) {
                let minimum = resources.iconImageMinimum ?? (16, 16)
                if Int(bitmap.width) >= minimum.width, Int(bitmap.height) >= minimum.height {
                    managed.iconPixmap = bitmap.pixmap
                    managed.iconMask = bitmap.mask
                } else {
                    report("icon image \(namedImage) is smaller than iconImageMinimum")
                }
            } else {
                report("cannot load icon image \(namedImage)")
            }
        }
        guard managed.iconPixmap != previousPixmap || managed.iconMask != previousMask else { return }
        if let icon = managed.icon {
            clientForIcon.removeValue(forKey: icon.window)
            icon.close()
            managed.icon = nil
        }
        if managed.minimized, windows[managed.client] != nil { showIcon(for: managed) }
    }

    func validClientIcon(_ pixmap: Pixmap) -> Bool {
        var sourceRoot: Window = 0
        var x: Int32 = 0
        var y: Int32 = 0
        var width: UInt32 = 0
        var height: UInt32 = 0
        var border: UInt32 = 0
        var sourceDepth: UInt32 = 0
        let minimum = resources.iconImageMinimum ?? (16, 16)
        return XGetGeometry(
            display, pixmap, &sourceRoot, &x, &y, &width, &height, &border, &sourceDepth
        ) != 0 && sourceRoot == root
            && Int(width) >= minimum.width && Int(height) >= minimum.height
            && (sourceDepth == 1 || sourceDepth == UInt32(depth))
    }

    func readMotifPolicy(
        _ client: Window,
        isTransient: Bool,
        resources: MwmResources? = nil
    ) -> MotifWindowPolicy {
        let property = readLongs(from: client, property: known.motifWmHints, type: known.motifWmHints, limit: 5)
        let effective = resources ?? self.resources
        let systemModalAllowed = !windows.values.contains {
            $0.client != client && $0.policy.inputMode == .systemModal
        }
        return MotifWindowPolicy(
            property: property,
            isTransient: isTransient,
            systemModalAllowed: systemModalAllowed,
            resourceFunctions: MotifWindowPolicy.resourceFunctions(effective.clientFunctions),
            resourceDecorations: MotifWindowPolicy.resourceDecorations(effective.clientDecoration),
            frameBorderWidth: effective.frameBorderWidth,
            resizeBorderWidth: effective.resizeBorderWidth,
            usesDecorationHints: effective.useClientDecorationHints,
            scale: DisplayScale.factor
        ).applying(windowType: readWindowType(client, isTransient: isTransient))
    }

    func updateMotifPolicy(_ managed: ManagedWindow) {
        let frame = currentFrameRect(managed)
        let oldLayout = managed.layout
        let transient = readTransientFor(managed.client)
        managed.clientResources = readClientResources(managed.client)
        managed.policy = readMotifPolicy(
            managed.client,
            isTransient: transient.isTransient,
            resources: managed.clientResources
        )
        managed.transientFor = managed.policy.inputMode == .systemModal
            ? nil
            : validTransientParent(transient.parent, for: managed.client)
        if managed.fullscreenGeometry != nil { managed.policy = managed.policy.fullscreen }
        let newLayout = managed.layout
        let newFrame = FrameRect(
            x: frame.x + oldLayout.clientX - newLayout.clientX,
            y: frame.y + oldLayout.clientY - newLayout.clientY,
            width: newLayout.frameWidth,
            height: newLayout.frameHeight
        )
        applyGeometry(managed, frame: newFrame)
        installModalGrab()
        publishWindowState(managed)
        publishAllowedActions(managed)
        publishFrameExtents(managed)
        draw(managed)
    }

    func readClientResources(_ client: Window) -> MwmResources {
        var hints = XClassHint()
        var instance = "defaults"
        var className = "defaults"
        if XGetClassHint(display, client, &hints) != 0 {
            if let resName = hints.res_name { instance = String(cString: resName) }
            if let resClass = hints.res_class { className = String(cString: resClass) }
            if let resName = hints.res_name { XFree(resName) }
            if let resClass = hints.res_class { XFree(resClass) }
        }
        var effectiveDatabase = ResourceDatabase(resourceDatabase)
        effectiveDatabase.merge(commandLineResourceDatabase)
        var clientResources = MwmResources()
        clientResources.merge(environment: ProcessInfo.processInfo.environment)
        clientResources.merge(
            effectiveDatabase,
            screen: Int(screen),
            screenName: resources.screenNames[Int(screen)],
            client: (instance, className),
            applicationName: applicationName,
            applicationIdentity: applicationIdentity
        )
        return clientResources
    }
}
