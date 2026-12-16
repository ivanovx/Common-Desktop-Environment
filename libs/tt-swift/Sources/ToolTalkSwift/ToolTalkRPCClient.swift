import Foundation

/// Persistent ONC RPC v2 client over the same AF_UNIX stream transport used by
/// CDE's `clnt_vc`/`svcfd_create` local ToolTalk connections.
public final class ToolTalkRPCClient {
    private let descriptor: Int32
    private let program: UInt32
    private let version: UInt32
    private let authentication: ToolTalkRPCAuthentication
    private let lock = NSLock()
    private var nextTransactionID = UInt32.random(in: 1...UInt32.max)

    public init(socketPath: String, program: UInt32, version: UInt32 = 4,
                authentication: ToolTalkRPCAuthentication = .none) throws {
        descriptor = try UnixSocket.connect(path: socketPath)
        self.program = program
        self.version = version
        self.authentication = authentication
    }

    public convenience init(sessionID: String, program: UInt32, version: UInt32 = 4,
                            authentication: ToolTalkRPCAuthentication = .none) throws {
        try self.init(socketPath: ToolTalkLegacySocketAddress.path(sessionID: sessionID),
                      program: program, version: version, authentication: authentication)
    }

    /// Connects using the address string published by legacy ttsession. The
    /// caller supplies the session's configured authentication material.
    public convenience init(sessionAddress: String, sessionID: String,
                            authentication: ToolTalkRPCAuthentication = .none) throws {
        let address = try ToolTalkLegacySocketAddress.parse(sessionAddress)
        try self.init(socketPath: ToolTalkLegacySocketAddress.path(sessionID: sessionID),
                      program: address.program, version: address.rpcVersion,
                      authentication: authentication)
    }

    deinit { _ = close(descriptor) }

    /// Sends XDR-encoded procedure arguments and returns the raw XDR result.
    /// The caller owns procedure-specific argument/result encoding.
    public func call(_ procedure: ToolTalkRPCProcedure, arguments: Data = Data()) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        let xid = nextTransactionID
        nextTransactionID &+= 1
        let credential = authentication.callFields()
        var writer = ToolTalkXDRWriter()
        writer.writeCallHeader(ToolTalkRPCCall(transactionID: xid, program: program,
                                                version: version, procedure: procedure.rawValue,
                                                credentialFlavor: credential.flavor,
                                                credential: credential.credential))
        var body = writer.data
        if let cookie = credential.cookie {
            var authWriter = ToolTalkXDRWriter()
            authWriter.writeToolTalkBytes(cookie)
            body.append(authWriter.data)
        }
        body.append(arguments)
        try UnixSocket.writeAll(descriptor, ToolTalkRPCRecord.frame(body))
        let reply = try UnixSocket.readRPCRecord(descriptor)
        return try ToolTalkRPCRecord.decodeSuccessReply(reply, expectedTransactionID: xid)
    }
}
