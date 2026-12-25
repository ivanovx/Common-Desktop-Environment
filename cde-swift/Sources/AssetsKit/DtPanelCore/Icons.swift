import Foundation

// MARK: - Растерно изображение

public struct RGBA: Equatable, Sendable {
    public var r: UInt8, g: UInt8, b: UInt8, a: UInt8
    public init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) { self.r = r; self.g = g; self.b = b; self.a = a }
    public static let transparent = RGBA(r: 0, g: 0, b: 0, a: 0)
}

public struct RGBAImage: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var pixels: [RGBA]
    public init(width: Int, height: Int, pixels: [RGBA]) {
        self.width = width; self.height = height; self.pixels = pixels
    }
}

// MARK: - Имена на цветове

public enum ColorNames {
    nonisolated(unsafe) private static var table: [String: RGBA]?

    /// `#rgb`, `#rrggbb`, `#rrrgggbbb`, `#rrrrggggbbbb`, `None` или име от rgb.txt.
    public static func parse(_ spec: String) -> RGBA? {
        let s = spec.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        if s.lowercased() == "none" { return .transparent }
        if s.hasPrefix("#") {
            let hex = String(s.dropFirst())
            guard hex.count % 3 == 0, hex.count >= 3, hex.count <= 12,
                  hex.allSatisfy({ $0.isHexDigit }) else { return nil }
            let n = hex.count / 3
            func comp(_ i: Int) -> UInt8 {
                let start = hex.index(hex.startIndex, offsetBy: i * n)
                let part = String(hex[start..<hex.index(start, offsetBy: n)])
                let v = Double(UInt32(part, radix: 16) ?? 0)
                let maxV = Double((1 << (4 * n)) - 1)
                return UInt8((v / maxV * 255).rounded())
            }
            return RGBA(r: comp(0), g: comp(1), b: comp(2))
        }
        return lookup(s)
    }

    private static func lookup(_ name: String) -> RGBA? {
        if table == nil { table = loadTable() }
        return table?[name.lowercased().replacingOccurrences(of: " ", with: "")]
    }

    private static func loadTable() -> [String: RGBA] {
        var t: [String: RGBA] = [
            "black": RGBA(r: 0, g: 0, b: 0), "white": RGBA(r: 255, g: 255, b: 255),
            "red": RGBA(r: 255, g: 0, b: 0), "green": RGBA(r: 0, g: 255, b: 0),
            "blue": RGBA(r: 0, g: 0, b: 255), "yellow": RGBA(r: 255, g: 255, b: 0),
            "gray": RGBA(r: 190, g: 190, b: 190), "grey": RGBA(r: 190, g: 190, b: 190),
            "cyan": RGBA(r: 0, g: 255, b: 255), "magenta": RGBA(r: 255, g: 0, b: 255),
        ]
        for path in ["/etc/X11/rgb.txt", "/usr/share/X11/rgb.txt", "/usr/lib/X11/rgb.txt"] {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") where !line.hasPrefix("!") {
                let f = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                guard f.count >= 4, let r = UInt8(f[0]), let g = UInt8(f[1]), let b = UInt8(f[2]) else { continue }
                t[f[3...].joined().lowercased()] = RGBA(r: r, g: g, b: b)
            }
            break
        }
        // grayNN / greyNN, ако липсва rgb.txt
        for n in 0...100 {
            let v = UInt8((Double(n) * 255 / 100).rounded())
            for p in ["gray", "grey"] where t["\(p)\(n)"] == nil { t["\(p)\(n)"] = RGBA(r: v, g: v, b: v) }
        }
        return t
    }
}

// MARK: - XPM3

public enum XpmDecoder {
    public static func decode(_ text: String) -> RGBAImage? {
        let strings = quotedStrings(text)
        guard let header = strings.first else { return nil }
        let h = header.split(separator: " ").compactMap { Int($0) }
        guard h.count >= 4 else { return nil }
        let (w, ht, ncolors, cpp) = (h[0], h[1], h[2], h[3])
        guard w > 0, ht > 0, ncolors > 0, cpp > 0, strings.count >= 1 + ncolors + ht else { return nil }

        var palette: [String: RGBA] = [:]
        for i in 0..<ncolors {
            let line = strings[1 + i]
            guard line.count >= cpp else { return nil }
            let key = String(line.prefix(cpp))
            let rest = String(line.dropFirst(cpp))
            if let c = pickColor(rest) { palette[key] = c }
        }

        var pixels: [RGBA] = []
        pixels.reserveCapacity(w * ht)
        for row in 0..<ht {
            let chars = Array(strings[1 + ncolors + row])
            for x in 0..<w {
                let start = x * cpp
                guard start + cpp <= chars.count else { pixels.append(.transparent); continue }
                let key = String(chars[start..<start + cpp])
                pixels.append(palette[key] ?? .transparent)
            }
        }
        return RGBAImage(width: w, height: ht, pixels: pixels)
    }

