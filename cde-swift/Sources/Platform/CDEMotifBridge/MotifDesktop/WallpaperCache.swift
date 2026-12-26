import CCairo
import DtPanelCore
import Foundation
import MotifTheme
import MotifX11

/// The wallpaper as the screen shows it, mapped from a file.
///
/// A picture of the whole screen takes 5 MB at 1280x1024 and 33 MB at 4K. In
/// a file its pages belong to the page cache: the process has them only while
/// it paints (`unload` gives them back), the system drops them when it needs
/// memory, and the next session neither decodes nor scales the picture.
public enum WallpaperCache {
    /// The key fills the first page, the pixels follow.
    private static let headerSize = 4096
    /// Wallpapers are changed back and forth, and there may be two screens.
    private static let maximumFiles = 4

    /// As `DesktopImage.wallpaper`, but nil for a plain colour, which needs no
    /// picture; the pixels are opaque and only for reading.
    public static func wallpaper(_ path: String?, mode: WallpaperMode, color: RGBColor, width: Int, height: Int,
                                 directory: String? = UserCache.directory.map { $0 + "/wallpaper" }) -> OpaquePointer? {
        func draw() -> OpaquePointer? {
            DesktopImage.wallpaper(path, mode: mode, color: color, width: width, height: height)
        }
        guard let path else { return nil }
        guard let directory, let key = key(path, mode, color, width, height) else { return draw() }
        let file = directory + "/" + UserCache.name(for: key)
        if let surface = map(file, key: key, width: width, height: height) { return surface }
        guard let drawn = draw() else { return nil }
        guard write(drawn, to: file, in: directory, key: key),
              let surface = map(file, key: key, width: width, height: height) else { return drawn }
        cairo_surface_destroy(drawn)
        return surface
    }

    /// Everything the picture depends on, the date of its file included.
    private static func key(_ path: String, _ mode: WallpaperMode, _ color: RGBColor, _ width: Int, _ height: Int) -> String? {
        var status = stat()
        guard stat(path, &status) == 0 else { return nil }
        let size = "\(DisplayScale.physical(width))x\(DisplayScale.physical(height))"
        let key = "CDEWALL1 \(size) \(mode.rawValue) \(color.red) \(color.green) \(color.blue) "
            + "\(status.st_mtim.tv_sec).\(status.st_mtim.tv_nsec) \(status.st_size) \(path)\n"
        return key.utf8.count <= headerSize ? key : nil
    }

    private static func write(_ surface: OpaquePointer, to file: String, in directory: String, key: String) -> Bool {
        guard let data = cairo_image_surface_get_data(surface) else { return false }
        let manager = FileManager.default
        try? manager.createDirectory(atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        removeOldest(in: directory)
        var temporary = Array("\(directory)/.new-XXXXXX".utf8CString)
        let descriptor = mkstemp(&temporary)
        guard descriptor >= 0 else { return false }
        let count = Int(cairo_image_surface_get_stride(surface)) * Int(cairo_image_surface_get_height(surface))
        let header = Array(key.utf8) + [UInt8](repeating: 0, count: headerSize - key.utf8.count)
        let written = header.withUnsafeBytes { writeAll($0, to: descriptor) }
            && writeAll(UnsafeRawBufferPointer(start: data, count: count), to: descriptor)
        close(descriptor)
        guard written, rename(temporary, file) == 0 else {
            unlink(temporary)
            return false
        }
        return true
    }

    private static func writeAll(_ bytes: UnsafeRawBufferPointer, to descriptor: Int32) -> Bool {
        var done = 0
        while done < bytes.count {
            let count = Foundation.write(descriptor, bytes.baseAddress! + done, bytes.count - done)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return false }
            done += count
        }
        return true
    }

    /// Makes room for one more. A file that is still mapped stays readable.
    private static func removeOldest(in directory: String) {
        let manager = FileManager.default
        let files = ((try? manager.contentsOfDirectory(atPath: directory)) ?? []).map { name in
            let path = directory + "/" + name
            var status = stat()
            return (path: path, date: stat(path, &status) == 0 ? status.st_mtim.tv_sec : 0)
        }
        for file in files.sorted(by: { $0.date > $1.date }).dropFirst(maximumFiles - 1) { unlink(file.path) }
    }

    // MARK: the mapping

    private final class Mapping {
        let address: UnsafeMutableRawPointer
        let count: Int

        init?(_ file: String, count: Int) {
            let descriptor = open(file, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
            guard descriptor >= 0 else { return nil }
            defer { close(descriptor) }
            var status = stat()
            // Reading beyond the end of a short file would end the process.
            guard fstat(descriptor, &status) == 0, Int(status.st_size) == count,
                  let address = mmap(nil, count, PROT_READ, MAP_SHARED, descriptor, 0), address != MAP_FAILED else { return nil }
            self.address = address
            self.count = count
        }

        deinit { munmap(address, count) }
    }

    /// Its address tells our data at a surface from that of others.
    nonisolated(unsafe) private static let userData = UnsafeMutablePointer<cairo_user_data_key_t>.allocate(capacity: 1)

    private static func map(_ file: String, key: String, width: Int, height: Int) -> OpaquePointer? {
        let width = DisplayScale.physical(width), height = DisplayScale.physical(height)
        guard width > 0, height > 0, let mapping = Mapping(file, count: headerSize + width * height * 4),
              UnsafeRawBufferPointer(start: mapping.address, count: key.utf8.count).elementsEqual(key.utf8),
              let surface = cairo_image_surface_create_for_data(
                (mapping.address + headerSize).assumingMemoryBound(to: UInt8.self), CAIRO_FORMAT_RGB24,
                Int32(width), Int32(height), Int32(width * 4)) else { return nil }
        let owner = Unmanaged.passRetained(mapping)
        guard cairo_surface_set_user_data(surface, userData, owner.toOpaque(), {
            $0.map { Unmanaged<Mapping>.fromOpaque($0).release() }
        }) == CAIRO_STATUS_SUCCESS else {
            cairo_surface_destroy(surface)
            owner.release()
            return nil
        }
        cairo_surface_set_device_scale(surface, Double(DisplayScale.factor), Double(DisplayScale.factor))
        return surface
    }

    /// Gives the pages of a mapped wallpaper back; painting it reads them
    /// again. Nothing happens to other surfaces.
    public static func unload(_ surface: OpaquePointer) {
        guard let data = cairo_surface_get_user_data(surface, userData) else { return }
        let mapping = Unmanaged<Mapping>.fromOpaque(data).takeUnretainedValue()
        madvise(mapping.address, mapping.count, Int32(MADV_DONTNEED))
    }
}
