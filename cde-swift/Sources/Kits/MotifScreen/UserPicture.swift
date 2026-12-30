import Foundation
import MotifDesktop

/// The face of a user on the login and lock screens.
public enum UserPicture {
    /// ~/.face or the icon of AccountsService, if this process may read
    /// them. The caller owns the Cairo surface.
    public static func load(name: String, home: String) -> OpaquePointer? {
        for path in [home + "/.face", home + "/.face.icon", "/var/lib/AccountsService/icons/" + name] {
            var status = stat()
            // A plain file of a sensible size: a pipe would stop the screen.
            guard stat(path, &status) == 0, status.st_mode & S_IFMT == S_IFREG, status.st_size > 0, status.st_size < 8 << 20,
                  access(path, R_OK) == 0 else { continue }
            if let picture = DesktopImage.thumbnail(path, width: 208, height: 208) { return picture }
        }
        return nil
    }
}
