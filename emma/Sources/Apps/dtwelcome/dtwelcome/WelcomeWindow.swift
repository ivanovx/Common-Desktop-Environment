import CCairo
import EDSGeometry
import EDSVersion
import DtWelcomeCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme

/// The logo on top, the description, a tile for each program to begin with,
/// and Swift, which it is written in.
final class WelcomeWindow: FormWindow {
    private static let width = 760, footerHeight = 164, bannerHeight = 118, margin = 32
    private static let columns = 2, tileHeight = 58, iconSize = 40
    /// The color of the logo (assets/logos).
    private static let brand = RGBColor(red: 0x22 / 255.0, green: 0x30 / 255.0, blue: 0xB8 / 255.0)

    private unowned let app: WelcomeApp
    private let words = WelcomeText.english
    private let logo: VectorArtwork?
    private let swiftLogo: OpaquePointer?

    init(_ app: WelcomeApp) {
        self.app = app
        logo = DesktopLogo.line.load(from: app.iconDirectories)
        swiftLogo = DesktopLogo.swift.picture(from: app.iconDirectories, size: 130)
        let contentWidth = Self.width - 2 * Self.margin
        let paragraphs = words.introduction.map { TextLayout.wrap($0, width: contentWidth - 4, size: 13, lines: 5) }
        // Larger text has more lines, and the window grows with them.
        let tilesTop = Self.bannerHeight + 20 + paragraphs.reduce(0) { $0 + $1.count * 20 + 7 }
        let rows = (WelcomeTopic.allCases.count + Self.columns - 1) / Self.columns
        let height = tilesTop + rows * Self.tileHeight + 12 + Self.footerHeight
        super.init(app.forms, title: words.title, width: Self.width, height: height)
        let banner = add(FormCanvas(PixelRect(x: 0, y: 0, width: Self.width, height: Self.bannerHeight)))
        banner.onDraw = { [unowned self] context, _ in drawBanner(context) }

        var y = Self.bannerHeight + 16
        for lines in paragraphs {
            for line in lines {
                add(FormLabel(PixelRect(x: Self.margin, y: y, width: contentWidth, height: 19), line, size: 13))
                y += 20
            }
            y += 7
        }
        let tileWidth = (contentWidth + 8) / Self.columns
        for (index, topic) in WelcomeTopic.allCases.enumerated() {
            addTile(topic, words.topics[index], PixelRect(x: Self.margin + index % Self.columns * tileWidth,
                                                         y: tilesTop + index / Self.columns * Self.tileHeight,
                                                         width: tileWidth - 8, height: Self.tileHeight - 4))
        }
        addFooter(contentWidth, height: height)
        defaultAction = { [unowned app] in app.quit() }
        cancelAction = { [unowned app] in app.quit() }
    }

    deinit { swiftLogo.map(cairo_surface_destroy) }

    private func addFooter(_ width: Int, height: Int) {
        // The picture is a square with the logo in its middle.
        let y = height - Self.footerHeight
        let picture = add(FormCanvas(PixelRect(x: Self.margin, y: y, width: 130, height: 44)))
        picture.onDraw = { [unowned self] context, _ in
            guard let swiftLogo else { return }
            cairo_set_source_surface(context, swiftLogo, Double(Self.margin), Double(y + 22 - 65))
            cairo_paint(context)
        }
        let left = Self.margin + 148
        add(FormLabel(PixelRect(x: left, y: y + 4, width: width - 148, height: 17), words.swift))
        let small = add(FormLabel(PixelRect(x: left, y: y + 24, width: width - 148, height: 16), words.trademark, size: 10))
        small.isEnabled = false
        let copyright = "\(EDSVersion.copyright) <\(EDSVersion.author.split(separator: "<").last ?? "")"
        add(FormLabel(PixelRect(x: Self.margin, y: y + 54, width: width, height: 16), copyright, size: 11))
        add(FormLabel(PixelRect(x: Self.margin, y: y + 71, width: width, height: 16), words.thanks, size: 11))

        let again = add(FormCheckBox(PixelRect(x: Self.margin, y: height - 50, width: width - 130, height: 22), words.showAgain,
                                     isOn: app.state.showsAlways))
        again.onChange = { [unowned app, unowned again] in app.save(always: again.isOn) }
        let close = add(FormButton(PixelRect(x: Self.margin + width - 110, y: height - 52, width: 110, height: 26), words.close) {
            [unowned app] in app.quit()
        })
        focus(on: close)
    }

    private func addTile(_ topic: WelcomeTopic, _ words: (title: String, text: String), _ frame: PixelRect) {
        let tile = add(FormCanvas(frame))
        tile.onClick = { [unowned app] _, _, _ in app.open(topic) }
        tile.onKey = { [unowned app] key in
            guard key.symbol == .space else { return false }
            app.open(topic)
            return true
        }
        tile.onDraw = { [unowned self, unowned tile] context, focused in
            let style = ControlStyle.standard, size = Self.iconSize
            CairoDrawing.fill(context, frame, style.divider)
            CairoDrawing.fill(context, frame.insetBy(1, 1), style.windowLight)
            if let icon = app.icon(topic.icon, size: size, loaded: { [weak tile] in tile?.redraw() }) {
                cairo_set_source_surface(context, icon, Double(frame.x + 8), Double(frame.y + (frame.height - size) / 2))
                cairo_paint(context)
            }
            let x = frame.x + 18 + size, room = frame.width - 26 - size
            Controls.label(context, words.title, x: Double(x), y: Double(frame.y + 22), size: 13, bold: true)
            Controls.label(context, TextLayout.fit(words.text, width: room, size: 11), x: Double(x), y: Double(frame.y + 41), size: 11)
            if focused { Controls.focusRing(context, frame.insetBy(2, 2)) }
        }
    }

    private func drawBanner(_ context: OpaquePointer) {
        CairoDrawing.fill(context, PixelRect(x: 0, y: 0, width: Self.width, height: Self.bannerHeight), Self.brand)
        let white = ControlStyle.standard.titleText
        if let logo {
            let width = Double(Self.width - 2 * Self.margin) * 0.86
            logo.draw(context, x: Double(Self.margin), y: 26, height: width / logo.aspectRatio, color: white)
        } else {
            Controls.label(context, "Emma Desktop System", x: Double(Self.margin), y: 62, size: 30, bold: true, color: white)
        }
        Controls.label(context, "\(words.version) \(EDSVersion.string)", x: Double(Self.margin), y: Double(Self.bannerHeight - 14), size: 12, color: white)
    }
}
