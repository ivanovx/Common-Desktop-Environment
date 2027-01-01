import CX11
import DtFileCore

/// A window that files can be dropped on.
protocol FileDropTarget: AnyObject {
    /// The pointer moved during a drag; the mode that a drop here would
    /// use, or nil when nothing can be dropped here.
    func dragMoved(rootX: Int, rootY: Int, mode: FileTransfer.Mode, isLocal: Bool) -> FileTransfer.Mode?
    func dragLeft()
    func dropped(_ paths: [String], mode: FileTransfer.Mode, rootX: Int, rootY: Int, isLocal: Bool)
}
