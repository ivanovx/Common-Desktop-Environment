import CDEText
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics

/// How one part of the panel or of a subpanel looks: everything that its
/// painting depends on. See `PaintedScene`.
enum PanelLook: Hashable {
    case bar
    case handle
    case sideFrame
    case launch(pressed: Bool)
    case launcher(icon: String, label: String, pressed: Bool)
    case button(label: String, active: Bool, centered: Bool)
    case taskPage(backward: Bool, active: Bool)
    case upArrow
    case lcdClock(time: String, date: String)
    case control(ControlFace, label: String?, pressed: Bool)

    case subpanel
    case subpanelTitle(String)
    case subpanelCell(icon: String?, name: String, label: String?, hover: Bool)
    case subpanelFrame
}

/// The picture inside a control.
enum ControlFace: Hashable {
    /// Angles of the hands.
    case clock(hour: Double, minute: Double)
    case date([String])
    case busy(Bool)
    case icon(String?, fallback: String, mail: Bool)
}

typealias PanelPart = ScenePart<PanelLook>

extension PixelRect {
    init(_ rect: Rect) { self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height) }
}

extension Rect {
    init(_ rect: PixelRect) { self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height) }
}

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
        let rect = PixelRect(item.rect)
        let isPressed = pressed == item.kind
        switch item.kind {
        case .handle: return PanelPart(rect, .handle)
        case .sideFrame: return PanelPart(rect, .sideFrame)
        case .startButton:
            // The outline reaches past the button.
            return PanelPart(rect, .launch(pressed: isPressed || (launchMenu != nil && !isPanelMenu)), visible: rect.insetBy(-2, 0))
        case .fileManager: return PanelPart(rect, .launcher(icon: "Fphome", label: "File Manager", pressed: isPressed))
        case .textEditor: return PanelPart(rect, .launcher(icon: "Dtpenpd", label: "Text Editor", pressed: isPressed))
        case .activeWindow(let index):
            guard clients.indices.contains(index) else { return nil }
            let client = clients[index]
            return PanelPart(rect, .button(label: client.isMinimized ? "· \(client.title)" : client.title,
                                           active: client.isActive || isPressed, centered: false))
        case .taskPage(let backward): return PanelPart(rect, .taskPage(backward: backward, active: isPressed))
        case .clock:
            let now = state.now.timeIntervalSince1970
            return PanelPart(rect, .lcdClock(time: TimeText.string(now, "%H:%M"), date: TimeText.string(now, "%a %-d %b %Y", .user)))
        case .subpanelArrow: return PanelPart(rect, .upArrow)
        case .workspace(let index):
            let name = index < workspaceNames.count && rect.width >= 60 ? workspaceNames[index] : "\(index + 1)"
            return PanelPart(rect, .button(label: name, active: index == currentWorkspace, centered: true))
        case .control(let box, let index):
            return part(of: config.boxes[box].controls[index].control, rect, pressed: isPressed, key: animationKey(item.kind))
        case .switchControl(let index):
            guard let controls = config.workspaceSwitch?.controls else { return nil }
            return part(of: controls[index], rect, pressed: isPressed, key: animationKey(item.kind))
        }
    }

    private func part(of control: ControlSpec, _ rect: PixelRect, pressed: Bool, key: String) -> PanelPart? {
        let face: ControlFace
        switch control.type {
        case .blank: return nil
        case .clock:
            let angles = DateFormatting.clockAngles(state.now)
            face = .clock(hour: angles.hour, minute: angles.minute)
        case .date: face = .date(DateFormatting.format(state.now, control.dateFormat).components(separatedBy: "\n"))
        case .busy: face = .busy(busyEnd.map { Date() < $0 } ?? false)
        case .icon, .file, .client:
            let hasContent = control.monitorType != .none && state.monitors[monitorKey(control)]?.hasContent == true
            let still = hasContent ? control.alternateIcon ?? control.icon : control.icon
            face = .icon(animationFrame(key)?.image ?? still, fallback: control.label ?? control.name,
                         mail: hasContent && control.monitorType == .mail && control.alternateIcon == nil)
        }
        return PanelPart(rect, .control(face, label: metrics.labelHeight > 0 ? control.label : nil, pressed: pressed))
    }

    // MARK: - Animations

    /// The frame that the animation of `key` shows now and when it ends;
    /// nil once the animation is over.
    private func animationFrame(_ key: String) -> (image: String, end: Date)? {
        guard let (start, animation) = animations[key] else { return nil }
        let now = Date()
        var end = start
        for frame in animation.frames {
            end += Double(max(frame.delayMs, 40)) / 1000
            if now < end { return (frame.image, end) }
        }
        return nil
    }

    /// Drops the finished animations and returns when the next frame is due.
    func nextAnimationFrame() -> Date? {
        guard !animations.isEmpty else { return nil }
        animations = animations.filter { animationFrame($0.key) != nil }
        return animations.keys.compactMap { animationFrame($0)?.end }.min()
    }

    // MARK: - A subpanel

    func parts(of popup: Popup) -> [PanelPart] {
        let window = PixelRect(x: 0, y: 0, width: popup.canvas.width, height: popup.canvas.height)
        var parts = [PanelPart(window, .subpanel)]
        if let title = popup.node.spec.title, popup.titleHeight > 0 {
            parts.append(PanelPart(PixelRect(x: 0, y: 0, width: window.width, height: popup.titleHeight), .subpanelTitle(title)))
        }
        for (index, cell) in popup.cells.enumerated() {
            let control = popup.node.controls[index]
            parts.append(PanelPart(PixelRect(cell), .subpanelCell(icon: control.icon, name: control.name, label: control.label,
                                                                  hover: popup.hover == index)))
        }
        parts.append(PanelPart(window, .subpanelFrame))
        return parts
    }
}
