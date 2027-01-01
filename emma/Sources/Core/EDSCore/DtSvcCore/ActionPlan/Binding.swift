import Foundation

struct Binding {
    enum Form { case names, paths, types }

    let objects: [TypedObject?]
    let hosts: ActionHosts
    let dataTypes: DataTypes
    private var answers: ArraySlice<String>
    private var used = Set<Int>()

    init(objects: [TypedObject?], answers: [String], hosts: ActionHosts, dataTypes: DataTypes) {
        self.objects = objects
        self.hosts = hosts
        self.dataTypes = dataTypes
        self.answers = answers[...]
    }

    private enum Value { case words([String]), raw(String) }

    private mutating func value(_ keyword: ActionKeyword, _ form: Form) -> Value {
        func text(_ object: TypedObject) -> String {
            switch form {
            case .types: return dataTypes.attribute("MEDIA", of: object.type, file: object.path) ?? object.type
            case .paths: return object.path
            case .names: return keyword.isFile && !object.isRawText ? object.path : object.name
            }
        }
        switch keyword.subject {
        case .localHost: return .words([hosts.local])
        case .databaseHost: return .words([hosts.database])
        case .displayHost: return .words([hosts.display])
        case .sessionHost: return .words([hosts.session])
        case .answer: return .raw(answers.popFirst() ?? "")
        case .argument(let n):
            used.insert(n - 1)
            guard objects.indices.contains(n - 1), let object = objects[n - 1] else { return .words([]) }
            return object.isRawText && form == .names ? .raw(object.name) : .words([text(object)])
        case .arguments:
            return .words(objects.enumerated().compactMap { index, object in
                used.contains(index) ? nil : object.map(text)
            })
        }
    }

    mutating func words(_ template: ActionTemplate) -> [String] {
        var builder = WordBuilder()
        for piece in template.pieces {
            switch piece {
            case .text(let text): builder.text(text)
            case .keyword(let keyword):
                switch value(keyword, .names) {
                case .words(let words): builder.insert(words)
                case .raw(let text): builder.text(text)
                }
            }
        }
        return builder.finish()
    }

    mutating func text(_ template: ActionTemplate, _ form: Form) -> String {
        var result = ""
        for piece in template.pieces {
            switch piece {
            case .text(let text): result += text
            case .keyword(let keyword):
                switch value(keyword, form) {
                case .words(let words): result += words.joined(separator: " ")
                case .raw(let text): result += text
                }
            }
        }
        return result
    }

    /// The value of a message argument and the argument it comes from.
    mutating func value(_ argument: MessageArgument) -> (MessagePlan.Value, Int?) {
        guard let template = argument.value else { return (.none, nil) }
        var source: Int?
        if case .argument(let n)? = template.keywords.first?.subject { source = n }
        if template.pieces.count == 1, let n = source, objects.indices.contains(n - 1),
           case .buffer(let buffer)? = objects[n - 1]?.object, argument.representation != .integer {
            used.insert(n - 1)
            return (.bytes(buffer.contents), source)
        }
        var text = ""
        for piece in template.pieces {
            switch piece {
            case .text(let part): text += part
            case .keyword(let keyword):
                if case .argument(let n) = keyword.subject, objects.indices.contains(n - 1), let object = objects[n - 1] {
                    used.insert(n - 1)
                    // The receiver works in another directory, but a word
                    // that is not a file must stay as it is.
                    text += keyword.isFile && !object.isRawText && fileExists(object.path) ? object.path : object.name
                } else {
                    switch value(keyword, .names) {
                    case .words(let words): text += words.joined(separator: " ")
                    case .raw(let raw): text += raw
                    }
                }
            }
        }
        switch argument.representation {
        case .integer?: return (.integer(Int32(truncatingIfNeeded: strtol(text, nil, 0))), source)
        case .buffer?: return (.bytes(Array(text.utf8)), source)
        case .undefined?, .string?, nil: return (.text(text), source)
        }
    }
}
