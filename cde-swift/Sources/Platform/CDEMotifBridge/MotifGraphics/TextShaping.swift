import CCairo
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// Pango, for the text Cairo cannot show by itself: characters that are in
/// another font, scripts whose letters join or change places (Arabic,
/// Devanagari), right-to-left text, emoji. Loaded with the first such text:
/// in most programs that never comes, and Pango with GLib and HarfBuzz is
/// memory for each of them.
///
/// The functions share one font map and are called under `lock`.
struct TextShaping: @unchecked Sendable {
    typealias Object = UnsafeMutableRawPointer
    struct Rectangle { var x: Int32 = 0, y: Int32 = 0, width: Int32 = 0, height: Int32 = 0 }
    static let scale = 1024.0 // PANGO_SCALE

    let layoutNew: @convention(c) (Object?) -> Object?
    let setText: @convention(c) (Object?, UnsafePointer<CChar>?, Int32) -> Void
    let setDescription: @convention(c) (Object?, Object?) -> Void
    let setSingleParagraph: @convention(c) (Object?, Int32) -> Void
    let getExtents: @convention(c) (Object?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    let getBaseline: @convention(c) (Object?) -> Int32
    let descriptionNew: @convention(c) () -> Object?
    let descriptionFree: @convention(c) (Object?) -> Void
    let setFamily: @convention(c) (Object?, UnsafePointer<CChar>?) -> Void
    let setWeight: @convention(c) (Object?, Int32) -> Void
    let setStyle: @convention(c) (Object?, Int32) -> Void
    let setSize: @convention(c) (Object?, Double) -> Void
    let updateLayout: @convention(c) (OpaquePointer?, Object?) -> Void
    let showLayout: @convention(c) (OpaquePointer?, Object?) -> Void
    let unref: @convention(c) (Object?) -> Void
    let context: Object

    static let lock = NSRecursiveLock()
    /// nil where Pango is not installed: missing characters stay boxes.
    static let shared = TextShaping()

    private init?() {
        let names = ["libpangocairo-1.0.so.0", "libpangocairo-1.0.so"]
        guard let library = names.lazy.compactMap({ (name: String) in dlopen(name, RTLD_NOW | RTLD_LOCAL) }).first else { return nil }
        // Finds the functions of the libraries it needs too.
        func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
        typealias Make = @convention(c) () -> Object?
        typealias Convert = @convention(c) (Object?) -> Object?
        guard let layoutNew = find("pango_layout_new", Convert.self),
              let setText = find("pango_layout_set_text", (@convention(c) (Object?, UnsafePointer<CChar>?, Int32) -> Void).self),
              let setDescription = find("pango_layout_set_font_description", (@convention(c) (Object?, Object?) -> Void).self),
              let setSingle = find("pango_layout_set_single_paragraph_mode", (@convention(c) (Object?, Int32) -> Void).self),
              let getExtents = find("pango_layout_get_extents", (@convention(c) (Object?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void).self),
              let getBaseline = find("pango_layout_get_baseline", (@convention(c) (Object?) -> Int32).self),
              let descriptionNew = find("pango_font_description_new", Make.self),
              let descriptionFree = find("pango_font_description_free", (@convention(c) (Object?) -> Void).self),
              let setFamily = find("pango_font_description_set_family", (@convention(c) (Object?, UnsafePointer<CChar>?) -> Void).self),
              let setWeight = find("pango_font_description_set_weight", (@convention(c) (Object?, Int32) -> Void).self),
              let setStyle = find("pango_font_description_set_style", (@convention(c) (Object?, Int32) -> Void).self),
              let setSize = find("pango_font_description_set_absolute_size", (@convention(c) (Object?, Double) -> Void).self),
              let updateLayout = find("pango_cairo_update_layout", (@convention(c) (OpaquePointer?, Object?) -> Void).self),
              let showLayout = find("pango_cairo_show_layout", (@convention(c) (OpaquePointer?, Object?) -> Void).self),
              let unref = find("g_object_unref", (@convention(c) (Object?) -> Void).self),
              // A map of our own: the default one belongs to a thread.
              let map = find("pango_cairo_font_map_new", Make.self)?(),
              let context = find("pango_font_map_create_context", Convert.self)?(map) else { return nil }
        self.layoutNew = layoutNew
        self.setText = setText
        self.setDescription = setDescription
        setSingleParagraph = setSingle
        self.getExtents = getExtents
        self.getBaseline = getBaseline
        self.descriptionNew = descriptionNew
        self.descriptionFree = descriptionFree
        self.setFamily = setFamily
        self.setWeight = setWeight
        self.setStyle = setStyle
        self.setSize = setSize
        self.updateLayout = updateLayout
        self.showLayout = showLayout
        self.unref = unref
        self.context = context
    }

    /// Text that is wrong when its characters are drawn one after another,
    /// even if the font has them all.
    static func isNeeded(for text: String) -> Bool {
        // Latin, Greek, Cyrillic and Armenian end below U+0590 (0xD6 0x90).
        guard text.utf8.contains(where: { $0 >= 0xCC }) else { return false }
        return text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x0300...0x036F, // combining marks
                 0x0590...0x10FF, // Hebrew ... Georgian: right-to-left, Indic, Thai
                 0x1100...0x11FF, 0x1780...0x18AF, 0x1A20...0x1CFF, // Jamo, Khmer, Mongolian, ...
                 0x200B...0x200F, 0x202A...0x202E, 0x2066...0x2069, // joiners and directions
                 0xFB1D...0xFDFF, 0xFE00...0xFE0F, 0xFE70...0xFEFC, // presentation forms, variations
                 0x10800...0x10FFF, 0x11000...0x11FFF, 0x1E800...0x1EFFF, 0x1F1E6...0x1FAFF: true
            default: false
            }
        }
    }
}

