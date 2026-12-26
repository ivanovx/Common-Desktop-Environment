import CCairo
import CX11
import DtwmCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

/// The notifications on the screen: one small window each, under one
/// another in the top right corner. Windows and pixels exist only while
/// something is shown.
final class NotificationPresenter {
    /// What a popup shows, broken into lines and placed.
    private struct Layout {
        static let width = 330
        static let iconSize = 32
        static let titleSize = 12.0
        static let bodySize = 11.0
        static let lineHeight = 15
        static let buttonHeight = 24

        let title: [String]
        let body: [String]
        let textX: Int
        let buttons: [PixelRect]
        let height: Int

        init(_ item: DesktopNotification, hasIcon: Bool) {
            textX = hasIcon ? 14 + Self.iconSize + 10 : 14
            // The cross at the right takes some of the first line.
            title = TextLayout.wrap(item.summary, width: Self.width - textX - 30, size: Self.titleSize, bold: true, lines: 2)
            let limit = Self.width - textX - 14
            var lines: [String] = []
            for paragraph in item.body.split(whereSeparator: \.isNewline) where lines.count < 6 {
                lines += TextLayout.wrap(String(paragraph.prefix(600)), width: limit, size: Self.bodySize, lines: 6 - lines.count)
            }
            body = lines
            let text = 12 + (title.count + lines.count) * Self.lineHeight + 8
            let content = max(text, hasIcon ? Self.iconSize + 22 : 0)
            let count = min(3, item.actions.count)
            let buttonWidth = count == 0 ? 0 : (Self.width - 20 - 6 * (count - 1)) / count
            buttons = (0..<count).map {
                PixelRect(x: 10 + $0 * (buttonWidth + 6), y: content, width: buttonWidth, height: Self.buttonHeight)
            }
            height = content + (count == 0 ? 0 : Self.buttonHeight + 10)
        }
    }

    private final class Popup {
        let surface: ControlWindow
        var layout: Layout
        /// Pixels sent with the notification; owned.
        var image: OpaquePointer?

        init(surface: ControlWindow, layout: Layout) { self.surface = surface; self.layout = layout }

        deinit {
            surface.destroy()
            if let image { cairo_surface_destroy(image) }
        }
    }

    enum Event {
        case closed(UInt32, DesktopNotification.CloseReason)
        case action(UInt32, String)
    }

    /// Tells the programs that sent them.
    var report: (Event) -> Void = { _ in }
    private let blitter: XImageBlitter
    private let root: Window
    private let router: XEventRouter
    private let icons: DesktopIconCache
    private let scheduler: TimerScheduler
    private let mailbox: MainThreadMailbox
    private var list = NotificationList()
    private var popups: [UInt32: Popup] = [:]
    private var screen = PixelRect(x: 0, y: 0, width: 0, height: 0)

    init(blitter: XImageBlitter, root: Window, router: XEventRouter, icons: DesktopIconCache,
         scheduler: TimerScheduler, mailbox: MainThreadMailbox) {
        self.blitter = blitter
        self.root = root
        self.router = router
        self.icons = icons
        self.scheduler = scheduler
        self.mailbox = mailbox
    }

    /// The windows, to be kept above all others.
    var windows: [Window] { list.items.compactMap { popups[$0.id]?.surface.window } }

    /// Shows `item` in `area` (the screen without the panel) and returns its number.
    func show(_ item: DesktopNotification, image: NotificationImage?, replacing: UInt32, in area: PixelRect) -> UInt32 {
        screen = area
        let (id, evicted) = list.add(item, replacing: replacing)
        if let evicted { discard(evicted, .expired) }
        guard let item = list[id] else { return id }
        let layout = Layout(item, hasIcon: image != nil || !item.icon.isEmpty)
        let popup: Popup
        if let shown = popups[id] {
            popup = shown
            popup.layout = layout
            popup.surface.resize(width: Layout.width, height: layout.height)
        } else {
            let surface = ControlWindow(blitter: blitter, parent: root, width: Layout.width, height: layout.height,
                                        eventMask: XEventMask.buttonPress, name: "notification", router: router)
            guard surface.isAlive else { return id }
            popup = Popup(surface: surface, layout: layout)
            popups[id] = popup
            surface.paint = { [weak self] context in self?.paint(id, context) }
        }
        if let old = popup.image { cairo_surface_destroy(old) }
        popup.image = image?.surface(size: Layout.iconSize)
        if popup.image == nil, !item.icon.isEmpty {
            let mailbox = mailbox
            icons.preload([item.icon], sizes: [Layout.iconSize], deliver: { mailbox.post($0) }) { [weak self] in
                self?.popups[id]?.surface.setNeedsRepaint()
            }
        }
        arrange()
        popup.surface.show()
        popup.surface.setNeedsRepaint()
        if let lifetime = item.lifetime {
            scheduler.schedule(Self.timer(id), after: lifetime) { [weak self] in self?.close(id, .expired) }
        } else {
            scheduler.cancel(Self.timer(id))
        }
        return id
    }

    func close(_ id: UInt32, _ reason: DesktopNotification.CloseReason) {
        guard list.remove(id) else { return }
        discard(id, reason)
        arrange()
    }

    /// The screen or the panel has another size.
    func moved(to area: PixelRect) {
        screen = area
        arrange()
    }

    /// A button in one of the popups; false when `window` is not one.
    func handleButton(_ event: XButtonEvent) -> Bool {
        guard let (id, popup) = popups.first(where: { $0.value.surface.window == event.window }),
              let item = list[id] else { return false }
        let x = Int(event.x), y = Int(event.y)
        if let index = popup.layout.buttons.firstIndex(where: { $0.contains(x: x, y: y) }), event.button == 1 {
            report(.action(id, item.actions[index].key))
        } else if event.button == 1, item.hasDefaultAction, !Self.cross.insetBy(-6, -6).contains(x: x, y: y) {
            report(.action(id, "default"))
        }
        close(id, .dismissed)
        return true
    }

