import EDSGeometry
import EDSText
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

extension PanelApp {
    // MARK: - The panel

    /// The whole panel as it should look now, from the back to the front.
    func panelParts() -> [PanelPart] {
        var parts = [PanelPart(PixelRect(x: 0, y: 0, width: windowWidth, height: windowHeight), .bar)]
        parts.reserveCapacity(layout.items.count + 1)
        for item in layout.items { if let part = part(of: item) { parts.append(part) } }
        return parts
    }

    private func part(of item: LayoutItem) -> PanelPart? {
        let rect = item.rect
        let isPressed = pressed == item.kind
        switch item.kind {
        case .startButton:
            // The outline reaches past the button.
            return PanelPart(rect, .launch(launchFace, pressed: isPressed || (launchMenu != nil && !isPanelMenu)), visible: rect.insetBy(-2, 0))
        case .activeWindow(let index):
            guard clients.indices.contains(index) else { return nil }
            let client = clients[index]
            return PanelPart(rect, .button(label: client.isMinimized ? "· \(client.title)" : client.title,
                                           active: client.isActive || isPressed, centered: false))
        case .taskPage(let backward): return PanelPart(rect, .taskPage(backward: backward, active: isPressed))
        case .clock:
            let now = self.now.timeIntervalSince1970
            return PanelPart(rect, .lcdClock(time: TimeText.string(now, "%H:%M"), date: TimeText.string(now, "%a %-d %b %Y")))
        case .workspace(let index):
            let name = index < workspaceNames.count && rect.width >= 60 ? workspaceNames[index] : "\(index + 1)"
            return PanelPart(rect, .button(label: name, active: index == currentWorkspace, centered: true))
        }
    }
}
