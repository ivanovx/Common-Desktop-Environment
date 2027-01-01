// dterror: shows a message in a window, for actions and shell scripts. It
// replaces the dtksh script dterror.ds, with the same arguments:
//   dterror message [title [button]]

import Foundation
import MotifControls
import MotifDtSvc

let arguments = Array(CommandLine.arguments.dropFirst())
guard let text = arguments.first, !text.isEmpty else {
    FileHandle.standardError.write(Data("Usage: dterror message [title [button]]\n".utf8))
    exit(1)
}
guard let program = DesktopProgram(display: nil, name: "dterror", className: "Dterror") else {
    // Not lost without a display.
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(1)
}
func argument(_ index: Int, default value: String) -> String {
    arguments.indices.contains(index) && !arguments[index].isEmpty ? arguments[index] : value
}
MessageForm(program.forms, owner: nil, title: argument(1, default: "Information"), text: text,
            buttons: [argument(2, default: "OK")]) { _ in program.quit() }
program.run()
