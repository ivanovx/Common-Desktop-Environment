import Foundation

/// Wire models shared by legacy ToolTalk RPC procedures. These follow
/// `mp_procid.C` and `mp_xdr_functions.C` for XDR version 3.
public struct ToolTalkProcID: Equatable, Sendable {
    public let identifier: String
    public let processID: Int32
    public let hostAddress: String

    public init(identifier: String, processID: Int32, hostAddress: String) {
        self.identifier = identifier
        self.processID = processID
        self.hostAddress = hostAddress
    }

    public func encodeXDR() -> Data {
        var writer = ToolTalkXDRWriter()
        writer.writeToolTalkString(identifier)
        writer.writeInt32(processID) // xdr_long is a 32-bit wire integer
        writer.writeToolTalkString(hostAddress)
        return writer.data
    }

    public static func decodeXDR(_ data: Data) throws -> ToolTalkProcID {
        var reader = ToolTalkXDRReader(data: data)
        guard let identifier = try reader.readToolTalkString() else {
            throw ToolTalkXDRFailure.invalidValue("ToolTalk procid has a null identifier")
        }
        let processID = try reader.readInt32()
        guard let hostAddress = try reader.readToolTalkString(), reader.remainingData.isEmpty else {
            throw ToolTalkXDRFailure.invalidValue("invalid ToolTalk procid XDR")
        }
        return ToolTalkProcID(identifier: identifier, processID: processID,
                              hostAddress: hostAddress)
    }
}

public struct ToolTalkFDChannelArguments: Equatable, Sendable {
    public let procID: ToolTalkProcID
    public let port: Int32
    public let startToken: String?

    public init(procID: ToolTalkProcID, port: Int32, startToken: String?) {
        self.procID = procID
        self.port = port
        self.startToken = startToken
    }

    public func encodeXDR() -> Data {
        var data = procID.encodeXDR()
        var writer = ToolTalkXDRWriter()
        writer.writeInt32(port)
        writer.writeToolTalkString(startToken)
        data.append(writer.data)
        return data
    }

    public static func decodeXDR(_ data: Data) throws -> ToolTalkFDChannelArguments {
        var reader = ToolTalkXDRReader(data: data)
        guard let identifier = try reader.readToolTalkString() else {
            throw ToolTalkXDRFailure.invalidValue("FD channel procid has no identifier")
        }
        let processID = try reader.readInt32()
        guard let host = try reader.readToolTalkString() else {
            throw ToolTalkXDRFailure.invalidValue("FD channel procid has no host")
        }
        let procID = ToolTalkProcID(identifier: identifier, processID: processID, hostAddress: host)
        let port = try reader.readInt32()
        let startToken = try reader.readToolTalkString()
        guard reader.remainingData.isEmpty else {
            throw ToolTalkXDRFailure.invalidValue("trailing bytes in FD channel arguments")
        }
        return ToolTalkFDChannelArguments(procID: procID, port: port, startToken: startToken)
    }
}

/// Exact CDE alphabet used by `_tt_base64_encode`, not RFC 4648 Base64.
public enum ToolTalkProcessKey {
    private static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-")

    public static func encode(_ value: UInt64) -> String {
        guard value != 0 else { return "0" }
        var remaining = value
        var result: [Character] = []
        while remaining > 0 {
            result.append(alphabet[Int(remaining & 0x3f)])
            remaining >>= 6
        }
        return String(result.reversed())
    }

    public static func make(sequence: UInt32, serverStartTime: UInt32) -> String {
        "\(encode(UInt64(sequence))).\(encode(UInt64(serverStartTime)))"
    }
}

public final class ToolTalkProcessKeyAllocator: @unchecked Sendable {
    private let lock = NSLock()
    private let serverStartTime: UInt32
    private var nextSequence: UInt32 = 0

    public init(serverStartTime: UInt32 = UInt32(Date().timeIntervalSince1970)) {
        self.serverStartTime = serverStartTime
    }

    /// Matches `_Tt_s_mp::alloc_procid_key()` and its process-local sequence.
    public func next() -> String {
        lock.lock()
        defer { lock.unlock() }
        let sequence = nextSequence
        nextSequence &+= 1
        return ToolTalkProcessKey.make(sequence: sequence, serverStartTime: serverStartTime)
    }
}
