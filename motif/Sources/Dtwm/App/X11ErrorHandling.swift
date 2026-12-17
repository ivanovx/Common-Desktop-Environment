import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

private var xErrorHandlerApplicationName = "dtwm"
private let xErrorLogLock = NSLock()
private var xErrorCounts: [UInt8: Int] = [:]

private func shouldLogXError(_ code: UInt8) -> (log: Bool, count: Int) {
    xErrorLogLock.lock()
    defer { xErrorLogLock.unlock() }
    let previous = xErrorCounts[code, default: 0]
    let count = previous == Int.max ? Int.max : previous + 1
    xErrorCounts[code] = count
    return (count <= 8 || count.isMultiple(of: 100), count)
}

func installWindowManagerXErrorHandler(applicationIdentity: String) {
    xErrorHandlerApplicationName = applicationIdentity
    _ = XSetErrorHandler { display, error in
        guard let display, let error else { return 0 }
        let code = error.pointee.error_code
        // X errors never terminate the WM. Log the first occurrences of every
        // code, including teardown races, then sample repeats to avoid stderr
        // floods if a bad client keeps issuing requests against stale XIDs.
        let occurrence = shouldLogXError(code)
        guard occurrence.log else { return 0 }
        var message = [CChar](repeating: 0, count: 256)
        XGetErrorText(display, Int32(code), &message, Int32(message.count))
        var requestName = [CChar](repeating: 0, count: 256)
        let requestKey = String(Int(error.pointee.request_code))
        _ = requestKey.withCString {
            XGetErrorDatabaseText(display, "XRequest", $0, " ", &requestName, Int32(requestName.count))
        }
        let description = String(cString: message)
        let request = String(cString: requestName).trimmingCharacters(in: .whitespaces)
        let serial = XNextRequest(display) - 1
        let report = """
        \(xErrorHandlerApplicationName): X error occurred during window management operation
          Description = '\(description)'
          MajorCode = \(error.pointee.request_code) (\(request))
          MinorCode = \(error.pointee.minor_code)
          ResourceID = \(error.pointee.resourceid)
          ErrorSerial = \(error.pointee.serial)
          CurrentSerial = \(serial)
          Occurrence = \(occurrence.count)

        """
        FileHandle.standardError.write(Data(report.utf8))
        return 0
    }
    _ = XSetIOErrorHandler { display in
        let displayName: String
        if let display, let value = XDisplayString(display) {
            displayName = String(cString: value)
        } else {
            displayName = "(unknown)"
        }
        FileHandle.standardError.write(Data("\(xErrorHandlerApplicationName): I/O error on display: \(displayName)\n".utf8))
        _exit(1)
    }
}

func reraiseFatalSignal(_ signalNumber: Int32) {
    // Calling Xlib from a synchronous crash handler can deadlock if the crash
    // interrupted Xlib while its display lock was held. Let process exit
    // release the WM selection and input grabs instead.
    _ = signal(signalNumber, SIG_DFL)
    _ = raise(signalNumber)
    _exit(128 + signalNumber)
}
