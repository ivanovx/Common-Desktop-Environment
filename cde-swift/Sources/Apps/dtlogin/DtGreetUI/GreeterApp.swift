// dtgreet: екранът за вход (vgmain.c, vgcallback.c).
//
// Говори с dtlogin през stdin и stdout (GreeterProtocol.swift) и се настройва от
// средата (GreeterVariable). Изходният му код е изборът на потребителя (Notify).
// Сам не пуска никого: паролата я проверява dtlogin.

import CLogin
import DtLoginCore
import Foundation
import MotifX11
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Паролата минава през този процес: без core файл и без достъп за другите
/// процеси на същия потребител.
func protectMemory() {
    var none = rlimit(rlim_cur: 0, rlim_max: 0)
    #if os(Linux)
    setrlimit(__rlimit_resource_t(UInt32(4)), &none)   // RLIMIT_CORE
    #else
    setrlimit(RLIMIT_CORE, &none)
    #endif
    typealias Control = @convention(c) (Int32, UInt, UInt, UInt, UInt) -> Int32
    if let symbol = dlsym(nil, "prctl") {
        _ = unsafeBitCast(symbol, to: Control.self)(4, 0, 0, 0, 0)   // PR_SET_DUMPABLE
    }
    cde_deny_tracing()
}

/// `-render файл.png [-size ШxВ]`: екранът без X сървър.
struct RenderRequest: Equatable {
    var path: String
    var width = 1024, height = 768

    init?(_ arguments: [String]) {
        guard let i = arguments.firstIndex(of: "-render"), i + 1 < arguments.count else { return nil }
        path = arguments[i + 1]
        if let j = arguments.firstIndex(of: "-size"), j + 1 < arguments.count {
            let parts = arguments[j + 1].split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2, parts.allSatisfy({ (320...16384).contains($0) }) else { return nil }
            (width, height) = (parts[0], parts[1])
        }
    }
}

public final class GreeterApp {
    private var conversation = GreeterConversation()
    private let dialog: LoginDialog
    private var exitCode: Int32?

    static func options(_ environment: [String: String]) -> LoginDialogOptions {
        func flag(_ name: String) -> Bool { environment[name] == "True" }
        var options = LoginDialogOptions()
        options.title = environment[GreeterVariable.greeting] ?? "Common Desktop Environment (\(LocalHost.name))"
        options.isLocal = environment[GreeterVariable.location] != "remote"
        options.allowShutdown = flag(GreeterVariable.allowShutdown)
        let sessions = SessionChoice.decode(environment[GreeterVariable.sessions] ?? "")
        if !sessions.isEmpty { options.sessions = sessions }
        if flag(GreeterVariable.showLanguage) {
            options.languages = (environment[GreeterVariable.languageList] ?? "").split(separator: " ").map(String.init)
            options.language = environment["LANG"] ?? ""
        }
        if flag(GreeterVariable.showUsers) { options.users = UserDirectory.all() }
        return options
    }

    init(dialog: LoginDialog) {
        self.dialog = dialog
        dialog.perform = { [unowned self] in perform($0) }
    }

    public static func main(_ arguments: [String]) -> Int32 {
        if arguments.contains(BackgroundStore.exportOption) { return Background.export() }
        let environment = ProcessInfo.processInfo.environment
        let app = GreeterApp(dialog: LoginDialog(options(environment)))
        let background = Background.stored(in: environment[GreeterVariable.background])
        if arguments.contains("-render") {
            guard let request = RenderRequest(arguments) else { return 1 }
            return render(app.dialog, background: background, width: request.width, height: request.height,
                          to: request.path) ? 0 : 1
        }
        return app.run(environment, background)
    }

    private func run(_ environment: [String: String], _ background: Background) -> Int32 {
        protectMemory()
        signal(SIGPIPE, SIG_IGN)
        guard let display = ScreenWindow.openDisplay() else { return Int32(Notify.abort) }
        let window = ScreenWindow(display: display, dialog: dialog, background: background,
                                  preferredMonitor: environment[GreeterVariable.preferredScreen].flatMap(Int.init) ?? 0)
        do {
            try window.grab(server: environment[GreeterVariable.grabServer] == "True",
                            seconds: environment[GreeterVariable.grabTimeout].flatMap(Int.init) ?? 3)
        } catch {
            FileHandle.standardError.write(Data("dtgreet: cannot grab the keyboard\n".utf8))
            return Int32(Notify.restart)
        }
        window.scheduler.schedule("cursor", after: 0.6, repeating: true) { [dialog] in dialog.cursorVisible.toggle() }

        let requests = X11EventLoop.Source(fileDescriptor: 0) { [unowned self] in
            guard let packet = GreeterWire.readPacket(fd: 0), let request = GreeterWire.decodeRequest(packet) else {
                exitCode = exitCode ?? Int32(Notify.abort)   // dtlogin го няма
                return false
            }
            apply(conversation.receive(request))
            return true
        }
        window.run(sources: [requests]) { exitCode == nil }
        window.close()
        return exitCode ?? Int32(Notify.abort)
    }

    private func perform(_ action: LoginDialog.Action) {
        switch action {
        case .submit(let login, let password): apply(conversation.submit(login: login, password: password))
        case .clear: apply(conversation.clear())
        case .language(let name): apply(conversation.choose(language: name))
        case .restartServer: exitCode = Int32(Notify.restart)
        case .disconnect: exitCode = Int32(Notify.abortDisplay)
        case .shutdown: exitCode = Int32(Notify.shutdown)
        case .reboot: exitCode = Int32(Notify.reboot)
        }
    }

    private func apply(_ effects: [GreeterConversation.Effect]) {
        for effect in effects {
            switch effect {
            case .send(let response): GreeterWire.write(GreeterWire.encode(response), to: 1)
            case .focusLogin: dialog.focusLogin()
            case .focusPassword: dialog.focusPassword()
            case .clearPassword: dialog.clearPassword()
            case .setLogin(let name): dialog.setLogin(name)
            case .showMessage(let text): dialog.show(text)
            case .prompt(let text, let echo): dialog.setPrompt(text, echo: echo)
            case .passwordExpired: dialog.show("Your password has expired.")
            case .badHostname: dialog.show("The host name is not valid.")
            case .reload: exitCode = Int32(Notify.langChange)
            case .finish: exitCode = Int32(dialog.session.code)
            }
        }
        dialog.isBusy = conversation.isBusy
    }
}
