import CCairo
import CX11
import DtwmCore
import MotifTheme

final class FrameRenderer {
    private let display: OpaquePointer
    private let visual: UnsafeMutablePointer<Visual>
    private let colormap: Colormap
    private let screen: Int32
    private let depth: UInt32
    private let palette: WindowPalette
    private var tileGC: GC?

    init(display: OpaquePointer, visual: UnsafeMutablePointer<Visual>, screen: Int32) {
        self.display = display
        self.visual = visual
        self.screen = screen
        colormap = XDefaultColormap(display, screen)
        depth = UInt32(XDefaultDepth(display, screen))
        palette = WindowPalette()
        // Frame pixmaps all use the screen's default depth, so one GC can be reused.
        tileGC = XCreateGC(display, XRootWindow(display, screen), 0, nil)
    }

    func close() {
        guard let tileGC else { return }
        XFreeGC(display, tileGC)
        self.tileGC = nil
    }

    func render(
        into pixmap: Pixmap,
        title: String,
        width: Int,
        height: Int,
        active: Bool,
        policy: MotifWindowPolicy,
        resources: MwmResources,
        bitmapCache: IconBitmapCache? = nil,
        pressedControl: FrameControl? = nil
    ) {
        guard width > 0, height > 0 else { return }
        guard let surface = cairo_xlib_surface_create(display, pixmap, visual, Int32(width), Int32(height)) else {
            return
        }
        defer { cairo_surface_destroy(surface) }
        guard cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
              let context = cairo_create(surface) else { return }
        defer { cairo_destroy(context) }

        drawFrame(
            context,
            title: title,
            width: width,
            height: height,
            active: active,
            policy: policy,
            palette: palette(overriding: resources, active: active),
            body: resolveColor(
                resources.matteBackground ?? resources.appearanceBackground,
                fallback: RGBColor(hex: 0xD5D6D8)
            ),
            pressedControl: pressedControl
        )
        let bodyPixmap = bitmapCache?.bitmap(
            named: active
                ? (resources.activeBackgroundPixmap ?? resources.backgroundPixmap)
                : resources.backgroundPixmap
        )
        let metrics = policy.metrics
        let bodyX = metrics.border
        let bodyY = metrics.border + metrics.titleHeight
        let bodyWidth = width - metrics.border * 2
        let bodyHeight = height - metrics.titleHeight - metrics.border * 2
        if let bodyPixmap, bodyWidth > 0, bodyHeight > 0 {
            cairo_surface_flush(surface)
            if tilePixmap(
                bodyPixmap.pixmap,
                sourceWidth: bodyPixmap.width,
                sourceHeight: bodyPixmap.height,
                sourceDepth: bodyPixmap.depth,
                into: pixmap,
                x: bodyX,
                y: bodyY,
                width: bodyWidth,
                height: bodyHeight
            ) {
                cairo_surface_mark_dirty_rectangle(
                    surface, Int32(bodyX), Int32(bodyY), Int32(bodyWidth), Int32(bodyHeight)
                )
            }
        }
        let topShadowPixmap = bitmapCache?.bitmap(named: resources.topShadowPixmap)
        let bottomShadowPixmap = bitmapCache?.bitmap(named: resources.bottomShadowPixmap)
        let shadowWidth = max(1, metrics.border)
        if policy.hasBorder, let topShadowPixmap {
            cairo_surface_flush(surface)
            _ = tilePixmap(topShadowPixmap.pixmap, sourceWidth: topShadowPixmap.width,
                           sourceHeight: topShadowPixmap.height, sourceDepth: topShadowPixmap.depth,
                           into: pixmap, x: 0, y: 0,
                           width: width, height: shadowWidth)
            _ = tilePixmap(topShadowPixmap.pixmap, sourceWidth: topShadowPixmap.width,
                           sourceHeight: topShadowPixmap.height, sourceDepth: topShadowPixmap.depth,
                           into: pixmap, x: 0, y: shadowWidth,
                           width: shadowWidth, height: max(0, height - shadowWidth * 2))
        }
        if policy.hasBorder, let bottomShadowPixmap {
            cairo_surface_flush(surface)
            _ = tilePixmap(bottomShadowPixmap.pixmap, sourceWidth: bottomShadowPixmap.width,
                           sourceHeight: bottomShadowPixmap.height, sourceDepth: bottomShadowPixmap.depth,
                           into: pixmap,
                           x: 0, y: max(0, height - shadowWidth),
                           width: width, height: shadowWidth)
            _ = tilePixmap(bottomShadowPixmap.pixmap, sourceWidth: bottomShadowPixmap.width,
                           sourceHeight: bottomShadowPixmap.height, sourceDepth: bottomShadowPixmap.depth,
                           into: pixmap,
                           x: max(0, width - shadowWidth), y: shadowWidth,
                           width: shadowWidth, height: max(0, height - shadowWidth * 2))
        }
        cairo_surface_flush(surface)
    }

