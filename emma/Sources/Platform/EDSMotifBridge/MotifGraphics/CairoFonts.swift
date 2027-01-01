import CCairo
import Foundation

/// Process-wide cache of Cairo toy font faces.
///
/// cairo_select_font_face() resolves the family through fontconfig on every
/// call. Font faces are reference counted and thread-safe, so one face per
/// (family, weight) is created once and shared by the X thread and the
/// rasterizer workers.
public enum CairoFonts {
    private static let lock = NSLock()
    /// Guarded by `lock`.
    nonisolated(unsafe) private static var faces: [Key: OpaquePointer] = [:]

    private struct Key: Hashable {
        let family: String
        let bold: Bool
    }

    public static func face(_ family: String, bold: Bool) -> OpaquePointer? {
        let key = Key(family: family, bold: bold)
        lock.lock()
        defer { lock.unlock() }
        if let face = faces[key] { return face }
        guard let face = cairo_toy_font_face_create(
            family, CAIRO_FONT_SLANT_NORMAL, bold ? CAIRO_FONT_WEIGHT_BOLD : CAIRO_FONT_WEIGHT_NORMAL
        ) else { return nil }
        faces[key] = face
        return face
    }

    /// Drop-in replacement for cairo_select_font_face(context, family, NORMAL, weight).
    public static func select(_ context: OpaquePointer, _ family: String, bold: Bool) {
        if let face = face(family, bold: bold) {
            cairo_set_font_face(context, face)
        } else {
            cairo_select_font_face(
                context, family, CAIRO_FONT_SLANT_NORMAL,
                bold ? CAIRO_FONT_WEIGHT_BOLD : CAIRO_FONT_WEIGHT_NORMAL
            )
        }
    }
}
