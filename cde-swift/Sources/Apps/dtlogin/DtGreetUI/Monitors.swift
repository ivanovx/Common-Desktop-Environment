import CX11
import MotifGraphics
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Мониторите през libXinerama, ако я има.
enum Monitors {
    private struct Info { var screen: Int32; var x, y, width, height: Int16 }
    private typealias Query = @convention(c) (OpaquePointer, UnsafeMutablePointer<Int32>) -> UnsafeMutableRawPointer?

    static func list(_ display: OpaquePointer, screen: Area) -> [Area] {
        guard let library = dlopen("libXinerama.so.1", RTLD_NOW),
              let symbol = dlsym(library, "XineramaQueryScreens") else { return [screen] }
        var count: Int32 = 0
        guard let raw = unsafeBitCast(symbol, to: Query.self)(display, &count) else { return [screen] }
        defer { XFree(raw) }
        let infos = raw.bindMemory(to: Info.self, capacity: Int(count))
        let areas = (0..<Int(count)).map {
            Area(x: Int(infos[$0].x), y: Int(infos[$0].y), width: Int(infos[$0].width), height: Int(infos[$0].height))
                .intersection(screen)
        }.filter { !$0.isEmpty }
        return areas.isEmpty ? [screen] : areas
    }
}
