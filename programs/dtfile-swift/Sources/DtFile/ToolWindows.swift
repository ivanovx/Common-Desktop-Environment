import CCairo
import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

/// A small top-level window with push buttons; the window manager frames it.
class ToolWindow: XEventTarget {
    struct PushButton {
        var label: String
        var rect: PixelRect
        var action: () -> Void
    }

    let context: AppContext
    let surface: ControlWindow
    var closed: () -> Void = {}
    var buttons: [PushButton] = []
    private var pressed: Int?

    init(context: AppContext, title: String, width: Int, height: Int, isDialog: Bool = true) {
        self.context = context
        // In the middle of the screen, a little above centre.
        let x = max(0, (context.screenWidth - width) / 2)
        let y = max(0, (context.screenHeight - height) * 2 / 5)
        surface = ControlWindow(
            blitter: context.blitter, parent: context.root, x: x, y: y, width: width, height: height,
            eventMask: XEventMask.buttonPress | XEventMask.buttonRelease | XEventMask.keyPress
                | XEventMask.structureNotify,
            overrideRedirect: false
        )
        let window = surface.window
        context.describe(window, title: title, instance: "dtfile", className: "Dtfile")
        context.properties.writeAtoms([context.atom("_NET_WM_WINDOW_TYPE_\(isDialog ? "DIALOG" : "NORMAL")")],
                                      to: window, property: context.atom("_NET_WM_WINDOW_TYPE"))
        var hints = XSizeHints()
        hints.flags = 1 << 2 | 1 << 3 // PPosition | PSize
        hints.x = Int32(x)
        hints.y = Int32(y)
        hints.width = Int32(width)
        hints.height = Int32(height)
        if isDialog {
            hints.flags |= 1 << 4 | 1 << 5 // PMinSize | PMaxSize
            hints.min_width = Int32(width)
            hints.max_width = Int32(width)
            hints.min_height = Int32(height)
            hints.max_height = Int32(height)
        }
        XSetWMNormalHints(context.display, window, &hints)
        context.router.register(window, self)
        surface.paint = { [unowned self] cairo in
            CairoDrawing.fill(cairo, PixelRect(x: 0, y: 0, width: surface.width, height: surface.height),
                              RGBColor(hex: 0xECE9D8))
            paint(cairo)
            for (index, button) in buttons.enumerated() {
                Controls.pushButton(cairo, button.rect, label: button.label, pressed: pressed == index)
            }
        }
    }

    func show() {
        surface.show()
        surface.commit()
    }

    func raise() { XMapRaised(context.display, surface.window) }

    func close() {
        guard surface.isAlive else { return }
        context.router.unregister(surface.window)
        // Withdrawn first, so the window manager takes its frame away in order.
        XWithdrawWindow(context.display, surface.window, context.screen)
        surface.destroy()
        // The caller may be a method of this very object.
        let closed = closed
        context.after(0) { closed() }
    }

    // For subclasses.
    func paint(_ cairo: OpaquePointer) {}
    func clicked(x: Int, y: Int, button: UInt32) {}
    func key(_ key: KeyStroke) { if key.symbol == Keys.escape { close() } }
    func resized() {}

    func handle(_ event: inout XEvent) -> Bool {
        switch event.type {
        case XEventKind.expose:
            return surface.handle(&event)
        case XEventKind.configureNotify:
            let width = Int(event.xconfigure.width), height = Int(event.xconfigure.height)
            guard width != surface.width || height != surface.height else { break }
            surface.sizeChanged(width: width, height: height)
            resized()
            surface.commit()
        case XEventKind.buttonPress:
            let x = Int(event.xbutton.x), y = Int(event.xbutton.y)
            pressed = event.xbutton.button == 1 ? buttons.firstIndex { $0.rect.contains(x: x, y: y) } : nil
            if pressed != nil { surface.redraw() } else { clicked(x: x, y: y, button: event.xbutton.button) }
        case XEventKind.buttonRelease:
            guard let index = pressed else { break }
            pressed = nil
            surface.redraw()
            if buttons.indices.contains(index),
               buttons[index].rect.contains(x: Int(event.xbutton.x), y: Int(event.xbutton.y)) {
                buttons[index].action()
            }
        case XEventKind.keyPress:
            key(KeyStroke(&event))
        case XEventKind.clientMessage where context.isDeleteRequest(event):
            close()
        default:
            return false
        }
        return true
    }

    static func wrap(_ text: String, width: Int, size: Double, bold: Bool = false) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .flatMap { TextLayout.wrap(String($0), width: width, size: size, bold: bold, lines: 4) }
    }
}

