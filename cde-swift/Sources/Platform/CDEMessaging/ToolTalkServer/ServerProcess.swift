import Foundation
import ToolTalkCore

/// `_Tt_s_procid`: one registered client. Every field is guarded by the
/// router's lock.
final class ServerProcess: @unchecked Sendable {
    let procid: TtProcID
    let id: String
    var isActive = false
    var channel: StreamSocket?
    /// A wake-up byte is on the channel and has not been consumed yet.
    var isSignalled = false
    var version: Int32
    var undelivered: [ServerMessage] = []
    /// Messages this client owes an answer to.
    var delivered: [ServerMessage] = []
    var patterns: [ServerPattern] = []
    var declaredPtypes: [String] = []
    var joinedFiles: Set<String> = []
    var onExitMessages: [ServerMessage] = []
    var startToken = ""
    /// Set for the session's own procid, which reacts in place.
    var isInternal = false

    init(_ procid: TtProcID, version: Int32) {
        self.procid = procid
        id = procid.key
        self.version = version
    }
}

/// Launch state of a ptype; it outlives a reload of the type database.
final class PtypeRuntime {
    var queue: [ServerMessage] = []
    var launching = false
    var pid: pid_t = 0
    var startMessage: ServerMessage?
}
