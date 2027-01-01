// dtlock: locks the screen until the user types the password. The session
// manager starts it: on request, or when nobody has used the computer for
// the time set in the Style Manager.

import EDSSystemPaths
import EDSVersion
import Foundation
import MotifScreen

func stop(_ text: String, _ status: Int32) -> Never {
    FileHandle.standardError.write(Data("dtlock: \(text)\n".utf8))
    exit(status)
}

let arguments = Array(CommandLine.arguments.dropFirst())
if ["-version", "--version"].contains(arguments.first) {
    print("dtlock (\(EDSVersion.title))\n\(EDSCredits.text)")
    exit(0)
}
if ["-help", "--help", "-h"].contains(arguments.first) {
    print("Usage: dtlock\nLocks the screen until the password of the user is typed.")
    exit(0)
}

// Taken from the system and not from the environment.
guard let account = getpwuid(getuid())?.pointee, let userName = account.pw_name.map({ String(cString: $0) }) else {
    stop("no user has the number \(getuid())", ScreenLock.unavailable.rawValue)
}
let home = account.pw_dir.map { String(cString: $0) } ?? "/"
// "Ivan Petrov,room,phone": the first field is the name.
let fullName = account.pw_gecos.map { String(cString: $0) }?.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? ""
let dialog = LockDialog(user: userName, title: fullName.isEmpty ? userName : fullName, picture: UserPicture.load(name: userName, home: home))
let background = Background.desktop(home: home)

// `-render file.png [-size WxH]`: the picture alone, without a server.
if let request = RenderRequest(arguments) {
    exit(render(dialog, background: background, width: request.width, height: request.height, to: request.path) ? 0 : 1)
}

let checker = PasswordChecker(user: userName)
guard checker.isAvailable else {
    stop("passwords cannot be checked on this system; the screen is not locked", ScreenLock.unavailable.rawValue)
}
PasswordMemory.protect()
signal(SIGPIPE, SIG_IGN)
signal(SIGINT, SIG_IGN)
guard let display = ScreenWindow.openDisplay() else { stop("unable to open the display", 1) }
LockApp(display: display, checker: checker, dialog: dialog, background: background).run()
exit(ScreenLock.unlocked.rawValue)
