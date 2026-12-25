// A procid of this process (lib/mp/mp_c_procid.C).

import Foundation
import ToolTalkCore

public final class ClientProcess: @unchecked Sendable {
    public let id: String
    public let pid = getpid()
    public let hostAddress = LocalHost.address
    // Guarded by the client's lock.
    var session: ClientSession
    var isCommitted = false
    var defaultPtype: String?
    var defaultFile: String?
    var joinedFiles: [String] = []
    var declaredPtypes: [String] = []
    var ptypeCallbacks: [TypeCallbackKey: TypeCallbacks] = [:]
    var otypeCallbacks: [TypeCallbackKey: TypeCallbacks] = [:]
    weak var unvoted: TtClientMessage?
    private var channel: StreamSocket?
    private var channelIsDead = false

    var ref: TtProcID { TtProcID(id: id, pid: pid, hostAddress: hostAddress) }

    /// Allocates the procid and opens its signalling channel.
    init(session: ClientSession, startToken: String?) throws {
        self.session = session
        let key = try session.call(.allocProcidKey) { try $0.ttString() }
        guard let key, !key.isEmpty else { throw TtStatus.errInternal }
        id = key + " " + (session.address ?? "")
        do { try openChannel(startToken: startToken) } catch { throw TtStatus.errProcid }
    }

    /// The server connects back to us and then writes a byte whenever
    /// messages are waiting; that descriptor is what `tt_fd` hands out.
    func openChannel(startToken: String? = nil) throws {
        let listener = try ListeningSocket.tcp()
        try session.status(.setFdChannel) { w in
            w.pointer(ref) { $1.encode(to: &$0) }
            w.int(Int32(listener.port))
            w.ttString(startToken)
        }.orThrow()
        guard let accepted = listener.accept(timeout: 30_000) else { throw TtStatus.errNoMP }
        channel = accepted
        channelIsDead = false
    }

    var fileDescriptor: Int32? { channel?.fd }

    /// Takes the byte announcing messages, if it has arrived.
    func clearSignal() {
        guard let channel, !channelIsDead else { return }
        var entry = pollfd(fd: channel.fd, events: Int16(POLLIN), revents: 0)
        if poll(&entry, 1, 0) > 0 { _ = try? channel.read(exactly: 1) }
    }

    /// A closed descriptor is readable for ever and would keep the
    /// application's main loop spinning: put a silent socket in its place.
    func silenceChannel() {
        guard let channel, !channelIsDead else { return }
        channelIsDead = true
        if let quiet = try? ListeningSocket.tcp(loopbackOnly: true) { _ = dup2(quiet.fd, channel.fd) }
    }

    func isHandling(_ message: TtMessage) -> Bool { message.handler?.id == id }

    /// Is an answer from this procid expected (`processing`)?
    func isProcessing(_ message: TtMessage) -> Bool {
        if message.state.isFinal { return false }
        return message.handler == nil ? message.messageClass == .offer : isHandling(message)
    }
}

struct TypeCallbackKey: Hashable { var type: String; var opnum: Int32 }

final class TypeCallbacks {
    var callbacks: [TtMessageCallback] = []
    var userData: Any?
}

public enum TtCallbackAction: Int32, Sendable { case proceed = 0, processed = 1 }

public typealias TtMessageCallback = (TtClientMessage, TtClientPattern?) -> TtCallbackAction
