import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// ONC RPC v2 over persistent AF_UNIX connections. Procedure payloads are
/// supplied as XDR by the ToolTalk service layer.
public final class ToolTalkRPCServer {
    public typealias Handler = (ToolTalkRPCCall, Data) throws -> Data
    public typealias TypedHandler = (ToolTalkRPCProcedure, ToolTalkRPCArguments) throws -> ToolTalkRPCValueResult

    public let socketPath: String
    public let program: UInt32
    public let version: UInt32
    private let verificationSessionID: String
    private let authentication: ToolTalkRPCServerAuthentication
    private let handler: Handler
    private let processKeyAllocator: ToolTalkProcessKeyAllocator
    private let listener: Int32

    public init(socketPath: String, sessionID: String, program: UInt32,
                verificationSessionID: String? = nil, version: UInt32 = 4,
                authentication: ToolTalkRPCServerAuthentication = .none,
                handler: @escaping Handler) throws {
        self.socketPath = socketPath
        self.program = program
        self.version = version
        self.verificationSessionID = verificationSessionID ?? sessionID
        self.authentication = authentication
        self.handler = handler
        processKeyAllocator = ToolTalkProcessKeyAllocator()
        listener = try UnixSocket.makeListener(path: socketPath)
    }

    public convenience init(sessionID: String, program: UInt32, version: UInt32 = 4,
                            verificationSessionID: String? = nil,
                            authentication: ToolTalkRPCServerAuthentication = .none,
                            handler: @escaping Handler) throws {
        try self.init(socketPath: ToolTalkLegacySocketAddress.path(sessionID: sessionID),
                      sessionID: sessionID, program: program,
                      verificationSessionID: verificationSessionID,
                      version: version, authentication: authentication,
                      handler: handler)
    }

    /// Typed entry point for implementations that dispatch actual ToolTalk
    /// procedure models. The raw-handler initializer remains for transport
    /// adapters and compatibility during incremental service migration.
    public convenience init(socketPath: String, sessionID: String, program: UInt32,
                            verificationSessionID: String? = nil, version: UInt32 = 4,
                            authentication: ToolTalkRPCServerAuthentication = .none,
                            typedHandler: @escaping TypedHandler) throws {
        try self.init(socketPath: socketPath, sessionID: sessionID, program: program,
                      verificationSessionID: verificationSessionID, version: version,
                      authentication: authentication) { call, payload in
            guard let procedure = ToolTalkRPCProcedure(rawValue: call.procedure) else {
                throw ToolTalkXDRFailure.invalidValue("unknown procedure")
            }
            let arguments = try ToolTalkRPCCodec.decodeArguments(procedure: procedure, data: payload)
            let result = try typedHandler(procedure, arguments)
            return ToolTalkRPCCodec.encode(result, layout: ToolTalkRPCCodec.resultLayout(for: procedure))
        }
    }

    deinit {
        _ = close(listener)
        _ = unlink(socketPath)
    }

    public func run() throws {
        FileHandle.standardError.write(Data("ttsession-swift: ONC RPC socket \(socketPath), program \(program)\n".utf8))
        while true {
            let client = accept(listener, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                throw ToolTalkError.connectionFailed(String(cString: strerror(errno)))
            }
            UnixSocket.setSendTimeout(client)
            Thread.detachNewThread { [self] in serve(client) }
        }
    }

    private func serve(_ descriptor: Int32) {
        defer {
            _ = shutdown(descriptor, Int32(SHUT_RDWR))
            _ = close(descriptor)
        }
        while true {
            do {
                let record = try UnixSocket.readRPCRecord(descriptor)
                var reader = ToolTalkXDRReader(data: record)
                let call = try reader.readCallHeader()
                let result = try reply(for: call, arguments: reader.remainingData)
                try UnixSocket.writeAll(descriptor, result)
            } catch let error as ToolTalkError {
                if case .connectionFailed = error { return }
                FileHandle.standardError.write(Data("ttsession-swift: rejected RPC record: \(error.localizedDescription)\n".utf8))
                return
            } catch {
                FileHandle.standardError.write(Data("ttsession-swift: RPC connection failed: \(error.localizedDescription)\n".utf8))
                return
            }
        }
    }

