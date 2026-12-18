import Foundation

public struct MwmFeedbackOptions: OptionSet, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let behavior = Self(rawValue: 1 << 0)
    public static let move = Self(rawValue: 1 << 1)
    public static let placement = Self(rawValue: 1 << 2)
    public static let resize = Self(rawValue: 1 << 3)
    public static let restart = Self(rawValue: 1 << 4)
    public static let quit = Self(rawValue: 1 << 5)
    public static let kill = Self(rawValue: 1 << 6)
    public static let all: Self = [.behavior, .move, .placement, .resize, .restart, .quit, .kill]
}

public struct MwmResources: Sendable {
    public enum FocusPolicy: String, Sendable {
        case explicit
        case pointer
    }

    public enum ColormapPolicy: String, Sendable {
        case keyboard
        case pointer
    }

    public enum ShowNames: String, Sendable {
        case none
        case all
        case title
    }

    public enum FrameStyle: String, Sendable {
        case slab
        case `default`
    }

    public enum AbsentMapBehavior: String, Sendable {
        case add
        case move
        case ignore
    }

    public var keyboardFocusPolicy = FocusPolicy.explicit
    public var colormapFocusPolicy = ColormapPolicy.keyboard
    public var autoRaiseDelay = 500
    public var focusAutoRaise = false
    public var autoKeyFocus = true
    public var deiconifyKeyFocus = true
    public var enforceKeyFocus = true
    public var raiseKeyFocus = false
    public var startupKeyFocus = true
    public var clientAutoPlace = true
    public var interactivePlacement = false
    public var iconAutoPlace = true
    public var useIconBox = false
    public var moveOpaque = true
    public var showFeedbackOptions = MwmFeedbackOptions.all
    public var showFeedback: Bool { !showFeedbackOptions.isEmpty }
    public var limitResize = true
    public var resizeCursors = true
    public var lowerOnIconify = true
    public var positionOnScreen = true
    public var positionIsFrame = false
    public var multiScreen = false
    public var configFile: String?
    public var rootMenu = "DefaultRootMenu"
    public var windowMenu = "DefaultWindowMenu"
    public var keyBindings = "DefaultKeyBindings"
    public var buttonBindings = "DefaultButtonBindings"
    public var bitmapDirectory: String?
    public var iconPlacement = "left bottom"
    public var iconPlacementMargin = -1
    public var maximumMaximumSize: (width: Int, height: Int)?
    public var iconImageMinimum: (width: Int, height: Int)? = (16, 16)
    public var iconImageMaximum: (width: Int, height: Int)? = (50, 50)
    public var screenNames: [Int: String] = [:]
    public var moveThreshold = 4
    public var doubleClickTime = 500
    public var passButtons = false
    public var passSelectButton = true
    public var enableWarp = true
    public var freezeOnConfig = true
    public var iconClick = true
    public var systemButtonClick = true
    public var systemButtonClick2 = true
    public var refreshByClearing = true
    public var transientDecoration = "title menu border resize"
    public var transientFunctions = "move resize close"
    public var frameBorderWidth = 4
    public var resizeBorderWidth = 4
    public var feedbackGeometry: String?
    public var clientDecoration: String?
    public var clientFunctions: String?
    public var maximumClientSize: (width: Int, height: Int)?
    public var useClientIcon = false
    public var clientIconImage: String?
    public var iconImageBackground: String?
    public var iconImageForeground: String?
    public var iconImageTopShadowColor: String?
    public var iconImageBottomShadowColor: String?
    public var matteBackground: String?
    public var matteForeground: String?
    public var matteTopShadowColor: String?
    public var matteBottomShadowColor: String?
    public var clientFocusAutoRaise = false
    public var clientWindowMenu: String?
    public var appearanceBackground: String?
    public var appearanceForeground: String?
    public var activeAppearanceBackground: String?
    public var activeAppearanceForeground: String?
    public var topShadowColor: String?
    public var bottomShadowColor: String?
    public var activeTopShadowColor: String?
    public var activeBottomShadowColor: String?
    public var backgroundPixmap: String?
    public var activeBackgroundPixmap: String?
    public var topShadowPixmap: String?
    public var bottomShadowPixmap: String?
    public var activeTopShadowPixmap: String?
    public var activeBottomShadowPixmap: String?

