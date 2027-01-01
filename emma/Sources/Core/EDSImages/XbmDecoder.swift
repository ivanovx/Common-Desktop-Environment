import Foundation

public enum XbmDecoder {
    public static func decode(_ text: String, foreground: RGBA = .black, background: RGBA = .transparent) -> RGBAImage? {
        var width = 0, height = 0, hotX: Int?, hotY: Int?
        for line in text.split(whereSeparator: \.isNewline) where line.hasPrefix("#define") {
            let f = line.split(whereSeparator: \.isWhitespace)
            guard f.count >= 3, let v = Int(f[2]) else { continue }
            if f[1].hasSuffix("_width") { width = v }
            if f[1].hasSuffix("_height") { height = v }
            if f[1].hasSuffix("_x_hot") { hotX = v }
            if f[1].hasSuffix("_y_hot") { hotY = v }
        }
        guard width > 0, height > 0, let open = text.firstIndex(of: "{"),
              let close = text.lastIndex(of: "}"), open < close else { return nil }
        let bytes = text[text.index(after: open)..<close]
            .split(whereSeparator: { $0 == "," || $0.isWhitespace })
            .compactMap { tok -> UInt8? in
                let t = tok.lowercased()
                return t.hasPrefix("0x") ? UInt8(t.dropFirst(2), radix: 16) : UInt8(t)
            }
        let rowBytes = (width + 7) / 8
        guard bytes.count >= rowBytes * height else { return nil }
        var pixels: [RGBA] = []
        pixels.reserveCapacity(width * height)
        for y in 0..<height {
            for x in 0..<width {
                let byte = bytes[y * rowBytes + x / 8]
                pixels.append((byte >> UInt8(x % 8)) & 1 == 1 ? foreground : background)
            }
        }
        var hotSpot: HotSpot?
        if let hotX, let hotY { hotSpot = HotSpot(x: hotX, y: hotY) }
        return RGBAImage(width: width, height: height, pixels: pixels, hotSpot: hotSpot)
    }
}