    private func drawFrame(
        _ context: OpaquePointer,
        title: String,
        width: Int,
        height: Int,
        active: Bool,
        policy: MotifWindowPolicy,
        palette: WindowPalette,
        body: RGBColor,
        pressedControl: FrameControl?
    ) {
        let metrics = policy.metrics
        let w = Double(width)
        let h = Double(height)
        let border = Double(metrics.border)
        let titleHeight = Double(metrics.titleHeight)
        let top = active ? palette.activeTop : palette.inactiveTop
        let bottom = active ? palette.activeBottom : palette.inactiveBottom

        cairo_set_operator(context, CAIRO_OPERATOR_SOURCE)
        if policy.hasBorder {
            setSource(context, palette.border)
            cairo_rectangle(context, 0, 0, w, h)
            cairo_fill(context)
            roundedRectangle(context, x: 0.5, y: 0.5, width: w - 1, height: h - 1, radius: 5)
            cairo_fill(context)
        } else {
            setSource(context, body)
            cairo_rectangle(context, 0, 0, w, h)
            cairo_fill(context)
        }

        cairo_set_operator(context, CAIRO_OPERATOR_OVER)
        if policy.hasBorder {
            setSource(context, palette.highlight)
            cairo_set_line_width(context, 1)
            cairo_move_to(context, 2, h - 3)
            cairo_line_to(context, 2, 5)
            cairo_curve_to(context, 2, 3, 3, 2, 5, 2)
            cairo_line_to(context, w - 5, 2)
            cairo_stroke(context)
        }

        setSource(context, body)
        cairo_rectangle(context, border, border + titleHeight, w - border * 2, h - titleHeight - border * 2)
        cairo_fill(context)

        if policy.hasTitle {
            let gradient = cairo_pattern_create_linear(0, border, 0, border + titleHeight)
            cairo_pattern_add_color_stop_rgb(gradient, 0, top.red, top.green, top.blue)
            cairo_pattern_add_color_stop_rgb(gradient, 1, bottom.red, bottom.green, bottom.blue)
            roundedTopRectangle(context, x: border, y: border, width: w - border * 2, height: titleHeight, radius: 2)
            cairo_set_source(context, gradient)
            cairo_fill(context)
            cairo_pattern_destroy(gradient)

            setSource(context, palette.highlight)
            cairo_set_line_width(context, 1)
            cairo_move_to(context, border + 3, border + 1)
            cairo_line_to(context, w - border - 3, border + 1)
            cairo_stroke(context)

            drawTitle(context, title, width: width, metrics: metrics, palette: palette)
            for control in FrameControl.allCases where policy.shows(control) {
                drawControl(context, control, width: width, metrics: metrics,
                            palette: palette, pressed: control == pressedControl)
            }
        }

        if policy.hasBorder {
            setSource(context, palette.shadow)
            cairo_set_line_width(context, 1)
            cairo_move_to(context, border, h - 2)
            cairo_line_to(context, w - border, h - 2)
            cairo_line_to(context, w - 2, h - border)
            cairo_stroke(context)
        }
    }

    private func drawTitle(
        _ context: OpaquePointer,
        _ title: String,
        width: Int,
        metrics: FrameMetrics,
        palette: WindowPalette
    ) {
        let titleHeight = metrics.titleHeight
        cairo_select_font_face(context, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD)
        cairo_set_font_size(context, 12)
        var extents = cairo_text_extents_t()
        title.withCString { cairo_text_extents(context, $0, &extents) }

        let layout = FrameLayout(clientWidth: width - metrics.border * 2, clientHeight: 1, metrics: metrics)
        let controlsLeft = layout.controlRect(.minimize).x - 6
        let clipLeft = Double(metrics.border + 4)
        let titleX = Double(metrics.border + 24)
        let availableWidth = max(0, Double(controlsLeft) - titleX - 4)
        let baseline = Double(metrics.border) + (Double(titleHeight) - extents.height) / 2 - extents.y_bearing
        cairo_save(context)
        cairo_rectangle(context, clipLeft, Double(metrics.border),
                        Double(controlsLeft) - clipLeft - 4, Double(titleHeight))
        cairo_clip(context)
        drawApplicationIcon(context, x: Double(metrics.border + 6),
                            y: Double(metrics.border) + (Double(titleHeight) - 15) / 2)
        setSource(context, palette.titleText)
        title.withCString { cairo_move_to(context, titleX, baseline); cairo_show_text(context, $0) }
        cairo_restore(context)
    }

