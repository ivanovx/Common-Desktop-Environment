import Foundation

extension MwmResources {
    mutating func apply(name: String, value rawValue: String) {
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

    static func parseBoolean(_ lower: String) -> Bool? {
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
        let parts = lower.split(separator: "x", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              let width = Int(parts[0]), let height = Int(parts[1]) else { return nil }
        return (width, height)
    }

    private static func expandPath(_ value: String) -> String {
        guard value.hasPrefix("~") else { return value }
        return UserHome.path + value.dropFirst()
    }
}
