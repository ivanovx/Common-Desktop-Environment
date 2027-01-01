import Foundation

/// Размери в пиксели. EDS има три резолюции: high (48px икони), medium (32), low (24).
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
