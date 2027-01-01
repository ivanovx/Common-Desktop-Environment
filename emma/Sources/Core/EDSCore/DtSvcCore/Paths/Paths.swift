// Where EDS is installed and where its databases are (DtSvc DbUtil.c,
// DtsInit.c).

import Foundation

public typealias Environment = [String: String]

// MARK: - files

func fileStatus(_ path: String) -> stat? {
    var status = stat()
    return stat(path, &status) == 0 ? status : nil
}

func linkStatus(_ path: String) -> stat? {
    var status = stat()
    return lstat(path, &status) == 0 ? status : nil
}

extension stat {
    var kind: mode_t { st_mode & S_IFMT }
    var isDirectory: Bool { kind == S_IFDIR }
    var isRegular: Bool { kind == S_IFREG }
}

func fileExists(_ path: String) -> Bool { fileStatus(path) != nil }

func isDirectory(_ path: String) -> Bool { fileStatus(path)?.isDirectory ?? false }

/// The first `name` along `path` that can be run; a name with a slash is
/// taken as it is (relative to `directory`).
public func findExecutable(_ name: String, path: String?, directory: String? = nil) -> String? {
    func runs(_ path: String) -> Bool { access(path, X_OK) == 0 && !isDirectory(path) }
    guard !name.isEmpty else { return nil }
    if name.contains("/") {
        let full = name.hasPrefix("/") ? name : (directory.map { $0 + "/" } ?? "") + name
        return runs(full) ? full : nil
    }
    return (path ?? "/usr/bin:/bin").split(separator: ":", omittingEmptySubsequences: false)
        .map { ($0.isEmpty ? "." : $0) + "/" + name }.first(where: runs)
}