    public var blinkOnExec = false
    /// False (per client class, e.g. `Dtwm*Firefox*useClientDecorationHints`)
    /// frames windows that ask for no decoration in _MOTIF_WM_HINTS, as
    /// toolkits drawing their own title bar (GTK headerbars, browsers) do.
    public var useClientDecorationHints = true
    public var cleanText = true
    public var saveUnder = false
    public var cppCommand: String?
    public var fadeNormalIcon = false
    public var frameExternalShadowWidth = 0
    public var iconExternalShadowWidth = 0
    public var frameStyle = FrameStyle.default
    public var iconDecoration = "label image"
    public var iconBoxGeometry: String?
    public var iconBoxLayout: String?
    public var iconBoxName = "iconbox"
    public var iconBoxScrollbarDisplayPolicy = "all"
    public var iconBoxScheme: String?
    public var iconBoxTitle = "Icons"
    public var marqueeSelectGranularity = 5
    public var quitTimeout = 1000
    public var rootButtonClick = true
    public var secondariesOnTop = false
    public var sessionVersion: String?
    public var sessionClientDatabase: String?
    public var showNames = ShowNames.all
    public var useFrontPanel = true
    public var useWindowOutline = false
    public var dtLite = false
    public var absentMapBehavior = AbsentMapBehavior.add
    public var ignoreWMSaveHints = false
    public var initialWorkspace: String?
    public var matteWidth = 0
    public var usePPosition = "nonzero"
    public var workspaceCount = 4
    public private(set) var workspaceCountSpecified = false
    public var workspaceList: [String] = []
    public var effectiveWorkspaceCount: Int {
        workspaceCountSpecified || workspaceList.isEmpty ? workspaceCount : workspaceList.count
    }
    public var helpDirectory: String?
    /// Retains recognized MWM resources whose rendering/runtime behavior is pending.
    public var additionalResources: [String: String] = [:]
    public private(set) var diagnostics: [String] = []

    public init() {}

    /// Merges a resource database string for the `mwm` application and, afterwards, `dtwm`.
    public mutating func merge(_ database: String) {
        merge(ResourceDatabase(database))
    }

    public mutating func merge(
        _ database: ResourceDatabase,
        screen: Int? = nil,
        screenName: String? = nil,
        client: (instance: String, className: String)? = nil,
        applicationName: String? = nil,
        applicationIdentity: String? = nil
    ) {
        diagnostics.append(contentsOf: database.diagnostics)
        let applications = [("mwm", "Mwm"), ("dtwm", "Dtwm")]
            .filter { applicationIdentity == nil || $0.0 == applicationIdentity }
        for (application, applicationClass) in applications {
            var names = [applicationName ?? application]
            var classes = [applicationClass]
            if let screen {
                let name = screenName ?? String(screen)
                names.append(name)
                classes.append(name)
            }
            if let client {
                names.append(client.instance)
                classes.append(client.className)
            }
            for name in Self.resourceNames {
                let className = name.prefix(1).uppercased() + name.dropFirst()
                if let value = database.value(names: names + [name], classes: classes + [className]) {
                    apply(name: name.lowercased(), value: value)
                }
            }
            if case nil = client {
                for component in ["client", "icon", "feedback"] {
                    let componentClass = component.prefix(1).uppercased() + component.dropFirst()
                    for (resource, className) in Self.appearanceResources {
                        var componentNames = [applicationName ?? application]
                        var componentClasses = [applicationClass]
                        if let screen {
                            componentNames.append(screenName ?? String(screen))
                            componentClasses.append(screenName ?? String(screen))
                        }
                        componentNames.append(component)
                        componentClasses.append(componentClass)
                        guard let value = database.value(
                            names: componentNames + [resource],
                            classes: componentClasses + [className]
                        ) else { continue }
                        let convertedValue: String
                        if resource.lowercased() == "saveunder" {
                            guard let saveUnder = Self.parseBoolean(value.trimmingCharacters(in: .whitespaces).lowercased()) else {
                                diagnostics.append("resource '\(component).saveUnder' has invalid value '\(value)'; expected a boolean")
                                continue
                            }
                            convertedValue = saveUnder ? "true" : "false"
                        } else {
                            convertedValue = value
                        }
                        additionalResources["\(component).\(resource.lowercased())"] = convertedValue
                        if component == "icon" {
                            guard let iconName = [
                                "background": "iconimagebackground",
                                "foreground": "iconimageforeground",
                                "topshadowcolor": "iconimagetopshadowcolor",
                                "bottomshadowcolor": "iconimagebottomshadowcolor",
                                "backgroundpixmap": "iconimagebackgroundpixmap",
                                "topshadowpixmap": "iconimagetopshadowpixmap",
                                "bottomshadowpixmap": "iconimagebottomshadowpixmap",
                            ][resource.lowercased()] else { continue }
                            apply(name: iconName, value: value)
                        } else if component == "client" {
                            apply(name: resource.lowercased(), value: value)
                        } else {
                            continue
                        }
                    }
                }
            }
        }
    }

