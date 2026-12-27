import CSM
import CICE
import Foundation

final class SessionCallbacks {
    let save: () -> Bool
    let die: () -> Void
    let saveComplete: () -> Void
    let shutdownCancelled: () -> Void

    init(save: @escaping () -> Bool, die: @escaping () -> Void,
         saveComplete: @escaping () -> Void, shutdownCancelled: @escaping () -> Void) {
        self.save = save
        self.die = die
        self.saveComplete = saveComplete
        self.shutdownCancelled = shutdownCancelled
    }

    static func from(_ data: SmPointer?) -> SessionCallbacks? {
        data.map { Unmanaged<SessionCallbacks>.fromOpaque($0).takeUnretainedValue() }
    }
}
