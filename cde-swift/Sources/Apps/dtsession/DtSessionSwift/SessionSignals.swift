import CDEWork
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// The signals of the session manager, on one thread that sleeps until
/// one comes.
enum SessionSignals {
    /// For SIGTERM, SIGINT and SIGHUP. Set before the first program starts.
    nonisolated(unsafe) static var endSession: () -> Void = {}

    /// Watches from the first use on.
    static let start: Void = {
        _ = SignalWatcher([SIGCHLD, SIGINT, SIGTERM, SIGHUP], on: SerialLoop()) { number in
            if number == SIGCHLD { SessionChild.collect() } else { BackgroundWork.dedicated { endSession() } }
        }
    }()
}
