import CCairo
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

extension PanelApp {
    func start(_ command: [String]) {
        if let error = DesktopLauncher.run(command) {
            report("cannot start \(command.joined(separator: " ")): \(error)")
        }
    }

    func launch(_ application: DesktopApplication) {
        if let error = DesktopLauncher.launch(
            application, terminal: [LaunchMenuModel.desktopBinary("dtterm"), "-e"]
        ) {
            report("cannot start '\(application.name)': \(error)")
        }
    }

    /// Lock and log out go to dtsession, exactly as dtwm sends them.
    func requestSession(_ request: SessionRequest) {
        if !desktop.send(request) {
            report("there is no EDS session (dtsession) to do \(request.rawValue)")
        }
    }

    func report(_ message: String) {
        FileHandle.standardError.write(Data("dtpanel: \(message)\n".utf8))
    }
}
