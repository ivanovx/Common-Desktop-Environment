import Foundation

public enum MwmConfigurationError: Error, LocalizedError {
    case includeNotFound(String)
    case includeCycle(String)
    case includeDepthExceeded(String)
    case invalidInclude(String)
    case unterminatedBlock(Int)

    public var errorDescription: String? {
        switch self {
        case .includeNotFound(let path): return "cannot read .mwmrc include: \(path)"
        case .includeCycle(let path): return "cyclic .mwmrc include: \(path)"
        case .includeDepthExceeded(let path): return ".mwmrc include nesting is too deep at: \(path)"
        case .invalidInclude(let detail): return "invalid .mwmrc include: \(detail)"
        case .unterminatedBlock(let line): return "line \(line): unterminated .mwmrc block"
        }
    }
}
