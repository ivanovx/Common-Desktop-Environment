import DtPanelCore

extension FpConfiguration {
    /// For --dump: what the .fp files amount to.
    func dump() {
        let p = panel
        print("PANEL \(p.name)  resolution=\(p.resolution) behavior=\(p.controlBehavior) labels=\(p.displayControlLabels)")
        func line(_ c: ControlSpec, _ indent: String) {
            var extra = ""
            if let a = c.pushAction { extra += " push=\(a.name)" + (a.arguments.isEmpty ? "" : "(\(a.arguments.joined(separator: ",")))") }
            if let i = c.icon { extra += " icon=\(i)" }
            if c.monitorType != .none { extra += " monitor=\(c.monitorType.rawValue)" }
            print("\(indent)CONTROL \(c.name) [\(c.type.rawValue)] pos=\(c.positionHints)\(extra)")
        }
        for b in boxes {
            print("  BOX \(b.spec.name)")
            for n in b.controls {
                line(n.control, "    ")
                if let s = n.subpanel {
                    print("      SUBPANEL \(s.spec.name) title=\(s.spec.title ?? "-")")
                    for c in s.controls { line(c, "        ") }
                }
            }
        }
        if let sw = workspaceSwitch {
            print("  SWITCH \(sw.spec.name) rows=\(sw.spec.numberOfRows) pos=\(sw.spec.positionHints)")
            for c in sw.controls { line(c, "    ") }
        }
        for d in diagnostics { print("! \(d)") }
    }
}