    public mutating func merge(environment: [String: String]) {
        if let file = environment["MWMRC"] { configFile = file }
    }

    public func forClient(database: String, instance: String, className: String) -> MwmResources {
        forClient(database: ResourceDatabase(database), instance: instance, className: className)
    }

    public func forClient(
        database: ResourceDatabase,
        instance: String,
        className: String,
        screen: Int? = nil,
        screenName: String? = nil,
        applicationName: String? = nil,
        applicationIdentity: String? = nil
    ) -> MwmResources {
        var result = self
        result.merge(
            database,
            screen: screen,
            screenName: screenName,
            client: (instance, className),
            applicationName: applicationName,
            applicationIdentity: applicationIdentity
        )
        return result
    }

    public func value(_ key: String) -> String? {
        switch key.lowercased() {
        case "keyboardfocuspolicy": return keyboardFocusPolicy.rawValue
        case "colormapfocuspolicy": return colormapFocusPolicy.rawValue
        case "configfile": return configFile
        case "rootmenu": return rootMenu
        case "windowmenu", "systemmenu": return windowMenu
        case "keybindings": return keyBindings
        case "buttonbindings": return buttonBindings
        case "bitmapdirectory": return bitmapDirectory
        case "iconplacement": return iconPlacement
        default: return additionalResources[key.lowercased()]
        }
    }

