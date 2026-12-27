// The small savers of dtscreen: blank, hop, qix, image, swarm and worm.

/// blank.c
final class Blank: Saver {
    private var isDrawn = false
    func draw(on canvas: Canvas, now: Double) {
        if !isDrawn { canvas.clear() }
        isDrawn = true
    }
}
