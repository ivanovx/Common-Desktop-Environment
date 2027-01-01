// Where the files of the system and of its packages are. Linux puts both in
// /usr and /etc; the packages of FreeBSD go to /usr/local, its base system
// does not. Every lookup of such a file starts here.

public struct SystemPaths: Equatable, Sendable {
    /// "/usr/local" where the packages have a tree of their own, else nil.
    public var packages: String?

    public init(packages: String?) { 
        self.packages = packages 
    }

    #if os(FreeBSD)
    public static let current = SystemPaths(packages: "/usr/local")
    #else
    public static let current = SystemPaths(packages: nil)
    #endif

    /// Paths under the package tree come first: X11 is a package there.
    private func list(_ inPackages: [String], _ inSystem: [String]) -> [String] {
        (packages.map { root in inPackages.map { root + $0 } } ?? []) + inSystem
    }

    /// Program `name` of a package.
    public func program(_ name: String) -> String { (packages ?? "/usr") + "/bin/" + name }

    /// The default of XDG_CONFIG_DIRS.
    public var configuration: [String] { list(["/etc/xdg"], ["/etc/xdg"]) }

    /// Icons outside of any icon theme.
    public var pixmaps: [String] { list(["/share/pixmaps"], ["/usr/share/pixmaps"]) }

    /// The names of the X11 colours.
    public var colorNames: [String] {
        list(["/share/X11/rgb.txt", "/lib/X11/rgb.txt"], ["/etc/X11/rgb.txt", "/usr/share/X11/rgb.txt", "/usr/lib/X11/rgb.txt"])
    }

    /// X bitmap files that resources name without a directory.
    public var bitmaps: [String] { list(["/include/X11/bitmaps"], ["/usr/lib/X11/bitmaps"]) }

    /// The default of XFILESEARCHPATH.
    public var applicationDefaults: String {
        list(["/etc/X11", "/share/X11", "/lib/X11"], ["/etc/X11", "/usr/share/X11", "/usr/lib/X11"])
            .flatMap { ["\($0)/%L/app-defaults/%N", "\($0)/app-defaults/%N"] }.joined(separator: ":")
    }

    /// Qt plugins, without the directories of one architecture on Linux.
    public var qtPlugins: [String] {
        list(["/lib/qt5/plugins", "/lib/qt6/plugins"],
             ["/usr/lib/qt5/plugins", "/usr/lib/qt6/plugins", "/usr/lib64/qt5/plugins", "/usr/lib64/qt6/plugins"])
    }
}
