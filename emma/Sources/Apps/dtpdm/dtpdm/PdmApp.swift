import Foundation
import enum DtSvcCore.ShortCommand
import MotifControls
import MotifDtSvc
import MotifGraphics

final class PdmApp: DesktopProgram {
    private var window: SetupWindow?

    func start(printer: String?, files: [String]) {
        let printers = execute(["lpstat", "-v"]).output.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("device for "), let colon = line.firstIndex(of: ":") else { return nil }
            return String(line[line.index(line.startIndex, offsetBy: 11)..<colon])
        }.sorted()
        let environment = ProcessInfo.processInfo.environment
        let systemDefault = execute(["lpstat", "-d"]).output.components(separatedBy: "destination: ").dropFirst().first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let chosen = printer ?? environment["LPDEST"] ?? environment["PRINTER"] ?? systemDefault ?? printers.first else {
            FileHandle.standardError.write(Data("dtpdm: there are no printers on this system\n".utf8))
            exit(1)
        }
        let window = SetupWindow(self, printers: printers.contains(chosen) ? printers : [chosen] + printers, printer: chosen, files: files)
        self.window = window
        window.show()
        run()
    }
}
