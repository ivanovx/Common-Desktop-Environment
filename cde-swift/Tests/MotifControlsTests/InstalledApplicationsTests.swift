import DtPanelCore
import Foundation
import MotifDesktop
import MotifX11
import XCTest

final class InstalledApplicationsTests: XCTestCase {
    private var data: URL!
    private var folder: URL { data.appendingPathComponent("applications") }
    private let scheduler = TimerScheduler()
    private let mailbox = MainThreadMailbox()

    override func setUpWithError() throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("cde-apps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: data) }

    private func install(_ name: String, in folder: URL? = nil) throws {
        let folder = folder ?? self.folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "[Desktop Entry]\nType=Application\nName=\(name)\nExec=\(name)\nCategories=Utility;\n"
            .write(to: folder.appendingPathComponent("\(name).desktop"), atomically: true, encoding: .utf8)
    }

    /// What the event loop of a program does, until `done`.
    private func runLoop(_ source: X11EventLoop.Source, seconds: Double = 6, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end {
            var descriptor = pollfd(fd: source.fileDescriptor, events: Int16(POLLIN), revents: 0)
            if poll(&descriptor, 1, 20) > 0 { XCTAssertTrue(source.service()) }
            mailbox.drain()
            scheduler.fireDue()
        }
        return done()
    }

    func testProgramsAppearAndLeaveWhileRunning() throws {
        let applications = InstalledApplications(catalog: DesktopApplicationCatalog(dataDirectories: [data]),
                                                 scheduler: scheduler, mailbox: mailbox)
        let source = try XCTUnwrap(applications.source)
        var changes = 0
        applications.changed = { changes += 1 }
        func names() -> [String] { applications.groups.flatMap(\.applications).map(\.name) }

        applications.refresh()
        XCTAssertFalse(runLoop(source, seconds: 0.5) { changes > 0 })
        // The folder itself does not exist yet.
        try install("editor")
        XCTAssertTrue(runLoop(source) { names() == ["editor"] })
        try install("player", in: folder.appendingPathComponent("kde"))
        XCTAssertTrue(runLoop(source) { names() == ["editor", "player"] })
        try FileManager.default.removeItem(at: folder.appendingPathComponent("editor.desktop"))
        XCTAssertTrue(runLoop(source) { names() == ["player"] })
        XCTAssertEqual(changes, 3)

        // Another file is no reason to read everything again.
        try Data().write(to: data.appendingPathComponent("notes.txt"))
        XCTAssertFalse(runLoop(source, seconds: 2) { changes > 3 })
    }

    func testReplacedFolderIsWatchedAnew() throws {
        try install("one")
        let watch = FolderWatch()
        watch.watch([folder.path])
        func isNoticed() -> Bool {
            var descriptor = pollfd(fd: watch.fileDescriptor, events: Int16(POLLIN), revents: 0)
            defer { watch.drain() }
            return poll(&descriptor, 1, 500) > 0
        }
        try FileManager.default.removeItem(at: folder)
        XCTAssertTrue(isNoticed())
        try install("two")
        watch.watch([folder.path])
        watch.drain()
        try install("three")
        XCTAssertTrue(isNoticed())
        watch.watch([])
        watch.drain()
        XCTAssertTrue(watch.isEmpty)
        try install("four")
        XCTAssertFalse(isNoticed())
    }
}
