import DtTermCore
import DtTermSystem
import Foundation

/// The selected text, and what is copied and pasted.
extension TerminalApp {
    var canCopy: Bool { !selectedText.isEmpty }

    /// One click only takes the old selection away, two take the word, three
    /// the line. What other programs have selected stays theirs: a click that
    /// gives this window the focus must not replace it.
    func startSelection(at point: Position, time: Time) {
        let now = Date()
        var count = 1
        if let last = lastClick, last.position == point, now.timeIntervalSince(last.time) < 0.45 { count = last.count % 3 + 1 }
        lastClick = (now, point, count)
        clearSelection()
        selectionStart = point
        let range = count == 2 ? terminal.wordRange(at: point.row, column: point.column)
            : count == 3 ? terminal.lineRange(at: point.row) : nil
        isSelecting = range == nil
        if let range { select(range.start, range.end, time: time) }
    }

    func extendSelection(to point: Position) {
        guard selected != nil || point != selectionStart else { return }
        selected = (selectionStart, point)
        textChanged = true
    }

    func finishSelection(time: Time) {
        isSelecting = false
        if let selected { select(selected.start, selected.end, time: time) }
    }

    /// Selects and gives the text to the middle button of all programs.
    func select(_ start: Position, _ end: Position, time: Time) {
        selected = (start, end)
        selectedText = terminal.text(from: start, to: end)
        selection.ownPrimary(selectedText, time: time)
        textChanged = true
    }

    func clearSelection() {
        selected = nil
        selectedText = ""
        isSelecting = false
        textChanged = true
    }

    /// Output came: `dropped` old lines are gone and the history has `history`
    /// more. The selection and the lines being read move with their text.
    func textMoved(dropped: Int, history: Int) {
        if scrollbackOffset > 0 {
            scrollbackOffset = max(0, min(terminal.maximumScrollbackOffset, scrollbackOffset + dropped + history))
        }
        selectionStart.row = max(0, selectionStart.row - dropped)
        guard var range = selected else { return }
        range.start.row -= dropped
        range.end.row -= dropped
        guard min(range.start.row, range.end.row) >= 0 else { return clearSelection() }
        selected = range
        // Lines in the history do not change; those on the screen can.
        if !isSelecting, max(range.start.row, range.end.row) >= terminal.historyRows,
           terminal.text(from: range.start, to: range.end) != selectedText { clearSelection() }
    }

    func copyToClipboard(time: Time) { selection.ownClipboard(selectedText, time: time) }

    func pasteClipboard(time: Time) { if let text = selection.pasteClipboard(time: time) { paste(text) } }
    func pastePrimary(time: Time) { if let text = selection.pastePrimary(time: time) { paste(text) } }

    func paste(_ text: String) { type(PastedText.bytes(text, isBracketed: terminal.bracketedPaste)) }

    /// Sends what the user typed and shows the line where it goes.
    func type(_ bytes: [UInt8]) {
        if scrollbackOffset != 0 {
            scrollbackOffset = 0
            textChanged = true
        }
        process.write(bytes)
    }
}
