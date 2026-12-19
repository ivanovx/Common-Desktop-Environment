// dtdbcache: checks the database of actions and data types.
//
// The C program wrote the database in the form of libDtSvc to
// /tmp/dtdbcache_$DISPLAY, for all programs to map. The Swift programs read
// the .dt files themselves and libDtSvc does it when there is no such file,
// so now there is none. What stays is to say what is wrong in the .dt files,
// and to answer the request that begins "Reload Actions": after the answer
// every program reads its database again, and an old file must not be there.

import DtSvcCore
import Foundation
import ToolTalkSwift

let log = MessageLog(program: "dtdbcache")

func removeOldCache() {
    guard var display = ProcessInfo.processInfo.environment.nonEmpty("DISPLAY") else { return }
    if let colon = display.lastIndex(of: ":"), let dot = display[colon...].firstIndex(of: ".") { display = String(display[..<dot]) }
    guard !display.contains("/") else { return }
    unlink("/tmp/dtdbcache_\(display)")
}

func check() {
    removeOldCache()
    let problems = DesktopDatabase.load().diagnostics
    if !problems.isEmpty { log.log(.warning, problems.map(\.description).joined(separator: "\n")) }
}

if CommandLine.arguments.contains("-init") {
    check()
    exit(0)
}

func fail(_ text: String, _ error: Error) -> Never {
    let message = "\(text):\n\(error)\nExiting"
    log.log(.error, message)
    FileHandle.standardError.write(Data("dtdbcache: \(message)\n".utf8))
    exit(1)
}

// Started by ttsession for a request.
let client = ToolTalkClient()
do { _ = try client.open() } catch { fail("Could not connect to ToolTalk", error) }
let descriptor: Int32
do {
    descriptor = try client.fileDescriptor()
    _ = try client.declarePtype("SDTDTSCACHE")
} catch { fail("Could not declare SDTDTSCACHE ptype", error) }

let idleTime: Int32 = 30_000
while true {
    do {
        while let message = try client.receive() {
            if message.messageClass == .request, message.state == .sent {
                if message.op == "DtDtsCache" {
                    check()
                    try message.reply()
                } else {
                    try message.reject()
                }
            }
            message.destroy()
        }
    } catch { fail("The connection to ToolTalk was lost", error) }
    var entry = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
    let ready = poll(&entry, 1, idleTime)
    if ready == 0 || (ready < 0 && errno != EINTR) { break }
}
_ = try? client.close()
