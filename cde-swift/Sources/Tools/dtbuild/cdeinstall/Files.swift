import DtBuildCore
import Foundation

// MARK: Files

let fm = FileManager.default

struct Step: Error, CustomStringConvertible { let description: String }

@discardableResult
func run(_ argv: [String], cwd: String? = nil, env: [String: String] = [:],
         stdin: String? = nil, stdout: String? = nil, quiet: Bool = false) throws -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = argv
    if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
    var environment = ProcessInfo.processInfo.environment
    for (k, v) in env { environment[k] = v }
    p.environment = environment
    if let stdin { p.standardInput = FileHandle(forReadingAtPath: stdin) }
    if let stdout {
        fm.createFile(atPath: stdout, contents: nil)
        p.standardOutput = FileHandle(forWritingAtPath: stdout)
    } else if quiet {
        p.standardOutput = FileHandle.nullDevice
    }
    try p.run()
    p.waitUntilExit()
    return p.terminationStatus
}

func mustRun(_ argv: [String], cwd: String? = nil, env: [String: String] = [:]) throws {
    let status = try run(argv, cwd: cwd, env: env)
    if status != 0 { throw Step(description: "\(argv.joined(separator: " ")) failed (\(status))") }
}

func makeDirectory(_ path: String) throws {
    try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
}

func setMode(_ path: String, _ mode: Int) throws {
    try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
}

func read(_ path: String) throws -> Data {
    guard let data = fm.contents(atPath: path) else { throw Step(description: "cannot read \(path)") }
    return data
}

func text(_ path: String) throws -> String {
    let data = try read(path)
    return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
}

func files(in dir: String) -> [String] {
    ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted()
}