    static let resourceNames = [
        "keyboardFocusPolicy", "colormapFocusPolicy", "autoKeyFocus", "deiconifyKeyFocus",
        "enforceKeyFocus", "raiseKeyFocus", "startupKeyFocus", "focusAutoRaise", "autoRaiseDelay",
        "clientAutoPlace", "interactivePlacement", "iconAutoPlace", "useIconBox", "moveOpaque",
        "showFeedback", "limitResize", "resizeCursors", "lowerOnIconify", "positionOnScreen",
        "positionIsFrame", "multiScreen", "configFile", "rootMenu", "windowMenu", "systemMenu",
        "keyBindings", "buttonBindings", "bitmapDirectory", "iconPlacement", "iconPlacementMargin",
        "moveThreshold", "doubleClickTime", "passButtons", "passSelectButton", "enableWarp",
        "freezeOnConfig", "iconClick", "systemButtonClick", "systemButtonClick2",
        "refreshByClearing", "transientDecoration", "transientFunctions", "frameBorderWidth",
        "resizeBorderWidth", "feedbackGeometry", "clientDecoration", "clientFunctions",
        "maximumClientSize", "useClientIcon", "iconImage", "iconImageBackground",
        "iconImageForeground", "iconImageTopShadowColor", "iconImageBottomShadowColor",
        "iconImageTopShadowPixmap", "iconImageBottomShadowPixmap",
        "matteBackground", "matteForeground", "matteTopShadowColor",
        "matteBottomShadowColor", "matteTopShadowPixmap", "matteBottomShadowPixmap",
        "maximumMaximumSize", "helpResources",
        "iconImageMinimum", "iconImageMaximum", "screens", "screenList",
        "blinkOnExec", "useClientDecorationHints", "cleanText", "cppCommand", "fadeNormalIcon",
        "frameExternalShadowWidth", "iconExternalShadowWidth", "frameStyle", "iconDecoration",
        "iconBoxGeometry", "iconBoxLayout", "iconBoxName", "iconBoxSBDisplayPolicy",
        "iconBoxScheme", "iconBoxTitle", "marqueeSelectGranularity", "quitTimeout",
        "rootButtonClick", "secondariesOnTop", "sessionVersion", "sessionClientDB", "showNames",
        "useFrontPanel", "useWindowOutline", "dtLite", "useDtLite", "absentMapBehavior", "ignoreWMSaveHints",
        "wMenuButtonClick", "wMenuButtonClick2",
        "initialWorkspace", "matteWidth", "usePPosition", "workspaceCount", "workspaceList",
        "helpDirectory", "background", "foreground", "activeBackground", "activeForeground",
        "topShadowColor", "bottomShadowColor", "activeTopShadowColor", "activeBottomShadowColor",
        "backgroundPixmap", "activeBackgroundPixmap", "topShadowPixmap", "bottomShadowPixmap",
        "activeTopShadowPixmap", "activeBottomShadowPixmap", "font", "saveUnder",
        // Historical Mwm.ad resource names which are also used by the PANELIST
        // build of dtwm. Keep them in the database even when this binary has no
        // Swift-side consumer yet, so resource matching and -xrm precedence
        // remain compatible and callers can inspect them through value(_:).
        "geometry", "subpanelDecoration", "subpanelResources", "image", "imageType",
        "imageBackground", "imageForeground", "colorSetId",
        // Standard Xt command-line resources consumed by the legacy mwm
        // executable. They are retained for shell compatibility even when
        // the corresponding top-level Xt shell is absent in this Xlib port.
        "iconic", "reverseVideo", "synchronous", "selectionTimeout",
        "xnllanguage", "borderColor", "borderWidth",
    ]

    private static let appearanceResources = [
        ("background", "Background"),
        ("foreground", "Foreground"),
        ("topShadowColor", "Foreground"),
        ("bottomShadowColor", "Foreground"),
        ("activeBackground", "Background"),
        ("activeForeground", "Foreground"),
        ("activeTopShadowColor", "Foreground"),
        ("activeBottomShadowColor", "Foreground"),
        ("backgroundPixmap", "Pixmap"),
        ("activeBackgroundPixmap", "Pixmap"),
        ("topShadowPixmap", "Pixmap"),
        ("bottomShadowPixmap", "Pixmap"),
        ("activeTopShadowPixmap", "Pixmap"),
        ("activeBottomShadowPixmap", "Pixmap"),
        ("font", "Font"),
        ("saveUnder", "Boolean"),
    ]

