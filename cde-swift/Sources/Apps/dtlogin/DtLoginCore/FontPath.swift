// Порт на dtlogin/fontpath.c: GetSysParms и ApplyFontPathMods
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).
//
// Частта с Xlib (XGetFontPath/XSetFontPath/XSync) е зад протокола FontPathServer,
// който ще се реализира, когато има C interop към libX11. Логиката за
// обединяване на пътищата е чист Swift и е тествана.
//
// Разлики от C:
//  - всички ключове на един ред се намират (в C strtok() режеше реда и
//    "FONT_PATH_HEAD=a; FONT_PATH_TAIL=b" на един ред губеше втория)
//  - редове над 254 знака не се режат на части (fgets(buf, 255))

public enum FontPath {
    /// Пътищата се сравняват без значение на повторени и завършващи '/'
    /// (в C: PathInPList/PathInZList).
    static func canonical(_ p: String) -> String {
        var out = ""
        var lastWasSlash = false
        for ch in p {
            if ch == "/" {
                if lastWasSlash { continue }
                lastWasSlash = true
            } else {
                lastWasSlash = false
            }
            out.append(ch)
        }
        if out.count > 1 && out.hasSuffix("/") { out.removeLast() }
        return out
    }

    public static func samePath(_ a: String, _ b: String) -> Bool { canonical(a) == canonical(b) }

    /// SeparateParts: разделя по ',' и пропуска празните части.
    public static func separateParts(_ s: String?) -> [String] {
        guard let s = s else { return [] }
        return s.split(separator: ",").map(String.init)
    }

    /// Новият път: heads, после текущите (без повторения и без тези от tails),
    /// после tails.
    public static func merge(current: [String], heads: [String], tails: [String]) -> [String] {
        var list: [String] = []
        func contains(_ p: String, in l: [String]) -> Bool { l.contains { samePath(p, $0) } }

        for h in heads where !contains(h, in: list) { list.append(h) }
        for p in current where !contains(p, in: list) && !contains(p, in: tails) {
            list.append(p)
        }
        for t in tails where !contains(t, in: list) { list.append(t) }
        return list
    }

    /// ApplyFontPathMods. false за отдалечен дисплей или ако пътят не се чете;
    /// true в останалите случаи (дори без промяна).
    @discardableResult
    public static func apply(
        display: ManagedDisplay,
        server: FontPathServer,
        headResource: String?,
        tailResource: String?,
        sysParmsFile: String?,
        logger: Logger
    ) -> Bool {
        logger.debug("ApplyFontPathMods() for \(display.name)\n")

        if display.displayType.location == .foreign {
            logger.debug("  Foreign display\n")
            return false
        }
        guard let current = server.fontPath() else {
            logger.debug("  Can't get font path\n")
            return false
        }

        let sys = SysParms.read(path: sysParmsFile, logger: logger)

        var head = sys.fontPathHead
        var headSource = "sys parm file"
        if head == nil, let r = headResource { head = r; headSource = "resource" }
        if head?.isEmpty == true { head = nil }
        if let h = head { logger.debug("  +fp (\(headSource)) \(h)\n") }

        var tail = sys.fontPathTail
        var tailSource = "sys parm file"
        if tail == nil, let r = tailResource { tail = r; tailSource = "resource" }
        if tail?.isEmpty == true { tail = nil }
        if let t = tail { logger.debug("  fp+ (\(tailSource)) \(t)\n") }

        let heads = separateParts(head)
        let tails = separateParts(tail)
        guard !heads.isEmpty || !tails.isEmpty else { return true }

        let newList = merge(current: current, heads: heads, tails: tails)
        let debugging = logger.config.debugLevel > 0
        if debugging { debugFontPath("Request (XSetFontPath)", newList, logger) }
        server.setFontPath(newList)
        if debugging, let confirmed = server.fontPath() {
            debugFontPath("Confirm (XGetFontPath)", confirmed, logger)
        }
        return true
    }

    private static func debugFontPath(_ note: String, _ path: [String], _ logger: Logger) {
        logger.debug("  \(note): \(path.count) elements\n")
        for p in path { logger.debug("    \(p)\n") }
    }
}