    func closeAll() {
        for item in list.items { close(item.id, .closed) }
    }

    // MARK: internals

    private static func timer(_ id: UInt32) -> String { "notification-\(id)" }
    private static let cross = PixelRect(x: Layout.width - 21, y: 11, width: 9, height: 9)

    private func discard(_ id: UInt32, _ reason: DesktopNotification.CloseReason) {
        scheduler.cancel(Self.timer(id))
        popups[id] = nil
        report(.closed(id, reason))
    }

    /// The oldest on top; those that do not fit wait below the edge.
    private func arrange() {
        var y = screen.y + 10
        for item in list.items {
            guard let popup = popups[item.id] else { continue }
            popup.surface.move(x: screen.maxX - Layout.width - 10, y: y)
            y += popup.layout.height + 8
        }
    }

    private func paint(_ id: UInt32, _ context: OpaquePointer) {
        guard let item = list[id], let popup = popups[id] else { return }
        let layout = popup.layout
        Controls.popupBackground(context, width: Layout.width, height: layout.height)
        // A stripe at the left in the colour of the panel, or a warning one.
        CairoDrawing.fill(context, PixelRect(x: 2, y: 2, width: 4, height: layout.height - 4),
                          item.urgency == .critical ? RGBColor(hex: 0xC8281E) : LaunchButtonStyle.standard.middle)
        if let icon = popup.image ?? (item.icon.isEmpty ? nil : icons.surface(for: item.icon, size: Layout.iconSize)) {
            let (width, height) = CairoDrawing.imageSize(icon), size = Double(Layout.iconSize)
            cairo_set_source_surface(context, icon, 14 + ((size - width) / 2).rounded(.down), 12 + ((size - height) / 2).rounded(.down))
            cairo_paint(context)
        }
        let style = ControlStyle.standard
        CairoDrawing.setSource(context, RGBColor(hex: 0x1C1E22))
        CairoDrawing.font(context, style.fontFamily, size: Layout.titleSize, bold: true)
        var baseline = 24
        for line in layout.title {
            CairoDrawing.showText(context, line, x: Double(layout.textX), y: Double(baseline))
            baseline += Layout.lineHeight
        }
        CairoDrawing.setSource(context, RGBColor(hex: 0x3A3E45))
        CairoDrawing.font(context, style.fontFamily, size: Layout.bodySize)
        for line in layout.body {
            CairoDrawing.showText(context, line, x: Double(layout.textX), y: Double(baseline))
            baseline += Layout.lineHeight
        }
        for (rect, action) in zip(layout.buttons, item.actions) {
            Controls.pushButton(context, rect, label: TextLayout.fit(action.label, width: rect.width - 10, size: 11, bold: true))
        }
        let cross = Self.cross
        CairoDrawing.setSource(context, RGBColor(hex: 0x70757D))
        cairo_set_line_width(context, 1.5)
        cairo_move_to(context, Double(cross.x), Double(cross.y))
        cairo_line_to(context, Double(cross.maxX), Double(cross.maxY))
        cairo_move_to(context, Double(cross.maxX), Double(cross.y))
        cairo_line_to(context, Double(cross.x), Double(cross.maxY))
        cairo_stroke(context)
    }
}

/// The `image-data` hint: raw RGB or RGBA rows.
struct NotificationImage: Sendable {
    let width: Int
    let height: Int
    let stride: Int
    let channels: Int
    let bytes: [UInt8]

    init?(width: Int, height: Int, stride: Int, channels: Int, bits: Int, bytes: [UInt8]) {
        guard bits == 8, channels == 3 || channels == 4, (1...1024).contains(width), (1...1024).contains(height),
              stride >= width * channels, stride <= 1 << 16, bytes.count >= stride * (height - 1) + width * channels else { return nil }
        (self.width, self.height, self.stride, self.channels, self.bytes) = (width, height, stride, channels, bytes)
    }

    /// Scaled to fit `size`; the caller owns the surface.
    func surface(size: Int) -> OpaquePointer? {
        guard let full = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(width), Int32(height)),
              let pixels = cairo_image_surface_get_data(full) else { return nil }
        defer { cairo_surface_destroy(full) }
        let row = Int(cairo_image_surface_get_stride(full))
        bytes.withUnsafeBufferPointer { source in
            for y in 0..<height {
                let line = UnsafeMutableRawPointer(pixels + y * row).assumingMemoryBound(to: UInt32.self)
                for x in 0..<width {
                    let at = y * stride + x * channels
                    let alpha = channels == 4 ? UInt32(source[at + 3]) : 255
                    func premultiplied(_ value: UInt8) -> UInt32 { (UInt32(value) * alpha + 127) / 255 }
                    line[x] = alpha << 24 | premultiplied(source[at]) << 16
                        | premultiplied(source[at + 1]) << 8 | premultiplied(source[at + 2])
                }
            }
        }
        cairo_surface_mark_dirty(full)
        let scale = min(1, Double(DisplayScale.physical(size)) / Double(max(width, height)))
        let result = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(max(1, (Double(width) * scale).rounded())),
                                                Int32(max(1, (Double(height) * scale).rounded())))
        guard let context = cairo_create(result) else { return result }
        cairo_scale(context, scale, scale)
        cairo_set_source_surface(context, full, 0, 0)
        cairo_paint(context)
        cairo_destroy(context)
        cairo_surface_set_device_scale(result, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return result
    }
}
