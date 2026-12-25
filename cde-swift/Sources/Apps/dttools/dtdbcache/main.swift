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
import CDEBus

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

// Started by the session bus for a request (D-Bus activation through
// org.cde.Handler.DtDtsCache.service); ends when idle for a while.
let queue = DispatchQueue.main
let bus: DesktopBus
do { bus = try DesktopBus(queue: queue) } catch { fail("Could not connect to the session bus", error) }
bus.onLost = { exit(0) }

let idleTime = 30.0
var idle: DispatchWorkItem?
func rest() {
    idle?.cancel()
    let item = DispatchWorkItem { bus.close(); exit(0) }
    idle = item
    queue.asyncAfter(deadline: .now() + idleTime, execute: item)
}

do {
    try bus.handle(["DtDtsCache"]) { request in
        check()
        request.reply(request.arguments)
        rest()
    }
} catch { fail("Could not handle DtDtsCache", error) }
rest()
dispatchMain()