    private mutating func apply(name: String, value rawValue: String) {
        let value = rawValue.trimmingCharacters(in: .whitespaces)
        let lower = value.lowercased()
        let flag = Self.parseBoolean(lower)
        let number = Int(value)

        func invalid(_ expected: String) {
            diagnostics.append("resource '\(name)' has invalid value '\(rawValue)'; expected \(expected)")
        }
        func set(_ target: inout Bool) {
            guard let flag else { invalid("a boolean") ; return }
            target = flag
        }
        func set(_ target: inout Int, minimum: Int = Int.min) {
            guard let number, number >= minimum else {
                invalid("an integer >= \(minimum)")
                return
            }
            target = number
        }

        switch name {
        case "keyboardfocuspolicy":
            if let policy = FocusPolicy(rawValue: lower) { keyboardFocusPolicy = policy }
            else { invalid("explicit or pointer") }
        case "colormapfocuspolicy":
            if let policy = ColormapPolicy(rawValue: lower) {
                colormapFocusPolicy = policy
            } else if lower == "explicit" {
                colormapFocusPolicy = .keyboard
            } else {
                invalid("explicit, keyboard, or pointer")
            }
        case "autokeyfocus": set(&autoKeyFocus)
        case "deiconifykeyfocus": set(&deiconifyKeyFocus)
        case "enforcekeyfocus": set(&enforceKeyFocus)
        case "raisekeyfocus": set(&raiseKeyFocus)
        case "startupkeyfocus": set(&startupKeyFocus)
        case "focusautoraise":
            set(&focusAutoRaise)
            clientFocusAutoRaise = focusAutoRaise
        case "autoraisedelay": set(&autoRaiseDelay)
        case "clientautoplace": set(&clientAutoPlace)
        case "interactiveplacement": set(&interactivePlacement)
        case "iconautoplace": set(&iconAutoPlace)
        case "useiconbox": set(&useIconBox)
        case "moveopaque": set(&moveOpaque)
        case "showfeedback":
            let parsed = Self.parseFeedbackOptions(value)
            showFeedbackOptions = parsed.options
            if !parsed.invalid.isEmpty {
                diagnostics.append("resource '\(name)' has unknown feedback tokens: \(parsed.invalid.joined(separator: ", ")); using recognized tokens")
            }
        case "limitresize": set(&limitResize)
        case "resizecursors": set(&resizeCursors)
        case "loweroniconify": set(&lowerOnIconify)
        case "positiononscreen": set(&positionOnScreen)
        case "positionisframe": set(&positionIsFrame)
        case "multiscreen": set(&multiScreen)
        case "configfile": configFile = Self.expandPath(value)
        case "rootmenu": rootMenu = value
        case "windowmenu", "systemmenu":
            windowMenu = value
            clientWindowMenu = value
        case "keybindings": keyBindings = value
        case "buttonbindings": buttonBindings = value
        case "bitmapdirectory": bitmapDirectory = Self.expandPath(value)
        case "iconplacement":
            var primary: String?
            var secondary: String?
            var tight = false
            var invalidTokens: [String] = []
            for token in lower.split(whereSeparator: { $0.isWhitespace }).map(String.init) {
                if token == "tight" { tight = true; continue }
                guard ["left", "right", "top", "bottom"].contains(token) else {
                    invalidTokens.append(token)
                    continue
                }
                if primary == nil {
                    primary = token
                } else if secondary == nil,
                          Set(["left", "right"]).contains(primary!) != Set(["left", "right"]).contains(token) {
                    secondary = token
                }
            }
            if !invalidTokens.isEmpty { invalid("icon placement tokens left/right/top/bottom/tight") }
            if primary == nil { tight = false }
            let first = primary ?? "left"
            let second = secondary ?? (Set(["left", "right"]).contains(first) ? "bottom" : "left")
            iconPlacement = ([first, second] + (tight ? ["tight"] : [])).joined(separator: " ")
        case "iconplacementmargin": set(&iconPlacementMargin)
        case "movethreshold": set(&moveThreshold)
        case "doubleclicktime": set(&doubleClickTime)
        case "passbuttons": set(&passButtons)
        case "passselectbutton": set(&passSelectButton)
        case "enablewarp": set(&enableWarp)
        case "freezeonconfig": set(&freezeOnConfig)
        case "iconclick": set(&iconClick)
        case "systembuttonclick", "wmenubuttonclick": set(&systemButtonClick)
        case "systembuttonclick2", "wmenubuttonclick2": set(&systemButtonClick2)
        case "refreshbyclearing": set(&refreshByClearing)
        case "transientdecoration": transientDecoration = lower
        case "transientfunctions": transientFunctions = lower
        case "frameborderwidth": set(&frameBorderWidth)
        case "resizeborderwidth": set(&resizeBorderWidth)
        case "feedbackgeometry": feedbackGeometry = value
        case "clientdecoration":
            let invalidTokens = MotifWindowPolicy.invalidResourcePolicyTokens(value, decorations: true)
            if !invalidTokens.isEmpty { invalid("decoration names all/none/title/menu/minimize/maximize/border/resize") }
            clientDecoration = lower
        case "clientfunctions":
            let invalidTokens = MotifWindowPolicy.invalidResourcePolicyTokens(value, decorations: false)
            if !invalidTokens.isEmpty { invalid("function names all/none/move/resize/minimize/maximize/close") }
            clientFunctions = lower
        case "maximumclientsize":
            if let size = Self.parseSize(value) { maximumClientSize = size }
            else { invalid("<width>x<height>, vertical, or horizontal") }
        case "useclienticon": set(&useClientIcon)
        case "iconimage": clientIconImage = value
        case "iconimagebackground": iconImageBackground = value
        case "iconimageforeground": iconImageForeground = value
        case "iconimagetopshadowcolor": iconImageTopShadowColor = value
        case "iconimagebottomshadowcolor": iconImageBottomShadowColor = value
        case "mattebackground": matteBackground = value
        case "matteforeground": matteForeground = value
        case "mattetopshadowcolor": matteTopShadowColor = value
        case "mattebottomshadowcolor": matteBottomShadowColor = value
        case "maximummaximumsize":
            if let size = Self.parseSize(value) { maximumMaximumSize = size }
            else { invalid("<width>x<height>, vertical, or horizontal") }
        case "iconimageminimum":
            if let size = Self.parseSize(value) { iconImageMinimum = size }
            else { invalid("<width>x<height>") }
        case "iconimagemaximum":
            if let size = Self.parseSize(value) { iconImageMaximum = size }
            else { invalid("<width>x<height>") }
        case "screens", "screenlist":
            screenNames = Dictionary(
                uniqueKeysWithValues: value
                    .split(whereSeparator: { $0 == "," || $0.isWhitespace })
                    .enumerated()
                    .map { ($0.offset, String($0.element)) }
            )
        case "blinkonexec": set(&blinkOnExec)
        case "useclientdecorationhints": set(&useClientDecorationHints)
        case "cleantext": set(&cleanText)
        case "saveunder": set(&saveUnder)
        case "cppcommand": cppCommand = value
        case "fadenormalicon": set(&fadeNormalIcon)
        case "frameexternalshadowwidth": set(&frameExternalShadowWidth)
        case "iconexternalshadowwidth": set(&iconExternalShadowWidth)
        case "framestyle":
            if let style = FrameStyle(rawValue: lower) { frameStyle = style }
            else { invalid("recessed or slab") }
        case "icondecoration": iconDecoration = lower
        case "iconboxgeometry": iconBoxGeometry = value
        case "iconboxlayout": iconBoxLayout = value
        case "iconboxname": iconBoxName = value
        case "iconboxsbdisplaypolicy": iconBoxScrollbarDisplayPolicy = lower
        case "iconboxscheme": iconBoxScheme = value
        case "iconboxtitle": iconBoxTitle = value
        case "marqueeselectgranularity": set(&marqueeSelectGranularity)
        case "quittimeout": set(&quitTimeout)
        case "rootbuttonclick": set(&rootButtonClick)
        case "secondariesontop": set(&secondariesOnTop)
        case "sessionversion": sessionVersion = value
        case "sessionclientdb": sessionClientDatabase = Self.expandPath(value)
        case "shownames":
            if let names = ShowNames(rawValue: lower) { showNames = names }
            else { invalid("none, all, or title") }
        case "usefrontpanel": set(&useFrontPanel)
        case "usewindowoutline": set(&useWindowOutline)
        case "dtlite", "usedtlite": set(&dtLite)
        case "absentmapbehavior":
            if let behavior = AbsentMapBehavior(rawValue: lower) { absentMapBehavior = behavior }
            else { invalid("add, move, or ignore") }
        case "ignorewmsavehints": set(&ignoreWMSaveHints)
        case "initialworkspace": initialWorkspace = value
        case "mattewidth": set(&matteWidth)
        case "usepposition":
            if ["on", "off", "nonzero"].contains(lower) { usePPosition = lower }
            else { invalid("on, off, or nonzero") }
        case "workspacecount":
            guard let number, number >= 1 else {
                invalid("an integer >= 1")
                return
            }
            workspaceCount = number
            workspaceCountSpecified = true
        case "workspacelist":
            workspaceList = value.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init)
        case "helpdirectory": helpDirectory = Self.expandPath(value)
        case "geometry", "subpaneldecoration", "subpanelresources", "image",
             "imagetype", "imagebackground", "imageforeground", "colorsetid":
            additionalResources[name] = value
        case "background": appearanceBackground = value
        case "foreground": appearanceForeground = value
        case "activebackground": activeAppearanceBackground = value
        case "activeforeground": activeAppearanceForeground = value
        case "topshadowcolor": topShadowColor = value
        case "bottomshadowcolor": bottomShadowColor = value
        case "activetopshadowcolor": activeTopShadowColor = value
        case "activebottomshadowcolor": activeBottomShadowColor = value
        case "backgroundpixmap": backgroundPixmap = value
        case "activebackgroundpixmap": activeBackgroundPixmap = value
        case "topshadowpixmap": topShadowPixmap = value
        case "bottomshadowpixmap": bottomShadowPixmap = value
        case "activetopshadowpixmap": activeTopShadowPixmap = value
        case "activebottomshadowpixmap": activeBottomShadowPixmap = value
        default:
            if Self.resourceNames.contains(where: { $0.lowercased() == name }) {
                additionalResources[name] = value
            }
        }
    }

    private static func parseBoolean(_ lower: String) -> Bool? {
        switch lower {
        case "true", "yes", "on", "1": return true
        case "false", "no", "off", "0": return false
        default: return nil
        }
    }

    private static func parseFeedbackOptions(_ value: String) -> (options: MwmFeedbackOptions, invalid: [String]) {
        let tokens = value.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return (.all, [""]) }
        var options: MwmFeedbackOptions = tokens[0].hasPrefix("-") ? .all : []
        var add = true
        var sawRecognized = false
        var invalid: [String] = []
        for rawToken in tokens {
            var token = rawToken
            if token == "+" { add = true; continue }
            if token == "-" { add = false; continue }
            if token.hasPrefix("+") { add = true; token.removeFirst() }
            else if token.hasPrefix("-") { add = false; token.removeFirst() }
            let option: MwmFeedbackOptions
            switch token.lowercased() {
            case "all": option = .all
            case "behavior": option = .behavior
            case "kill": option = .kill
            case "move": option = .move
            case "none": sawRecognized = true; continue
            case "placement": option = .placement
            case "quit": option = .quit
            case "resize": option = .resize
            case "restart": option = .restart
            default: invalid.append(rawToken); continue
            }
            sawRecognized = true
            if add { options.formUnion(option) } else { options.subtract(option) }
        }
        if !sawRecognized { return (.all, invalid.isEmpty ? [value] : invalid) }
        return (options, invalid)
    }

    private static func parseSize(_ value: String) -> (width: Int, height: Int)? {
        let lower = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower == "vertical" { return (0, 65_535) }
        if lower == "horizontal" { return (65_535, 0) }
        guard let match = lower.range(of: #"^\s*([0-9]+)\s*x\s*([0-9]+)\s*$"#, options: .regularExpression) else {
            return nil
        }
        let parts = lower[match].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    private static func expandPath(_ value: String) -> String {
        guard value.hasPrefix("~") else { return value }
        return UserHome.path + value.dropFirst()
    }
}