    /// Всички низове в двойни кавички (без съдържанието на коментарите).
    static func quotedStrings(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inString = false
        var inComment = false
        var prev: Character = " "
        for ch in text {
            if inComment {
                if prev == "*" && ch == "/" { inComment = false }
            } else if inString {
                if ch == "\"" { result.append(current); current = ""; inString = false }
                else { current.append(ch) }
            } else if ch == "\"" {
                inString = true
            } else if prev == "/" && ch == "*" {
                inComment = true
            }
            prev = ch
        }
        return result
    }

    /// От „c #FF0000 m white s name“ избира c, после g, g4, m.
    static func pickColor(_ spec: String) -> RGBA? {
        let keys: Set<String> = ["m", "s", "g4", "g", "c"]
        let tokens = spec.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        var values: [String: String] = [:]
        var i = 0
        while i < tokens.count {
            if keys.contains(tokens[i]) {
                let k = tokens[i]
                var parts: [String] = []
                i += 1
                while i < tokens.count, !keys.contains(tokens[i]) { parts.append(tokens[i]); i += 1 }
                values[k] = parts.joined(separator: " ")
            } else { i += 1 }
        }
        for k in ["c", "g", "g4", "m"] {
            if let v = values[k], let c = ColorNames.parse(v) { return c }
        }
        return nil
    }
}

// MARK: - XBM (монохромни .bm икони)

public enum XbmDecoder {
    public static func decode(_ text: String, foreground: RGBA = RGBA(r: 0, g: 0, b: 0)) -> RGBAImage? {
        var width = 0, height = 0
        for line in text.split(separator: "\n") where line.hasPrefix("#define") {
            let f = line.split(separator: " ")
            guard f.count >= 3, let v = Int(f[2]) else { continue }
            if f[1].hasSuffix("_width") { width = v }
            if f[1].hasSuffix("_height") { height = v }
        }
        guard width > 0, height > 0, let open = text.firstIndex(of: "{"),
              let close = text.lastIndex(of: "}"), open < close else { return nil }
        let bytes = text[text.index(after: open)..<close]
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" })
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
                pixels.append((byte >> UInt8(x % 8)) & 1 == 1 ? foreground : .transparent)
            }
        }
        return RGBAImage(width: width, height: height, pixels: pixels)
    }
}

// MARK: - Търсене на икони

/// The SVG icons by name, per icon directory: `<dir>/<context>/<name>.svg`
/// (installed from assets/icons) and `<dir>/<name>.svg`. Built once per
/// directory, so a lookup does not list the directories again.
final class SVGIconIndex: @unchecked Sendable {
    static let shared = SVGIconIndex()
    private let lock = NSLock()
    private var indexes: [String: [String: String]] = [:]

    /// The applications' own icons in the system theme.
    static let systemDirectories = [
        "/usr/share/icons/hicolor/scalable/apps", "/usr/local/share/icons/hicolor/scalable/apps",
    ]

    func path(of name: String, in directory: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if indexes[directory] == nil { indexes[directory] = Self.scan(directory) }
        return indexes[directory]?[name]
    }

    private static func scan(_ directory: String) -> [String: String] {
        let fm = FileManager.default
        var index: [String: String] = [:]
        func add(_ folder: String) {
            for file in (try? fm.contentsOfDirectory(atPath: folder))?.sorted() ?? []
            where file.hasSuffix(".svg") {
                let name = String(file.dropLast(4))
                if index[name] == nil { index[name] = folder + "/" + file }
            }
        }
        add(directory)
        for context in (try? fm.contentsOfDirectory(atPath: directory))?.sorted() ?? [] {
            var isDirectory: ObjCBool = false
            let folder = directory + "/" + context
            if fm.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue { add(folder) }
        }
        return index
    }
}

/// Finds an icon by its CDE name. SVG icons come first: the freedesktop names
/// of `IconNames` and the name itself, in the icon directories and then in the
/// system theme. The old bitmaps follow, as `Fpterm.l.pm`, `Fpterm.m.pm`...
/// by size: `.l` (48x48), `.m` (32x32), `.s` (24x24), `.t` (16x16); `.pm`
/// (XPM) before `.bm` (XBM). Monochrome `-symbolic` icons are the last resort.
public struct IconLocator: Sendable {
    public var directories: [String]
    public init(directories: [String]) { self.directories = directories }

