import CCairo
import CX11
import DtPanelCore
import Foundation
import MotifControls
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#endif

var panelXErrorApplication = "dtpanel"
private let panelXErrorLock = NSLock()
private var panelXErrorCounts: [UInt8: Int] = [:]

private func panelXErrorOccurrence(_ code: UInt8) -> (shouldLog: Bool, count: Int) {
    panelXErrorLock.lock()
    defer { panelXErrorLock.unlock() }
    let count = panelXErrorCounts[code, default: 0] + 1
    panelXErrorCounts[code] = count
    return (count <= 8 || count.isMultiple(of: 100), count)
}

func installPanelXErrorHandlers() {
    _ = XSetErrorHandler { display, error in
        guard let display, let error else { return 0 }
        let occurrence = panelXErrorOccurrence(error.pointee.error_code)
        guard occurrence.shouldLog else { return 0 }
        var description = [CChar](repeating: 0, count: 256)
        XGetErrorText(display, Int32(error.pointee.error_code), &description, Int32(description.count))
        let report = """
        \(panelXErrorApplication): X error: \(String(cString: description))
          request=\(error.pointee.request_code).\(error.pointee.minor_code) resource=0x\(String(error.pointee.resourceid, radix: 16)) serial=\(error.pointee.serial) occurrence=\(occurrence.count)

        """
        FileHandle.standardError.write(Data(report.utf8))
        return 0
    }
    _ = XSetIOErrorHandler { display in
        let name: String
        if let display, let value = XDisplayString(display) {
            name = String(cString: value)
        } else {
            name = "(unknown)"
        }
        FileHandle.standardError.write(Data("dtpanel: X connection lost on display \(name)\n".utf8))
        _exit(1)
    }
}
