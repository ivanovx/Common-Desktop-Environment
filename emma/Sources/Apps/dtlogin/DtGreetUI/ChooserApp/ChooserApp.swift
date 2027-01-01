// dtchooser: избор на хост за X терминал (chooser.c, dtchooser.c).
//
//   dtchooser [-xdmaddress HEX] [-clientaddress HEX] [-connectionType N] хост...
//
// Хостовете са имена, адреси в hex или BROADCAST. На всеки се праща XDMCP Query и
// се показват отговорилите с Willing. Изборът отива на dtlogin през -xdmaddress.

import DtLoginCore
import DtPanelCore
import Foundation
import MotifGraphics
import MotifScreen
import MotifX11

public enum ChooserApp {
    public static func main(_ arguments: [String]) -> Int32 {
        let parsed = ChooserArguments(Array(arguments.dropFirst()))
        let environment = ProcessInfo.processInfo.environment
        let background = Background.stored(in: environment[GreeterVariable.background])
        let dialog = ChooserDialog()
        if let request = RenderRequest(arguments) {
            return render(dialog, background: background, width: request.width, height: request.height, to: request.path) ? 0 : 1
        }
        guard let query = HostQuery(parsed.hosts.isEmpty ? ["BROADCAST"] : parsed.hosts),
              let display = ScreenWindow.openDisplay() else { return 1 }
        let window = ScreenWindow(display: display, name: "dtchooser", over: .bareServer, dialog: dialog, background: background)
        do { try window.grab(server: false, seconds: 3) } catch { return 1 }

        var exitCode: Int32?
        // Заявката може да се изгуби: повтаря се няколко пъти, както в C.
        func ask() {
            for i in 0..<4 { window.scheduler.schedule("query\(i)", after: Double(i) * 2) { query.send() } }
            window.scheduler.schedule("nobody", after: 10) {
                if dialog.hosts.isEmpty { dialog.message = "No hosts answered." }
            }
        }
        dialog.perform = { action in
            switch action {
            case .update: ask()
            case .cancel: exitCode = 0
            case .accept(let host):
                if parsed.manager == nil {
                    print(host.name)
                    exitCode = 0
                } else if HostQuery.reply(host.address, parsed) {
                    exitCode = 0
                } else {
                    dialog.message = "The login manager did not accept the choice."
                }
            }
        }
        ask()
        window.run(sources: [X11EventLoop.Source(fileDescriptor: query.fd) {
            query.receive().forEach(dialog.add)
            return true
        }]) { exitCode == nil }
        window.close()
        return exitCode ?? 1
    }
}
