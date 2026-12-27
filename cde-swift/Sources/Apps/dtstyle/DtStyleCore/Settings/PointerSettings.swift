/// `_DT_SM_POINTER_INFO` and the mouse resources.
public struct PointerSettings: Equatable, Sendable {
    public static let defaultDoubleClick = 500, doubleClickUnit = 100

    /// The logical button of each physical one.
    public var map: [UInt8]
    public var acceleration: Int, threshold: Int
    /// Milliseconds.
    public var doubleClick: Int

    public init(map: [UInt8], acceleration: Int, threshold: Int, doubleClick: Int) {
        (self.map, self.acceleration, self.threshold, self.doubleClick) = (map, acceleration, threshold, doubleClick)
    }

    /// Buttons 1 and 3 changed places (or 1 and 2 of a mouse with two).
    public var isLeftHanded: Bool {
        get { map.count > 1 && map[0] == (map.count == 2 ? 2 : 3) }
        set {
            guard map.count > 1, newValue != isLeftHanded else { return }
            let other = map.count == 2 ? 1 : 2
            (map[0], map[other]) = newValue ? (UInt8(other + 1), 1) : (1, UInt8(other + 1))
        }
    }

    public var doubleClickResource: String { "*multiClickTime: \(doubleClick)\n" }

    /// "buttons map acceleration threshold resource".
    public var property: String {
        "\(map.count) \(map.map(String.init).joined(separator: "_")) \(acceleration) \(threshold) *multiClickTime:\(doubleClick)\n"
    }

    /// Button 2 drags (transfer) or extends a selection (adjust).
    public static func button2Resource(transfers: Bool) -> String {
        "*enableBtn1Transfer: \(transfers ? "button2_transfer" : "True")\n"
    }
    public static func button2Transfers(_ resource: String?) -> Bool { resource?.lowercased() != "true" }
}
