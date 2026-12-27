import Foundation

/// The command line.
struct TerminalOptions {
    static let usage = "Usage: dtterm [-display display] [-title title] [-geometry colsxrows] [-font font] "
        + "[-fg color] [-bg color] [-xrm resource:value] [-e command [args...]]"

    var title = "dtterm"
    var geometry: String?
    var font: String?
    var foreground: String?
    var background: String?
    var display: String?
    var command: [String] = []
    var resourceOverrides: [String] = []
    var help = false

    init(_ arguments: [String]) {
        var rest = arguments[...]
        while let option = rest.popFirst() {
            switch option {
            case "-title", "-T": title = rest.popFirst() ?? title
            case "-geometry", "-geom": geometry = rest.popFirst() ?? geometry
            case "-fn", "-font": font = rest.popFirst() ?? font
            case "-fg", "-foreground": foreground = rest.popFirst() ?? foreground
            case "-bg", "-background": background = rest.popFirst() ?? background
            case "-xrm": if let resource = rest.popFirst() { resourceOverrides.append(resource) }
            case "-display": display = rest.popFirst() ?? display
            case "-e":
                command = Array(rest)
                return
            case "-help", "--help": help = true
            default: break
            }
        }
    }
}
