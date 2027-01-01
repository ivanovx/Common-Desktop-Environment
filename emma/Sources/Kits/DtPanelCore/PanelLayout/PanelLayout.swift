import EDSGeometry
import Foundation

public struct PanelLayout: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var items: [LayoutItem]

    public func item(at x: Int, _ y: Int) -> LayoutItem? {
        items.first(where: { $0.rect.contains(x: x, y: y) })
    }

    /// Fits the italic label of the Launch button, its arrow and S-curve.
    public static let launchTextWidth = 98

    /// JDS-style bottom panel: Launch, the buttons of the open windows,
    /// workspace switcher and an LCD clock at the far right.
    public static func dock(workspaceCount: Int, displayWidth: Int,
                            activeWindowCount: Int, activeWindowOffset: Int = 0,
                            startWidth: Int = launchTextWidth) -> PanelLayout {
        let width = max(displayWidth, 1)
        let panelHeight = 45
        // The two-line LCD clock needs only the width of "Thu, 17 Dec 2026".
        let clockWidth = 104
        let workspaceCount = max(1, workspaceCount)
        let workspaceColumns = max(1, (workspaceCount + 1) / 2)
        // Full names on a wide screen, numbers on a narrow one.
        let preferredWorkspaceButton = width >= 1280 ? 92 : 24
        let workspaceWidth = min(width / 3, max(52, workspaceColumns * preferredWorkspaceButton + 8))
        let clockX = max(startWidth, width - clockWidth)
        let workspaceX = max(startWidth, clockX - workspaceWidth)

        var items: [LayoutItem] = [
            .init(kind: .startButton,
                  rect: PixelRect(x: 0, y: 0, width: startWidth, height: panelHeight)),
        ]

        let taskStart = startWidth + 4
        let taskWidth = max(workspaceX - taskStart, 0)
        if activeWindowCount > 0, taskWidth > 0 {
            let minimumTaskWidth = 92
            let needsPaging = activeWindowCount > max(1, taskWidth / minimumTaskWidth) * 2
            let pageButtonWidth = needsPaging ? min(18, max(taskWidth / 6, 1)) : 0
            let tasksWidth = max(taskWidth - 2 * pageButtonWidth, 1)
            let visibleTaskCount = needsPaging
                ? min(activeWindowCount, max(1, tasksWidth / minimumTaskWidth) * 2) : activeWindowCount
            let grid = WindowButtonGrid(count: visibleTaskCount, width: tasksWidth)
            let lastOffset = max(0, activeWindowCount - visibleTaskCount)
            let offset = min(max(activeWindowOffset, 0), lastOffset)
            if needsPaging, offset > 0 {
                items.append(.init(
                    kind: .taskPage(backward: true),
                    rect: PixelRect(x: taskStart, y: 0, width: pageButtonWidth, height: panelHeight)
                ))
            }
            for index in 0..<visibleTaskCount {
                items.append(.init(kind: .activeWindow(index: offset + index),
                                   rect: grid.cell(index, x: taskStart + pageButtonWidth)))
            }
            if needsPaging, offset + visibleTaskCount < activeWindowCount {
                items.append(.init(
                    kind: .taskPage(backward: false),
                    rect: PixelRect(x: taskStart + taskWidth - pageButtonWidth, y: 0,
                               width: pageButtonWidth, height: panelHeight)
                ))
            }
        }

        let workspaceButtonWidth = max(14, min(preferredWorkspaceButton,
                                               (workspaceWidth - 8) / workspaceColumns))
        for index in 0..<workspaceCount {
            let column = index % workspaceColumns
            let row = index / workspaceColumns
            let x = workspaceX + 4 + column * workspaceButtonWidth
            guard x + workspaceButtonWidth <= clockX - 3 else { break }
            items.append(.init(
                kind: .workspace(index: index),
                rect: PixelRect(x: x, y: row == 0 ? 0 : 23,
                           width: workspaceButtonWidth, height: 22)
            ))
        }

        items.append(.init(
            kind: .clock,
            rect: PixelRect(x: clockX, y: 0, width: min(clockWidth, width - clockX), height: panelHeight)
        ))

        return PanelLayout(width: width, height: panelHeight, items: items)
    }
}
