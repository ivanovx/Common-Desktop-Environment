import DtLoginCore
import DtPanelCore

struct LoginUser: Equatable {
    var name: String
    var isRoot = false
    var picture: OpaquePointer?
}
