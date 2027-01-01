#if canImport(Glibc)
import Glibc
#endif

/// Threads that end with their work.
public enum WorkerThread {
    private final class Body {
        let run: () -> Void

        init(_ run: @escaping () -> Void) { self.run = run }
    }

    /// Runs `body` on a thread of its own, or here when there can be no
    /// more threads. Signals are left to the other threads: they interrupt
    /// the poll() of the main one.
    ///
    /// A pthread and not libdispatch, whose queues do not work in a child
    /// made by fork() without exec, as dtlogin makes them.
    public static func start(_ body: @escaping () -> Void) {
        let box = Unmanaged.passRetained(Body(body))
        #if os(Linux)
        var thread = pthread_t()
        #else
        var thread: pthread_t?   // a pointer on the BSDs
        #endif
        let result = pthread_create(&thread, nil, { argument in
            var all = sigset_t()
            sigfillset(&all)
            pthread_sigmask(SIG_BLOCK, &all, nil)
            Unmanaged<Body>.fromOpaque(argument!).takeRetainedValue().run()
            return nil
        }, box.toOpaque())
        guard result == 0 else { return box.takeRetainedValue().run() }
        #if os(Linux)
        pthread_detach(thread)
        #else
        if let thread { pthread_detach(thread) }
        #endif
    }
}
