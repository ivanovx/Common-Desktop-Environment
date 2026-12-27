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
    // MARK: - Действия

    func runPush(_ c: ControlSpec, key: String?) {
        var action = c.pushAction
        if action == nil, c.type == .file, let f = c.fileName { action = PanelAction(name: "Open", arguments: [f]) }
        guard let a = action else { return }
        launch(a)
        busyEnd = Date().addingTimeInterval(3)
        if let key = key, let name = c.pushAnimation, let anim = config.animations[name], !anim.frames.isEmpty {
            animations[key] = (Date(), anim)
        }
        needsRedraw = true
    }

    func runSubpanelItem(_ c: ControlSpec) { runPush(c, key: nil) }

    func launch(_ a: PanelAction) {
        // Make directory opening use the Swift CDE file manager even when the
        // optional CDE action database is unavailable on this installation.
        if a.name == "Open", let path = a.arguments.first {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                launchFileManager(at: path)
                return
            }
        }
        if a.name == "LockDisplay" { requestSession(SessionRequest.lock); return }
        if a.name == "ExitSession" { requestSession(SessionRequest.exit); return }
        if cdeWmWindow != nil {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = [LaunchMenuModel.desktopBinary("dtaction"), a.name] + a.arguments
            p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch {
                FileHandle.standardError.write(Data("dtpanel: неуспешно CDE действие '\(a.name)': \(error)\n".utf8))
            }
            return
        }
        var command = actions.shellCommand(for: a)
        // Без ACTION дефиниция „Open“ се предава на xdg-open (вместо DtDts).
        if a.name == "Open", actions.definitions["Open"] == nil {
            command = (["xdg-open"] + a.arguments.map(ActionRegistry.shellQuote)).joined(separator: " ")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch {
            FileHandle.standardError.write(Data("dtpanel: неуспешно стартиране на '\(command)': \(error)\n".utf8))
        }
    }

    func launchFileManager(at path: String) {
        start([LaunchMenuModel.desktopBinary("dtfile"), "-dir", path])
    }

    func launchTextEditor() {
        start([LaunchMenuModel.desktopBinary("dtpad")])
    }

    func start(_ command: [String]) {
        if let error = DesktopLauncher.run(command) {
            report("неуспешно стартиране на \(command.joined(separator: " ")): \(error)")
        }
    }

    func launch(_ application: DesktopApplication) {
        if let error = DesktopLauncher.launch(
            application, terminal: [LaunchMenuModel.desktopBinary("dtterm"), "-e"]
        ) {
            report("неуспешно стартиране на '\(application.name)': \(error)")
        }
    }

    /// Lock and log out go to dtsession, exactly as dtwm sends them.
    func requestSession(_ request: String) {
        if !canvas.sendSessionRequest(request) {
            report("няма CDE сесия (dtsession), която да изпълни \(request)")
        }
    }

    func report(_ message: String) {
        FileHandle.standardError.write(Data("dtpanel: \(message)\n".utf8))
    }
}
