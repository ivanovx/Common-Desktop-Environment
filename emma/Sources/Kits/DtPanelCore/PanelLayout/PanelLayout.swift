import EDSGeometry
import Foundation

public struct PanelLayout: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var items: [LayoutItem]

    public func item(at x: Int, _ y: Int) -> LayoutItem? {
        // стрелките лежат над клетките, затова търсим отзад напред
        items.last(where: { $0.rect.contains(x: x, y: y) })
    }

    public static func compute(_ config: FpConfiguration, metrics m: PanelMetrics,
                               workspaceCount: Int) -> PanelLayout {
        var items: [LayoutItem] = []
        let barHeight = m.arrowHeight + m.cellHeight
        var x = 0

        if config.panel.displayHandles {
            items.append(.init(kind: .handle(left: true),
                               rect: PixelRect(x: 0, y: 0, width: m.handleWidth, height: barHeight)))
            x += m.handleWidth
        }

        enum Entry { case control(Int), workspaceSwitch }

        for (bi, box) in config.boxes.enumerated() {
            // Превключвателят се вмъква сред контролите според POSITION_HINTS.
            var entries: [(hint: Int, entry: Entry)] = box.controls.enumerated().map {
                ($0.element.control.positionHints, .control($0.offset))
            }
            if let sw = config.workspaceSwitch, sw.spec.containerName == box.spec.name {
                let pos = entries.firstIndex(where: { $0.hint > sw.spec.positionHints }) ?? entries.count
                entries.insert((sw.spec.positionHints, .workspaceSwitch), at: pos)
            }

            for (_, entry) in entries {
                switch entry {
                case .control(let ci):
                    let node = box.controls[ci]
                    if node.subpanel != nil {
                        items.append(.init(kind: .subpanelArrow(box: bi, index: ci),
                                           rect: PixelRect(x: x, y: 0, width: m.cellWidth, height: m.arrowHeight)))
                    }
                    items.append(.init(kind: .control(box: bi, index: ci),
                                       rect: PixelRect(x: x, y: m.arrowHeight, width: m.cellWidth, height: m.cellHeight)))
                    x += m.cellWidth

                case .workspaceSwitch:
                    guard let sw = config.workspaceSwitch else { continue }
                    let rows = max(1, sw.spec.numberOfRows)
                    let cols = max(1, (max(workspaceCount, 1) + rows - 1) / rows)
                    let bh = (barHeight - (rows + 1) * m.gap) / rows
                    for w in 0..<max(workspaceCount, 0) {
                        let col = w / rows, row = w % rows
                        items.append(.init(
                            kind: .workspace(index: w),
                            rect: PixelRect(x: x + m.gap + col * (m.workspaceButtonWidth + m.gap),
                                       y: m.gap + row * (bh + m.gap),
                                       width: m.workspaceButtonWidth, height: bh)))
                    }
                    x += m.gap + cols * (m.workspaceButtonWidth + m.gap)
                    for (si, _) in sw.controls.enumerated() {
                        items.append(.init(kind: .switchControl(index: si),
                                           rect: PixelRect(x: x, y: m.arrowHeight, width: m.cellWidth, height: m.cellHeight)))
                        x += m.cellWidth
                    }
                }
            }
        }

        if config.panel.displayHandles {
            items.append(.init(kind: .handle(left: false),
                               rect: PixelRect(x: x, y: 0, width: m.handleWidth, height: barHeight)))
            x += m.handleWidth
        }
        return PanelLayout(width: x, height: barHeight, items: items)
    }

    /// Fits the italic label of the Launch button, its arrow and S-curve.
    public static let launchTextWidth = 98

    /// JDS-style bottom panel: Launch, EDS controls, active-window buttons,
    /// workspace switcher and an LCD clock at the far right.
    public static func dock(_ config: FpConfiguration, metrics m: PanelMetrics,
                            workspaceCount: Int, displayWidth: Int,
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

        var candidates: [(box: Int, index: Int)] = []
        for (boxIndex, box) in config.boxes.enumerated() {
            for (controlIndex, node) in box.controls.enumerated() {
                let control = node.control
                guard !control.delete, control.type != .client,
                      control.pushAction != nil || control.fileName != nil
                        || control.icon != nil || node.subpanel != nil else { continue }
                candidates.append((box: boxIndex, index: controlIndex))
            }
        }
        let controlSlotWidth = 24
        let launcherButtonWidth = 44
        let launcherIconsWidth = 2 * launcherButtonWidth
        let launcherEnd = startWidth + launcherIconsWidth
        let availableControlWidth = max(workspaceX - launcherEnd - 184, 0)
        let visibleControlCount = min(candidates.count, availableControlWidth / controlSlotWidth)
        let controlsStart = launcherEnd
        var items: [LayoutItem] = [
            .init(kind: .startButton,
                  rect: PixelRect(x: 0, y: 0, width: startWidth, height: panelHeight)),
            .init(kind: .fileManager,
                  rect: PixelRect(x: startWidth, y: 0, width: launcherButtonWidth, height: panelHeight)),
            .init(kind: .textEditor,
                  rect: PixelRect(x: startWidth + launcherButtonWidth, y: 0,
                             width: launcherButtonWidth, height: panelHeight)),
        ]

        for slot in 0..<visibleControlCount {
            let candidate = candidates[slot]
            let x = controlsStart + slot * controlSlotWidth
            items.append(.init(
                kind: .control(box: candidate.box, index: candidate.index),
                rect: PixelRect(x: x, y: 0, width: controlSlotWidth, height: panelHeight)
            ))
            if config.boxes[candidate.box].controls[candidate.index].subpanel != nil {
                items.append(.init(
                    kind: .subpanelArrow(box: candidate.box, index: candidate.index),
                    rect: PixelRect(x: x + controlSlotWidth - 10, y: 2, width: 10, height: 10)
                ))
            }
        }

        let taskStart = controlsStart + visibleControlCount * controlSlotWidth
        let taskWidth = max(workspaceX - taskStart, 0)
        if activeWindowCount > 0, taskWidth > 0 {
            let minimumTaskWidth = 92
            let rawColumns = min(3, max(1, taskWidth / minimumTaskWidth))
            let needsPaging = activeWindowCount > rawColumns * 2
            let pageButtonWidth = needsPaging ? min(18, max(taskWidth / 6, 1)) : 0
            let tasksWidth = max(taskWidth - 2 * pageButtonWidth, 1)
            let columns = min(3, max(1, tasksWidth / minimumTaskWidth))
            let visibleTaskCount = min(activeWindowCount, columns * 2)
            let lastOffset = max(0, activeWindowCount - visibleTaskCount)
            let offset = min(max(activeWindowOffset, 0), lastOffset)
            let buttonWidth = max(1, tasksWidth / columns)
            if needsPaging, offset > 0 {
                items.append(.init(
                    kind: .taskPage(backward: true),
                    rect: PixelRect(x: taskStart, y: 0, width: pageButtonWidth, height: panelHeight)
                ))
            }
            for index in 0..<visibleTaskCount {
                let slot = index
                let row = slot / columns
                let column = slot % columns
                items.append(.init(
                    kind: .activeWindow(index: offset + index),
                    rect: PixelRect(x: taskStart + pageButtonWidth + column * buttonWidth,
                               y: row == 0 ? 0 : 23, width: buttonWidth, height: 22)
                ))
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

    /// Вертикален подпанел (изскача над контрола).
    public static func subpanel(_ node: SubpanelNode, metrics m: PanelMetrics)
        -> (width: Int, height: Int, titleHeight: Int, cells: [PixelRect])
    {
        let titleH = (node.spec.title?.isEmpty == false) ? 18 : 0
        let cellH = m.iconSize + 2 * m.padding + 14   // в подпанела етикетите са винаги видими
        var cells: [PixelRect] = []
        var y = titleH
        for _ in node.controls {
            cells.append(PixelRect(x: 0, y: y, width: m.cellWidth + 40, height: cellH))
            y += cellH
        }
        return (m.cellWidth + 40, max(y, 1), titleH, cells)
    }

    /// Позиция на прозореца: по подразбиране долен център; PANEL_GEOMETRY отмества (+x+y / -x-y).
    public static func placement(geometry: XGeometry?, screenWidth: Int, screenHeight: Int,
                                 width: Int, height: Int) -> (x: Int, y: Int) {
        guard var g = geometry else { return ((screenWidth - width) / 2, screenHeight - height) }
        g.flags.subtract([.width, .height])
        let r = g.resolved(screenWidth: screenWidth, screenHeight: screenHeight,
                           defaultWidth: width, defaultHeight: height)
        return (r.x, r.y)
    }
}
