import CCairo
import MotifTheme
#if canImport(Glibc)
import Glibc
#endif

// FreeBSD's pthread_mutex_t is a pointer, and the functions take a
// pointer to an optional one.
#if os(FreeBSD) || os(OpenBSD)
private typealias MutexStorage = pthread_mutex_t?
#else
private typealias MutexStorage = pthread_mutex_t
#endif

/// Flyweight store of what painters would otherwise rebuild on every draw():
/// bevel colors per background, gradient patterns per set of stops, and the
/// 50% stipple. Cairo patterns are reference counted and immutable once
/// built, so one instance is shared by the X thread and raster workers.
public final class ThemeCache: @unchecked Sendable {
    public static let shared = ThemeCache()

    private struct GradientKey: Hashable {
        let x0: Double, y0: Double, x1: Double, y1: Double
        let stops: [GradientStop]
    }

    /// Buttons and bars have two stops: looked up without building an array.
    private struct TwoStopKey: Hashable {
        let top: Double, bottom: Double
        let start: RGBColor, end: RGBColor
    }

    private let mutex = UnsafeMutablePointer<MutexStorage>.allocate(capacity: 1)
    private var bevels: [RGBColor: BevelColors] = [:]
    private var gradients: [GradientKey: OpaquePointer] = [:]
    private var twoStopGradients: [TwoStopKey: OpaquePointer] = [:]
    private var stippleSurface: OpaquePointer?
    private var stipplePattern: OpaquePointer?
    /// Gradients are keyed by their exact geometry; a program that draws
    /// many sizes would otherwise grow the table without bound.
    private let gradientLimit = 256

    public init() { pthread_mutex_init(mutex, nil) }

    deinit {
        for pattern in gradients.values { cairo_pattern_destroy(pattern) }
        for pattern in twoStopGradients.values { cairo_pattern_destroy(pattern) }
        if let stipplePattern { cairo_pattern_destroy(stipplePattern) }
        if let stippleSurface { cairo_surface_destroy(stippleSurface) }
        pthread_mutex_destroy(mutex)
        mutex.deallocate()
    }

    private func locked<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }

    public func bevel(for background: RGBColor) -> BevelColors {
        locked {
            if let colors = bevels[background] { return colors }
            let colors = BevelColors(background: background)
            bevels[background] = colors
            return colors
        }
    }

    /// A vertical linear gradient from `top` to `bottom`. The pattern belongs
    /// to the cache: do not destroy it.
    public func verticalGradient(top: Double, bottom: Double, stops: [GradientStop]) -> OpaquePointer? {
        linearGradient(x0: 0, y0: top, x1: 0, y1: bottom, stops: stops)
    }

    /// A vertical gradient of two colors; the pattern belongs to the cache too.
    public func verticalGradient(top: Double, bottom: Double, from start: RGBColor, to end: RGBColor) -> OpaquePointer? {
        locked {
            let key = TwoStopKey(top: top, bottom: bottom, start: start, end: end)
            if let pattern = twoStopGradients[key] { return pattern }
            guard let pattern = cairo_pattern_create_linear(0, top, 0, bottom) else { return nil }
            cairo_pattern_add_color_stop_rgb(pattern, 0, start.red, start.green, start.blue)
            cairo_pattern_add_color_stop_rgb(pattern, 1, end.red, end.green, end.blue)
            if twoStopGradients.count >= gradientLimit {
                for old in twoStopGradients.values { cairo_pattern_destroy(old) }
                twoStopGradients.removeAll(keepingCapacity: true)
            }
            twoStopGradients[key] = pattern
            return pattern
        }
    }

    /// A linear gradient along (x0, y0)-(x1, y1). The pattern belongs to the
    /// cache: do not destroy it.
    public func linearGradient(x0: Double, y0: Double, x1: Double, y1: Double,
                               stops: [GradientStop]) -> OpaquePointer? {
        locked {
            let key = GradientKey(x0: x0, y0: y0, x1: x1, y1: y1, stops: stops)
            if let pattern = gradients[key] { return pattern }
            guard let pattern = cairo_pattern_create_linear(x0, y0, x1, y1) else { return nil }
            for stop in stops {
                cairo_pattern_add_color_stop_rgb(pattern, stop.offset, stop.color.red, stop.color.green, stop.color.blue)
            }
            if gradients.count >= gradientLimit {
                for old in gradients.values { cairo_pattern_destroy(old) }
                gradients.removeAll(keepingCapacity: true)
            }
            gradients[key] = pattern
            return pattern
        }
    }

    /// The classic 50% checkerboard of insensitive Motif widgets, as a 2x2
    /// alpha mask repeated over any area.
    public var stipple: OpaquePointer? {
        locked {
            if let stipplePattern { return stipplePattern }
            guard let surface = cairo_image_surface_create(CAIRO_FORMAT_A8, 2, 2),
                  cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
                  let data = cairo_image_surface_get_data(surface) else { return nil }
            let stride = Int(cairo_image_surface_get_stride(surface))
            data[0] = 0xFF
            data[1] = 0
            data[stride] = 0
            data[stride + 1] = 0xFF
            cairo_surface_mark_dirty(surface)
            guard let pattern = cairo_pattern_create_for_surface(surface) else {
                cairo_surface_destroy(surface)
                return nil
            }
            cairo_pattern_set_extend(pattern, CAIRO_EXTEND_REPEAT)
            cairo_pattern_set_filter(pattern, CAIRO_FILTER_NEAREST)
            stippleSurface = surface
            stipplePattern = pattern
            return pattern
        }
    }
}
