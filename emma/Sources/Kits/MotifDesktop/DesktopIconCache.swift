import EDSWork
import CCairo
import DtPanelCore
import MotifGraphics
import MotifX11
import Foundation

/// Icons for menus and panels as ready-to-paint Cairo image surfaces.
///
/// Lookup and decoding (directory walks, SVG rendering, PNG/XPM decoding,
/// scaling) run on worker threads, several icons in parallel; only the
/// finished surfaces are handed to the main thread, so opening a menu never
/// waits for the disk. A key may list fallbacks: "Dtterm|utilities-terminal".
public final class DesktopIconCache {
    private var surfaces: [String: OpaquePointer] = [:]
    private var budget = IconBudget(limit: 8 << 20)
    private var pending = Set<String>()
    /// Found nowhere: looking again at every repaint would never end.
    private var missing = Set<String>()
    private let resolver: IconThemeResolver
    private let queue = SerialLoop()

    public init(edsIconDirectories: [String]) {
        resolver = IconThemeResolver(edsIconDirectories: edsIconDirectories)
    }

    deinit {
        for surface in surfaces.values { cairo_surface_destroy(surface) }
    }

    /// Decodes the icon file at `path` (SVG, PNG, XPM, XBM) now, scaled to
    /// `size`×`size` logical pixels. The caller owns the surface.
    public static func decode(_ path: String, size: Int) -> OpaquePointer? {
        IconThemeResolver.decode(path, size: size)
    }

    /// The decoded icon for `key` at `size`, or nil while it is not loaded.
    public func surface(for key: String, size: Int) -> OpaquePointer? {
        let key = Self.cacheKey(key, size)
        guard let surface = surfaces[key] else { return nil }
        budget.touch(key, now: MonotonicClock.now())
        return surface
    }

    /// Looks again for the icons that were not found: a program was installed.
    public func forgetMissing() { missing.removeAll() }

    /// An icon and the size it is wanted in, in logical pixels.
    public struct Request: Hashable, Sendable {
        public var key: String
        public var size: Int

        public init(key: String, size: Int) { (self.key, self.size) = (key, size) }
    }

    /// `preload(_:deliver:completion:)` for every key in every size.
    public func preload(_ keys: [String], sizes: [Int], deliver: @escaping (@escaping () -> Void) -> Void,
                        completion: @escaping () -> Void) {
        preload(keys.flatMap { key in sizes.map { Request(key: key, size: $0) } }, deliver: deliver, completion: completion)
    }

    /// Decodes the missing icons off the main thread. `deliver` must run its
    /// closure on the main thread (e.g. MainThreadMailbox.post); `completion`
    /// then runs there once the new icons are in the cache.
    public func preload(_ icons: [Request], deliver: @escaping (@escaping () -> Void) -> Void,
                        completion: @escaping () -> Void) {
        let wanted = Set(icons).filter {
            let key = Self.cacheKey($0.key, $0.size)
            return surfaces[key] == nil && !missing.contains(key) && pending.insert(key).inserted
        }
        guard !wanted.isEmpty else { return }
        let resolver = resolver
        let jobs = Array(wanted) // fixed from here on: workers only read it
        queue.async { [weak self] in
            // Each worker writes only its own slot.
            nonisolated(unsafe) let results = UnsafeMutableBufferPointer<OpaquePointer?>.allocate(capacity: jobs.count)
            results.initialize(repeating: nil)
            BackgroundWork.parallel(jobs.count) { index in
                results[index] = resolver.surface(for: jobs[index].key, size: jobs[index].size)
            }
            let loaded = Array(results)
            results.deallocate()
            deliver { [weak self] in
                guard let self else {
                    loaded.forEach { $0.map(cairo_surface_destroy) }
                    return
                }
                for (job, surface) in zip(jobs, loaded) {
                    let cacheKey = Self.cacheKey(job.key, job.size)
                    self.pending.remove(cacheKey)
                    if let surface { self.keep(surface, as: cacheKey) } else { self.missing.insert(cacheKey) }
                }
                // The decoders' scratch memory is free now: give it back.
                ProcessMemory.trim()
                completion()
            }
        }
    }

    private func keep(_ surface: OpaquePointer, as key: String) {
        if let old = surfaces.updateValue(surface, forKey: key) { cairo_surface_destroy(old) }
        let bytes = Int(cairo_image_surface_get_stride(surface)) * Int(cairo_image_surface_get_height(surface))
        for dropped in budget.add(key, bytes: bytes, now: MonotonicClock.now()) {
            surfaces.removeValue(forKey: dropped).map(cairo_surface_destroy)
        }
    }

    private static func cacheKey(_ key: String, _ size: Int) -> String { "\(key)@\(size)" }
}
