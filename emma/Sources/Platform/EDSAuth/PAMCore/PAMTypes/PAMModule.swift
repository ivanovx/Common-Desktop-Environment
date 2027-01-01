public protocol PAMModule: AnyObject {
    func invoke(_ operation: PAMOperation, flags: Int32, in transaction: PAMTransaction,
                arguments: [String]) -> PAMStatus
}
