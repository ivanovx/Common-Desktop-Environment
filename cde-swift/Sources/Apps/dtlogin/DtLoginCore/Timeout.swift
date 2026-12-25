// Замества sigsetjmp/siglongjmp + alarm() от reset.c и server.c.
//
// В C блокиращо извикване (XOpenDisplay, XSync...) се прекъсваше със SIGALRM и
// siglongjmp извън Xlib. Swift няма siglongjmp, затова операцията тече в
// работна нишка, а извикващият чака най-много `seconds`.
//
// ВНИМАНИЕ: нишката не може да се прекрати. При изтекло време тя остава
// блокирана, докато операцията не приключи сама; ако върне резултат след това,
// `onLateResult` се вика, за да се освободи (напр. да се затвори връзката).
// Правилното дългосрочно решение е libxcb с poll() върху дескриптора,
// което не се нуждае нито от сигнали, нито от изоставени нишки.

// Нишката е pthread, а не libdispatch: процесът за дисплея е fork() без exec, а
// опашките на libdispatch не работят в такова дете, ако родителят вече ги е ползвал.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Dispatch

private final class ThreadBody {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
}

/// Пуска `body` в отделна самостоятелна нишка; ако нишка не може да се създаде,
/// го изпълнява на място.
func startDetachedThread(_ body: @escaping () -> Void) {
    let box = Unmanaged.passRetained(ThreadBody(body))
    #if os(Linux)
    var thread = pthread_t()
    #else
    var thread: pthread_t?   // a pointer on the BSDs
    #endif
    let rc = pthread_create(&thread, nil, { argument in
        // Сигналите остават за главната нишка, за да прекъсват нейния poll().
        var all = sigset_t()
        sigfillset(&all)
        pthread_sigmask(SIG_BLOCK, &all, nil)
        Unmanaged<ThreadBody>.fromOpaque(argument!).takeRetainedValue().run()
        return nil
    }, box.toOpaque())
    if rc == 0 {
        #if os(Linux)
        pthread_detach(thread)
        #else
        if let thread { pthread_detach(thread) }
        #endif
    } else {
        box.takeRetainedValue().run()
    }
}

public enum TimedResult<T> {
    case completed(T)
    case timedOut
}

private final class TimeoutBox<T>: @unchecked Sendable {
    private let lock = DispatchQueue(label: "dtlogin.timeout")
    private var value: T?
    private var abandoned = false
    let done = DispatchSemaphore(value: 0)

    /// Вика се от работната нишка.
    func finish(_ v: T, late: (T) -> Void) {
        var isLate = false
        lock.sync {
            if abandoned { isLate = true } else { value = v }
        }
        if isLate { late(v) } else { done.signal() }
    }

    func take() -> T? { lock.sync { value } }

    /// Отказва се от резултата; ако междувременно е пристигнал, връща го.
    func abandon() -> T? {
        lock.sync {
            if let v = value { return v }
            abandoned = true
            return nil
        }
    }
}

/// seconds <= 0 значи без ограничение (като alarm(0)): body се изпълнява директно.
public func runWithTimeout<T>(
    seconds: Double,
    onLateResult: @escaping (T) -> Void = { _ in },
    _ body: @escaping () -> T
) -> TimedResult<T> {
    guard seconds > 0 else { return .completed(body()) }

    let box = TimeoutBox<T>()
    startDetachedThread {
        box.finish(body(), late: onLateResult)
    }
    let wait = DispatchTime.now() + .milliseconds(Int(seconds * 1000))
    if box.done.wait(timeout: wait) == .success, let v = box.take() { return .completed(v) }
    if let v = box.abandon() { return .completed(v) }
    return .timedOut
}
