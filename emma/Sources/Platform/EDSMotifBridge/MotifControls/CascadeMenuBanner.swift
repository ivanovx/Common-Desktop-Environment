import MotifGraphics

/// What stands upright along the left edge of the first level of a menu.
public struct CascadeMenuBanner: Sendable {
    /// Written when there is no logo.
    public let text: String
    public let logo: VectorArtwork?

    public init(text: String, logo: VectorArtwork? = nil) {
        self.text = text
        self.logo = logo
    }
}
