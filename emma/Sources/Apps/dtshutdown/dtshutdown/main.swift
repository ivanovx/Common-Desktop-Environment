// dtshutdown: asks, and then turns the computer off or on again. The
// session manager saves and ends the session first.

import EDSBus
import EDSSystemPaths
import EDSVersion
import DtPanelCore
import Foundation
import enum DtSvcCore.ShortCommand
import MotifControls
import MotifDesktop
import MotifDtSvc

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}

let usage = "Usage: dtshutdown [-restart] [-display <display>]"
var power = MachinePower.shutDown
var displayName: String?
var arguments = CommandLine.arguments.dropFirst()
while let option = arguments.popFirst() {
    switch option {
    case "-restart", "--restart": power = .restart
    case "-display", "--display":
        guard let value = arguments.popFirst() else { stop(usage) }
        displayName = value
    case "-version", "--version":
        print("dtshutdown (\(EDSVersion.title))\n\(EDSCredits.text)")
        exit(0)
    case "-help", "--help", "-h":
        print(usage)
        exit(0)
    default: stop("dtshutdown: unknown option \(option)\n\(usage)")
    }
}
guard let program = DesktopProgram(display: displayName, name: "dtshutdown", className: "Dtshutdown") else {
    stop("dtshutdown: unable to open the display")
}

/// Without a session manager, or where it may not: the program of the
/// system, in a terminal that asks for the password when one is needed.
func runDirectly() {
    let answer = power.permissionQuery.flatMap {
        ShortCommand.run($0[0], Array($0.dropFirst()), capture: true, quietErrors: true)?.text
    }
    let command = power.isAllowed(answer: answer) ? power.command
        : [LaunchMenuModel.desktopBinary("dtterm"), "-e"] + RootCommand.argv(power.command)
    program.mailbox.post {
        if let error = DesktopLauncher.run(command) {
            MessageForm(program.forms, owner: nil, title: "Error", text: "\(command[0]) cannot be started: \(error)") { _ in program.quit() }
        } else {
            program.quit()
        }
    }
}

var bus: DesktopBus?
func confirmed() {
    program.inBackground({ try? DesktopBus() }, then: { connection in
        bus = connection
        guard let connection else { return Thread.detachNewThread { runDirectly() } }
        connection.request(power.operation, []) { result in
            switch result {
            case .failure(.noHandler), .failure(.unavailable): Thread.detachNewThread { runDirectly() }
            case .failure(.failed(let why)) where why.contains(MachinePower.needsPassword):
                Thread.detachNewThread { runDirectly() }
            // The session ends, or a program has stopped that.
            case .success, .failure: program.mailbox.post { program.quit() }
            }
        }
    })
}

let verb = power == .shutDown ? "Shut Down" : "Restart"
MessageForm(program.forms, owner: nil, title: verb,
            text: (power == .shutDown ? "Shut down the computer?" : "Restart the computer?")
                + "\nThe session is saved and all programs are closed. Save your documents first.",
            buttons: [verb, "Cancel"]) { answer in
    if answer == 0 { confirmed() } else { program.quit() }
}
program.run()
