import CCairo
import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
import MotifTheme

/// Rasterized decoration of one frame: the four strips around the client
/// (title bar + top border, left, right, bottom border). The client window
/// covers the rest of the frame, so the WM never stores or paints it.
///
/// Each strip has its own key holding only what affects its pixels, so:
/// - a title change or a pressed button repaints the top strip only;
/// - a vertical resize repaints left/right only (no text shaping);
/// - a horizontal resize repaints top/bottom only.
/// Only strips that were repainted or moved are uploaded.
///
/// Thread confinement: `render` may run on a worker thread; each raster is
/// touched by exactly one thread at a time (the X thread hands it to a
/// worker for the duration of DecorationRenderer.rasterize and waits).
final class DecorationRaster {
    enum Role: Int, CaseIterable {
        case top, left, right, bottom
    }

    /// Pixel-relevant inputs of one strip. Painting is translation-invariant
    /// relative to the edges a strip is attached to, so absolute positions
    /// that do not change its pixels are left out.
    struct StripKey: Equatable {
        let role: Role
        let width: Int
        let height: Int
        let clientX: Int
        let clientY: Int
        let rightGap: Int
        let bottomGap: Int
        /// Small clients bring the bottom edge close to the title; above
        /// this the top strip no longer depends on the frame height.
        let nearBottom: Int
        let active: Bool
        let palette: WindowPalette
        let body: RGBColor
        let metrics: FrameMetrics
        let hasBorder: Bool
        let hasTitle: Bool
        let title: String?
        let pressed: FrameControl?
        let controls: [FrameControl]
        let icon: TitleIcon?
        let maximized: Bool
        let roundedCorners: Bool
    }

    struct Strip {
        let role: Role
        let surface: RasterSurface
        let x: Int
        let y: Int
        let width: Int
        let height: Int
    }

    /// In physical pixels, as the geometry of clients is.
    private let surfaces = Role.allCases.map { _ in RasterSurface(scale: 1) }
    private var stripKeys: [StripKey?] = Array(repeating: nil, count: Role.allCases.count)
    /// Strip origin last uploaded to the frame, per role.
    private var uploadedOrigin: [(x: Int, y: Int)?] = Array(repeating: nil, count: Role.allCases.count)
    private var needsUpload: [Bool] = Array(repeating: true, count: Role.allCases.count)
    private(set) var renderedKey: DecorationKey?

    func strips(for key: DecorationKey) -> [Strip] {
        let middleHeight = key.clientHeight
        let rightWidth = key.frameWidth - key.clientX - key.clientWidth
        let bottomHeight = key.frameHeight - key.clientY - key.clientHeight
        return [
            Strip(role: .top, surface: surfaces[0], x: 0, y: 0, width: key.frameWidth, height: key.clientY),
            Strip(role: .left, surface: surfaces[1], x: 0, y: key.clientY, width: key.clientX, height: middleHeight),
            Strip(role: .right, surface: surfaces[2], x: key.clientX + key.clientWidth, y: key.clientY,
                  width: rightWidth, height: middleHeight),
            Strip(role: .bottom, surface: surfaces[3], x: 0, y: key.clientY + key.clientHeight,
                  width: key.frameWidth, height: bottomHeight),
        ].filter { $0.width > 0 && $0.height > 0 }
    }

    private func stripKey(_ strip: Strip, _ key: DecorationKey) -> StripKey {
        let top = strip.role == .top
        return StripKey(
            role: strip.role, width: strip.width, height: strip.height,
            clientX: key.clientX, clientY: key.clientY,
            rightGap: key.frameWidth - key.clientX - key.clientWidth,
            bottomGap: key.frameHeight - key.clientY - key.clientHeight,
            nearBottom: min(key.clientHeight, DisplayScale.physical(8)),
            active: key.active, palette: key.palette, body: key.body, metrics: key.metrics,
            hasBorder: key.hasBorder, hasTitle: key.hasTitle,
            title: top ? key.title : nil,
            pressed: top ? key.pressed : nil,
            controls: top ? key.controls : [],
            icon: top ? key.icon : nil,
            maximized: top && key.maximized,
            roundedCorners: top && key.roundedCorners
        )
    }

    /// True when `render` has to run for `key`. It repaints only the strips
    /// that differ, but must also run when none do (a fullscreen frame has
    /// no strips): `renderedKey` has to describe the current frame.
    func needsRender(_ key: DecorationKey) -> Bool { renderedKey != key }

    /// The server lost the frame's pixels: the next upload sends every strip.
    func contentsLost() {
        needsUpload = Array(repeating: true, count: Role.allCases.count)
    }

    func render(_ key: DecorationKey) {
        for strip in strips(for: key) {
            let index = strip.role.rawValue
            let wanted = stripKey(strip, key)
            guard stripKeys[index] != wanted || strip.surface.width != strip.width
                    || strip.surface.height != strip.height else { continue }
            guard strip.surface.prepare(width: strip.width, height: strip.height) else { continue }
            strip.surface.draw { context in
                cairo_translate(context, -Double(strip.x), -Double(strip.y))
                if DisplayScale.factor != 1 { cairo_scale(context, Double(DisplayScale.factor), Double(DisplayScale.factor)) }
                DecorationPainter.paint(context, key: key, includeTitle: strip.role == .top)
            }
            stripKeys[index] = wanted
            needsUpload[index] = true
        }
        renderedKey = key
    }

    /// Strips to send to the server: repainted or moved ones, or all.
    func stripsToUpload(all: Bool) -> [Strip] {
        guard let key = renderedKey else { return [] }
        return strips(for: key).filter { strip in
            let index = strip.role.rawValue
            let origin = uploadedOrigin[index]
            return all || needsUpload[index] || origin == nil || origin! != (strip.x, strip.y)
        }
    }

    func markUploaded(_ strip: Strip) {
        needsUpload[strip.role.rawValue] = false
        uploadedOrigin[strip.role.rawValue] = (strip.x, strip.y)
    }

    /// Frees the pixels of a frame nobody sees. Showing it again brings an
    /// Expose, which paints it anew.
    func release() {
        for surface in surfaces { surface.release() }
        invalidate()
    }

    func invalidate() {
        renderedKey = nil
        stripKeys = Array(repeating: nil, count: Role.allCases.count)
        uploadedOrigin = Array(repeating: nil, count: Role.allCases.count)
        needsUpload = Array(repeating: true, count: Role.allCases.count)
    }
}
