// dtaction: runs an action of the desktop from a script or a menu.

import CX11
import DtSvc
import DtSvcCore
import Foundation
import MotifDtSvc
import MotifGraphics
import MotifX11

func stop(_ text: String) -> Never {
    FileHandle.standardError.write(Data("dtaction: \(text)\n".utf8))
    exit(255)
}

let arguments = DtActionArguments(Array(CommandLine.arguments.dropFirst()))
var environment = ProcessInfo.processInfo.environment
if let display = arguments.display { environment["DISPLAY"] = display }
var desktop = DesktopEnvironment()
desktop.prepare(&environment)
for (name, value) in environment { setenv(name, value, 1) }

guard let display = XOpenDisplay(arguments.display) else { stop("Can't open display.") }
_ = fcntl(XConnectionNumber(display), F_SETFD, FD_CLOEXEC)
guard let action = arguments.action else { stop("No action name specified.") }

let screen = XDefaultScreen(display), root = XDefaultRootWindow(display)
let blitter = XImageBlitter(display: display, root: root, visual: XDefaultVisual(display, screen),
                            depth: XDefaultDepth(display, screen))
let router = XEventRouter(), mailbox = MainThreadMailbox()
let dialogs = ActionDialogs(blitter: blitter, root: root, router: router)
let log = MessageLog(program: "dtaction", environment: environment)
/// Set when there is nothing more to wait for but the open windows.
var status: Int32?

func refuse(_ text: String, title: String) {
    log.log(.error, text)
    dialogs.report(text, action: title)
    status = 255
}

func invoke() {
    if let directory = arguments.directory, chdir(directory) != 0 {
        return refuse("\(directory): \(String(cString: strerror(errno)))", title: action)
    }
    let invoker = ActionInvoker(database: .load(environment: environment), environment: environment,
                                interface: dialogs, log: log, deliver: mailbox.post)
    var options = ActionInvoker.Options()
    options.directory = FileManager.default.currentDirectoryPath
    options.host = arguments.host
    options.terminalOptions = (arguments.terminalOptions ?? "").split(separator: " ").map(String.init)
    invoker.invoke(action, arguments.files.map { .file($0) }, options: options, completion: { result in
        status = result.errors.isEmpty && !result.isCanceled ? 0 : 1
    })
}

switch arguments.user.map({ OtherUser.become($0, arguments, environment: &environment) }) ?? .done {
case .done: invoke()
case .failed(let text): refuse(text, title: "Action Invoker - Unknown User")
case .command(let plan):
    do {
        let child = try CommandLauncher(environment: environment).launch(plan, log: log)
        Thread.detachNewThread {
            var ended: Int32 = 0
            while waitpid(child, &ended, 0) < 0, errno == EINTR {}
            let isFine = ended == 0
            mailbox.post { status = isFine ? 0 : 1 }
        }
    } catch { refuse("\(error)", title: action) }
}

while status == nil || !dialogs.isEmpty {
    while XPending(display) > 0 {
        var event = XEvent()
        XNextEvent(display, &event)
        _ = router.route(&event)
    }
    mailbox.drain()
    XFlush(display)
    guard status == nil || !dialogs.isEmpty, XPending(display) == 0 else { continue }
    var entries = [pollfd(fd: XConnectionNumber(display), events: Int16(POLLIN), revents: 0)]
    if let descriptor = mailbox.fileDescriptor { entries.append(pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)) }
    _ = poll(&entries, nfds_t(entries.count), -1)
}
XCloseDisplay(display)
exit(status ?? 0)
