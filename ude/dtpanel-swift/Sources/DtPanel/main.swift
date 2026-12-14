import DtPanelCore
import Foundation

func printUsage() {
    print("""
    dtpanel – Front Panel на CDE, реализиран на Swift

    Употреба: dtpanel [опции]
      --fp FILE         чете само този .fp файл (може да се повтори)
      --demo            използва вградена примерна конфигурация
      --icons DIR       допълнителна директория с икони (може да се повтори)
      --display NAME    X дисплей (по подразбиране $DISPLAY)
      --workspaces N    принудителен брой работни пространства
      --stats           показва натоварване/батерия в долна лента
      --no-wm           не резервира място за панела на екрана
      --dump            отпечатва разрешената конфигурация и излиза (не трябва X)
      -h, --help        тази помощ
    """)
}

func parseOptions() -> Options? {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    func next(_ flag: String) -> String? {
        guard !args.isEmpty else {
            FileHandle.standardError.write(Data("dtpanel: \(flag) очаква стойност\n".utf8))
            return nil
        }
        return args.removeFirst()
    }
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "--fp": guard let v = next(a) else { return nil }; o.fpFiles.append(v)
        case "--icons": guard let v = next(a) else { return nil }; o.iconDirs.append(v)
        case "--display": guard let v = next(a) else { return nil }; o.displayName = v
        case "--workspaces": guard let v = next(a), let n = Int(v), n > 0 else { return nil }; o.workspaces = n
        case "--exit-after": guard let v = next(a), let n = Double(v) else { return nil }; o.screenshotAfter = n
        case "--stats": o.stats = true
        case "--no-wm": o.noWM = true
        case "--demo": o.demo = true
        case "--dump": o.dump = true
        case "-h", "--help": printUsage(); exit(0)
        default:
            FileHandle.standardError.write(Data("dtpanel: непозната опция \(a)\n".utf8))
            printUsage()
            return nil
        }
    }
    return o
}

func dump(_ cfg: FpConfiguration) {
    let p = cfg.panel
    print("PANEL \(p.name)  resolution=\(p.resolution) behavior=\(p.controlBehavior) labels=\(p.displayControlLabels)")
    func line(_ c: ControlSpec, _ indent: String) {
        var extra = ""
        if let a = c.pushAction { extra += " push=\(a.name)" + (a.arguments.isEmpty ? "" : "(\(a.arguments.joined(separator: ",")))") }
        if let i = c.icon { extra += " icon=\(i)" }
        if c.monitorType != .none { extra += " monitor=\(c.monitorType.rawValue)" }
        print("\(indent)CONTROL \(c.name) [\(c.type.rawValue)] pos=\(c.positionHints)\(extra)")
    }
    for b in cfg.boxes {
        print("  BOX \(b.spec.name)")
        for n in b.controls {
            line(n.control, "    ")
            if let s = n.subpanel {
                print("      SUBPANEL \(s.spec.name) title=\(s.spec.title ?? "-")")
                for c in s.controls { line(c, "        ") }
            }
        }
    }
    if let sw = cfg.workspaceSwitch {
        print("  SWITCH \(sw.spec.name) rows=\(sw.spec.numberOfRows) pos=\(sw.spec.positionHints)")
        for c in sw.controls { line(c, "    ") }
    }
    for d in cfg.diagnostics { print("! \(d)") }
}

guard let options = parseOptions() else { exit(2) }

let loader = FpLoader()
var diagnostics: [FpDiagnostic] = []
var configuration: FpConfiguration
var actionRecords: [FpRecord] = []

do {
    if options.demo {
        let recs = FpReader().parse(DefaultConfig.fpText, source: "<demo>", diagnostics: &diagnostics)
        configuration = try FpResolver().resolve(records: recs, diagnostics: diagnostics)
    } else {
        configuration = try loader.loadConfiguration(explicitFiles: options.fpFiles)
        actionRecords = loader.loadRecords(fileExtension: "dt", diagnostics: &diagnostics)
    }
} catch {
    FileHandle.standardError.write(Data("dtpanel: \(error)\n".utf8))
    FileHandle.standardError.write(Data("Търсих в: \(loader.searchDirectories.joined(separator: ", "))\nОпитайте с --demo или --fp FILE.\n".utf8))
    exit(1)
}

if options.dump {
    dump(configuration)
    exit(0)
}

for d in configuration.diagnostics { FileHandle.standardError.write(Data("dtpanel: \(d)\n".utf8)) }

var applicationDiagnostics: [String] = []
let applicationGroups = DesktopApplicationCatalog().load(diagnostics: &applicationDiagnostics)
for diagnostic in applicationDiagnostics {
    FileHandle.standardError.write(Data("dtpanel: applications: \(diagnostic)\n".utf8))
}

let iconDirs = options.iconDirs + loader.iconDirectories()
guard let app = PanelApp(options: options, config: configuration,
                         actions: ActionRegistry(records: actionRecords), iconDirs: iconDirs,
                         applicationGroups: applicationGroups) else { exit(1) }
app.run()