    public static func sizeSuffixes(for resolution: PanelResolution) -> [String] {
        switch resolution {
        case .high, .matchDisplay: return ["l", "m", "s", "t"]
        case .medium: return ["m", "s", "l", "t"]
        case .low: return ["s", "t", "m", "l"]
        }
    }

    public func path(for name: String, resolution: PanelResolution) -> String? {
        let fm = FileManager.default
        if name.hasPrefix("/") { return fm.fileExists(atPath: name) ? name : nil }
        let names = IconNames.candidates(for: name)
        let svgDirectories = directories + SVGIconIndex.systemDirectories
        for candidate in names {
            for dir in svgDirectories {
                if let path = SVGIconIndex.shared.path(of: candidate, in: dir) { return path }
            }
        }
        var bitmaps: [String] = []
        for suffix in Self.sizeSuffixes(for: resolution) {
            bitmaps += ["\(name).\(suffix).pm", "\(name).\(suffix).bm"]
        }
        bitmaps += ["\(name).pm", "\(name).bm", name]
        for dir in directories {
            for c in bitmaps {
                let p = (dir as NSString).appendingPathComponent(c)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: p, isDirectory: &isDir), !isDir.boolValue { return p }
            }
        }
        for candidate in names {
            for dir in directories {
                if let path = SVGIconIndex.shared.path(of: candidate + "-symbolic", in: dir) { return path }
            }
        }
        return nil
    }

    public func load(_ name: String, resolution: PanelResolution) -> RGBAImage? {
        guard let p = path(for: name, resolution: resolution),
              let data = FileManager.default.contents(atPath: p) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        if p.lowercased().hasSuffix(".svg") { return Self.decodeSVG(p) }
        if p.hasSuffix(".bm") { return XbmDecoder.decode(text) }
        return XpmDecoder.decode(text) ?? XbmDecoder.decode(text)
    }

    private static func decodeSVG(_ path: String, size: Int = 128) -> RGBAImage? {
        var argb = [UInt32](repeating: 0, count: size * size)
        let rendered = path.withCString { file in
            argb.withUnsafeMutableBufferPointer { buffer in
                dtpanel_svg_render(file, Int32(size), Int32(size), buffer.baseAddress, buffer.count)
            }
        }
        guard rendered != 0 else { return nil }
        let pixels = argb.map { value -> RGBA in
            let a = UInt8((value >> 24) & 0xff)
            guard a > 0 else { return .transparent }
            // Cairo ARGB32 stores premultiplied channels; restore straight RGBA
            // for the panel's existing software compositor.
            func channel(_ shift: UInt32) -> UInt8 {
                let c = UInt32((value >> shift) & 0xff)
                return UInt8(min(255, (c * 255 + UInt32(a) / 2) / UInt32(a)))
            }
            return RGBA(r: channel(16), g: channel(8), b: channel(0), a: a)
        }
        return RGBAImage(width: size, height: size, pixels: pixels)
    }
}

public extension RGBAImage {
    /// Мащабиране „най-близък съсед“ – използва се, ако иконата е по-голяма от клетката.
    func scaledNearest(toWidth w: Int, height h: Int) -> RGBAImage {
        guard w > 0, h > 0, width > 0, height > 0 else { return self }
        var out: [RGBA] = []
        out.reserveCapacity(w * h)
        for y in 0..<h {
            let sy = min(height - 1, y * height / h)
            for x in 0..<w {
                out.append(pixels[sy * width + min(width - 1, x * width / w)])
            }
        }
        return RGBAImage(width: w, height: h, pixels: out)
    }

    /// Вписва изображението в квадрат `size` x `size`, запазвайки пропорциите (само намаляване).
    func fitted(into size: Int) -> RGBAImage {
        guard width > size || height > size else { return self }
        let f = Double(size) / Double(max(width, height))
        return scaledNearest(toWidth: max(1, Int(Double(width) * f)), height: max(1, Int(Double(height) * f)))
    }

    /// Преоразмерява нагоре или надолу, за да запълни максимално квадрат, без да деформира иконата.
    func resized(toFit size: Int) -> RGBAImage {
        guard size > 0, width > 0, height > 0 else { return self }
        let scale = Double(size) / Double(max(width, height))
        return scaledNearest(
            toWidth: max(1, Int((Double(width) * scale).rounded())),
            height: max(1, Int((Double(height) * scale).rounded()))
        )
    }
}
