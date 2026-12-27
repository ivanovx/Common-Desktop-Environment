import MotifGraphics
import DtwmCore
import Dispatch
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// The signals that end the window manager, and SIGCHLD to collect the
/// children, without blocking the event loop.
final class SignalCoordinator {
    private let sources: [DispatchSourceSignal]

    init(managers: [WindowManager]) {
        // Not a global queue: see BackgroundWork.
        let queue = DispatchQueue(label: "dtwm.signals", qos: .userInitiated)
        func source(_ number: Int32, _ handler: @escaping () -> Void) -> DispatchSourceSignal {
            let source = DispatchSource.makeSignalSource(signal: number, queue: queue)
            source.setEventHandler(handler: handler)
            source.resume()
            return source
        }
        sources = [SIGINT, SIGTERM, SIGHUP, SIGQUIT].map { number in
            _ = signal(number, SIG_IGN)
            return source(number) { managers.forEach { $0.requestSignalShutdown() } }
        } + [source(SIGCHLD) {
            var status: Int32 = 0
            while waitpid(-1, &status, WNOHANG) > 0 {}
        }]
    }
}
