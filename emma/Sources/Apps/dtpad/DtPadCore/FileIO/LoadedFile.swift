import Foundation

public struct LoadedFile: Sendable {
    public var status: LoadStatus
    public var text: String?
    public var encoding: TextEncoding
}
