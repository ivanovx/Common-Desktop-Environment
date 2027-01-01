import CCairo
import DtPanelCore
import MotifGraphics
import MotifTheme

public struct Painter {
    public let context: OpaquePointer
    public init(_ context: OpaquePointer) { self.context = context }

    public static let text = RGBColor(hex: JDSTheme.panelText)
    public static let white = RGBColor(hex: 0xFFFFFF)
    public static let disabled = RGBColor(hex: JDSTheme.panelBottom)
    public static let error = RGBColor(hex: 0x9C1C1C)
    public static let body = 13.0

    // MARK: текст

    public func font(_ size: Double = Painter.body, bold: Bool = false, family: String = "Sans") {
        CairoDrawing.font(context, family, size: size, bold: bold)
    }

    public func width(_ text: String) -> Double { CairoDrawing.extents(context, text).x_advance }

    /// `text`, съкратен с многоточие до `limit` пиксела.
    public func fitted(_ text: String, _ limit: Double) -> String {
        guard width(text) > limit else { return text }
        var characters = Array(text)
        while !characters.isEmpty, width(String(characters) + "…") > limit { characters.removeLast() }
        return characters.isEmpty ? "" : String(characters) + "…"
    }

    public func baseline(in area: Area) -> Double {
        var font = cairo_font_extents_t()
        cairo_font_extents(context, &font)
        return (Double(area.y) + (Double(area.height) + font.ascent - font.descent) / 2).rounded()
    }

    /// Един ред, центриран по височина. `mnemonic` е номерът на подчертания знак.
    public func label(_ text: String, in area: Area, align: TextAlignment = .left, color: RGBColor = Painter.text,
               mnemonic: Int? = nil) {
        let shown = fitted(text, Double(area.width))
        let free = Double(area.width) - width(shown)
        let x = (Double(area.x) + (align == .left ? 0 : align == .center ? free / 2 : free)).rounded()
        let y = baseline(in: area)
        CairoDrawing.setSource(context, color)
        CairoDrawing.showText(context, shown, x: x, y: y)
        if let mnemonic, mnemonic < shown.count {
            let start = shown.index(shown.startIndex, offsetBy: mnemonic)
            cairo_rectangle(context, (x + width(String(shown[..<start]))).rounded(), y + 2,
                            width(String(shown[start])).rounded(), 1)
            cairo_fill(context)
        }
    }

    // MARK: повърхнини

    private func path(_ area: Area, radius: Double, inset: Double = 0) {
        CairoDrawing.roundedRectangle(context, x: Double(area.x) + inset, y: Double(area.y) + inset,
                                      width: Double(area.width) - 2 * inset, height: Double(area.height) - 2 * inset,
                                      radius: radius)
    }

    private func stroke(_ area: Area, radius: Double, inset: Double, _ color: RGBColor, alpha: Double = 1) {
        path(area, radius: radius, inset: inset)
        cairo_set_source_rgba(context, color.red, color.green, color.blue, alpha)
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
    }

    public func gradient(_ area: Area, _ top: UInt32, _ bottom: UInt32, radius: Double = 0) {
        if radius > 0 {
            path(area, radius: radius)
        } else {
            cairo_rectangle(context, Double(area.x), Double(area.y), Double(area.width), Double(area.height))
        }
        CairoDrawing.verticalGradient(context, top: Double(area.y), bottom: Double(area.maxY),
                                      from: RGBColor(hex: top), to: RGBColor(hex: bottom))
    }

    public enum ButtonStyle { case normal, launch }

    public func button(_ title: String, in area: Area, style: ButtonStyle = .normal, mnemonic: Int? = nil,
                pressed: Bool, hovered: Bool, focused: Bool, enabled: Bool = true) {
        let launch = style == .launch && enabled
        switch (launch, pressed) {
        case (true, false): gradient(area, JDSTheme.launchTop, JDSTheme.launchBottom, radius: 4)
        case (true, true): gradient(area, JDSTheme.launchPressed, JDSTheme.launch, radius: 4)
        case (false, false): gradient(area, JDSTheme.taskTop, JDSTheme.taskBottom, radius: 4)
        case (false, true): gradient(area, JDSTheme.panelBottom, JDSTheme.taskBottom, radius: 4)
        }
        if hovered && !pressed && enabled {
            path(area, radius: 4)
            cairo_set_source_rgba(context, 1, 1, 1, 0.22)
            cairo_fill(context)
        }
        stroke(area, radius: 3, inset: 1.5, Self.white, alpha: launch ? 0.25 : 0.6)
        stroke(area, radius: 3.5, inset: 0.5, RGBColor(hex: launch ? JDSTheme.launchPressed : JDSTheme.panelBorder))
        if focused { stroke(area, radius: 2, inset: 3.5, RGBColor(hex: launch ? 0xFFFFFF : JDSTheme.taskActiveBottom)) }
        font(bold: launch)
        var place = area
        if pressed { place.x += 1; place.y += 1 }
        label(title, in: place, align: .center,
              color: !enabled ? Self.disabled : launch ? Self.white : Self.text, mnemonic: mnemonic)
    }

