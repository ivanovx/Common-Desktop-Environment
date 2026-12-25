import CXext
#if canImport(Glibc)
import Glibc
#endif

/// Keeps the heap of a desktop program small.
///
/// glibc gives each thread that allocates an arena of its own (up to eight
/// per core) and keeps freed memory in it. Icon decoders and raster workers
/// would leave a few MB in each. Two arenas are plenty for one X thread and
/// short-lived workers; MALLOC_ARENA_MAX from the environment still wins.
public enum ProcessMemory {
    nonisolated(unsafe) private static var configured = false

    /// Call early, before worker threads start. Idempotent.
    public static func limitArenas() {
        #if os(Linux)
        guard !configured else { return }
        configured = true
        if getenv("MALLOC_ARENA_MAX") == nil { _ = mallopt(M_ARENA_MAX, 2) }
        #endif
    }

    /// Hands free heap pages back to the system, e.g. after a burst of
    /// decoding or when a large window was closed.
    public static func trim() {
        #if os(Linux)
        _ = malloc_trim(0)
        #endif
    }
}
