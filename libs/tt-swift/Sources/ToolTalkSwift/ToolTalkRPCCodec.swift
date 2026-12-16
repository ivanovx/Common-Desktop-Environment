import Foundation

/// Decoded argument layouts for the fixed ToolTalk RPC v4 procedure table.
/// Nested `_Tt_message`, `_Tt_pattern`, and `_Tt_msg_context` values use the
/// legacy object's own XDR codec; until that object codec is selected, their
/// bytes are retained verbatim as a terminal XDR tail (never reinterpreted as
/// a string or integer).
public enum ToolTalkRPCArguments: Sendable {
    case empty
    case procID(ToolTalkProcID)
    case procIDAndString(ToolTalkProcID, String?)
    case file(ToolTalkProcID, String?)
    case fdChannel(ToolTalkFDChannelArguments)
    case property(name: String?, value: String?, number: Int32)
    case object(Data)
    case update(state: Int32, object: Data)
    case procIDAndObject(ToolTalkProcID, Data)
    case context(ToolTalkProcID, Data)
    case objectAndClearSignal(Data, Int32)
    case otype(base: String?, derived: String?, first: Int32, second: Int32)
    case types(String?)
}

public struct ToolTalkRPCValueResult: Equatable, Sendable {
    public let status: Int32
    public let stringValue: String?
    public let integerValue: Int32
    /// Exact XDR bytes for nested ToolTalk list/message objects whose
    /// versioned object codec is handled by the service layer.
    public let opaqueValue: Data?

    public init(status: Int32, stringValue: String? = nil, integerValue: Int32 = 0,
                opaqueValue: Data? = nil) {
        self.status = status
        self.stringValue = stringValue
        self.integerValue = integerValue
        self.opaqueValue = opaqueValue
    }
}

public enum ToolTalkRPCResultLayout: Sendable {
    case void
    case integer
    case string
    case standardResult
    case dispatchReply
    case messageList
}

/// Per-procedure XDR schemas, taken from `mp_rpc_implement.C` and
/// `mp_xdr_functions.C`. This table covers the complete wire procedure range.
public enum ToolTalkRPCCodec {
    public static func resultLayout(for procedure: ToolTalkRPCProcedure) -> ToolTalkRPCResultLayout {
        switch procedure {
        case .null, .dispatchV2, .dispatchV2WithContext, .messageReadV2,
             .updateMessageV2, .handlerDispatch, .handlerUpdateMessage:
            return .void
        case .dispatch, .dispatchWithContext, .dispatchOnExit:
            return .dispatchReply
        case .allocateProcIDKey, .verifySession:
            return .string
        case .nextMessage:
            return .messageList
        case .getProperty, .propertyCount, .propertyName, .propertyNamesCount,
             .otypeDerivedCount, .otypeDerived, .otypeBase, .otypeIsDerived,
             .otypeObserveCount, .otypeHandleCount, .otypeObserveOperation,
             .otypeHandleOperation, .otypeObserveArgumentCount,
             .otypeHandleArgumentCount, .otypeObserveArgumentMode,
             .otypeHandleArgumentMode, .otypeObserveArgumentType,
             .otypeHandleArgumentType:
            return .standardResult
        default:
            return .integer
        }
    }

