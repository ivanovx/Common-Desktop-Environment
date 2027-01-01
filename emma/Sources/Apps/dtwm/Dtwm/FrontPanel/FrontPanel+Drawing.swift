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
    func drawPanel(_ context: OpaquePointer, width: Int, in area: PixelRect? = nil) {
        PanelControls.bar(context, PixelRect(x: 0, y: 0, width: width, height: height))
        for (button, face) in zip(buttons, faces) where area.map({ face.rect.insetBy(-1, -1).touches($0) }) ?? true {
            draw(button, in: context)
        }
    }

    func makeButtons(availableWidth: Int) -> [Button] {
        var result = [
            Button(x: 0, width: launchWidth, title: "Launch", control: .rootMenu, active: launchPressed,
                   identity: "launch", y: 0, height: height),
        ]
        // The applets, right-aligned; measured once per layout.
        let applets = tray?.shown ?? []
        let appletWidths = measure { context in applets.map { $0.width(context) } } ?? applets.map { _ in 34 }
        let appletGap = 3
        let trayWidth = appletWidths.reduce(0, +) + appletGap * max(0, applets.count - 1)
        let trayX = availableWidth - trayWidth - 8
        // Workspace switcher: two rows, so four workspaces make a 2x2 grid.
        let workspaceColumns = (workspaceNames.count + 1) / 2
        let workspaceGap = 2
        let workspaceWidth = Int(Double(min(88, max(48, (workspaceNames.map(\.count).max() ?? 0) * 7 + 14))) * max(1, TextScale.factor))
        let workspaceTotal = workspaceColumns * (workspaceWidth + workspaceGap)
        let iconsWidth = systemTray?.width ?? 0
        let iconsX = trayX - (iconsWidth == 0 ? 0 : iconsWidth + 6)
        if iconsWidth > 0 { systemTray?.place(x: iconsX) }
        let workspaceStart = iconsX - workspaceTotal - (applets.isEmpty && iconsWidth == 0 ? 0 : 6)
        let taskStart = min(launchWidth + 8, workspaceStart)
        let taskAreaWidth = max(0, workspaceStart - taskStart - 4)
        // Keep every managed top-level window reachable from the panel. The
        // old cap silently dropped tasks once the task area filled up, which
        // made open windows impossible to restore from the panel.
        let grid = WindowButtonGrid(count: windowTasks.count, width: taskAreaWidth)
        for (index, task) in windowTasks.enumerated() {
            let rect = grid.cell(index, x: taskStart).insetBy(1, 1)
            result.append(Button(
                x: rect.x, width: rect.width, title: task.title, control: .window(task.window), active: task.active,
                identity: "window:\(task.window)", y: rect.y, height: rect.height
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
        case .window:
            PanelControls.button(context, rect, label: button.title, active: button.active, centered: false)
        case .workspace:
            PanelControls.button(context, rect, label: button.title, active: button.active)
        }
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
