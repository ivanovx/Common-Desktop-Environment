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

extension FrontPanel {
    func iconPath(for name: String) -> String? {
        if let cached = iconPaths[name] { return cached }
        let resolved = iconLocator.path(for: name, resolution: .matchDisplay)
        iconPaths[name] = resolved
        return resolved
    }

    func drawPanel(_ context: OpaquePointer, width: Int, in area: PixelRect? = nil) {
        PanelControls.bar(context, PixelRect(x: 0, y: 0, width: width, height: height))
        for (button, face) in zip(buttons, faces) where area.map({ face.rect.insetBy(-1, -1).touches($0) }) ?? true {
            draw(button, in: context)
        }
    }

    func makeButtons(availableWidth: Int) -> [Button] {
        var result = [
            Button(x: 0, width: launchWidth, title: "Launch", control: .rootMenu, active: launchPressed,
                   iconPath: nil, subpanel: nil, controlSpec: nil, identity: "launch", y: 0, height: height),
        ]
        // The applets, right-aligned; measured once per layout.
        let applets = tray?.shown ?? []
        let appletWidths = measure { context in applets.map { $0.width(context) } } ?? applets.map { _ in 34 }
        let appletGap = 3
        let trayWidth = appletWidths.reduce(0, +) + appletGap * max(0, applets.count - 1)
        let trayX = availableWidth - trayWidth - 8
        var x = launchWidth + 8
        let launcherEnd = min(560, availableWidth * 2 / 5)
        for box in controller.configuration?.boxes ?? [] where !box.spec.delete {
            for node in box.controls where !node.control.delete {
                guard node.control.pushAction != nil || node.control.dropAction != nil
                    || node.subpanel != nil else { continue }
                let width = node.subpanel == nil ? 106 : 110
                guard x + width <= launcherEnd else { break }
                let title = node.control.label
                    ?? node.control.pushAction.flatMap { controller.label(for: $0) }
                    ?? node.control.name
                result.append(Button(
                    x: x, width: width, title: title,
                    control: .none, active: false,
                    iconPath: node.control.icon.flatMap { iconPath(for: $0) },
                    subpanel: node.subpanel?.controls,
                    controlSpec: node.control,
                    identity: "main:\(box.spec.name):\(node.control.name)"
                ))
                x += width + 3
            }
        }
        // Workspace switcher: two rows, so four workspaces make a 2x2 grid.
        let workspaceColumns = (workspaceNames.count + 1) / 2
        let workspaceGap = 2
        let workspaceWidth = Int(Double(min(88, max(48, (workspaceNames.map(\.count).max() ?? 0) * 7 + 14))) * max(1, TextScale.factor))
        let workspaceTotal = workspaceColumns * (workspaceWidth + workspaceGap)
        let iconsWidth = systemTray?.width ?? 0
        let iconsX = trayX - (iconsWidth == 0 ? 0 : iconsWidth + 6)
        if iconsWidth > 0 { systemTray?.place(x: iconsX) }
        let workspaceStart = iconsX - workspaceTotal - (applets.isEmpty && iconsWidth == 0 ? 0 : 6)
        let taskStart = min(x + 4, workspaceStart)
        let taskAreaWidth = max(0, workspaceStart - taskStart - 4)
        // Keep every managed top-level window reachable from the panel. The
        // old cap silently dropped tasks once the task area filled up, which
        // made open windows impossible to restore from the panel.
        let taskColumns = (windowTasks.count + 1) / 2
        let taskGap = taskColumns > 1 ? min(2, taskAreaWidth / (taskColumns - 1)) : 0
        let taskButtonWidth = taskColumns > 0
            ? max(1, (taskAreaWidth - taskGap * (taskColumns - 1)) / taskColumns)
            : 0
        for (index, task) in windowTasks.enumerated() {
            let column = index / 2
            let row = index % 2
            result.append(Button(
                x: taskStart + column * (taskButtonWidth + taskGap), width: taskButtonWidth,
                title: task.title, control: .window(task.window), active: task.active,
                identity: "window:\(task.window)", y: 2 + row * 21, height: 20
            ))
        }
        for index in workspaceNames.indices {
            result.append(Button(
                x: workspaceStart + index % workspaceColumns * (workspaceWidth + workspaceGap),
                width: workspaceWidth, title: workspaceNames[index],
                control: .workspace(index), active: index == currentWorkspace,
                identity: "workspace:\(index)", y: 2 + index / workspaceColumns * 21, height: 20
            ))
        }
        var appletX = trayX
        for (applet, width) in zip(applets, appletWidths) {
            result.append(Button(
                x: appletX, width: width, title: applet.title, control: .applet(applet.id), active: false,
                identity: "applet:" + applet.id, y: 3, height: 39
            ))
            appletX += width + appletGap
        }
        return result
    }

    func draw(_ button: Button, in context: OpaquePointer) {
        let rect = PixelRect(x: button.x, y: button.y, width: button.width, height: button.height)
        switch button.control {
        case .rootMenu:
            PanelControls.launchButton(context, rect, launchContent, pressed: button.active)
        case .applet(let id):
            tray?.applet(id)?.draw(context, rect)
        default:
            let hasArrow = button.subpanel != nil
            var isTask = false
            if case .window = button.control { isTask = true }
            PanelControls.button(context, rect, label: button.title, active: button.active,
                                 leading: button.iconPath == nil ? 0 : 24, trailing: hasArrow ? 12 : 0,
                                 centered: !isTask && button.iconPath == nil)
            if hasArrow {
                PanelControls.arrow(context, x: Double(rect.maxX) - 9, y: Double(rect.y) + 16, .up)
            }
            paintIcon(button.iconPath, in: context, x: button.x + 5, y: 13, size: 20)
        }
    }

    /// Paints the icon at `path` (any format DesktopIconCache decodes) into
    /// the raster, so an Expose only re-copies the raster.
    func paintIcon(_ path: String?, in context: OpaquePointer, x: Int, y: Int, size: Int) {
        guard let path else { return }
        let key = "\(path)@\(size)"
        if iconSurfaces[key] == nil, let decoded = DesktopIconCache.decode(path, size: size) {
            iconSurfaces[key] = decoded
        }
        guard let surface = iconSurfaces[key] else { return }
        cairo_save(context)
        cairo_set_source_surface(context, surface, Double(x), Double(y))
        cairo_paint(context)
        cairo_restore(context)
    }

    /// Text metrics outside a paint pass (layout needs widths first).
    func measure<T>(_ body: (OpaquePointer) -> T) -> T? {
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1) else { return nil }
        defer { cairo_surface_destroy(surface) }
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        guard let context = cairo_create(surface) else { return nil }
        defer { cairo_destroy(context) }
        return body(context)
    }
}
