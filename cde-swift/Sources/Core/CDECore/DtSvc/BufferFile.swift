// Data that an action sees as a file (DtSvc ActionUtil.c,
// `_DtActGenerateTmpFile`).

import DtSvcCore
import Foundation

/// A buffer in a directory of its own, so that the file can have exactly the
/// name of the buffer.
struct BufferFile {
    let path: String
    let isWritable: Bool
    private let directory: String

    init(_ buffer: ActionBuffer, type: String, dataTypes: DataTypes, environment: Environment) throws {
        let parents = [environment.home + "/.dt/tmp", environment.nonEmpty("TMPDIR"), "/tmp"].compactMap { $0 }
        var made: String?, reason = ""
        for parent in parents where made == nil {
            // mkdtemp makes it 0700.
            var template = Array((parent + "/dtsvcXXXXXX").utf8CString)
            if mkdtemp(&template) != nil {
                made = template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            } else {
                reason = "\(parent): \(String(cString: strerror(errno)))"
            }
        }
        guard let made else { throw ActionError.temporaryFile(reason) }
        directory = made
        path = made + "/" + Self.fileName(buffer, type: type, dataTypes: dataTypes)
        isWritable = buffer.isWritable

        let executable = DataTypes.isTrue(dataTypes.rawAttribute("IS_EXECUTABLE", of: type))
        let mode = 0o400 | (isWritable ? 0o200 : 0) | (executable ? 0o100 : 0)
        guard FileManager.default.createFile(atPath: path, contents: Data(buffer.contents), attributes: [.posixPermissions: mode]) else {
            rmdir(made)
            throw ActionError.temporaryFile("\(path): \(String(cString: strerror(errno)))")
        }
    }

    private static func fileName(_ buffer: ActionBuffer, type: String, dataTypes: DataTypes) -> String {
        func valid(_ name: String) -> Bool { !name.isEmpty && name != "." && name != ".." && name.utf8.count < 250 }
        if let name = buffer.name.map({ ($0 as NSString).lastPathComponent }), valid(name) { return name }
        // "%s.bm": the name has to show the type.
        if let template = dataTypes.rawAttribute("NAME_TEMPLATE", of: type) {
            let name = template.replacingOccurrences(of: "%s", with: "buffer").replacingOccurrences(of: "/", with: "_")
            if valid(name) { return name }
        }
        return "buffer"
    }

    /// What the action left there; nil when it was only to be read.
    func result() -> [UInt8]? {
        isWritable ? FileManager.default.contents(atPath: path).map { Array($0) } : nil
    }

    func remove() { try? FileManager.default.removeItem(atPath: directory) }
}
