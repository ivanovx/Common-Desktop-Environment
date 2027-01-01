import CCairo
import EDSImages
import Foundation
import MotifGraphics
#if canImport(Glibc)
import Glibc
#endif

/// The few gdk-pixbuf entry points needed, resolved with dlopen.
final class Pixbuf: @unchecked Sendable {
    static let shared = Pixbuf()

    private typealias Object = UnsafeMutableRawPointer
    private typealias FileInfo = @convention(c) (UnsafePointer<CChar>, UnsafeMutablePointer<Int32>,
                                                 UnsafeMutablePointer<Int32>) -> Object?
    private typealias LoadAtScale = @convention(c) (UnsafePointer<CChar>, Int32, Int32, Int32, Object?) -> Object?
    private typealias GetInt = @convention(c) (Object) -> Int32
    private typealias GetPixels = @convention(c) (Object) -> UnsafePointer<UInt8>?
    private typealias Unref = @convention(c) (Object) -> Void

    private let fileInfo: FileInfo
    private let loadAtScale: LoadAtScale
    private let width: GetInt, height: GetInt, stride: GetInt, channels: GetInt
    private let pixels: GetPixels
    private let unref: Unref

    private init?() {
        guard let library = dlopen("libgdk_pixbuf-2.0.so.0", RTLD_NOW | RTLD_GLOBAL) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: type) }
        }
        guard let fileInfo = symbol("gdk_pixbuf_get_file_info", FileInfo.self),
              let loadAtScale = symbol("gdk_pixbuf_new_from_file_at_scale", LoadAtScale.self),
              let width = symbol("gdk_pixbuf_get_width", GetInt.self),
              let height = symbol("gdk_pixbuf_get_height", GetInt.self),
              let stride = symbol("gdk_pixbuf_get_rowstride", GetInt.self),
              let channels = symbol("gdk_pixbuf_get_n_channels", GetInt.self),
              let pixels = symbol("gdk_pixbuf_get_pixels", GetPixels.self),
              let unref = symbol("g_object_unref", Unref.self) else { return nil }
        self.fileInfo = fileInfo
        self.loadAtScale = loadAtScale
        self.width = width
        self.height = height
        self.stride = stride
        self.channels = channels
        self.pixels = pixels
        self.unref = unref
    }

    func size(of path: String) -> (width: Int, height: Int)? {
        var width: Int32 = 0
        var height: Int32 = 0
        guard fileInfo(path, &width, &height) != nil else { return nil }
        return (Int(width), Int(height))
    }

    func load(_ path: String, width targetWidth: Int, height targetHeight: Int) -> OpaquePointer? {
        guard let image = loadAtScale(path, Int32(targetWidth), Int32(targetHeight), 0, nil) else { return nil }
        defer { unref(image) }
        let columns = Int(width(image)), rows = Int(height(image))
        let sourceStride = Int(stride(image)), channelCount = Int(channels(image))
        guard channelCount >= 3, let source = pixels(image) else { return nil }
        return ArgbSurface.make(width: columns, height: rows) { row, output in
            var input = source + row * sourceStride
            for column in 0..<columns {
                output[column] = RGBA(r: input[0], g: input[1], b: input[2],
                                      a: channelCount == 4 ? input[3] : 255).premultiplied
                input += channelCount
            }
        }
    }
}
