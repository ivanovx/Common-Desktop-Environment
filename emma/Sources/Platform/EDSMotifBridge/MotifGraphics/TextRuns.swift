import CCairo
import Foundation

/// The runs drawn lately, for all threads. Two generations: when the young
/// one is full the old one goes, so what is on the screen stays and nothing
/// has to be sorted.
enum TextRuns {
    private struct Key: Hashable {
        /// The scaled font: face, size and scale. Referenced by the cache.
        let font: OpaquePointer
        let text: String
    }

    private static let limit = 300
    /// Longer than any label: a paragraph being measured.
    private static let longest = 200
    private static let lock = NSLock()
    /// Guarded by `lock`.
    nonisolated(unsafe) private static var young: [Key: TextRun] = [:]
    nonisolated(unsafe) private static var old: [Key: TextRun] = [:]

    static func run(_ text: String, _ context: OpaquePointer) -> TextRun? {
        guard let font = cairo_get_scaled_font(context), cairo_scaled_font_status(font) == CAIRO_STATUS_SUCCESS else { return nil }
        guard text.utf8.count <= longest else { return TextRun(text, font: font, context: context) }
        let key = Key(font: font, text: text)
        lock.lock()
        if let run = young[key] {
            lock.unlock()
            return run
        }
        let earlier = old[key]
        lock.unlock()
        let run = earlier ?? TextRun(text, font: font, context: context)
        lock.lock()
        if young.count >= limit {
            for key in old.keys { cairo_scaled_font_destroy(key.font) }
            old = young
            young = [:]
        }
        if young.updateValue(run, forKey: key) == nil { cairo_scaled_font_reference(font) }
        lock.unlock()
        return run
    }
}
