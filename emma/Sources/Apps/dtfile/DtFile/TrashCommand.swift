import DtFileCore
import Foundation

/// `dtfile -trash FILE...` and `dtfile -empty-trash`: the actions Dttrash and
/// DtEmptyTrash. They return the exit status.
enum TrashCommand {
    static func move(_ files: [String]) -> Int32 {
        // The trash remembers where a file was: full paths only.
        let paths = files.map { URL(fileURLWithPath: $0).path }
        return attempt("Cannot move to the trash") { try TrashCan().trash(paths) }
    }

    static func empty() -> Int32 {
        guard let context = AppContext() else {
            FileHandle.standardError.write(Data("dtfile: cannot open the X display\n".utf8))
            return 1
        }
        guard !TrashCan().isEmpty else {
            wait(for: MessageWindow(context: context, title: "The trash is empty", text: "", confirm: nil) {})
            return 0
        }
        var isConfirmed = false
        wait(for: FileActions.emptyTrashQuestion(context) { isConfirmed = true })
        return isConfirmed ? attempt("Cannot empty the trash") { try TrashCan().empty() } : 0
    }

    /// Started from an icon there is no terminal: a failure is shown in a window too.
    private static func attempt(_ failure: String, _ body: () throws -> Void) -> Int32 {
        do {
            try body()
            return 0
        } catch {
            let reason = (error as? CustomStringConvertible)?.description ?? error.localizedDescription
            FileHandle.standardError.write(Data("dtfile: \(failure): \(reason)\n".utf8))
            if let context = AppContext() {
                wait(for: MessageWindow(context: context, title: failure, text: reason, confirm: nil) {})
            }
            return 1
        }
    }

    private static func wait(for window: MessageWindow) {
        let context = window.context
        window.closed = { context.stopped = true }
        window.show()
        withExtendedLifetime(window) { context.run() }
    }
}
