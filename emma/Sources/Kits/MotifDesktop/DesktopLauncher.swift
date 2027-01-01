import DtPanelCore
import Foundation

/// Starts applications detached from the caller's event loop.
public enum DesktopLauncher {
    public static func launch(_ application: DesktopApplication, terminal: [String] = ["dtterm", "-e"]) -> Error? {
        guard !application.command.isEmpty else { return nil }
        let command = application.runsInTerminal ? terminal + application.command : application.command
        return run(command, directory: application.workingDirectory)
    }

    public static func run(_ command: [String], directory: String? = nil) -> Error? {
        guard let first = command.first else { return nil }
        let process = Process()
        if first.contains("/") {
            process.executableURL = URL(fileURLWithPath: first)
            process.arguments = Array(command.dropFirst())
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = command
        }
        // A stale Path= in a .desktop file must not stop the program.
        var isDirectory: ObjCBool = false
        if let directory, FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory),
           isDirectory.boolValue {
            process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true)
        }
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            return nil
        } catch {
            return error
        }
    }
}