    private func drawApplicationIcon(_ context: OpaquePointer, x: Double, y: Double) {
        let gradient = cairo_pattern_create_linear(x, y, x, y + 15)
        cairo_pattern_add_color_stop_rgb(gradient, 0, 0.88, 0.94, 1.0)
        cairo_pattern_add_color_stop_rgb(gradient, 1, 0.24, 0.42, 0.68)
        roundedRectangle(context, x: x, y: y, width: 15, height: 15, radius: 2)
        cairo_set_source(context, gradient)
        cairo_fill_preserve(context)
        cairo_pattern_destroy(gradient)
        setSource(context, RGBColor(hex: 0x294D7B))
        cairo_set_line_width(context, 0.8)
        cairo_stroke(context)
        setSource(context, RGBColor(hex: 0xF5FAFF))
        cairo_rectangle(context, x + 3, y + 3, 9, 6)
        cairo_fill(context)
        cairo_rectangle(context, x + 5, y + 10, 5, 1)
        cairo_fill(context)
        cairo_rectangle(context, x + 4, y + 12, 7, 1)
        cairo_fill(context)
    }

    private func drawControl(
        _ context: OpaquePointer,
        _ control: FrameControl,
        width: Int,
        metrics: FrameMetrics,
        palette: WindowPalette,
        pressed: Bool
    ) {
        let titleHeight = metrics.titleHeight
        let layout = FrameLayout(clientWidth: width - metrics.border * 2, clientHeight: 1, metrics: metrics)
        let rect = layout.controlRect(control)
        let x = Double(rect.x) + Double(rect.width) / 2
        let y = Double(metrics.border + (titleHeight - rect.height) / 2) + Double(rect.height) / 2
        let buttonWidth = max(11.0, Double(rect.width) - 2)
        let buttonHeight = max(11.0, Double(rect.height) - 2)
        let buttonX = x - buttonWidth / 2
        let buttonY = y - buttonHeight / 2
        let light: RGBColor
        let dark: RGBColor
        let outline: RGBColor
        let symbol: RGBColor
        switch control {
        case .minimize, .maximize:
            light = RGBColor(hex: pressed ? 0x5E84C8 : 0xD8E9FF)
            dark = RGBColor(hex: pressed ? 0x355D9F : 0x78A1DD)
            outline = RGBColor(hex: 0x315A96)
            symbol = RGBColor(hex: 0x153A6D)
        case .close:
            light = RGBColor(hex: pressed ? 0xB73C3C : 0xF5A0A0)
            dark = RGBColor(hex: pressed ? 0x852626 : 0xD95454)
            outline = RGBColor(hex: 0x8B3030)
            symbol = RGBColor(hex: 0x6E1717)
        }
        let gradient = cairo_pattern_create_linear(buttonX, buttonY, buttonX, buttonY + buttonHeight)
        cairo_pattern_add_color_stop_rgb(gradient, 0, light.red, light.green, light.blue)
        cairo_pattern_add_color_stop_rgb(gradient, 1, dark.red, dark.green, dark.blue)
        cairo_rectangle(context, buttonX, buttonY, buttonWidth, buttonHeight)
        cairo_set_source(context, gradient)
        cairo_fill_preserve(context)
        cairo_pattern_destroy(gradient)
        setSource(context, outline)
        cairo_set_line_width(context, 0.8)
        cairo_stroke(context)

        setSource(context, RGBColor(hex: pressed ? 0x7894BD : 0xF5FAFF))
        cairo_set_line_width(context, 1)
        cairo_move_to(context, buttonX + 1, buttonY + buttonHeight - 1)
        cairo_line_to(context, buttonX + 1, buttonY + 1)
        cairo_line_to(context, buttonX + buttonWidth - 1, buttonY + 1)
        cairo_stroke(context)

        setSource(context, symbol)
        cairo_set_line_width(context, 1.5)
        switch control {
        case .minimize:
            cairo_move_to(context, x - 3, y + 2)
            cairo_line_to(context, x + 3, y + 2)
            cairo_stroke(context)
        case .maximize:
            cairo_rectangle(context, x - 3, y - 3, 6, 6)
            cairo_stroke(context)
        case .close:
            cairo_move_to(context, x - 2.5, y - 2.5)
            cairo_line_to(context, x + 2.5, y + 2.5)
            cairo_move_to(context, x + 2.5, y - 2.5)
            cairo_line_to(context, x - 2.5, y + 2.5)
            cairo_stroke(context)
        }
    }

