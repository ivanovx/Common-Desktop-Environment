import Foundation

public struct Rect: Equatable, Sendable {
    public var x: Int, y: Int, width: Int, height: Int
    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public func contains(_ px: Int, _ py: Int) -> Bool {
        px >= x && px < x + width && py >= y && py < y + height
    }
    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
}

/// Размери в пиксели. CDE има три резолюции: high (48px икони), medium (32), low (24).
public struct PanelMetrics: Equatable, Sendable {
    public var iconSize: Int
    public var padding = 5
    public var labelHeight: Int
    public var handleWidth = 14
    public var arrowHeight = 14
    public var workspaceButtonWidth: Int
    public var gap = 2

    public init(iconSize: Int, labelHeight: Int, workspaceButtonWidth: Int) {
        self.iconSize = iconSize
        self.labelHeight = labelHeight
        self.workspaceButtonWidth = workspaceButtonWidth
    }

    public static func make(resolution: PanelResolution, displayWidth: Int,
                            showLabels: Bool) -> PanelMetrics {
        var r = resolution
        if r == .matchDisplay {
            r = displayWidth >= 1280 ? .high : (displayWidth >= 1024 ? .medium : .low)
        }
        let icon: Int, ws: Int
        switch r {
        case .high, .matchDisplay: icon = 48; ws = 64
        case .medium: icon = 32; ws = 52
        case .low: icon = 24; ws = 44
        }
        return PanelMetrics(iconSize: icon, labelHeight: showLabels ? 14 : 0, workspaceButtonWidth: ws)
    }

    public var cellWidth: Int { iconSize + 2 * padding }
    public var cellHeight: Int { iconSize + 2 * padding + labelHeight }
}

public struct LayoutItem: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case handle(left: Bool)
        case sideFrame(left: Bool)
        case startButton
        case activeWindow(index: Int)
        case clock
        case control(box: Int, index: Int)
        case subpanelArrow(box: Int, index: Int)
        case switchControl(index: Int)
        case workspace(index: Int)
    }
    public var kind: Kind
    public var rect: Rect
}

