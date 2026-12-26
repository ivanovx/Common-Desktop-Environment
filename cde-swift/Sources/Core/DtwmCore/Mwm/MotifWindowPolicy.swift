public enum MotifInputMode: Int, Sendable {
    case modeless = 0
    case primaryApplicationModal = 1
    case systemModal = 2
    case fullApplicationModal = 3
}

public struct MotifWindowPolicy: Equatable, Sendable {
    private static let allFlag = 1
    private static let resize = 1 << 1
    private static let move = 1 << 2
    private static let minimize = 1 << 3
    private static let maximize = 1 << 4
    private static let close = 1 << 5

    private static let border = 1 << 1
    private static let resizeHandle = 1 << 2
    private static let title = 1 << 3
    private static let menu = 1 << 4
    private static let minimizeDecoration = 1 << 5
    private static let maximizeDecoration = 1 << 6

    private var functions: Int
    private var decorations: Int
    private let frameBorderWidth: Int?
    private let resizeBorderWidth: Int?
    /// Frame pixels for each logical one.
    private let scale: Int
    public let inputMode: MotifInputMode

    public init(
        property: [Int] = [],
        isTransient: Bool = false,
        systemModalAllowed: Bool = true,
        resourceFunctions: Int? = nil,
        resourceDecorations: Int? = nil,
        frameBorderWidth: Int? = nil,
        resizeBorderWidth: Int? = nil,
        usesDecorationHints: Bool = true,
        scale: Int = 1
    ) {
        self.scale = max(1, scale)
        let allFunctions = isTransient
            ? Self.resize | Self.move | Self.close
            : Self.resize | Self.move | Self.minimize | Self.maximize | Self.close
        let allDecorations = isTransient
            ? Self.border | Self.resizeHandle | Self.title | Self.menu
            : Self.border | Self.resizeHandle | Self.title | Self.menu
                | Self.minimizeDecoration | Self.maximizeDecoration
        let flags = property.first ?? 0
        let functionHints = property.count >= 2 && flags & 1 != 0 ? property[1] : nil
        let decorationHints = usesDecorationHints && property.count >= 3 && flags & 2 != 0 ? property[2] : nil

        let functionBaseline = resourceFunctions ?? allFunctions
        let decorationBaseline = resourceDecorations ?? allDecorations
        let allowedFunctions = Self.resolve(functionHints, all: functionBaseline)
        var allowedDecorations = Self.resolve(decorationHints, all: decorationBaseline)
        if allowedDecorations & (Self.menu | Self.minimizeDecoration | Self.maximizeDecoration) != 0 {
            allowedDecorations |= Self.title
        }
        if allowedDecorations & Self.resizeHandle != 0 { allowedDecorations |= Self.border }
        if allowedFunctions & Self.resize == 0 { allowedDecorations &= ~Self.resizeHandle }
        if allowedFunctions & Self.minimize == 0 { allowedDecorations &= ~Self.minimizeDecoration }
        if allowedFunctions & Self.maximize == 0 { allowedDecorations &= ~Self.maximizeDecoration }
        let requestedMode = property.count >= 4 && flags & 4 != 0
            ? MotifInputMode(rawValue: property[3]) ?? .modeless
            : .modeless
        inputMode = requestedMode == .systemModal && !systemModalAllowed ? .modeless : requestedMode
        functions = inputMode == .systemModal ? allowedFunctions & ~Self.minimize : allowedFunctions
        decorations = allowedDecorations
        self.frameBorderWidth = frameBorderWidth.map { max(0, $0) }
        self.resizeBorderWidth = resizeBorderWidth.map { max(0, $0) }
    }

    private static func resolve(_ hints: Int?, all: Int) -> Int {
        guard let hints else { return all }
        return hints & allFlag != 0 ? all & ~hints : all & hints
    }

    public var canMove: Bool { functions & Self.move != 0 }
    public var canResize: Bool { functions & Self.resize != 0 }
    public var canMinimize: Bool { functions & Self.minimize != 0 }
    public var canMaximize: Bool { functions & Self.maximize != 0 }
    public var canClose: Bool { functions & Self.close != 0 }
    public var hasBorder: Bool { decorations & Self.border != 0 }
    public var hasResizeHandles: Bool { decorations & Self.resizeHandle != 0 }
    public var hasTitle: Bool { decorations & Self.title != 0 }
    public var canShowMenu: Bool { decorations & Self.menu != 0 }

