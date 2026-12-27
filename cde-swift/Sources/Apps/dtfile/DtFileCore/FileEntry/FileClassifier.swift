import Foundation

public enum FileClassifier {
    /// Прочита записа за `path` (lstat + stat за връзки) и определя логическия тип.
    public static func entry(atPath path: String, name: String? = nil) -> FileEntry? {
        var lst = stat()
        guard lstat(path, &lst) == 0 else { return nil }
        let displayName = name ?? (path as NSString).lastPathComponent
        let isLink = (lst.st_mode & S_IFMT) == S_IFLNK
        var st = lst
        var type: LogicalType = .data
        var target: String?
        var isDir = (lst.st_mode & S_IFMT) == S_IFDIR

        if isLink {
            target = try? FileManager.default.destinationOfSymbolicLink(atPath: path)
            if stat(path, &st) != 0 {
                type = .brokenLink
            } else {
                isDir = (st.st_mode & S_IFMT) == S_IFDIR
                if isDir, isRecursive(link: path) { type = .recursiveLink }
            }
        }

        if type == .data {
            if displayName == "." { type = .currentFolder }
            else if displayName == ".." { type = .dotFolder }
            else if isDir {
                type = access(path, W_OK) == 0 ? .folder : .nonWritableFolder
            } else if (st.st_mode & S_IFMT) == S_IFREG, (st.st_mode & 0o111) != 0 {
                type = .executable
            }
        }

        return FileEntry(
            name: displayName, path: path, type: type, isDirectory: isDir, isSymlink: isLink,
            linkTarget: target, size: UInt64(max(0, lst.st_size)),
            modified: Date(timeIntervalSince1970: TimeInterval(lst.st_mtim.tv_sec)),
            mode: UInt16(lst.st_mode & 0o7777),
            owner: ownerName(lst.st_uid), group: groupName(lst.st_gid))
    }

    /// Връзка към папка, която е предшественик на собственото си място (цикъл).
    static func isRecursive(link: String) -> Bool {
        let parent = ((link as NSString).deletingLastPathComponent as NSString).resolvingSymlinksInPath
        let target = (link as NSString).resolvingSymlinksInPath
        return parent == target || parent.hasPrefix(target == "/" ? "/" : target + "/")
    }

    static func ownerName(_ uid: uid_t) -> String {
        if let pw = getpwuid(uid) { return String(cString: pw.pointee.pw_name) }
        return String(uid)
    }

    static func groupName(_ gid: gid_t) -> String {
        if let gr = getgrgid(gid) { return String(cString: gr.pointee.gr_name) }
        return String(gid)
    }
}