    private func reply(for call: ToolTalkRPCCall, arguments: Data) throws -> Data {
        guard call.program == program else {
            return ToolTalkRPCRecord.acceptedErrorReply(
                transactionID: call.transactionID, status: .programUnavailable
            )
        }
        guard call.version == version else {
            return ToolTalkRPCRecord.acceptedErrorReply(transactionID: call.transactionID,
                                                        status: .programVersionMismatch,
                                                        lowVersion: version,
                                                        highVersion: version) // PROG_MISMATCH
        }
        let procedureArguments: Data
        do {
            procedureArguments = try authorizedArguments(call: call, arguments: arguments)
        } catch {
            return ToolTalkRPCRecord.deniedAuthReply(transactionID: call.transactionID, authStatus: 1)
        }
        if call.procedure == ToolTalkRPCProcedure.null.rawValue {
            guard procedureArguments.isEmpty else {
                return ToolTalkRPCRecord.acceptedErrorReply(
                    transactionID: call.transactionID, status: .garbageArguments
                )
            }
            return ToolTalkRPCRecord.successReply(transactionID: call.transactionID)
        }
        if call.procedure == ToolTalkRPCProcedure.verifySession.rawValue {
            guard procedureArguments.isEmpty else {
                return ToolTalkRPCRecord.acceptedErrorReply(
                    transactionID: call.transactionID, status: .garbageArguments
                )
            }
            var result = ToolTalkXDRWriter()
            result.writeToolTalkString(verificationSessionID)
            return ToolTalkRPCRecord.successReply(transactionID: call.transactionID, payload: result.data)
        }
        if call.procedure == ToolTalkRPCProcedure.allocateProcIDKey.rawValue {
            guard procedureArguments.isEmpty else {
                return ToolTalkRPCRecord.acceptedErrorReply(
                    transactionID: call.transactionID, status: .garbageArguments
                )
            }
            var result = ToolTalkXDRWriter()
            result.writeToolTalkString(processKeyAllocator.next())
            return ToolTalkRPCRecord.successReply(transactionID: call.transactionID, payload: result.data)
        }
        guard ToolTalkRPCProcedure(rawValue: call.procedure) != nil else {
            return ToolTalkRPCRecord.acceptedErrorReply(
                transactionID: call.transactionID, status: .procedureUnavailable
            )
        }
        do {
            guard let procedure = ToolTalkRPCProcedure(rawValue: call.procedure) else {
                return ToolTalkRPCRecord.acceptedErrorReply(transactionID: call.transactionID,
                                                            status: .procedureUnavailable)
            }
            // Validate every argument envelope before allowing any service
            // handler to run, so malformed lengths/trailing data map to
            // GARBAGE_ARGS rather than reaching application logic.
            _ = try ToolTalkRPCCodec.decodeArguments(procedure: procedure, data: procedureArguments)
            return ToolTalkRPCRecord.successReply(
                transactionID: call.transactionID,
                payload: try handler(call, procedureArguments)
            )
        } catch is ToolTalkXDRFailure {
            return ToolTalkRPCRecord.acceptedErrorReply(
                transactionID: call.transactionID, status: .garbageArguments
            )
        } catch {
            return ToolTalkRPCRecord.acceptedErrorReply(
                transactionID: call.transactionID, status: .systemError
            )
        }
    }

    private func authorizedArguments(call: ToolTalkRPCCall, arguments: Data) throws -> Data {
        switch authentication {
        case .none:
            guard call.credentialFlavor == 0, call.credential.isEmpty,
                  call.verifierFlavor == 0, call.verifier.isEmpty else {
                throw ToolTalkError.protocolError("unexpected RPC credentials")
            }
            return arguments
        case .unix(let expectedUID):
            guard call.credentialFlavor == 1, call.verifierFlavor == 0,
                  call.verifier.isEmpty else {
                throw ToolTalkError.protocolError("RPC AUTH_SYS credentials required")
            }
            var credential = ToolTalkXDRReader(data: call.credential)
            _ = try credential.readUInt32() // stamp
            _ = try credential.readString(maximumLength: 255) // machine name
            let uid = try credential.readUInt32()
            _ = try credential.readUInt32() // primary gid
            let groupCount = try credential.readUInt32()
            guard groupCount <= 16, uid == expectedUID else {
                throw ToolTalkError.protocolError("RPC AUTH_SYS uid/groups rejected")
            }
            for _ in 0..<groupCount { _ = try credential.readUInt32() }
            guard credential.remainingData.isEmpty else {
                throw ToolTalkError.protocolError("trailing bytes in RPC AUTH_SYS credentials")
            }
            return arguments
        case .iceAuth(let expectedCookie):
            guard call.credentialFlavor == 0, call.credential.isEmpty,
                  call.verifierFlavor == 0, call.verifier.isEmpty else {
                throw ToolTalkError.protocolError("ToolTalk ICEAUTH requires AUTH_NONE RPC credentials")
            }
            var reader = ToolTalkXDRReader(data: arguments)
            guard let cookie = try reader.readToolTalkBytes(),
                  constantTimeEqual(cookie, expectedCookie) else {
                throw ToolTalkError.protocolError("ToolTalk ICEAUTH cookie rejected")
            }
            return reader.remainingData
        }
    }

    private func constantTimeEqual(_ left: Data, _ right: Data) -> Bool {
        let leftBytes = Array(left), rightBytes = Array(right)
        var difference = UInt64(leftBytes.count ^ rightBytes.count)
        for index in 0..<max(leftBytes.count, rightBytes.count) {
            let a = index < leftBytes.count ? leftBytes[index] : 0
            let b = index < rightBytes.count ? rightBytes[index] : 0
            difference |= UInt64(a ^ b)
        }
        return difference == 0
    }
}