    public func shows(_ control: FrameControl) -> Bool {
        guard hasTitle else { return false }
        switch control {
        case .minimize: return decorations & Self.minimizeDecoration != 0
        case .maximize: return decorations & Self.maximizeDecoration != 0
        case .close: return canClose
        }
    }

    public var metrics: FrameMetrics {
        FrameMetrics(
            border: hasBorder ? (frameBorderWidth ?? 4) * scale : 0,
            resizeBorder: hasResizeHandles ? (resizeBorderWidth ?? frameBorderWidth ?? 4) * scale : 0,
            titleHeight: hasTitle ? 26 * scale : 0,
            controlDiameter: 21 * scale,
            controlGap: 2 * scale,
            controlInset: 2 * scale
        )
    }

    public static func resourceFunctions(_ value: String?) -> Int? {
        resourceMask(value, named: [
                "resize": resize,
                "move": move,
                "minimize": minimize,
                "maximize": maximize,
                "close": close,
            ], all: resize | move | minimize | maximize | close).mask
    }

    public static func resourceDecorations(_ value: String?) -> Int? {
        resourceMask(value, named: [
                "border": border,
                "resizeh": resizeHandle,
                "resize": resizeHandle,
                "title": title,
                "titlebar": title,
                "menu": menu,
                "minimize": minimizeDecoration,
                "maximize": maximizeDecoration,
            ], all: border | resizeHandle | title | menu | minimizeDecoration | maximizeDecoration).mask
    }

    public static func invalidResourcePolicyTokens(_ value: String?, decorations: Bool) -> [String] {
        let all = decorations
            ? border | resizeHandle | title | menu | minimizeDecoration | maximizeDecoration
            : resize | move | minimize | maximize | close
        let named = decorations
            ? ["border", "resizeh", "resize", "title", "titlebar", "menu", "minimize", "maximize"]
            : ["resize", "move", "minimize", "maximize", "close"]
        return resourceMask(value, named: Dictionary(uniqueKeysWithValues: named.map { ($0, 0) }), all: all).invalid
    }

    private static func resourceMask(
        _ value: String?,
        named: [String: Int],
        all: Int
    ) -> (mask: Int?, invalid: [String]) {
        guard let value else { return (nil, []) }
        var result = 0
        var add = true
        var sawValid = false
        var invalid: [String] = []
        let tokens = value.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if tokens.first?.hasPrefix("-") == true { result = all }
        for raw in tokens {
            var token = raw
            if token == "+" { add = true; continue }
            if token == "-" { add = false; continue }
            if token.hasPrefix("+") { add = true; token.removeFirst() }
            else if token.hasPrefix("-") { add = false; token.removeFirst() }
            guard !token.isEmpty else { continue }
            if token == "all" {
                result = add ? all : 0
                sawValid = true
            } else if token == "none" {
                sawValid = true
            } else if let bit = named[token] {
                result = add ? result | bit : result & ~bit
                sawValid = true
            } else {
                invalid.append(token)
            }
        }
        return (sawValid ? result : all, invalid)
    }
}

extension MotifWindowPolicy {
    /// Applies EWMH _NET_WM_WINDOW_TYPE semantics on top of the Motif hints:
    /// undecorated types lose the frame, dialog-like types lose iconify and
    /// maximize (as Motif does for transients).
    public func applying(windowType: EwmhWindowType) -> MotifWindowPolicy {
        var copy = self
        if !windowType.isDecorated {
            copy.decorations = 0
        }
        if windowType.isDialogLike {
            copy.functions &= ~(Self.minimize | Self.maximize)
            copy.decorations &= ~(Self.minimizeDecoration | Self.maximizeDecoration)
        }
        if !windowType.isUserMovable {
            copy.functions &= ~(Self.move | Self.resize)
            copy.decorations &= ~Self.resizeHandle
        }
        return copy
    }

    /// _NET_WM_STATE_FULLSCREEN: no frame at all; functions are kept so the
    /// window can still be closed or restored from the window menu keys.
    public var fullscreen: MotifWindowPolicy {
        var copy = self
        copy.decorations = 0
        return copy
    }
}