/// A message, or a question with a confirming button and Cancel.
final class MessageWindow: ToolWindow {
    private let title: [String]
    private let text: [String]
    private let isQuestion: Bool
    private let action: () -> Void

    init(context: AppContext, title: String, text: String, confirm: String?, action: @escaping () -> Void) {
        let width = 420
        self.title = Self.wrap(title, width: width - 90, size: 13, bold: true)
        self.text = Self.wrap(text, width: width - 90, size: 12)
        self.action = action
        isQuestion = confirm != nil
        let height = 30 + self.title.count * 19 + self.text.count * 17 + 52
        super.init(context: context, title: "File Manager", width: width, height: max(120, height))
        let y = surface.height - 37
        let accept = { [unowned self] in
            close()
            action()
        }
        if let confirm {
            buttons = [PushButton(label: confirm, rect: PixelRect(x: width - 240, y: y, width: 120, height: 25),
                                  action: accept),
                       PushButton(label: "Cancel", rect: PixelRect(x: width - 110, y: y, width: 96, height: 25),
                                  action: { [unowned self] in close() })]
        } else {
            buttons = [PushButton(label: "OK", rect: PixelRect(x: width - 110, y: y, width: 96, height: 25),
                                  action: accept)]
        }
        context.iconsChanged.append { [weak self] in self?.surface.redraw() }
    }

    override func paint(_ cairo: OpaquePointer) {
        if let icon = context.icon(isQuestion ? "dialog-question|dialog-warning" : "dialog-information|dialog-warning",
                                   size: 40) {
            cairo_set_source_surface(cairo, icon, 18, 18)
            cairo_paint(cairo)
        }
        var y = 32.0
        for line in title {
            Controls.label(cairo, line, x: 74, y: y, size: 13, bold: true)
            y += 19
        }
        y += 2
        for line in text {
            Controls.label(cairo, line, x: 74, y: y, size: 12)
            y += 17
        }
    }

    override func key(_ key: KeyStroke) {
        if key.symbol == Keys.returnKey { buttons.first?.action() } else { super.key(key) }
    }
}

/// Name, kind, size, dates and permissions of one file.
final class PropertiesWindow: ToolWindow {
    private var entry: FileEntry
    private let home: String
    private let changed: () -> Void
    private var contents: String?
    private var error: String?
    private let cancelled = CancelFlag()

    private final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    init(context: AppContext, entry: FileEntry, home: String, changed: @escaping () -> Void) {
        self.entry = entry
        self.home = home
        self.changed = changed
        super.init(context: context, title: "Properties: \(entry.name)", width: 400, height: 372)
        buttons = [PushButton(label: "Close", rect: PixelRect(x: 290, y: 335, width: 96, height: 25),
                              action: { [unowned self] in close() })]
        context.iconsChanged.append { [weak self] in self?.surface.redraw() }
        if entry.isDirectory { countContents() }
    }

    override func close() {
        cancelled.set()
        super.close()
    }

