import CCairo
import CX11
import Foundation
import Glibc
import MotifX11
import SVGRendering

extension IconEditor {
    func handleButton(_ e: XButtonEvent) {
        let x = Int(e.x)
        let y = Int(e.y)
        if y >= 42 && y < 80 {
            let index = (x - 6) / 66
            switch index {
            case 0: newDoc()
            case 1: ask("Open path: ", action: .open)
            case 2: save()
            case 3: ask("Save as: ", action: .save)
            case 4: undoDoc()
            case 5: copySelection(cut: true)
            case 6: copySelection(cut: false)
            case 7:
                tool = .paste
                message = clipboard == nil ? "Select an area and copy it first" : "Click in the canvas to paste"
            case 8:
                checkpoint()
                doc.rotateClockwise()
                selection = nil
            case 9:
                checkpoint()
                doc.flipHorizontally()
                selection = nil
            case 10:
                checkpoint()
                doc.flipVertically()
                selection = nil
            case 11: ask("New size (width,height): ", action: .resize)
            case 12: gridEnabled.toggle()
            case 13:
                filledShapes.toggle()
                message = filledShapes ? "Filled shapes enabled" : "Outline shapes enabled"
            default: break
            }
            draw()
            return
        }
        let side = width - 180
        if x >= side && y >= 110 && y < 461 {
            let i = (y - 110) / 27
            if i < Tool.allCases.count {
                tool = Tool.allCases[i]
                pathPoints = []
                cursor = nil
                draw()
            }
            return
        }
        if x >= side + 12 && x < side + 156 && y >= 475 && y < 529 {
            let cx = (x - side - 12) / 36
            let cy = (y - 475) / 30
            let i = cy * 4 + cx
            if i < 8 {
                color = palette(i)
                draw()
            }
            return
        }
        if x >= side + 12 && x < side + 160 && y >= 540 && y < 568 {
            ask("Color (#RRGGBB): ", action: .color)
            draw()
            return
        }
        guard let p = canvasPoint(x, y) else { return }
        if prompt != nil { return }
        if tool == .polygon || tool == .polyline {
            if e.button == 3 {
                finishPath()
                return
            }
            pathPoints.append(p)
            cursor = p
            draw()
            return
        }
        switch tool {
        case .picker:
            let picked = doc[p.0, p.1]
            if picked.a > 0 { color = picked }
            draw()
        case .fill:
            checkpoint()
            doc.fill(p.0, p.1, with: color)
            draw()
        case .hotspot:
            checkpoint()
            doc.hotSpot = p
            draw()
        case .paste:
            if let clipboard {
                checkpoint()
                doc.paste(clipboard, at: p.0, y: p.1)
                message = "Pasted selection"
                draw()
            }
        default:
            dragStart = p
            draw()
        }
    }

    func finishStroke(_ e: XButtonEvent) {
        guard let a = dragStart, let b = canvasPoint(Int(e.x), Int(e.y)) else {
            dragStart = nil
            return
        }
        switch tool {
        case .select:
            let left = min(a.0, b.0)
            let top = min(a.1, b.1)
            selection = (left, top, abs(b.0 - a.0) + 1, abs(b.1 - a.1) + 1)
        case .pencil, .erase, .line, .rectangle, .ellipse:
            checkpoint()
            switch tool {
            case .pencil, .erase: doc.line(a.0, a.1, b.0, b.1, color: tool == .erase ? .transparent : color)
            case .line: doc.line(a.0, a.1, b.0, b.1, color: color)
            case .rectangle: doc.shape(a, b, color: color, ellipse: false, filled: filledShapes)
            case .ellipse: doc.shape(a, b, color: color, ellipse: true, filled: filledShapes)
            default: break
            }
        default: break
        }
        dragStart = nil
        draw()
    }

    func finishPath() {
        guard pathPoints.count >= 2 else {
            pathPoints = []
            cursor = nil
            draw()
            return
        }
        checkpoint()
        if tool == .polygon {
            doc.polygon(pathPoints, color: color, filled: filledShapes)
        } else {
            for i in 1..<pathPoints.count {
                let a = pathPoints[i - 1]
                let b = pathPoints[i]
                doc.line(a.0, a.1, b.0, b.1, color: color)
            }
        }
        pathPoints = []
        cursor = nil
        draw()
    }

    func handleKey(_ event: XKeyEvent) {
        var e = event
        var buf = [CChar](repeating: 0, count: 64)
        var keysym: KeySym = 0
        let n = buf.withUnsafeMutableBufferPointer {
            XLookupString(&e, $0.baseAddress, Int32($0.count - 1), &keysym, nil)
        }
        buf[min(max(0, Int(n)), buf.count - 1)] = 0
        let ch = n > 0 ? String(cString: buf) : ""
        if prompt != nil {
            if keysym == XK_Return {
                let value = promptValue
                let action = promptAction
                prompt = nil
                promptValue = ""
                applyPrompt(value, action: action)
            } else if keysym == XK_Escape {
                prompt = nil
                promptValue = ""
            } else if keysym == XK_BackSpace {
                if !promptValue.isEmpty { promptValue.removeLast() }
            } else if !ch.isEmpty {
                promptValue += ch
            }
            draw()
            return
        }
        let controlDown = (e.state & UInt32(ControlMask)) != 0
        if controlDown && (keysym == XK_o || keysym == XK_O) {
            ask("Open path: ", action: .open)
        } else if controlDown && (keysym == XK_s || keysym == XK_S) {
            currentURL == nil ? ask("Save as: ", action: .save) : save()
        } else if controlDown && (keysym == XK_n || keysym == XK_N) {
            newDoc()
        } else if controlDown && (keysym == XK_z || keysym == XK_Z) {
            undoDoc()
        } else if controlDown && (keysym == XK_c || keysym == XK_C) {
            copySelection(cut: false)
        } else if controlDown && (keysym == XK_x || keysym == XK_X) {
            copySelection(cut: true)
        } else if controlDown && (keysym == XK_v || keysym == XK_V) {
            tool = .paste
            message = "Click in the canvas to paste"
        } else if keysym == XK_Escape {
            running = false
        }
        draw()
    }
}
