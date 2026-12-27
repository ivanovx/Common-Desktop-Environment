import Foundation

/// The pixels of SVG files that were drawn before, in ~/.cache/cde/svg.
///
/// librsvg costs every process that loads it more than half a megabyte of its
/// own and some milliseconds for each icon. The programs of the desktop show
/// the same icons at the same sizes each time, so they read them from here
/// and load librsvg only for a new one.
///
/// A file is named after the path and the size of the picture, and holds a
/// `Header`, the path and the pixels. It counts only while the SVG file has
/// the same date and length, and is written over when it does not.
struct SVGCache {
    private struct Header: Equatable {
        var magic: UInt64 = 0x3130_4756_5345_4443   // "CDESVG01"
        var seconds: Int64
        var nanoseconds: Int64
        var length: Int64
        var width: Int32
        var height: Int32
        var pathLength: Int64
    }

    /// Wallpapers and the like are not kept.
    static let maximumPixels = 256 * 256

    let directory: String

    static let shared = UserCache.directory.map { SVGCache(directory: $0 + "/svg") }

    private func file(_ path: String, _ width: Int32, _ height: Int32) -> String {
        "\(directory)/\(UserCache.name(for: path))-\(width)x\(height)"
    }

    private func header(_ path: String, _ width: Int32, _ height: Int32) -> Header? {
        var status = stat()
        guard Int(width) * Int(height) <= Self.maximumPixels, stat(path, &status) == 0 else { return nil }
        return Header(seconds: Int64(status.st_mtim.tv_sec), nanoseconds: Int64(status.st_mtim.tv_nsec),
                      length: Int64(status.st_size), width: width, height: height, pathLength: Int64(path.utf8.count))
    }

    /// Reads the picture into `pixels`; false when it is not here.
    func read(_ path: String, _ width: Int32, _ height: Int32, into pixels: UnsafeMutablePointer<UInt32>) -> Bool {
        guard let wanted = header(path, width, height) else { return false }
        let descriptor = open(file(path, width, height), O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var found = wanted
        found.magic = 0
        var name = [UInt8](repeating: 0, count: path.utf8.count)
        guard withUnsafeMutableBytes(of: &found, { Self.fill($0, from: descriptor) }), found == wanted,
              name.withUnsafeMutableBytes({ Self.fill($0, from: descriptor) }), name.elementsEqual(path.utf8) else { return false }
        return Self.fill(UnsafeMutableRawBufferPointer(start: pixels, count: Int(width) * Int(height) * 4), from: descriptor)
    }

    private static func fill(_ buffer: UnsafeMutableRawBufferPointer, from descriptor: Int32) -> Bool {
        var done = 0
        while done < buffer.count {
            let count = Foundation.read(descriptor, buffer.baseAddress! + done, buffer.count - done)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return false }
            done += count
        }
        return true
    }

    /// Keeps the picture. Without room or rights for it nothing is kept.
    func write(_ path: String, _ width: Int32, _ height: Int32, _ pixels: UnsafePointer<UInt32>) {
        guard var header = header(path, width, height) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        // Complete or not at all: other programs read at the same time.
        var temporary = Array("\(directory)/.new-XXXXXX".utf8CString)
        let descriptor = mkstemp(&temporary)
        guard descriptor >= 0 else { return }
        var bytes = Data(bytes: &header, count: MemoryLayout<Header>.size)
        bytes.append(contentsOf: path.utf8)
        bytes.append(UnsafeRawBufferPointer(start: pixels, count: Int(width) * Int(height) * 4).bindMemory(to: UInt8.self))
        let count = bytes.withUnsafeBytes { Foundation.write(descriptor, $0.baseAddress, $0.count) }
        close(descriptor)
        if count != bytes.count || rename(temporary, file(path, width, height)) != 0 { unlink(temporary) }
    }
}
