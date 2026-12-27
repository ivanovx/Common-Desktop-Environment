import CDEGeometry
import DesktopModel
import CDEText
import CCairo
import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

/// Picture chooser for the desktop background. A click applies the picture
/// at once: the desktop watches its settings file.
final class BackgroundWindow: ToolWindow {
    private enum Thumbnail {
        case loading, failed
        case ready(OpaquePointer)
    }

    let file: String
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
            pictures += names.filter { DesktopImage.isPicture($0) }
                .sorted(by: NameOrder.precedes)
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

    var columns: Int { max(1, (surface.width - 16) / cellWidth) }
    private var viewHeight: Int { max(1, surface.height - headerHeight - footerHeight) }
    private var maximumScroll: Int { max(0, (pictures.count + columns - 1) / columns * cellHeight - viewHeight) }

    func rect(_ index: Int) -> PixelRect {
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
            let (width, height) = CairoDrawing.imageSize(image)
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
        let mailbox = context.mailbox
        Self.queue.addOperation { [weak self] in
            let image = DesktopImage.thumbnail(path, width: 160, height: 90)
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
        case XKey.down: scrollBy(cellHeight)
        case XKey.up: scrollBy(-cellHeight)
        case XKey.pageDown: scrollBy(viewHeight)
        case XKey.pageUp: scrollBy(-viewHeight)
        case XKey.home: scrollBy(-scroll)
        case XKey.end: scrollBy(maximumScroll)
        default: super.key(key)
        }
    }
}
