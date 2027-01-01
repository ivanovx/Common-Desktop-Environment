import EDSImages
import DtBuildCore
import Foundation
import SVGRendering

extension Builder {
    /// The cursor theme of assets/icons/cursors, drawn from its SVG files as
    /// `share/icons/elementary/cursors`. Xsession puts it on XCURSOR_PATH and
    /// sys.resources names it.
    func stageCursors() throws {
        let folder = src("assets/icons/cursors"), theme = l.share + "/icons/elementary"
        var made = Set<String>()
        for file in files(in: folder) where file.hasSuffix(".in") {
            let cursor = String(file.dropLast(3))
            var images: [XcursorFile.Image] = []
            for frame in CursorSources.frames(try text(folder + "/" + file)) {
                let drawing = "\(folder)/cursors_scalable/\(cursor)/\(frame.name).svg", size = frame.size
                var pixels = [UInt32](repeating: 0, count: size * size)
                let drawn = pixels.withUnsafeMutableBufferPointer {
                    renderSVG(drawing, Int32(size), Int32(size), $0.baseAddress, $0.count)
                }
                guard drawn != 0 else {
                    return warn("cannot draw \(drawing) (is librsvg installed?); the cursor theme is left out")
                }
                images.append(.init(nominalSize: size, width: size, height: size, hotSpot: HotSpot(x: frame.x, y: frame.y),
                                    delay: frame.delay, pixels: pixels))
            }
            guard !images.isEmpty else { continue }
            try stage.write(XcursorFile(images: images).data, to: theme + "/cursors/" + cursor)
            made.insert(cursor)
        }
        for (alias, cursor) in CursorSources.aliases(meson: try text(folder + "/meson.build")).sorted(by: { $0.key < $1.key })
        where made.contains(cursor) && !made.contains(alias) {
            try stage.link(theme + "/cursors/" + alias, to: cursor)
        }
        try stage.write("[Icon Theme]\nName=Elementary\nComment=The cursors of the desktop\n", to: theme + "/index.theme")
    }
}
