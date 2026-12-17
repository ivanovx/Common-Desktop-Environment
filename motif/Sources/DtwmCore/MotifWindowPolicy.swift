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

    private let functions: Int
    private let decorations: Int
    public let inputMode: MotifInputMode

    public init(
        property: [Int] = [],
        isTransient: Bool = false,
        systemModalAllowed: Bool = true,
        resourceFunctions: Int? = nil,
        resourceDecorations: Int? = nil
    ) {
        let allFunctions = isTransient
            ? Self.resize | Self.move | Self.close
            : Self.resize | Self.move | Self.minimize | Self.maximize | Self.close
        let allDecorations = isTransient
            ? Self.border | Self.resizeHandle | Self.title | Self.menu
            : Self.border | Self.resizeHandle | Self.title | Self.menu
                | Self.minimizeDecoration | Self.maximizeDecoration
        let flags = property.first ?? 0
        let functionHints = property.count >= 2 && flags & 1 != 0 ? property[1] : nil
        let decorationHints = property.count >= 3 && flags & 2 != 0 ? property[2] : nil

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
        FrameMetrics(border: hasBorder ? 3 : 0, titleHeight: hasTitle ? 26 : 0)
    }

    public static func resourceFunctions(_ value: String?) -> Int? {
        resourceMask(
            value,
            named: [
                "resize": resize,
                "move": move,
                "minimize": minimize,
                "maximize": maximize,
                "close": close,
            ],
            all: resize | move | minimize | maximize | close
        )
    }

    public static func resourceDecorations(_ value: String?) -> Int? {
        resourceMask(
            value,
            named: [
                "border": border,
                "resizeh": resizeHandle,
                "resize": resizeHandle,
                "title": title,
                "menu": menu,
                "minimize": minimizeDecoration,
                "maximize": maximizeDecoration,
            ],
            all: border | resizeHandle | title | menu | minimizeDecoration | maximizeDecoration
        )
    }

    private static func resourceMask(
        _ value: String?,
        named: [String: Int],
        all: Int
    ) -> Int? {
        guard var text = value?.lowercased() else { return nil }
        if text == "all" { return all }
        if text == "none" { return 0 }
        var result = 0
        let subtract = text.contains("all") && text.contains("-")
        if subtract { result = all }
        text = text.replacingOccurrences(of: "all", with: "")
        for (name, bit) in named {
            let token = text
                .split(whereSeparator: { !$0.isLetter })
                .map(String.init)
                .contains(name)
            if token { subtract ? (result &= ~bit) : (result |= bit) }
        }
        return result
    }
}
