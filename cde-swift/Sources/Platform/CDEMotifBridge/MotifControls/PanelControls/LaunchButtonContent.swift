import MotifGraphics

/// What the Launch button shows: a text, a logo, or the logo and the text.
public struct LaunchButtonContent: Sendable {
    public let label: String?
    public let logo: VectorArtwork?

    public init(label: String?, logo: VectorArtwork?) {
        self.label = label
        self.logo = logo
    }
}
