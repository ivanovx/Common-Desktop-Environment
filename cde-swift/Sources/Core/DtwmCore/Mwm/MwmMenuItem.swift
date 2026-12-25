import Foundation

public struct MwmMenuItem: Hashable, Sendable {
    public let label: String
    public let mnemonic: String?
    public let accelerator: String?
    public let action: MwmAction
    public let sourceLocation: String?

    public init(
        label: String,
        mnemonic: String?,
        accelerator: String?,
        action: MwmAction,
        sourceLocation: String? = nil
    ) {
        self.label = label
        self.mnemonic = mnemonic
        self.accelerator = accelerator
        self.action = action
        self.sourceLocation = sourceLocation
    }
}