    public static func decodeArguments(procedure: ToolTalkRPCProcedure, data: Data) throws -> ToolTalkRPCArguments {
        var r = ToolTalkXDRReader(data: data)
        let value: ToolTalkRPCArguments
        switch procedure {
        case .null, .allocateProcIDKey, .verifySession:
            value = .empty
        case .joinSession, .quitSession, .nextMessage, .closeProcID, .messageReadV2:
            let proc = try readProcID(&r)
            value = .procID(proc)
        case .joinFile, .quitFile:
            value = .file(try readProcID(&r), try r.readToolTalkString())
        case .setFDChannel:
            value = .fdChannel(try ToolTalkFDChannelArguments.decodeXDR(data))
        case .setProperty, .addProperty, .getProperty, .propertyCount,
             .propertyName, .propertyNamesCount, .otypeDerivedCount, .otypeDerived,
             .otypeBase, .otypeIsDerived, .otypeObserveCount, .otypeHandleCount, .otypeObserveOperation,
             .otypeHandleOperation, .otypeObserveArgumentCount,
             .otypeHandleArgumentCount, .otypeObserveArgumentMode,
             .otypeHandleArgumentMode, .otypeObserveArgumentType,
             .otypeHandleArgumentType:
            if procedure == .otypeDerived || procedure == .otypeBase || procedure == .otypeIsDerived ||
                (20...33).contains(procedure.rawValue) {
                let derived = try r.readToolTalkString()
                let base = try r.readToolTalkString()
                value = .otype(base: base, derived: derived, first: try r.readInt32(), second: try r.readInt32())
            } else {
                value = .property(name: try r.readToolTalkString(), value: try r.readToolTalkString(), number: try r.readInt32())
            }
        case .addPattern, .addPatternWithContext:
            let proc = try readProcID(&r)
            value = .procIDAndObject(proc, r.remainingData)
        case .deletePattern:
            value = .procIDAndString(try readProcID(&r), try r.readToolTalkString())
        case .declarePType, .undeclarePType, .existsPType, .unblockPType:
            value = .procIDAndString(try readProcID(&r), try r.readToolTalkString())
        case .updateMessage, .updateMessageV2:
            let state = try r.readInt32()
            value = .update(state: state, object: r.remainingData)
        case .handlerUpdateMessage:
            let state = try r.readInt32()
            value = .update(state: state, object: r.remainingData)
        case .dispatch, .dispatchV2, .dispatchWithContext, .dispatchV2WithContext,
             .handlerDispatch, .dispatchOnExit:
            value = .object(r.remainingData)
        case .joinContext, .quitContext:
            let proc = try readProcID(&r)
            value = .context(proc, r.remainingData)
        case .loadTypes:
            value = .types(try r.readToolTalkString())
        }
        // Most schemas have no unconsumed bytes. Opaque legacy object codecs
        // intentionally own their complete remainder.
        switch value {
        case .object, .update, .procIDAndObject, .context, .objectAndClearSignal: break
        default:
            guard r.remainingData.isEmpty else { throw ToolTalkXDRFailure.invalidValue("trailing bytes in RPC arguments for procedure \(procedure.rawValue)") }
        }
        return value
    }

    public static func encode(_ result: ToolTalkRPCValueResult, layout: ToolTalkRPCResultLayout) -> Data {
        var w = ToolTalkXDRWriter()
        switch layout {
        case .void: break
        case .integer: w.writeInt32(result.integerValue)
        case .string: w.writeToolTalkString(result.stringValue)
        case .standardResult:
            w.writeInt32(result.status); w.writeToolTalkString(result.stringValue); w.writeInt32(result.integerValue)
        case .dispatchReply:
            w.writeInt32(result.status)
            // qmsg_info is a nullable XDR object pointer. The null pointer is
            // represented by the legacy serializer's false discriminant.
            w.writeBool(false)
        case .messageList:
            w.data.append(result.opaqueValue ?? Data())
            w.writeInt32(result.integerValue) // clear_signal follows message-list XDR
        }
        return w.data
    }

    public static func decodeResult(_ data: Data, layout: ToolTalkRPCResultLayout) throws -> ToolTalkRPCValueResult {
        var r = ToolTalkXDRReader(data: data)
        let result: ToolTalkRPCValueResult
        switch layout {
        case .void:
            result = ToolTalkRPCValueResult(status: 0)
        case .integer:
            result = ToolTalkRPCValueResult(status: 0, integerValue: try r.readInt32())
        case .string:
            result = ToolTalkRPCValueResult(status: 0, stringValue: try r.readToolTalkString())
        case .standardResult:
            result = ToolTalkRPCValueResult(status: try r.readInt32(), stringValue: try r.readToolTalkString(), integerValue: try r.readInt32())
        case .dispatchReply:
            let status = try r.readInt32()
            _ = try r.readBool()
            result = ToolTalkRPCValueResult(status: status)
        case .messageList:
            guard data.count >= 4 else { throw ToolTalkXDRFailure.truncated }
            let listBytes = Data(data.dropLast(4))
            guard listBytes.count >= 4 else { throw ToolTalkXDRFailure.truncated }
            var listHeader = ToolTalkXDRReader(data: listBytes)
            let itemCount = try listHeader.readInt32()
            guard itemCount >= 0, itemCount <= 1_000_000 else {
                throw ToolTalkXDRFailure.invalidValue("invalid ToolTalk message-list count")
            }
            var tail = ToolTalkXDRReader(data: Data(data.suffix(4)))
            result = ToolTalkRPCValueResult(status: 0, integerValue: try tail.readInt32(), opaqueValue: listBytes)
            r = ToolTalkXDRReader(data: Data())
        }
        guard r.remainingData.isEmpty else { throw ToolTalkXDRFailure.invalidValue("trailing bytes in RPC result") }
        return result
    }

    private static func readProcID(_ r: inout ToolTalkXDRReader) throws -> ToolTalkProcID {
        guard let id = try r.readToolTalkString() else { throw ToolTalkXDRFailure.invalidValue("null procid identifier") }
        let pid = try r.readInt32()
        guard let host = try r.readToolTalkString() else { throw ToolTalkXDRFailure.invalidValue("null procid host") }
        return ToolTalkProcID(identifier: id, processID: pid, hostAddress: host)
    }
}
