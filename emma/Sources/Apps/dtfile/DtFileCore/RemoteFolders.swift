import Foundation

/// Folders whose changes other machines can make unseen by this kernel.
public enum RemoteFolders {
    private static let types: Set<String> = ["nfs", "nfs4", "cifs", "smb3", "smbfs", "9p", "ceph", "afs", "ncpfs", "glusterfs"]

    /// `mounts` has the lines of /proc/self/mounts. The last mount with the
    /// longest matching point holds the path.
    public static func isRemote(_ path: String, mounts: String) -> Bool {
        var best = -1, type: Substring = ""
        for line in mounts.split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count >= 3 else { continue }
            let point = fields[1].replacingOccurrences(of: "\\040", with: " ")
            guard path == point || path.hasPrefix(point == "/" ? "/" : point + "/"), point.count >= best else { continue }
            (best, type) = (point.count, fields[2])
        }
        // fuse.sshfs, fuse.rclone, ...; fuseblk is a local disk.
        return types.contains(String(type)) || type.hasPrefix("fuse.")
    }

    #if os(Linux)
    public static func isRemote(_ path: String) -> Bool {
        guard let mounts = try? String(contentsOfFile: "/proc/self/mounts", encoding: .utf8) else { return false }
        return isRemote(path, mounts: mounts)
    }
    #else
    public static func isRemote(_ path: String) -> Bool {
        var info = statfs()
        return statfs(path, &info) == 0 && info.f_flags & UInt64(MNT_LOCAL) == 0
    }
    #endif
}
