#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: живите транзакции

/// C кодът дава обратно само указател; тук се вижда дали е от жива транзакция.
enum LiveTransactions {
    private struct Weak { unowned(unsafe) let transaction: PAMTransaction }
    private static var table: [UInt: Weak] = [:]
    private static var owned: [UInt: PAMTransaction] = [:]
    private static let mutex: UnsafeMutablePointer<MutexStorage> = {
        let mutex = UnsafeMutablePointer<MutexStorage>.allocate(capacity: 1)
        pthread_mutex_init(mutex, nil)
        return mutex
    }()

    private static func locked<T>(_ body: () -> T) -> T {
        pthread_mutex_lock(mutex)
        defer { pthread_mutex_unlock(mutex) }
        return body()
    }

    private static func key(_ handle: OpaquePointer) -> UInt { UInt(bitPattern: UnsafeRawPointer(handle)) }

    static func add(_ transaction: PAMTransaction) {
        locked { table[key(transaction.handle)] = Weak(transaction: transaction) }
    }

    static func remove(_ transaction: PAMTransaction) {
        locked { _ = table.removeValue(forKey: key(transaction.handle)) }
    }

    static func find(_ handle: OpaquePointer?) -> PAMTransaction? {
        guard let handle else { return nil }
        return locked { table[key(handle)]?.transaction }
    }

    /// Транзакция, започната от C кода: живее до pam_end.
    static func own(_ transaction: PAMTransaction) {
        locked { owned[key(transaction.handle)] = transaction }
    }

    static func disown(_ handle: OpaquePointer) -> PAMTransaction? {
        locked { owned.removeValue(forKey: key(handle)) }
    }
}
