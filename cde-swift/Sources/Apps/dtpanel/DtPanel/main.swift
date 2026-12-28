import DtPanelCore
import Foundation

guard let options = Options.parse() else { exit(2) }

let loader = FpLoader()
let configuration: FpConfiguration

do {
    if options.demo {
        var diagnostics: [FpDiagnostic] = []
        let recs = FpReader().parse(DefaultConfig.fpText, source: "<demo>", diagnostics: &diagnostics)
        configuration = try FpResolver().resolve(records: recs, diagnostics: diagnostics)
    } else {
        configuration = try loader.loadConfiguration(explicitFiles: options.fpFiles)
    }
} catch {
    FileHandle.standardError.write(Data("dtpanel: \(error)\n".utf8))
    FileHandle.standardError.write(Data("Търсих в: \(loader.searchDirectories.joined(separator: ", "))\nОпитайте с --demo или --fp FILE.\n".utf8))
    exit(1)
}

if options.dump {
    configuration.dump()
    exit(0)
}

for d in configuration.diagnostics { FileHandle.standardError.write(Data("dtpanel: \(d)\n".utf8)) }

guard let app = PanelApp(options: options, config: configuration, loader: loader) else { exit(1) }
app.run()