public struct PanelLayout: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var items: [LayoutItem]

    public func item(at x: Int, _ y: Int) -> LayoutItem? {
        // стрелките лежат над клетките, затова търсим отзад напред
        items.last(where: { $0.rect.contains(x, y) })
    }

    public static func compute(_ config: FpConfiguration, metrics m: PanelMetrics,
                               workspaceCount: Int) -> PanelLayout {
        var items: [LayoutItem] = []
        let barHeight = m.arrowHeight + m.cellHeight
        var x = 0

        if config.panel.displayHandles {
            items.append(.init(kind: .handle(left: true),
                               rect: Rect(x: 0, y: 0, width: m.handleWidth, height: barHeight)))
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
                                           rect: Rect(x: x, y: 0, width: m.cellWidth, height: m.arrowHeight)))
                    }
                    items.append(.init(kind: .control(box: bi, index: ci),
                                       rect: Rect(x: x, y: m.arrowHeight, width: m.cellWidth, height: m.cellHeight)))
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
                            rect: Rect(x: x + m.gap + col * (m.workspaceButtonWidth + m.gap),
                                       y: m.gap + row * (bh + m.gap),
                                       width: m.workspaceButtonWidth, height: bh)))
                    }
                    x += m.gap + cols * (m.workspaceButtonWidth + m.gap)
                    for (si, _) in sw.controls.enumerated() {
                        items.append(.init(kind: .switchControl(index: si),
                                           rect: Rect(x: x, y: m.arrowHeight, width: m.cellWidth, height: m.cellHeight)))
                        x += m.cellWidth
                    }
                }
            }
        }

        if config.panel.displayHandles {
            items.append(.init(kind: .handle(left: false),
                               rect: Rect(x: x, y: 0, width: m.handleWidth, height: barHeight)))
            x += m.handleWidth
        }
        return PanelLayout(width: x, height: barHeight, items: items)
    }

    /// Фиксирано оформление по цялата ширина с активни прозорци на два реда.
    public static func dock(_ config: FpConfiguration, metrics m: PanelMetrics,
                            workspaceCount: Int, displayWidth: Int,
                            activeWindowCount: Int) -> PanelLayout {
        let width = max(displayWidth, 1)
        let sideWidth = max(width / 20, 1)
        let contentWidth = max(width - 2 * sideWidth, 0)
        let startWidth = min(110, contentWidth / 8)
        let clockWidth = min(136, contentWidth / 8)
        let flexibleWidth = max(contentWidth - startWidth - clockWidth, 0)

        var iconConfig = config
        iconConfig.panel.displayHandles = false
        let iconLayout = compute(iconConfig, metrics: m, workspaceCount: workspaceCount)
        var iconItems: [LayoutItem] = []
        var removedWidth = 0
        for item in iconLayout.items {
            var remove = false
            switch item.kind {
            case .control(let box, let index):
                remove = iconConfig.boxes[box].controls[index].control.type == .clock
                if remove { removedWidth += item.rect.width }
            case .subpanelArrow(let box, let index):
                remove = iconConfig.boxes[box].controls[index].control.type == .clock
            case .switchControl(let index):
                remove = iconConfig.workspaceSwitch?.controls[index].type == .clock
                if remove { removedWidth += item.rect.width }
            default:
                break
            }
            if !remove {
                var adjusted = item
                adjusted.rect.x -= removedWidth
                iconItems.append(adjusted)
            }
        }
        let naturalIconWidth = max(iconLayout.width - removedWidth, 0)
        let minimumWindowWidth = min(260, flexibleWidth / 3)
        let iconWidth = min(naturalIconWidth, max(flexibleWidth - minimumWindowWidth, 0))
        let iconX = width - sideWidth - clockWidth - iconWidth
        let windowX = sideWidth + startWidth
        let windowWidth = max(iconX - windowX, 0)
        // Намаляваме дока приблизително с 10%; височината на реда с икони
        // остава долна граница, за да не се отрязват контролите.
        let naturalHeight = max(76, iconLayout.height + 4)
        let panelHeight = max(iconLayout.height, max(68, Int((Double(naturalHeight) * 0.9).rounded())))
        let iconY = (panelHeight - iconLayout.height) / 2

        var items: [LayoutItem] = [
            .init(kind: .sideFrame(left: true),
                  rect: Rect(x: 0, y: 0, width: sideWidth, height: panelHeight)),
            .init(kind: .startButton,
                  rect: Rect(x: sideWidth, y: 0, width: startWidth, height: panelHeight)),
            .init(kind: .sideFrame(left: false),
                  rect: Rect(x: width - sideWidth, y: 0, width: sideWidth, height: panelHeight)),
            .init(kind: .clock,
                  rect: Rect(x: width - sideWidth - clockWidth, y: 0,
                             width: clockWidth, height: panelHeight)),
        ]

        if activeWindowCount > 0, windowWidth > 0 {
            let columns = (activeWindowCount + 1) / 2
            for index in 0..<activeWindowCount {
                let row = index < columns ? 0 : 1
                let column = index < columns ? index : index - columns
                let x = windowX + column * windowWidth / columns
                let nextX = windowX + (column + 1) * windowWidth / columns
                let rowHeight = panelHeight / 2
                items.append(.init(
                    kind: .activeWindow(index: index),
                    rect: Rect(x: x, y: row * rowHeight, width: nextX - x,
                               height: row == 1 ? panelHeight - rowHeight : rowHeight)))
            }
        }

        for item in iconItems where item.rect.maxX <= iconWidth {
            items.append(.init(
                kind: item.kind,
                rect: Rect(x: iconX + item.rect.x, y: iconY + item.rect.y,
                           width: item.rect.width, height: item.rect.height)))
        }

        return PanelLayout(width: width, height: panelHeight, items: items)
    }

    /// Вертикален подпанел (изскача над контрола).
    public static func subpanel(_ node: SubpanelNode, metrics m: PanelMetrics)
        -> (width: Int, height: Int, titleHeight: Int, cells: [Rect])
    {
        let titleH = (node.spec.title?.isEmpty == false) ? 18 : 0
        let cellH = m.iconSize + 2 * m.padding + 14   // в подпанела етикетите са винаги видими
        var cells: [Rect] = []
        var y = titleH
        for _ in node.controls {
            cells.append(Rect(x: 0, y: y, width: m.cellWidth + 40, height: cellH))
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
