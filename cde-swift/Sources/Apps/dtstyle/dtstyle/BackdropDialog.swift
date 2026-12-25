// The picture behind the windows (Backdrop.c). `dtfile -desktop` paints it and
// watches the file of its settings.

import CCairo
import DtFileCore
import DtStyleCore
import DtSvcCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme

final class BackdropDialog: StyleDialog {
    private static let modes: [(title: String, mode: WallpaperMode)] = [
        ("Fill", .fill), ("Fit", .fit), ("Stretched", .stretch), ("Centered", .center), ("Tiled", .tile),
    ]
    private let file: String
    private var settings = DesktopSettings(), old = DesktopSettings()
    /// The first row of the list has no picture.
    private var pictures: [String] = []
    private let list = FormList(PixelRect(x: margin, y: 14, width: 210, height: 200), [])
    private let preview = FormCanvas(PixelRect(x: 238, y: 14, width: 248, height: 142))
    private let mode = FormRadioGroup(x: margin, y: 224, width: 472, modes.map(\.title), selected: 0, vertical: false)
    private var image: (path: String, surface: OpaquePointer)?
    private var loading: String?

    init(_ app: StyleApp) {
        file = DesktopSettings.defaultPath(home: app.environment.home)
        super.init(app, .backdrop, width: 500, height: 256)
        add(list).onChange = { [unowned self] row in
            settings.wallpaper = row == 0 ? "" : pictures[row - 1]
            preview.redraw()
        }
        add(preview).onDraw = { [unowned self] cairo, _ in drawPreview(cairo) }
        add(FormButton(PixelRect(x: 238, y: 168, width: 120, height: 25), "Color...") { [unowned self] in chooseColor() })
        add(mode).onChange = { [unowned self] in
            settings.wallpaperMode = Self.modes[mode.selected].mode.rawValue
            preview.redraw()
        }
    }

    deinit { if let image { cairo_surface_destroy(image.surface) } }

    override func load() {
        old = DesktopSettings.load(from: file) ?? DesktopSettings()
        settings = old
        let home = app.environment.home
        pictures = DesktopFolder.wallpaperDirectories(home: home, installationTop: CDEPaths.installation(app.environment)).flatMap { directory in
            ((try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []).filter { DesktopImage.isPicture($0) }
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.map { directory + "/" + $0 }
        }
        // One that was chosen in the file manager.
        if let picture = settings.wallpaper, !picture.isEmpty, !pictures.contains(picture) { pictures.insert(picture, at: 0) }
        // Nothing is chosen while the desktop shows its own default.
        let row = settings.wallpaper.map { $0.isEmpty ? 0 : (pictures.firstIndex(of: $0) ?? -1) + 1 }
        list.replace(["No Picture"] + pictures.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension },
                     selected: row.map { [$0] } ?? [])
        mode.selected = Self.modes.firstIndex { $0.mode.rawValue == settings.wallpaperMode } ?? 0
    }

    private func chooseColor() {
        func wide(_ value: UInt32) -> UInt16 { UInt16(value & 0xff) * 257 }
        let color = RGB(red: wide(settings.color >> 16), green: wide(settings.color >> 8), blue: wide(settings.color))
        ColorEditor(app, owner: self, title: "Style Manager - Backdrop Color", color: color) { [self] color in
            settings.color = UInt32(color.red >> 8) << 16 | UInt32(color.green >> 8) << 8 | UInt32(color.blue >> 8)
            preview.redraw()
        }
    }

    override func apply() -> Bool {
        guard settings != old else { return true }
        // The desktop keeps the places of its icons in the same file: take them as they are now.
        var latest = DesktopSettings.load(from: file) ?? old
        (latest.wallpaper, latest.wallpaperMode, latest.color) = (settings.wallpaper, settings.wallpaperMode, settings.color)
        do { try latest.save(to: file) } catch {
            inform("Could not write \(file).\n\(error.localizedDescription)", title: "Error")
            return false
        }
        return true
    }

    // MARK: preview

    /// The screen made small, with the picture as it will lie on it.
    private func drawPreview(_ cairo: OpaquePointer) {
        let frame = preview.frame
        CairoDrawing.fill(cairo, frame, ControlStyle.standard.fieldBorder)
        let area = frame.insetBy(2, 2)
        let scale = min(Double(area.width) / Double(app.forms.screenWidth), Double(area.height) / Double(app.forms.screenHeight))
        let width = Double(app.forms.screenWidth) * scale, height = Double(app.forms.screenHeight) * scale
        cairo_translate(cairo, Double(area.x) + (Double(area.width) - width) / 2, Double(area.y) + (Double(area.height) - height) / 2)
        cairo_rectangle(cairo, 0, 0, width, height)
        cairo_clip(cairo)
        CairoDrawing.setSource(cairo, RGBColor(hex: settings.color))
        cairo_paint(cairo)
        guard let path = settings.wallpaper, !path.isEmpty else { return }
        guard let image, image.path == path else { return load(path) }

        let imageWidth = Double(cairo_image_surface_get_width(image.surface)), imageHeight = Double(cairo_image_surface_get_height(image.surface))
        // The thumbnail is smaller than the picture; on the screen that has its full size.
        let natural = DesktopImage.size(of: path).map { Double($0.width) * scale / imageWidth } ?? scale
        let across = width / imageWidth, down = height / imageHeight
        let factor: (Double, Double)
        switch Self.modes[mode.selected].mode {
        case .fill: factor = (max(across, down), max(across, down))
        case .fit: factor = (min(across, down), min(across, down))
        case .stretch: factor = (across, down)
        case .center, .tile: factor = (natural, natural)
        }
        let isTiled = Self.modes[mode.selected].mode == .tile
        if !isTiled { cairo_translate(cairo, (width - imageWidth * factor.0) / 2, (height - imageHeight * factor.1) / 2) }
        cairo_scale(cairo, factor.0, factor.1)
        cairo_set_source_surface(cairo, image.surface, 0, 0)
        if isTiled { cairo_pattern_set_extend(cairo_get_source(cairo), CAIRO_EXTEND_REPEAT) }
        cairo_paint(cairo)
    }

    private func load(_ path: String) {
        guard loading != path else { return }
        loading = path
        let mailbox = app.mailbox
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let surface = DesktopImage.thumbnail(path, width: 480, height: 360)
            mailbox.post {
                // A later click may have asked for another one.
                guard let self, self.loading == path, let surface else {
                    if let surface { cairo_surface_destroy(surface) }
                    return
                }
                self.loading = nil
                if let old = self.image { cairo_surface_destroy(old.surface) }
                self.image = (path, surface)
                self.preview.redraw()
            }
        }
    }
}
