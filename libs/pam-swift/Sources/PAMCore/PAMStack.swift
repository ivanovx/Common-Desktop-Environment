/// Изпълнява един стек по правилата на Linux-PAM (`_pam_dispatch_aux`).
struct PAMStack {
    enum Impression { case undefined, positive, negative }

    let entries: [PAMConfigEntry]
    let resolver: PAMModuleResolving

    /// `chain` са отговорите на модулите от първата фаза (authenticate,
    /// open_session, предварителната проверка на паролата). Втората фаза избира
    /// действията по тях и така минава през същите модули.
    func run(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
             chain: inout [PAMStatus?]) -> PAMStatus {
        guard !entries.isEmpty else { return .permissionDenied }
        if operation.chain == .records || chain.count != entries.count {
            chain = [PAMStatus?](repeating: nil, count: entries.count)
        }

        var impression = Impression.undefined
        var status = PAMStatus.permissionDenied
        var entryStates: [Int: (Impression, PAMStatus)] = [0: (impression, status)]
        var level = 0
        var index = 0

        func accept(_ result: PAMStatus, recorded: PAMStatus) {
            guard impression == .undefined || (impression == .positive && status == .success) else { return }
            if result != .ignore || recorded == result {
                impression = .positive
                status = result
            }
        }

        while index < entries.count {
            let entry = entries[index]
            if entry.level > level {
                for nested in (level + 1)...entry.level { entryStates[nested] = (impression, status) }
            }
            level = entry.level

            var result = invoke(entry, operation, flags: flags, in: transaction)
            let recorded: PAMStatus
            var action: PAMControlAction
            switch operation.chain {
            case .records:
                chain[index] = result
                recorded = result
                action = entry.control.action(for: result)
            case .own:
                recorded = result
                action = entry.control.action(for: result)
            case .follows:
                recorded = chain[index] ?? result
                action = entry.control.action(for: recorded)
            case .mustFollow:
                if let first = chain[index] {
                    recorded = first
                    action = entry.control.action(for: first)
                } else {
                    result = .permissionDenied
                    recorded = result
                    action = .bad
                }
            }
            index += 1

            var decided = false
            switch action {
            case .ignore:
                break
            case .ok:
                accept(result, recorded: recorded)
            case .done:
                accept(result, recorded: recorded)
                decided = impression == .positive
            case .bad, .die:
                if impression != .negative {
                    impression = .negative
                    status = recorded == .ignore && result != .ignore ? .permissionDenied : result
                }
                decided = action == .die
            case .reset:
                (impression, status) = entryStates[level] ?? (.undefined, .permissionDenied)
            case .jump(var count):
                if operation.chain == .follows || operation.chain == .mustFollow {
                    accept(result, recorded: recorded)
                }
                // Цял substack се прескача като един модул.
                while count > 0, index < entries.count, entries[index].level >= level {
                    repeat { index += 1 } while index < entries.count && entries[index].level > level
                    count -= 1
                }
                if count > 0 {
                    impression = .negative
                    status = .permissionDenied
                }
            }
            if decided {
                while index < entries.count, entries[index].level >= level { index += 1 }
            }
        }
        return status == .success && impression != .positive ? .permissionDenied : status
    }

    private func invoke(_ entry: PAMConfigEntry, _ operation: PAMOperation, flags: Int32,
                        in transaction: PAMTransaction) -> PAMStatus {
        do {
            let module = try resolver.module(for: entry)
            return transaction.whileRunning(entry, operation) {
                module.invoke(operation, flags: flags, in: transaction, arguments: entry.arguments)
            }
        } catch {
            return .moduleUnknown
        }
    }
}
