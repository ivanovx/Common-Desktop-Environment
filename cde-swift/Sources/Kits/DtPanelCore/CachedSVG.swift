import SVGRendering

/// `renderSVG`, or the same picture from the cache on disk: then
/// librsvg is not even loaded.
public func cachedSVG(_ path: String, _ width: Int32, _ height: Int32, _ pixels: UnsafeMutablePointer<UInt32>?, _ count: Int) -> Int32 {
    cachedSVG(path, width, height, pixels, count, cache: .shared)
}

func cachedSVG(_ path: String, _ width: Int32, _ height: Int32, _ pixels: UnsafeMutablePointer<UInt32>?, _ count: Int,
               cache: SVGCache?) -> Int32 {
    guard let pixels, width > 0, height > 0, count >= Int(width) * Int(height) else { return 0 }
    if cache?.read(path, width, height, into: pixels) == true { return 1 }
    let drawn = renderSVG(path, width, height, pixels, count)
    if drawn != 0 { cache?.write(path, width, height, pixels) }
    return drawn
}
