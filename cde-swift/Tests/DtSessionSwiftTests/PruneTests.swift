import Foundation
import XCTest
@testable import DtSessionSwift

final class PruneTests: XCTestCase {
    /// `PruneSessionDirectory`: beyond the backups kept, the oldest goes,
    /// after its DiscardCommands ran with it in the session's place.
    func testOldestBackupIsDiscarded() throws {
        let fileManager = FileManager.default
        let base = NSTemporaryDirectory() + "dtsession-swift-prune-" + UUID().uuidString
        for (name, age) in [("current", 0.0), ("current.old", 500.0), ("current.aaaaaa", 300.0),
                            ("current.bbbbbb", 200.0), ("current.cccccc", 100.0)] {
            let path = base + "/" + name
            try fileManager.createDirectory(atPath: path, withIntermediateDirectories: true)
            XCTAssertTrue(fileManager.createFile(atPath: path + "/marker", contents: Data(name.utf8)))
            try fileManager.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: path)
        }
        var paths = SessionPaths()
        paths.savePath = base
        paths.restoreSession = "current"
        paths.type = .current

        var discarded: [String] = []
        paths.pruneBackups(keep: 2, shuttingDown: false, startsHomeNext: false) { database in
            discarded.append(database)
            // The oldest backup stands in the session's place meanwhile.
            let marker = (database as NSString).deletingLastPathComponent + "/marker"
            XCTAssertEqual(fileManager.contents(atPath: marker), Data("current.aaaaaa".utf8))
        }
        XCTAssertEqual(discarded, [base + "/current/dtsession.db"])
        let names = Set(try fileManager.contentsOfDirectory(atPath: base))
        XCTAssertEqual(names, ["current", "current.old", "current.bbbbbb", "current.cccccc"])
        XCTAssertEqual(fileManager.contents(atPath: base + "/current/marker"), Data("current".utf8))

        // Within the limit nothing goes.
        discarded = []
        paths.pruneBackups(keep: 2, shuttingDown: false, startsHomeNext: false) { discarded.append($0) }
        XCTAssertEqual(discarded, [])
    }
}
