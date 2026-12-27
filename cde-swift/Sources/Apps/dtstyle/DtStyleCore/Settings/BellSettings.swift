/// `_DT_SM_AUDIO_INFO`.
public struct BellSettings: Equatable, Sendable {
    public static let pitchRange = 82...9000
    /// Tenths of a second on the slider, milliseconds for the server.
    public static let durationUnit = 100, maximumDuration = 25

    public var percent: Int, pitch: Int, milliseconds: Int
    public init(percent: Int, pitch: Int, milliseconds: Int) {
        (self.percent, self.pitch, self.milliseconds) = (percent, pitch, milliseconds)
    }
    public var property: [Int] { [0, percent, pitch, milliseconds] }
}
