import MotifGraphics
import DtwmCore
import EDSWork
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// The signals that end the window manager, and SIGCHLD to collect the
/// children, without blocking the event loop.
final class SignalCoordinator {
    private let signals: SignalWatcher

    init(managers: [WindowManager]) {
        signals = SignalWatcher([SIGINT, SIGTERM, SIGHUP, SIGQUIT, SIGCHLD], on: SerialLoop()) { number in
            if number == SIGCHLD {
                while waitpid(-1, nil, WNOHANG) > 0 {}
            } else {
                managers.forEach { $0.requestSignalShutdown() }
            }
        }
    }
}