    private func countContents() {
        contents = "counting…"
        let path = entry.path, flag = cancelled, mailbox = context.mailbox
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var files = 0, folders = 0
            var bytes: UInt64 = 0
            let all = FileManager.default.enumerator(atPath: path)
            while !flag.isSet, let name = all?.nextObject() as? String {
                var status = stat()
                guard lstat(path + "/" + name, &status) == 0 else { continue }
                if status.st_mode & S_IFMT == S_IFDIR { folders += 1 } else {
                    files += 1
                    bytes += UInt64(max(0, status.st_size))
                }
            }
            let text = "\(Self.size(bytes)), \(files) files, \(folders) folders"
            mailbox.post {
                self?.contents = text
                self?.surface.redraw()
            }
        }
    }

    private static func size(_ bytes: UInt64) -> String {
        guard bytes >= 1024 else { return "\(bytes) bytes" }
        var value = Double(bytes)
        var unit = 0
        while value >= 1024, unit < 4 { value /= 1024; unit += 1 }
        return String(format: "%.1f %@", value, ["", "KB", "MB", "GB", "TB"][unit])
    }

    private var kind: String {
        if let target = entry.linkTarget { return "Link to \(target)" }
        if entry.isDirectory { return "Folder" }
        if entry.type == .executable { return "Program" }
        let suffix = (entry.name as NSString).pathExtension
        return suffix.isEmpty ? "File" : "\(suffix.uppercased()) file"
    }

    private var canChangeMode: Bool {
        var status = stat()
        return lstat(entry.path, &status) == 0 && (geteuid() == 0 || status.st_uid == geteuid()) && !entry.isSymlink
    }

    private static let bits: [(String, [WritableKeyPath<Permissions, Bool>])] = [
        ("Owner", [\.ownerRead, \.ownerWrite, \.ownerExecute]),
        ("Group", [\.groupRead, \.groupWrite, \.groupExecute]),
        ("Others", [\.otherRead, \.otherWrite, \.otherExecute]),
    ]

    private func boxOrigin(row: Int, column: Int) -> (x: Int, y: Int) { (130 + column * 80, 240 + row * 22) }

    override func paint(_ cairo: OpaquePointer) {
        if let icon = context.icon(FileIcon.key(for: entry, home: home), size: 48) {
            cairo_set_source_surface(cairo, icon, 16, 12)
            cairo_paint(cairo)
        }
        Controls.label(cairo, TextLayout.fit(entry.name, width: 310, size: 14, bold: true), x: 78, y: 42, size: 14,
                       bold: true)
        let rule = RGBColor(hex: 0xACA899)
        Controls.horizontalRule(cairo, x: 14, y: 72.5, width: 372, color: rule)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMMM yyyy, HH:mm:ss"
        let rows = [
            ("Type:", kind),
            ("Location:", (entry.path as NSString).deletingLastPathComponent),
            ("Size:", contents ?? "\(Self.size(entry.size)) (\(entry.size) bytes)"),
            ("Modified:", formatter.string(from: entry.modified)),
            ("Owner:", "\(entry.owner), group \(entry.group)"),
        ]
        for (index, row) in rows.enumerated() {
            let y = Double(94 + index * 22)
            Controls.label(cairo, row.0, x: 18, y: y, size: 12, bold: true)
            Controls.label(cairo, TextLayout.fit(row.1, width: 280, size: 12), x: 106, y: y, size: 12)
        }
        Controls.horizontalRule(cairo, x: 14, y: 198.5, width: 372, color: rule)
        Controls.label(cairo, "Permissions", x: 18, y: 222, size: 12, bold: true)
        let columns = entry.isDirectory ? ["List", "Change", "Enter"] : ["Read", "Write", "Execute"]
        for (column, name) in columns.enumerated() {
            Controls.label(cairo, name, x: Double(boxOrigin(row: 0, column: column).x), y: 222, size: 12)
        }
        let permissions = Permissions(mode: entry.mode)
        for (row, bits) in Self.bits.enumerated() {
            Controls.label(cairo, bits.0, x: 34, y: Double(boxOrigin(row: row, column: 0).y + 12), size: 12)
            for (column, bit) in bits.1.enumerated() {
                let origin = boxOrigin(row: row, column: column)
                Controls.checkBox(cairo, x: Double(origin.x) + 0.5, y: Double(origin.y) + 0.5,
                                  checked: permissions[keyPath: bit])
            }
        }
        if let error {
            Controls.label(cairo, TextLayout.fit(error, width: 260, size: 11), x: 18, y: 352, size: 11,
                           color: RGBColor(hex: 0xB00020))
        } else if !canChangeMode {
            Controls.label(cairo, "Only the owner can change these.", x: 18, y: 352, size: 11)
        }
    }

    override func clicked(x: Int, y: Int, button: UInt32) {
        guard button == 1, canChangeMode else { return }
        for (row, bits) in Self.bits.enumerated() {
            for (column, bit) in bits.1.enumerated() {
                let origin = boxOrigin(row: row, column: column)
                guard PixelRect(x: origin.x - 4, y: origin.y - 4, width: 22, height: 22).contains(x: x, y: y) else {
                    continue
                }
                var permissions = Permissions(mode: entry.mode)
                permissions[keyPath: bit].toggle()
                do {
                    try FileOps.setPermissions(permissions, at: entry.path)
                    error = nil
                } catch {
                    self.error = "\(error)"
                }
                if let current = FileClassifier.entry(atPath: entry.path) { entry = current }
                surface.redraw()
                changed()
                return
            }
        }
    }

    override func key(_ key: KeyStroke) {
        if key.symbol == Keys.returnKey { close() } else { super.key(key) }
    }
}

/// Picture chooser for the desktop background. A click applies the picture
/// at once: the desktop watches its settings file.
final class BackgroundWindow: ToolWindow {
    private enum Thumbnail {
        case loading, failed
        case ready(OpaquePointer)
    }

    /// CDE's single-colour "patterns"; Plain Colour does the same.
    private static let plain: Set<String> = ["NoBackdrop", "Background", "Foreground"]

