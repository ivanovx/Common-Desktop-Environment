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
    public internal(set) var workspaceCountSpecified = false
    public var workspaceList: [String] = []
    public var effectiveWorkspaceCount: Int {
        workspaceCountSpecified || workspaceList.isEmpty ? workspaceCount : workspaceList.count
    }
    public var helpDirectory: String?
    /// Retains recognized MWM resources whose rendering/runtime behavior is pending.
    public var additionalResources: [String: String] = [:]
    public internal(set) var diagnostics: [String] = []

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

}
