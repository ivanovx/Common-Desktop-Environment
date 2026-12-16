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

        for entry in stackEntries {
            let status: PAMStatus
            do {
                status = try resolver.module(for: entry).invoke(operation, flags: flags,
                                                                in: transaction, arguments: entry.arguments)
            } catch let error as PAMStatus {
                status = error
            } catch {
                status = .openError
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
                if entry.control == .requisite { return status }
                if entry.control == .required {
                    if firstRequiredFailure == nil { firstRequiredFailure = status }
                } else if firstOptionalFailure == nil { firstOptionalFailure = status }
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