    private let file: String
    private var settings: DesktopSettings
    private var pictures: [String] = []
    private var thumbnails: [String: Thumbnail] = [:]
    private var scroll = 0
    private let cellWidth = 176, cellHeight = 128, headerHeight = 44, footerHeight = 30
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = max(2, ProcessInfo.processInfo.activeProcessorCount / 2)
        queue.qualityOfService = .utility
        return queue
    }()

    init(context: AppContext, home: String) {
        file = DesktopSettings.defaultPath(home: home)
        settings = DesktopSettings.load(from: file) ?? DesktopSettings()
        super.init(context: context, title: "Desktop Background", width: 4 * 176 + 26,
                   height: min(44 + 4 * 128 + 30, context.screenHeight * 3 / 4), isDialog: false)
        layoutButtons()
        let top = ProcessInfo.processInfo.environment["CDE_INSTALLATION_TOP"]
        for directory in DesktopFolder.wallpaperDirectories(home: home, installationTop: top) {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
            pictures += names.filter { DesktopImage.isPicture($0) && !Self.plain.contains(($0 as NSString).deletingPathExtension) }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
                .map { directory + "/" + $0 }
        }
    }

    deinit {
        for case .ready(let image) in thumbnails.values { cairo_surface_destroy(image) }
    }

    override func close() {
        Self.queue.cancelAllOperations()
        super.close()
    }

    private func layoutButtons() {
        var x = 90
        buttons = WallpaperMode.allCases.map { mode in
            let selected = settings.wallpaperMode == mode.rawValue
            defer { x += 82 }
            return PushButton(label: selected ? "• \(mode.title)" : mode.title,
                              rect: PixelRect(x: x, y: 10, width: 76, height: 25)) { [unowned self] in
                apply { $0.wallpaperMode = mode.rawValue }
            }
        }
        buttons.append(PushButton(label: "Plain Colour", rect: PixelRect(x: x + 10, y: 10, width: 110, height: 25)) {
            [unowned self] in apply { $0.wallpaper = "" }
        })
    }

    private func apply(_ change: (inout DesktopSettings) -> Void) {
        // The desktop stores icon places in the same file: read it again.
        settings = DesktopSettings.load(from: file) ?? settings
        change(&settings)
        try? settings.save(to: file)
        layoutButtons()
        surface.redraw()
    }

    private var columns: Int { max(1, (surface.width - 16) / cellWidth) }
    private var viewHeight: Int { max(1, surface.height - headerHeight - footerHeight) }
    private var maximumScroll: Int { max(0, (pictures.count + columns - 1) / columns * cellHeight - viewHeight) }

    private func rect(_ index: Int) -> PixelRect {
        PixelRect(x: 8 + index % columns * cellWidth, y: headerHeight + index / columns * cellHeight - scroll,
                  width: cellWidth, height: cellHeight)
    }

    override func resized() { scroll = min(scroll, maximumScroll) }

    override func paint(_ cairo: OpaquePointer) {
        Controls.label(cairo, "Position:", x: 14, y: 27, size: 12, bold: true)
        let area = PixelRect(x: 0, y: headerHeight, width: surface.width, height: viewHeight)
        cairo_save(cairo)
        cairo_rectangle(cairo, Double(area.x), Double(area.y), Double(area.width), Double(area.height))
        cairo_clip(cairo)
        CairoDrawing.fill(cairo, area, RGBColor(hex: 0xFFFFFF))
        for index in pictures.indices {
            let cell = rect(index)
            guard cell.maxY > area.y, cell.y < area.maxY else { continue }
            paintCell(cairo, pictures[index], cell)
        }
        if maximumScroll > 0 {
            let height = max(24, viewHeight * viewHeight / (viewHeight + maximumScroll))
            CairoDrawing.fill(cairo, PixelRect(x: surface.width - 8,
                                               y: area.y + (viewHeight - height) * scroll / maximumScroll, width: 6,
                                               height: height), RGBColor(hex: 0x9DB9EB))
        }
        cairo_restore(cairo)
        Controls.label(cairo, pictures.isEmpty
            ? "No pictures are installed. Right-click a picture file and choose “Set as Background”."
            : "Other pictures: right-click a picture file and choose “Set as Background”.",
            x: 14, y: Double(surface.height - 10), size: 11)
    }

    private func paintCell(_ cairo: OpaquePointer, _ path: String, _ cell: PixelRect) {
        if settings.wallpaper == path {
            CairoDrawing.fill(cairo, cell.insetBy(3, 3), RGBColor(hex: 0x316AC5))
        }
        switch thumbnails[path] {
        case .ready(let image):
            let width = Double(cairo_image_surface_get_width(image))
            let height = Double(cairo_image_surface_get_height(image))
            cairo_set_source_surface(cairo, image, Double(cell.x) + ((Double(cell.width) - width) / 2).rounded(),
                                     Double(cell.y) + 8 + ((90 - height) / 2).rounded())
            cairo_paint(cairo)
        case .failed, .loading:
            CairoDrawing.fill(cairo, PixelRect(x: cell.x + 8, y: cell.y + 8, width: 160, height: 90),
                              RGBColor(hex: 0xE4E8F0))
        case nil:
            load(path)
        }
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let label = TextLayout.fit(name, width: cell.width - 12, size: 11)
        let width = TextLayout.width(label, size: 11)
        Controls.label(cairo, label, x: Double(cell.x) + ((Double(cell.width) - width) / 2).rounded(),
                       y: Double(cell.y + 115), size: 11,
                       color: settings.wallpaper == path ? RGBColor(hex: 0xFFFFFF) : nil)
    }

    private func load(_ path: String) {
        thumbnails[path] = .loading
        let mailbox = context.mailbox, color = RGBColor(hex: settings.color)
        Self.queue.addOperation { [weak self] in
            let image = DesktopImage.thumbnail(path, width: 160, height: 90, tint: color)
            mailbox.post {
                guard let self, self.surface.isAlive else {
                    if let image { cairo_surface_destroy(image) }
                    return
                }
                self.thumbnails[path] = image.map { .ready($0) } ?? .failed
                if let index = self.pictures.firstIndex(of: path) { self.surface.redraw(self.rect(index)) }
            }
        }
    }

    private func scrollBy(_ distance: Int) {
        let next = max(0, min(maximumScroll, scroll + distance))
        guard next != scroll else { return }
        scroll = next
        surface.redraw()
    }

    override func clicked(x: Int, y: Int, button: UInt32) {
        switch button {
        case 4: scrollBy(-cellHeight / 2)
        case 5: scrollBy(cellHeight / 2)
        case 1 where y >= headerHeight && y < headerHeight + viewHeight:
            if let index = pictures.indices.first(where: { rect($0).contains(x: x, y: y) }) {
                apply { $0.wallpaper = pictures[index] }
            }
        default: break
        }
    }

    override func key(_ key: KeyStroke) {
        switch key.symbol {
        case Keys.down: scrollBy(cellHeight)
        case Keys.up: scrollBy(-cellHeight)
        case Keys.pageDown: scrollBy(viewHeight)
        case Keys.pageUp: scrollBy(-viewHeight)
        case Keys.home: scrollBy(-scroll)
        case Keys.end: scrollBy(maximumScroll)
        default: super.key(key)
        }
    }
}

