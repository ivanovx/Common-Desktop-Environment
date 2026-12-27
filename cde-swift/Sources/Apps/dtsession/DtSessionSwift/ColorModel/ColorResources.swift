import Dispatch
import DtSvcCore
import CX11
import Foundation

/// Resources of one screen (`Appdata`), as XtGetSubresources gives them.
struct ColorResources {
    var colorUse = MonitorType.unset
    var shadowPixmaps: Int32 = -1
    var foreground = ForegroundUse.dynamic
    var dynamicColor = true
    var writeXrdbColors = true
    var colorPalette = "DEFAULT"
    var monochromePalette = "Black.dp"

    init(_ db: XResourceDatabase, screen: Int32) {
        func value(_ name: String, _ className: String) -> String? {
            db.string("dtsession.\(screen).\(name)", "ColorServer.\(screen).\(className)")
        }
        func warn(_ text: String, _ type: String) {
            fputs("dtsession-swift: Cannot convert string \"\(text)\" to type \(type)\n", stderr)
        }
        if let text = value("colorUse", "ColorUse") {
            switch text.lowercased() {
            case "high_color": colorUse = MonitorType.highColor.rawValue
            case "medium_color": colorUse = MonitorType.mediumColor.rawValue
            case "low_color": colorUse = MonitorType.lowColor.rawValue
            case "b_w": colorUse = MonitorType.blackWhite.rawValue
            case "default": colorUse = MonitorType.unset
            default: warn(text, "ColorUse")
            }
        }
        if let text = value("shadowPixmaps", "ShadowPixmaps") {
            switch text.lowercased() {
            case "true": shadowPixmaps = 1
            case "false": shadowPixmaps = 0
            case "default": shadowPixmaps = -1
            default: warn(text, "ShadowPixmaps")
            }
        }
        if let text = value("foregroundColor", "ForegroundColor") {
            switch text.lowercased() {
            case "dynamic": foreground = .dynamic
            case "black": foreground = .black
            case "white": foreground = .white
            default: warn(text, "ForegroundColor")
            }
        }
        if let text = value("dynamicColor", "DynamicColor") {
            if let b = XResourceDatabase.boolean(text) { dynamicColor = b } else { warn(text, "Boolean") }
        }
        if let text = value("writeXrdbColors", "WriteXrdbColors") {
            if let b = XResourceDatabase.boolean(text) { writeXrdbColors = b } else { warn(text, "Boolean") }
        }
        if let text = value("colorPalette", "ColorPalette") { colorPalette = text }
        if let text = value("monochromePalette", "MonochromePalette") { monochromePalette = text }
    }
}
