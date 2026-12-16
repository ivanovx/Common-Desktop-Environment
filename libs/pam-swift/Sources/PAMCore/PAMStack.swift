import Foundation

public struct PAMStack {
    public let service: String
    public let entries: [PAMConfigEntry]
    public let resolver: PAMModuleResolving

    public init(service: String, entries: [PAMConfigEntry], resolver: PAMModuleResolving) {
        self.service = service; self.entries = entries; self.resolver = resolver
    }

    public func run(_ operation: PAMOperation, flags: Int32 = 0,
                    in transaction: PAMTransaction) -> PAMStatus {
        let stackEntries = PAMConfigurationParser.entries(for: service, type: operation.moduleType, in: entries)
        guard !stackEntries.isEmpty else { return operation.defaultFailure }

        var firstOptionalFailure: PAMStatus?
        var firstRequiredFailure: PAMStatus?
        var hadSuccess = false

        var index = 0
        while index < stackEntries.count {
            let entry = stackEntries[index]
            index += 1
            let status: PAMStatus
            do {
                status = try resolver.module(for: entry).invoke(operation, flags: flags,
                                                                in: transaction, arguments: entry.arguments)
            } catch let error as PAMStatus {
                status = error
            } catch {
                status = .openError
            }

            if case .extended(let actions, let fallback) = entry.control {
                switch actions[status.rawValue] ?? fallback {
                case .ok: if status == .success { hadSuccess = true }
                          else if firstRequiredFailure == nil { firstRequiredFailure = status }
                case .done:
                    if status == .success {
                        if firstRequiredFailure == nil { return .success }
                    } else if firstRequiredFailure == nil { firstRequiredFailure = status }
                case .bad: if firstRequiredFailure == nil { firstRequiredFailure = status }
                case .die: return status
                case .ignore: break
                case .reset:
                    firstOptionalFailure = nil
                    firstRequiredFailure = nil
                    hadSuccess = false
                case .jump(let count): index = min(stackEntries.count, index + count)
                }
                continue
            }

            switch status {
            case .ignore:
                continue
            case .success:
                hadSuccess = true
                let sufficientStopsStack = operation != .setCredentials
                    && operation != .preliminaryPasswordChange
                if entry.control == .sufficient && sufficientStopsStack
                    && firstRequiredFailure == nil { return .success }
            default:
                switch entry.control {
                case .requisite: return status
                case .required:
                    if firstRequiredFailure == nil { firstRequiredFailure = status }
                case .sufficient, .optional:
                    if firstOptionalFailure == nil { firstOptionalFailure = status }
                case .extended: break // Evaluated above for every PAM return code.
                }
            }
        }

        if let firstRequiredFailure { return firstRequiredFailure }
        if hadSuccess { return .success }
        return firstOptionalFailure ?? operation.defaultFailure
    }

    public func changeAuthToken(in transaction: PAMTransaction, flags: Int32 = 0) -> PAMStatus {
        guard flags & (PAMFlags.preliminaryPasswordCheck | PAMFlags.updateAuthToken) == 0 else {
            return .symbolError
        }
        let preliminary = run(.preliminaryPasswordChange,
                              flags: flags | PAMFlags.preliminaryPasswordCheck, in: transaction)
        guard preliminary == .success else { return preliminary }
        return run(.updatePassword, flags: flags | PAMFlags.updateAuthToken, in: transaction)
    }
}
