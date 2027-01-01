import CCairo
import EDSImages
import CX11
import Foundation
import Glibc
import MotifX11
import SVGRendering

extension IconEditor {
    func ask(_ s: String, action: PromptAction) {
        prompt = s
        promptValue = ""
        promptAction = action
        message = s
    }

    func applyPrompt(_ value: String, action: PromptAction) {
        switch action {
        case .open: if !value.isEmpty { open(value) }
        case .save: if !value.isEmpty { save(URL(fileURLWithPath: value)) }
        case .resize:
            let parts = value.split(whereSeparator: { $0 == "," || $0 == "x" || $0 == "X" || $0.isWhitespace })
                .compactMap { Int($0) }
            if parts.count >= 2 {
                checkpoint()
                doc.resize(width: parts[0], height: parts[1])
                selection = nil
                message = "Resized icon"
            } else {
                message = "Enter width,height (1–512)"
            }
        case .color:
            let hex = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
            if hex.count == 6, let rgb = UInt32(hex, radix: 16) {
                color = RGBA(r: UInt8(rgb >> 16), g: UInt8((rgb >> 8) & 255), b: UInt8(rgb & 255), a: 255)
                message = "Selected #\(hex.uppercased())"
            } else {
                message = "Enter a color as #RRGGBB"
            }
        }
    }

    func copySelection(cut: Bool) {
        guard let (x, y, w, h) = selection else {
            message = "Select an area first"
            return
        }
        clipboard = doc.extract(x: x, y: y, width: w, height: h)
        if cut {
            checkpoint()
            for py in y..<min(doc.height, y + h) { for px in x..<min(doc.width, x + w) { doc[px, py] = .transparent } }
            selection = nil
            message = "Cut selection"
        } else {
            message = "Copied selection"
        }
        draw()
    }

    func checkpoint() {
        undo.append(doc)
        if undo.count > 30 { undo.removeFirst() }
    }

    func undoDoc() {
        guard let d = undo.popLast() else { return }
        doc = d
    }

    func newDoc() {
        checkpoint()
        doc = IconDocument()
        currentURL = nil
        selection = nil
        message = "New icon"
    }

    func open(_ path: String) {
        do {
            doc = try IconDocument.load(URL(fileURLWithPath: path))
            currentURL = URL(fileURLWithPath: path)
            message = "Opened"
        } catch { message = "Could not open: \(error.localizedDescription)" }
    }

    func save(_ url: URL? = nil) {
        let target = url ?? currentURL
        guard let target else {
            ask("Save as: ", action: .save)
            return
        }
        do {
            try doc.save(target)
            currentURL = target
            message = "Saved \(target.lastPathComponent)"
        } catch { message = "Could not save: \(error.localizedDescription)" }
    }
}
