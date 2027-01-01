public struct ResourceOption {
    public enum Kind {
        case sepArg            // -opt значение
        case noArg(String)     // -opt (стойност по подразбиране)
        case skipArg           // -opt значение: оставя ги в argv
        case resArg            // -xrm "ред от ресурс"
    }
    public var option: String
    public var specifier: String?
    public var kind: Kind

    public init(_ option: String, _ specifier: String?, _ kind: Kind) {
        self.option = option
        self.specifier = specifier
        self.kind = kind
    }
}
