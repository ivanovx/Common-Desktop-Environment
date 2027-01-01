// dthello: a message over the whole screen until the window manager runs.

import CX11
import DtHelloCore
import DtPanelCore
import DtwmCore
import Foundation
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

let program = CommandLine.arguments.first ?? "dthello"

func report(_ text: String) { FileHandle.standardError.write(Data((text + "\n").utf8)) }

guard let options = HelloOptions(Array(CommandLine.arguments.dropFirst()), program: program) else {
    report(HelloOptions.usage(program))
    exit(1)
}
options.warnings.forEach(report)
guard let display = XOpenDisplay(options.display) else {
    report("\(program): can't open display")
    exit(1)
}

let screen = XDefaultScreen(display)
let resources = ResourceDatabase(XResourceManagerString(display).map { String(cString: $0) } ?? "")
func resource(_ name: String) -> String? {
    resources.value(names: ["dthello", name], classes: ["Dthello", name.prefix(1).uppercased() + name.dropFirst()])
}

DisplayScale.configure(display)
var metrics = HelloMetrics(screenWidth: DisplayScale.screenWidth(display, screen))
if let font = options.font ?? resource("vfont"), let size = HelloMetrics.size(ofFont: font) { metrics.fontSize = size }
if let offset = resource("xoffset").flatMap({ Int($0) }) { metrics.offset = abs(offset) }

let colors = ColorResolver(display: display, colormap: XDefaultColormap(display, screen))
func color(_ name: String?, _ role: String, default standard: String) -> RGBColor {
    if let name {
        if let color = colors.color(name) { return color }
        report("\(program): can't set \(role) to \(name), using \(standard).")
    }
    return colors.color(standard) ?? (role == "background" ? RGBColor(red: 0, green: 0, blue: 0) : RGBColor(red: 1, green: 1, blue: 1))
}

// Files of the options are added to the one of the resource.
let names = ((resource("file").map { [$0] } ?? []) + options.files).prefix(HelloOptions.maximumFiles)
let files = names.compactMap { name -> String? in
    guard let data = FileManager.default.contents(atPath: name) else {
        report("\(program): unable to open file \(name)")
        return nil
    }
    return String(decoding: data, as: UTF8.self)
}
let room = Int((Double(DisplayScale.screenHeight(display, screen)) - 2 * Double(metrics.box)) / (metrics.fontSize * 1.35))
let lines = HelloText.lines(string: options.string ?? resource("string") ?? HelloOptions.defaultText, files: files, maximum: room)
let timeout = options.timeout ?? resource("timeout").flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil } ?? HelloOptions.defaultTimeout

// Without the logo the message stands alone, as it always did.
let iconDirectories = FpLoader().iconDirectories()
let logo = DesktopLogo.line.load(from: iconDirectories)
let swift = logo == nil ? nil : DesktopLogo.swiftIcon.picture(from: iconDirectories, size: 28)

HelloScreen(display: display, lines: lines, metrics: metrics, logo: logo, swift: swift,
            background: color(options.background ?? resource("vbackground"), "background", default: logo == nil ? "cornflowerblue" : "#2230B8"),
            foreground: color(options.foreground ?? resource("vforeground"), "foreground", default: "white"))
    .wait(seconds: timeout)
XCloseDisplay(display)