    /// Вдлъбнато поле: текст, списък.
    public func sunken(_ area: Area, focused: Bool, fill: RGBColor = Painter.white) {
        CairoDrawing.fill(context, area, fill)
        func line(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ hex: UInt32) {
            CairoDrawing.fill(context, Area(x: x, y: y, width: w, height: h), RGBColor(hex: hex))
        }
        let edge = focused ? JDSTheme.taskActiveBottom : JDSTheme.panelBorder
        line(area.x, area.y, area.width, 1, edge)
        line(area.x, area.y, 1, area.height, edge)
        line(area.x, area.maxY - 1, area.width, 1, focused ? JDSTheme.taskActiveTop : JDSTheme.panelTextLight)
        line(area.maxX - 1, area.y, 1, area.height, focused ? JDSTheme.taskActiveTop : JDSTheme.panelTextLight)
        line(area.x + 1, area.y + 1, area.width - 2, 1, focused ? JDSTheme.taskActiveTop : JDSTheme.panelMiddle)
        line(area.x + 1, area.y + 1, 1, area.height - 2, focused ? JDSTheme.taskActiveTop : JDSTheme.panelMiddle)
    }

    /// Поле за писане. Дългият текст се измества така, че курсорът да се вижда.
    public func field(_ characters: [Character], cursor: Int, in area: Area, focused: Bool, showsCursor: Bool) {
        sunken(area, focused: focused)
        font()
        let inside = Area(x: area.x + 5, y: area.y, width: area.width - 10, height: area.height)
        let before = width(String(characters[..<cursor]))
        let shift = max(0, before - Double(inside.width) + 2)
        cairo_save(context)
        cairo_rectangle(context, Double(inside.x), Double(area.y), Double(inside.width), Double(area.height))
        cairo_clip(context)
        CairoDrawing.setSource(context, Painter.text)
        CairoDrawing.showText(context, String(characters), x: Double(inside.x) - shift, y: baseline(in: inside))
        if focused && showsCursor {
            cairo_rectangle(context, (Double(inside.x) + before - shift).rounded(), Double(area.y + 5), 1, Double(area.height - 10))
            cairo_fill(context)
        }
        cairo_restore(context)
    }

    /// Вдлъбната черта.
    public func separator(x: Int, y: Int, length: Int, vertical: Bool) {
        let dark = vertical ? Area(x: x, y: y, width: 1, height: length) : Area(x: x, y: y, width: length, height: 1)
        var light = dark
        if vertical { light.x += 1 } else { light.y += 1 }
        CairoDrawing.fill(context, dark, RGBColor(hex: JDSTheme.panelBottom))
        CairoDrawing.fill(context, light, RGBColor(hex: JDSTheme.panelTextLight))
    }

    public func selection(_ area: Area) { gradient(area, JDSTheme.taskActiveTop, JDSTheme.taskActiveBottom, radius: 2) }

    /// Триъгълник на падащ списък.
    public func arrow(in area: Area, up: Bool = false) {
        let x = Double(area.x) + Double(area.width) / 2, y = Double(area.y) + Double(area.height) / 2
        let s = up ? -1.0 : 1.0
        cairo_move_to(context, x - 4, y - 2 * s)
        cairo_line_to(context, x + 4, y - 2 * s)
        cairo_line_to(context, x, y + 3 * s)
        cairo_close_path(context)
        CairoDrawing.setSource(context, Self.text)
        cairo_fill(context)
    }

    public func scrollBar(_ area: Area, offset: Int, visible: Int, total: Int) {
        guard total > visible else { return }
        CairoDrawing.fill(context, area, RGBColor(hex: JDSTheme.taskBottom))
        let height = max(14, area.height * visible / total)
        let y = area.y + (area.height - height) * offset / max(1, total - visible)
        let thumb = Area(x: area.x, y: y, width: area.width, height: height)
        gradient(thumb, JDSTheme.taskTop, JDSTheme.panelMiddle, radius: 2)
        stroke(thumb, radius: 2, inset: 0.5, RGBColor(hex: JDSTheme.panelBorder))
    }

    // MARK: прозорец