    private func setSource(_ context: OpaquePointer, _ color: RGBColor) {
        cairo_set_source_rgb(context, color.red, color.green, color.blue)
    }

    private func palette(overriding resources: MwmResources, active: Bool) -> WindowPalette {
        return WindowPalette(
            activeTop: resolveColor(resources.activeAppearanceBackground, fallback: palette.activeTop),
            activeBottom: resolveColor(
                resources.activeBottomShadowColor ?? resources.activeAppearanceBackground,
                fallback: palette.activeBottom
            ),
            inactiveTop: resolveColor(resources.appearanceBackground, fallback: palette.inactiveTop),
            inactiveBottom: resolveColor(
                resources.bottomShadowColor ?? resources.appearanceBackground,
                fallback: palette.inactiveBottom
            ),
            border: palette.border,
            highlight: resolveColor(
                active ? resources.activeTopShadowColor : resources.topShadowColor,
                fallback: palette.highlight
            ),
            shadow: resolveColor(
                active ? resources.activeBottomShadowColor : resources.bottomShadowColor,
                fallback: palette.shadow
            ),
            titleText: resolveColor(
                active ? resources.activeAppearanceForeground : resources.appearanceForeground,
                fallback: active ? palette.titleText : RGBColor(hex: 0x30343A)
            )
        )
    }

    private func resolveColor(_ name: String?, fallback: RGBColor) -> RGBColor {
        guard let name, !name.isEmpty else { return fallback }
        var color = XColor()
        guard name.withCString({ XParseColor(display, colormap, $0, &color) }) != 0 else {
            return fallback
        }
        return RGBColor(
            red: Double(color.red) / Double(UInt16.max),
            green: Double(color.green) / Double(UInt16.max),
            blue: Double(color.blue) / Double(UInt16.max)
        )
    }

    private func tilePixmap(
        _ source: Pixmap,
        sourceWidth: UInt32,
        sourceHeight: UInt32,
        sourceDepth: UInt32,
        into destination: Pixmap,
        x: Int,
        y: Int,
        width: Int,
        height: Int
    ) -> Bool {
        guard width > 0, height > 0,
        sourceDepth == 1 || sourceDepth == depth,
        sourceWidth > 0, sourceHeight > 0,
        let gc = tileGC else { return false }
        if sourceDepth == 1 {
            XSetForeground(display, gc, XBlackPixel(display, screen))
            XSetBackground(display, gc, XWhitePixel(display, screen))
        }
        var tileY = 0
        while tileY < height {
            let copyHeight = min(Int(sourceHeight), height - tileY)
            var tileX = 0
            while tileX < width {
                let copyWidth = min(Int(sourceWidth), width - tileX)
                if sourceDepth == 1 {
                    XCopyPlane(
                        display, source, destination, gc, 0, 0,
                        UInt32(copyWidth), UInt32(copyHeight),
                        Int32(x + tileX), Int32(y + tileY), 1
                    )
                } else {
                    XCopyArea(
                        display, source, destination, gc, 0, 0,
                        UInt32(copyWidth), UInt32(copyHeight),
                        Int32(x + tileX), Int32(y + tileY)
                    )
                }
                tileX += copyWidth
            }
            tileY += copyHeight
        }
        return true
    }

    private func roundedRectangle(
        _ context: OpaquePointer,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        radius: Double
    ) {
        cairo_new_sub_path(context)
        cairo_arc(context, x + width - radius, y + radius, radius, -1.570796326794897, 0)
        cairo_arc(context, x + width - radius, y + height - radius, radius, 0, 1.570796326794897)
        cairo_arc(context, x + radius, y + height - radius, radius, 1.570796326794897, 3.141592653589793)
        cairo_arc(context, x + radius, y + radius, radius, 3.141592653589793, 4.71238898038469)
        cairo_close_path(context)
    }

    private func roundedTopRectangle(
        _ context: OpaquePointer,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        radius: Double
    ) {
        cairo_new_sub_path(context)
        cairo_move_to(context, x, y + height)
        cairo_line_to(context, x, y + radius)
        cairo_arc(context, x + radius, y + radius, radius, 3.141592653589793, 4.71238898038469)
        cairo_arc(context, x + width - radius, y + radius, radius, -1.570796326794897, 0)
        cairo_line_to(context, x + width, y + height)
        cairo_close_path(context)
    }
}
