import CLogin
import DtLoginCore

/// `-render файл.png [-size ШxВ]`: екранът без X сървър.
struct RenderRequest: Equatable {
    var path: String
    var width = 1024, height = 768

    init?(_ arguments: [String]) {
        guard let i = arguments.firstIndex(of: "-render"), i + 1 < arguments.count else { return nil }
        path = arguments[i + 1]
        if let j = arguments.firstIndex(of: "-size"), j + 1 < arguments.count {
            let parts = arguments[j + 1].split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2, parts.allSatisfy({ (320...16384).contains($0) }) else { return nil }
            (width, height) = (parts[0], parts[1])
        }
    }
}
