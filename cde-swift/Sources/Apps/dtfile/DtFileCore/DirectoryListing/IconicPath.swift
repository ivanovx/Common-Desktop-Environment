import Foundation

public enum IconicPath {
    /// `/home/ivan/src` -> [("/", "/"), ("/home", "home"), ("/home/ivan", "ivan"), ("/home/ivan/src", "src")].
    /// При `restrictedRoot` компонентите над корена се скриват.
    public static func components(of path: String, restrictedRoot: String? = nil)
        -> [(path: String, label: String)]
    {
        let std = (path as NSString).standardizingPath
        var result: [(String, String)] = [("/", "/")]
        var acc = ""
        for part in std.split(separator: "/") {
            acc += "/" + part
            result.append((acc, String(part)))
        }
        if let root = restrictedRoot.map({ ($0 as NSString).standardizingPath }),
           let i = result.firstIndex(where: { $0.0 == root }) {
            result = Array(result[i...])
        }
        return result
    }

    public static func parent(of path: String, restrictedRoot: String? = nil) -> String? {
        let std = (path as NSString).standardizingPath
        if std == "/" { return nil }
        if let r = restrictedRoot, std == (r as NSString).standardizingPath { return nil }
        let p = (std as NSString).deletingLastPathComponent
        return p.isEmpty ? "/" : p
    }
}