/// Measuring and breaking text without a window at hand.
enum TextLayout {
    private static let context: OpaquePointer? = {
        guard let surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1) else { return nil }
        defer { cairo_surface_destroy(surface) } // the context keeps a reference
        return cairo_create(surface)
    }()

    static func width(_ text: String, size: Double, bold: Bool = false) -> Double {
        guard let context, !text.isEmpty else { return 0 }
        CairoDrawing.font(context, size: size, bold: bold)
        return CairoDrawing.extents(context, text).x_advance
    }

    /// Shortens the text with an ellipsis until it fits.
    static func fit(_ text: String, width limit: Int, size: Double, bold: Bool = false) -> String {
        if width(text, size: size, bold: bold) <= Double(limit) { return text }
        let characters = Array(text)
        var low = 0, high = characters.count
        while low < high {
            let middle = (low + high + 1) / 2
            if width(String(characters[..<middle]) + "…", size: size, bold: bold) <= Double(limit) {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return String(characters[..<low]) + "…"
    }

    /// Breaks at spaces and punctuation, inside a word only when it is too
    /// long for a line of its own. The last line is shortened to fit.
    static func wrap(_ text: String, width limit: Int, size: Double, bold: Bool = false, lines: Int) -> [String] {
        var result: [String] = []
        var rest = Array(text)
        while result.count < lines - 1, width(String(rest), size: size, bold: bold) > Double(limit) {
            var low = 1, high = rest.count
            while low < high {
                let middle = (low + high + 1) / 2
                if width(String(rest[..<middle]), size: size, bold: bold) <= Double(limit) { low = middle } else {
                    high = middle - 1
                }
            }
            let cut = rest[..<low].lastIndex { " -_.,".contains($0) }.map { $0 + 1 } ?? low
            let end = cut > low / 3 ? cut : low
            result.append(String(rest[..<end]).trimmingCharacters(in: .whitespaces))
            rest.removeFirst(end)
        }
        result.append(fit(String(rest).trimmingCharacters(in: .whitespaces), width: limit, size: size, bold: bold))
        return result
    }
}