/// A line laid out by Pango in the font of a Cairo context.
final class ShapedText: @unchecked Sendable {
    private let layout: TextShaping.Object
    private let baseline: Double
    let extents: cairo_text_extents_t

    init?(_ text: String, context: OpaquePointer) {
        TextShaping.lock.lock()
        defer { TextShaping.lock.unlock() }
        guard let pango = TextShaping.shared, let layout = pango.layoutNew(pango.context) else { return nil }
        self.layout = layout
        if let description = pango.descriptionNew() {
            var matrix = cairo_matrix_t()
            cairo_get_font_matrix(context, &matrix)
            if let face = cairo_get_font_face(context), cairo_font_face_get_type(face) == CAIRO_FONT_TYPE_TOY {
                pango.setFamily(description, cairo_toy_font_face_get_family(face))
                pango.setWeight(description, cairo_toy_font_face_get_weight(face) == CAIRO_FONT_WEIGHT_BOLD ? 700 : 400)
                pango.setStyle(description, cairo_toy_font_face_get_slant(face) == CAIRO_FONT_SLANT_ITALIC ? 2 : 0)
            }
            pango.setSize(description, matrix.xx * TextShaping.scale)
            pango.setDescription(layout, description)
            pango.descriptionFree(description)
        }
        pango.setSingleParagraph(layout, 1)
        text.withCString { pango.setText(layout, $0, -1) }
        pango.updateLayout(context, layout)
        var ink = TextShaping.Rectangle(), logical = TextShaping.Rectangle()
        withUnsafeMutablePointer(to: &ink) { ink in
            withUnsafeMutablePointer(to: &logical) { pango.getExtents(layout, ink, $0) }
        }
        func units(_ value: Int32) -> Double { Double(value) / TextShaping.scale }
        baseline = units(pango.getBaseline(layout))
        extents = cairo_text_extents_t(x_bearing: units(ink.x), y_bearing: units(ink.y) - baseline,
                                       width: units(ink.width), height: units(ink.height),
                                       x_advance: units(logical.width), y_advance: 0)
    }

    func draw(_ context: OpaquePointer, x: Double, y: Double) {
        TextShaping.lock.lock()
        defer { TextShaping.lock.unlock() }
        cairo_move_to(context, x, y - baseline)
        TextShaping.shared?.showLayout(context, layout)
        cairo_new_path(context)
    }

    deinit {
        TextShaping.lock.lock()
        TextShaping.shared?.unref(layout)
        TextShaping.lock.unlock()
    }
}
