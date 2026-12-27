import CDEGeometry
import MotifGraphics

extension IconEditor {
    /// The whole window as it should look now, from the back to the front.
    func iconParts() -> [IconPart] {
        var parts = [
            IconPart(PixelRect(x: 0, y: 0, width: width, height: height), .background),
            IconPart(PixelRect(x: 0, y: 0, width: width, height: 36), .menuBar),
            IconPart(PixelRect(x: 0, y: 36, width: width, height: 48), .toolbar),
        ]
        for (index, action) in Self.actions.enumerated() {
            parts.append(IconPart(PixelRect(x: 6 + index * 66, y: 42, width: 63, height: 36), .action(icon: action.icon, label: action.label)))
        }
        addTools(to: &parts)
        addCanvas(to: &parts)
        if let prompt {
            parts.append(IconPart(PixelRect(x: 0, y: height - 64, width: width - 180, height: 64), .prompt(prompt + promptValue)))
        }
        parts.append(IconPart(
            PixelRect(x: 0, y: height - 36, width: width, height: 36),
            .status("\(doc.width) × \(doc.height) px     \(currentURL?.lastPathComponent ?? "Untitled")     \(message)")))
        return parts
    }

    private static let actions: [(icon: String, label: String)] = [
        ("document-new-symbolic.svg", "New"), ("document-open-symbolic.svg", "Open"),
        ("document-save-symbolic.svg", "Save"), ("document-save-as-symbolic.svg", "Save As"),
        ("edit-undo-symbolic.svg", "Undo"), ("edit-cut-symbolic.svg", "Cut"), ("edit-copy-symbolic.svg", "Copy"),
        ("edit-paste-symbolic.svg", "Paste"), ("object-rotate-right-symbolic.svg", "Rotate"),
        ("object-flip-horizontal-symbolic.svg", "Flip H"), ("object-flip-vertical-symbolic.svg", "Flip V"),
        ("zoom-fit-best-symbolic.svg", "Resize"), ("view-grid-symbolic.svg", "Grid"),
        ("view-grid-symbolic.svg", "Fill"),
    ]

    private func addTools(to parts: inout [IconPart]) {
        let left = width - 180
        func addLabel(_ text: String, y: Int) {
            let frame = PixelRect(x: left + 12, y: y, width: 160, height: 20)
            // Letters may begin a little before their origin.
            parts.append(IconPart(frame, .label(text, size: 13), visible: frame.insetBy(-2, 0)))
        }
        parts.append(IconPart(PixelRect(x: left, y: 84, width: 180, height: height - 120), .toolPanel))
        addLabel("Tools", y: 90)
        for (index, item) in Tool.allCases.enumerated() {
            parts.append(IconPart(PixelRect(x: left + 8, y: 110 + index * 27, width: 164, height: 23), .tool(item.rawValue, isActive: item == tool)))
        }
        addLabel("Color", y: 450)
        for index in 0..<8 {
            let swatch = palette(index)
            let frame = PixelRect(x: left + 12 + (index % 4) * 36, y: 475 + (index / 4) * 30, width: 28, height: 24)
            parts.append(IconPart(frame, .swatch(swatch, isActive: color == swatch), visible: frame.insetBy(-1, -1)))
        }
        parts.append(IconPart(PixelRect(x: left + 12, y: 540, width: 146, height: 26), .customColor))
    }

    /// The icon, its grid and what is being drawn on it.
    private func addCanvas(to parts: inout [IconPart]) {
        let place = canvasGeometry
        let (scale, left, top) = place
        let canvas = PixelRect(x: left, y: top, width: doc.width * scale, height: doc.height * scale)
        parts.append(IconPart(canvas.insetBy(-1, -1), .canvas))
        parts += tiles.tiles(of: doc, at: place)
        if gridEnabled && scale >= 6 { parts.append(IconPart(canvas, .grid(scale: scale), visible: canvas.insetBy(-1, -1))) }
        if let (x, y, width, height) = selection {
            let frame = PixelRect(x: left + x * scale, y: top + y * scale, width: width * scale, height: height * scale)
            parts.append(IconPart(frame, .selection, visible: frame.insetBy(-1, -1)))
        }
        if !pathPoints.isEmpty {
            let points = (pathPoints + (cursor.map { [$0] } ?? [])).map {
                ScreenPoint(x: left + $0.0 * scale + scale / 2, y: top + $0.1 * scale + scale / 2)
            }
            let xs = points.map(\.x), ys = points.map(\.y)
            let frame = PixelRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()! + 1, height: ys.max()! - ys.min()! + 1)
            // A sharp corner reaches five line widths past its point.
            let reach = (points.count > 2 ? 5 : 1) * scale + 1
            parts.append(IconPart(frame, .path(points, color: color, width: max(1, scale)), visible: frame.insetBy(-reach, -reach)))
        }
        if let hotSpot = doc.hotSpot {
            let frame = PixelRect(x: left + hotSpot.0 * scale - 5, y: top + hotSpot.1 * scale - 5, width: 10, height: 10)
            parts.append(IconPart(frame, .hotSpot, visible: frame.insetBy(-1, -1)))
        }
    }
}
