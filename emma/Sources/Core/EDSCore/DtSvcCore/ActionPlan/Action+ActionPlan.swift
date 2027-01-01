public extension Action {
    /// The fields with keywords, in the order the answers are used.
    private var templates: [ActionTemplate] {
        switch body {
        case .command(let command): [command.host, command.exec, command.terminalOptions].compactMap { $0 }
        case .message(let message):
            [message.operation] + [message.file].compactMap { $0 } + message.arguments.map(\.type)
                + message.arguments.compactMap(\.value)
        case .map: []
        }
    }

    var arity: ActionArity { ActionTemplate.arity(of: templates) }

    /// What to ask when there are `count` arguments.
    func questions(for count: Int) -> [ActionQuestion] {
        var asked = Set<Int>(), result: [ActionQuestion] = []
        for keyword in templates.flatMap(\.keywords) {
            guard let prompt = keyword.prompt else { continue }
            switch keyword.subject {
            case .answer: result.append(ActionQuestion(prompt: prompt, argument: nil, isFile: false))
            case .argument(let n) where n > count && asked.insert(n).inserted:
                result.append(ActionQuestion(prompt: prompt, argument: n, isFile: keyword.isFile))
            case .arguments where count == 0 && asked.insert(1).inserted:
                result.append(ActionQuestion(prompt: prompt, argument: 1, isFile: keyword.isFile))
            default: break
            }
        }
        return result
    }

    /// How many of `count` arguments, from the end, nothing refers to.
    func unusedArguments(of count: Int) -> Int {
        var last = 0
        for keyword in templates.flatMap(\.keywords) {
            switch keyword.subject {
            case .arguments: return 0
            case .argument(let n): last = max(last, n)
            default: break
            }
        }
        return max(0, count - last)
    }
}
