extension Preprocessor {
    /// Runs a template with these defines, as `dtcpp -P [-C] -D...` would.
    public static func generate(_ path: String, defines: [TemplateDefines.Define],
                                comments: Bool = false) throws -> [UInt8] {
        let cpp = Preprocessor()
        cpp.retainComments = comments
        cpp.defineBuiltins()
        for d in defines { cpp.define(d.name, d.value) }
        guard let out = cpp.process(file: path), !cpp.failed else {
            throw GenerateError(path: path, messages: cpp.messages)
        }
        return out
    }

    public struct GenerateError: Error, CustomStringConvertible {
        public let path: String
        public let messages: [String]
        public var description: String { "\(path): " + messages.joined(separator: "; ") }
    }
}
