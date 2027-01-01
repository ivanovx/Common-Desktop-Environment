/// The thanks to those whose work this desktop continues. The full list of
/// names is in CONTRIBUTORS, at the top of the repository.
public enum EDSCredits {
    public static let title = "Special thanks to the creators of CDE"

    /// The holders of the copyright of CDE 1.0 to 2.1.
    public static let creators = "Hewlett-Packard, IBM, Sun Microsystems, Novell (Unix System Laboratories), "
        + "Santa Cruz Organization, Digital Equipment, Fujitsu and Hitachi, who created "
        + "the Common Desktop Environment."

    public static let openSource = "The Open Group, which released it as open source in 2012; Peter Howkins, Jon Trulson "
        + "and all contributors of the CDE project, who have kept it alive since then."

    /// Author, copyright and thanks, for `--version` and for a message.
    public static var text: String {
        "Author: \(EDSVersion.author)\n\(EDSVersion.copyright)\n\n\(title):\n\n\(creators)\n\n\(openSource)"
    }
}
