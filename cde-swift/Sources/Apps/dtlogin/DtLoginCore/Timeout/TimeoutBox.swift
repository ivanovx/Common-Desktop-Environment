#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Dispatch

final class TimeoutBox<T>: @unchecked Sendable {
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
