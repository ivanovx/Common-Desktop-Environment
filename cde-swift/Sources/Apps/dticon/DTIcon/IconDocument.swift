import CDESystemPaths
import Foundation
import SVGRendering

struct RGBA: Hashable {
    var r: UInt8
    var g: UInt8
    var b: UInt8
    var a: UInt8
    static let clear = RGBA(r: 0, g: 0, b: 0, a: 0)
    static let black = RGBA(r: 0, g: 0, b: 0, a: 255)
}

struct IconDocument {
    var width: Int
    var height: Int
    var pixels: [RGBA]
    var hotSpot: (Int, Int)? = nil

    init(width: Int = 64, height: Int = 64) {
        self.width = max(1, min(width, 512))
        self.height = max(1, min(height, 512))
        self.pixels = Array(repeating: .clear, count: self.width * self.height)
    }
    func contains(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < width && y < height }
    subscript(_ x: Int, _ y: Int) -> RGBA {
        get { contains(x, y) ? pixels[y * width + x] : .clear }
        set { if contains(x, y) { pixels[y * width + x] = newValue } }
    }
    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, color: RGBA) {
        var x = x0
        var y = y0
        let dx = abs(x1 - x0)
        let sx = x0 < x1 ? 1 : -1
        let dy = -abs(y1 - y0)
        let sy = y0 < y1 ? 1 : -1
        var err = dx + dy
        while true {
            self[x, y] = color
            if x == x1 && y == y1 { break }
            let e = 2 * err
            if e >= dy {
                err += dy
                x += sx
            }
            if e <= dx {
                err += dx
                y += sy
            }
        }
    }
    mutating func shape(_ a: (Int, Int), _ b: (Int, Int), color: RGBA, ellipse: Bool, filled: Bool = false) {
        let x0 = min(a.0, b.0)
        let x1 = max(a.0, b.0)
        let y0 = min(a.1, b.1)
        let y1 = max(a.1, b.1)
        if ellipse {
            let rx = max(0.5, Double(x1 - x0) / 2)
            let ry = max(0.5, Double(y1 - y0) / 2)
            let cx = Double(x0 + x1) / 2
            let cy = Double(y0 + y1) / 2
            for y in y0...y1 {
                for x in x0...x1 {
                    let v = pow((Double(x) - cx) / rx, 2) + pow((Double(y) - cy) / ry, 2)
                    if filled ? v <= 1 : abs(v - 1) < max(0.04, 1 / max(rx, ry)) { self[x, y] = color }
                }
            }
        } else if filled {
            for y in y0...y1 { line(x0, y, x1, y, color: color) }
        } else {
            line(x0, y0, x1, y0, color: color)
            line(x1, y0, x1, y1, color: color)
            line(x1, y1, x0, y1, color: color)
            line(x0, y1, x0, y0, color: color)
        }
    }
    mutating func polygon(_ points: [(Int, Int)], color: RGBA, filled: Bool) {
        guard points.count >= 3 else { return }
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            line(a.0, a.1, b.0, b.1, color: color)
        }
        guard filled else { return }
        let minY = max(0, points.map(\.1).min() ?? 0)
        let maxY = min(height - 1, points.map(\.1).max() ?? -1)
        guard minY <= maxY else { return }
        for y in minY...maxY {
            let scanY = Double(y) + 0.5
            var intersections = [Double]()
            for i in points.indices {
                let a = points[i]
                let b = points[(i + 1) % points.count]
                let ay = Double(a.1)
                let by = Double(b.1)
                guard (ay <= scanY && by > scanY) || (by <= scanY && ay > scanY) else { continue }
                intersections.append(Double(a.0) + (scanY - ay) * Double(b.0 - a.0) / (by - ay))
            }
            intersections.sort()
            if intersections.count >= 2 {
                for pair in stride(from: 0, to: intersections.count - 1, by: 2) {
                    let left = max(0, Int(ceil(intersections[pair])))
                    let right = min(width - 1, Int(floor(intersections[pair + 1])))
                    if left <= right { for x in left...right { self[x, y] = color } }
                }
            }
        }
    }
    mutating func fill(_ x: Int, _ y: Int, with color: RGBA) {
        guard contains(x, y) else { return }
        let target = self[x, y]
        guard target != color else { return }
        var stack = [(x, y)]
        while let (px, py) = stack.popLast() {
            guard contains(px, py), self[px, py] == target else { continue }
            self[px, py] = color
            stack.append((px - 1, py))
            stack.append((px + 1, py))
            stack.append((px, py - 1))
            stack.append((px, py + 1))
        }
    }
    mutating func resize(width newWidth: Int, height newHeight: Int) {
        let w = max(1, min(512, newWidth))
        let h = max(1, min(512, newHeight))
        var next = Array(repeating: RGBA.clear, count: w * h)
        for y in 0..<min(h, height) { for x in 0..<min(w, width) { next[y * w + x] = self[x, y] } }
        width = w
        height = h
        pixels = next
    }

    mutating func flipHorizontally() {
        for y in 0..<height {
            for x in 0..<(width / 2) {
                let other = width - 1 - x
                let p = self[x, y]
                self[x, y] = self[other, y]
                self[other, y] = p
            }
        }
        if let h = hotSpot { hotSpot = (width - 1 - h.0, h.1) }
    }
    mutating func flipVertically() {
        for y in 0..<(height / 2) {
            let other = height - 1 - y
            for x in 0..<width {
                let p = self[x, y]
                self[x, y] = self[x, other]
                self[x, other] = p
            }
        }
        if let h = hotSpot { hotSpot = (h.0, height - 1 - h.1) }
    }
    mutating func rotateClockwise() {
        var rotated = IconDocument(width: height, height: width)
        for y in 0..<height { for x in 0..<width { rotated[height - 1 - y, x] = self[x, y] } }
        if let h = hotSpot { rotated.hotSpot = (height - 1 - h.1, h.0) }
        self = rotated
    }
    func extract(x: Int, y: Int, width w: Int, height h: Int) -> IconFragment {
        let left = max(0, x)
        let top = max(0, y)
        let right = min(width, x + w)
        let bottom = min(height, y + h)
        guard right > left, bottom > top else { return IconFragment(width: 1, height: 1, pixels: [.clear]) }
        var result = IconFragment(
            width: right - left, height: bottom - top,
            pixels: Array(repeating: .clear, count: (right - left) * (bottom - top)))
        for py in 0..<result.height { for px in 0..<result.width { result[px, py] = self[left + px, top + py] } }
        return result
    }
    mutating func paste(_ fragment: IconFragment, at x: Int, y: Int, transparent: Bool = true) {
        for py in 0..<fragment.height {
            for px in 0..<fragment.width {
                let p = fragment[px, py]
                if !transparent || p.a > 0 { self[x + px, y + py] = p }
            }
        }
    }

    static func load(_ url: URL) throws -> IconDocument {
        let ext = url.pathExtension.lowercased()
        if ext == "svg" { return try loadSVG(url) }
        let text = try String(contentsOf: url, encoding: .utf8)
        if ["xbm", "bm"].contains(ext) {
            var document = try loadXBM(text)
            let maskURL = url.deletingLastPathComponent().appendingPathComponent(
                url.deletingPathExtension().lastPathComponent + "_m." + url.pathExtension)
            if let maskText = try? String(contentsOf: maskURL, encoding: .utf8),
                let mask = try? loadXBM(maskText)
            {
                for y in 0..<min(document.height, mask.height) {
                    for x in 0..<min(document.width, mask.width) {
                        if mask[x, y] != .black { document[x, y] = .clear }
                    }
                }
            }
            return document
        }
        return try loadXPM(text)
    }
    func save(_ url: URL) throws {
        switch url.pathExtension.lowercased() {
        case "svg": try svg().write(to: url, atomically: true, encoding: .utf8)
        case "xbm", "bm":
            try xbm().write(to: url, atomically: true, encoding: .utf8)
            let maskURL = url.deletingLastPathComponent().appendingPathComponent(
                url.deletingPathExtension().lastPathComponent + "_m." + url.pathExtension)
            if pixels.contains(where: { $0.a == 0 }) {
                try xbm(mask: true).write(to: maskURL, atomically: true, encoding: .utf8)
            } else if FileManager.default.fileExists(atPath: maskURL.path) {
                try FileManager.default.removeItem(at: maskURL)
            }
        default: try xpm().write(to: url, atomically: true, encoding: .utf8)
        }
    }
    private func svg() -> String {
        var s =
            "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\">\n"
        for y in 0..<height {
            for x in 0..<width {
                let p = self[x, y]
                if p.a > 0 {
                    s +=
                        "<rect x=\"\(x)\" y=\"\(y)\" width=\"1\" height=\"1\" fill=\"#\(String(format:"%02X%02X%02X",p.r,p.g,p.b))\" fill-opacity=\"\(Double(p.a)/255)\"/>\n"
                }
            }
        }
        return s + "</svg>\n"
    }
    private static func loadSVG(_ url: URL) throws -> IconDocument {
        let src = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let w = dimension(src, "width") ?? 64
        let h = dimension(src, "height") ?? w
        var d = IconDocument(width: w, height: h)
        var words = [UInt32](repeating: 0, count: d.width * d.height)
        let ok = url.path.withCString { path in
            words.withUnsafeMutableBufferPointer { buffer in
                renderSVG(path, Int32(d.width), Int32(d.height), buffer.baseAddress, buffer.count)
            }
        }
        guard ok != 0 else { throw CocoaError(.fileReadCorruptFile) }
        for i in words.indices {
            let v = words[i]
            let a = UInt32((v >> 24) & 255)
            func channel(_ shift: UInt32) -> UInt8 {
                guard a > 0 else { return 0 }
                return UInt8(min(255, (((v >> shift) & 255) * 255 + a / 2) / a))
            }
            d.pixels[i] = RGBA(r: channel(16), g: channel(8), b: channel(0), a: UInt8(a))
        }
        return d
    }
    private static func dimension(_ s: String, _ key: String) -> Int? {
        guard let r = s.range(of: "\\b\(key)\\s*=\\s*['\"]([0-9]+)", options: .regularExpression) else { return nil }
        let v = String(s[r]).filter(\.isNumber)
        return Int(v)
    }
    private func xpm() -> String {
        var palette = [RGBA: Int]()
        for p in pixels where p.a > 0 { if palette[p] == nil { palette[p] = palette.count } }
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&()*+-/:;<=>?@[]^_{}")
        let cpp = palette.count + 1 > chars.count ? 2 : 1
        func key(_ n: Int) -> String {
            var n = n
            var out = ""
            for _ in 0..<cpp {
                out = String(chars[n % chars.count]) + out
                n /= chars.count
            }
            return out
        }
        let transparentKey = String(repeating: ".", count: cpp)
        let hotSpotHeader = hotSpot.map { " \($0.0) \($0.1)" } ?? ""
        var s =
            "/* XPM */\nstatic char * icon[] = {\n\"\(width) \(height) \(palette.count+1) \(cpp)\(hotSpotHeader)\",\n\"\(transparentKey) c None\",\n"
        for (p, n) in palette.sorted(by: { $0.value < $1.value }) {
            s += "\"\(key(n)) c #\(String(format:"%02X%02X%02X",p.r,p.g,p.b))\",\n"
        }
        for y in 0..<height {
            var row = ""
            for x in 0..<width {
                let p = self[x, y]
                row += p.a == 0 ? transparentKey : key(palette[p] ?? 0)
            }
            s += "\"\(row)" + (y == height - 1 ? "\"\n" : "\",\n")
        }
        return s + "};\n"
    }
    private static func loadXPM(_ input: String) throws -> IconDocument {
        let lines = input.components(separatedBy: .newlines).compactMap { line -> String? in
            guard let a = line.firstIndex(of: "\""), let b = line[line.index(after: a)...].firstIndex(of: "\"") else {
                return nil
            }
            return String(line[line.index(after: a)..<b])
        }
        guard let header = lines.first else { throw CocoaError(.fileReadCorruptFile) }
        let h = header.split(whereSeparator: { $0.isWhitespace }).compactMap { Int($0) }
        guard h.count >= 4 else { throw CocoaError(.fileReadCorruptFile) }
        let w = h[0]
        let ht = h[1]
        let colors = h[2]
        let cpp = h[3]
        guard lines.count >= 1 + colors + ht else { throw CocoaError(.fileReadCorruptFile) }
        var palette = [String: RGBA]()
        if colors > 0 {
            for line in lines[1...colors] {
                let key = String(line.prefix(cpp))
                let rest = String(line.dropFirst(cpp))
                if let color = parseXPMColor(rest) { palette[key] = color }
            }
        }
        var d = IconDocument(width: w, height: ht)
        if h.count >= 6 { d.hotSpot = (h[4], h[5]) }
        for y in 0..<d.height {
            let row = Array(lines[1 + colors + y])
            if row.count < d.width * cpp { continue }
            for x in 0..<d.width {
                let k = String(row[(x * cpp)..<((x + 1) * cpp)])
                d[x, y] = palette[k] ?? .clear
            }
        }
        return d
    }
    private static func parseXPMColor(_ entry: String) -> RGBA? {
        let fields = entry.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let markers = ["c", "g", "g4", "m", "s"]
        var value = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in ["c", "g", "g4", "m"] {
            if let index = fields.firstIndex(of: marker), index + 1 < fields.count {
                let end = ((index + 1)..<fields.count).first(where: { markers.contains(fields[$0]) }) ?? fields.count
                value = fields[(index + 1)..<end].joined(separator: " ")
                break
            }
        }
        if value.localizedCaseInsensitiveContains("none") { return .clear }
        if value.hasPrefix("#") {
            let hex = String(value.dropFirst())
            let componentLength = hex.count / 3
            guard [1, 2, 3, 4].contains(componentLength), hex.count == componentLength * 3,
                let number = UInt64(hex, radix: 16)
            else { return nil }
            let maxComponent = Double((UInt64(1) << (componentLength * 4)) - 1)
            func component(_ index: Int) -> UInt8 {
                let shift = (2 - index) * componentLength * 4
                let part = (number >> shift) & ((1 << (componentLength * 4)) - 1)
                return UInt8((Double(part) / maxComponent * 255).rounded())
            }
            return RGBA(r: component(0), g: component(1), b: component(2), a: 255)
        }
        let basic: [String: (UInt8, UInt8, UInt8)] = [
            "black": (0, 0, 0), "white": (255, 255, 255), "red": (255, 0, 0), "green": (0, 255, 0), "blue": (0, 0, 255),
            "yellow": (255, 255, 0), "cyan": (0, 255, 255), "magenta": (255, 0, 255), "gray": (190, 190, 190),
            "grey": (190, 190, 190), "lightgray": (211, 211, 211), "darkgray": (169, 169, 169),
        ]
        let normalized = value.lowercased().replacingOccurrences(of: " ", with: "")
        if let rgb = basic[normalized] { return RGBA(r: rgb.0, g: rgb.1, b: rgb.2, a: 255) }
        return X11ColorTable.values[normalized]
    }
    private func xbm(mask: Bool = false) -> String {
        var s = "#define icon_width \(width)\n#define icon_height \(height)\n"
        if let h = hotSpot { s += "#define icon_x_hot \(h.0)\n#define icon_y_hot \(h.1)\n" }
        s += "static unsigned char icon_bits[] = {\n"
        for y in 0..<height {
            var bytes = [UInt8](repeating: 0, count: (width + 7) / 8)
            for x in 0..<width {
                let p = self[x, y]
                let set = mask ? p.a > 0 : (p.a > 0 && (Int(p.r) + Int(p.g) + Int(p.b)) / 3 < 128)
                if set { bytes[x / 8] |= 1 << (x % 8) }
            }
            s += bytes.map { String(format: "0x%02x", $0) }.joined(separator: ",") + (y == height - 1 ? "\n" : ",\n")
        }
        return s + "};\n"
    }
    private static func loadXBM(_ s: String) throws -> IconDocument {
        func val(_ name: String) -> Int? {
            guard let r = s.range(of: "#define\\s+\\w+_\(name)\\s+([0-9]+)", options: .regularExpression) else {
                return nil
            }
            return Int(s[r].split(whereSeparator: { $0.isWhitespace }).last ?? "")
        }
        guard let w = val("width"), let h = val("height") else { throw CocoaError(.fileReadCorruptFile) }
        let body =
            s.components(separatedBy: "{").dropFirst().joined(separator: "{").components(separatedBy: "}").first ?? ""
        let nums = body.matches(of: #/0x[0-9a-fA-F]+/#).compactMap { UInt8($0.output.dropFirst(2), radix: 16) }
        var d = IconDocument(width: w, height: h)
        d.pixels = Array(repeating: RGBA(r: 255, g: 255, b: 255, a: 255), count: d.width * d.height)
        for y in 0..<d.height {
            for x in 0..<d.width {
                let i = y * ((d.width + 7) / 8) + x / 8
                if i < nums.count && (nums[i] & (1 << (x % 8))) != 0 { d[x, y] = .black }
            }
        }
        if let x = val("x_hot"), let y = val("y_hot") { d.hotSpot = (x, y) }
        return d
    }
}

struct IconFragment {
    var width: Int
    var height: Int
    var pixels: [RGBA]
    subscript(_ x: Int, _ y: Int) -> RGBA {
        get { x >= 0 && y >= 0 && x < width && y < height ? pixels[y * width + x] : .clear }
        set { if x >= 0 && y >= 0 && x < width && y < height { pixels[y * width + x] = newValue } }
    }
}

private enum X11ColorTable {
    static let values: [String: RGBA] = {
        var result: [String: RGBA] = [:]
        for path in SystemPaths.current.colorNames {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                let fields = line.split(whereSeparator: \.isWhitespace)
                guard fields.count >= 4,
                    let red = UInt8(fields[0]), let green = UInt8(fields[1]), let blue = UInt8(fields[2])
                else { continue }
                result[fields.dropFirst(3).joined().lowercased()] = RGBA(r: red, g: green, b: blue, a: 255)
            }
            if !result.isEmpty { break }
        }
        return result
    }()
}