    /// Сянка, рамка, заглавие и сивото тяло на панела.
    public func window(_ area: Area, title: String) {
        let palette = WindowPalette.active
        for step in stride(from: DialogFrame.shadow, to: 0, by: -2) {
            let grown = Area(x: area.x - step, y: area.y - step + 4, width: area.width + 2 * step, height: area.height + 2 * step)
            path(grown, radius: DialogFrame.radius + Double(step))
            cairo_set_source_rgba(context, 0, 0, 0, 0.055)
            cairo_fill(context)
        }

        cairo_save(context)
        CairoDrawing.roundedTopRectangle(context, x: Double(area.x), y: Double(area.y), width: Double(area.width),
                                         height: Double(area.height), radius: DialogFrame.radius)
        cairo_clip(context)
        CairoDrawing.fill(context, area, palette.border)
        let client = DialogFrame.client(width: area.width, height: area.height)
        let band = client.y
        cairo_rectangle(context, Double(area.x), Double(area.y), Double(area.width), Double(band))
        cairo_translate(context, 0, Double(area.y))
        CairoDrawing.verticalGradient(context, top: 0, bottom: Double(band), stops: palette.titleStops)
        cairo_translate(context, 0, -Double(area.y))
        func line(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: RGBColor) {
            CairoDrawing.fill(context, Area(x: x, y: y, width: w, height: h), color)
        }
        for (i, colors) in [(palette.lightOuter, palette.darkOuter), (palette.lightInner, palette.darkInner)].enumerated() {
            line(area.x + i, area.y + 6, 1, area.height - 6, colors.0)
            line(area.maxX - 1 - i, area.y + 6, 1, area.height - 6 - i, colors.1)
            line(area.x + i, area.maxY - 1 - i, area.width - 2 * i, 1, colors.1)
        }
        cairo_restore(context)

        font(13, bold: true, family: "Trebuchet MS")
        let titleArea = Area(x: area.x + 10, y: area.y + DialogFrame.border, width: area.width - 20, height: DialogFrame.title - 2)
        if let shadow = palette.titleShadow {
            label(title, in: Area(x: titleArea.x + 1, y: titleArea.y + 1, width: titleArea.width, height: titleArea.height),
                  align: .center, color: shadow)
        }
        label(title, in: titleArea, align: .center, color: palette.titleText)

        let inside = Area(x: area.x + client.x, y: area.y + client.y, width: client.width, height: client.height)
        gradient(inside, JDSTheme.taskTop, JDSTheme.panelTop)
    }

    // MARK: картинки

    /// Знакът на EDS: зъбно колело и буквите върху синьо.
    public func logo(in area: Area) {
        gradient(area, JDSTheme.taskActiveTop, JDSTheme.taskActiveBottom, radius: 5)
        stroke(area, radius: 4, inset: 1.5, Self.white, alpha: 0.35)
        stroke(area, radius: 4.5, inset: 0.5, RGBColor(hex: JDSTheme.panelBorder))
        let unit = Double(area.width) / 96
        cairo_save(context)
        cairo_translate(context, Double(area.x) + 48 * unit, Double(area.y) + 40 * unit)
        cairo_scale(context, unit, unit)
        let teeth = 12
        for pass in 0..<2 {   // сянка, после колелото
            cairo_save(context)
            if pass == 0 { cairo_translate(context, 1.5, 2) }
            cairo_new_path(context)
            for i in 0..<teeth {
                let step = 2 * Double.pi / Double(teeth), start = Double(i) * step
                cairo_arc(context, 0, 0, 31, start - step * 0.24, start + step * 0.24)
                cairo_arc(context, 0, 0, 25, start + step * 0.34, start + step * 0.66)
            }
            cairo_close_path(context)
            cairo_new_sub_path(context)
            cairo_arc_negative(context, 0, 0, 13, 2 * .pi, 0)
            if pass == 0 {
                cairo_set_source_rgba(context, 0, 0, 0, 0.3)
            } else {
                CairoDrawing.setSource(context, RGBColor(hex: JDSTheme.taskTop))
            }
            cairo_fill(context)
            cairo_restore(context)
        }
        cairo_restore(context)
        font(21 * unit, bold: true, family: "Serif")
        let letters = Area(x: area.x, y: area.maxY - Int(27 * unit), width: area.width, height: Int(24 * unit))
        label("EDS", in: Area(x: letters.x + 1, y: letters.y + 1, width: letters.width, height: letters.height),
              align: .center, color: RGBColor(hex: JDSTheme.panelText))
        label("EDS", in: letters, align: .center, color: Self.white)
    }

    /// Лицето на потребител: картинката му или силует.
    public func face(_ picture: OpaquePointer?, in area: Area, isRoot: Bool) {
        cairo_save(context)
        path(area, radius: 5)
        cairo_clip(context)
        if let picture {
            let (w, h) = CairoDrawing.imageSize(picture)
            let scale = max(Double(area.width) / w, Double(area.height) / h)
            cairo_translate(context, Double(area.x) + (Double(area.width) - w * scale) / 2,
                            Double(area.y) + (Double(area.height) - h * scale) / 2)
            cairo_scale(context, scale, scale)
            cairo_set_source_surface(context, picture, 0, 0)
            cairo_paint(context)
        } else {
            gradient(area, isRoot ? 0xD9A441 : JDSTheme.taskActiveTop, isRoot ? 0x8F5902 : JDSTheme.taskActiveBottom)
            let s = Double(area.width) / 48
            cairo_translate(context, Double(area.x), Double(area.y))
            cairo_scale(context, s, s)
            CairoDrawing.setSource(context, RGBColor(hex: JDSTheme.panelTextLight))
            cairo_arc(context, 24, 19, 9, 0, 2 * .pi)
            cairo_fill(context)
            cairo_save(context)
            cairo_translate(context, 24, 48)
            cairo_scale(context, 17, 17)
            cairo_arc(context, 0, 0, 1, .pi, 2 * .pi)
            cairo_restore(context)
            cairo_fill(context)
        }
        cairo_restore(context)
        stroke(area, radius: 4.5, inset: 0.5, RGBColor(hex: JDSTheme.panelBorder))
    }
}
