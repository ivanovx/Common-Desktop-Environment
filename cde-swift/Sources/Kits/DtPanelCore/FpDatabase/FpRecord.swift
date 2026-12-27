/// Един запис от `.fp`/`.dt` файл, напр. `CONTROL Clock { TYPE clock ... }`.
public struct FpRecord: Equatable, Sendable {
    public var kind: String
    public var name: String
    public var fields: [FpField]
    public var source: String
    public var line: Int

    /// Последната стойност на ключова дума (при повторение печели последната).
    public func value(_ keyword: String) -> String? {
        fields.last(where: { $0.keyword == keyword })?.value
    }

    public func values(_ keyword: String) -> [String] {
        fields.filter { $0.keyword == keyword }.map(\.value)
    }
}
