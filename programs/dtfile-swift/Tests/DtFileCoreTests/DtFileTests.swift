import XCTest
@testable import DtFileCore

class TempTestCase: XCTestCase {
    var root = ""
    override func setUpWithError() throws {
        root = NSTemporaryDirectory() + "dtfile-test-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(atPath: root) }

    func write(_ rel: String, _ text: String = "x", mtime: TimeInterval? = nil) {
        let p = root + "/" + rel
        try? FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent,
                                                 withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: p, contents: Data(text.utf8))
        if let m = mtime { try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: m)], ofItemAtPath: p) }
    }
    func read(_ rel: String) -> String? {
        FileManager.default.contents(atPath: root + "/" + rel).map { String(decoding: $0, as: UTF8.self) }
    }
    func exists(_ rel: String) -> Bool {
        var st = stat(); return lstat(root + "/" + rel, &st) == 0
    }
}

final class OptionsTests: XCTestCase {
    func testParse() throws {
        let o = try DtFileOptions.parse(["-dir", "/tmp,host:/var", "-view", "attributes", "-order", "size",
                                         "-direction", "descending", "-grid", "off", "-restricted", "-title", "T"])
        XCTAssertEqual(o.directories, [.init(host: nil, path: "/tmp"), .init(host: "host", path: "/var")])
        XCTAssertEqual(o.view, .attributes)
        XCTAssertEqual(o.order, .size)
        XCTAssertEqual(o.direction, .descending)
        XCTAssertFalse(o.grid)
        XCTAssertTrue(o.restricted)
        XCTAssertEqual(o.dirWidth, 555)
        XCTAssertThrowsError(try DtFileOptions.parse(["-view", "huge"]))
        XCTAssertThrowsError(try DtFileOptions.parse(["-nope"]))
        XCTAssertThrowsError(try DtFileOptions.parse(["-dir"]))
    }
}

final class ListingTests: TempTestCase {
    func testClassifyFilterSort() throws {
        write("b.txt", "12345", mtime: 2000)
        write("a.txt", "1", mtime: 3000)
        write(".hidden", "h")
        write("run.sh", "#!/bin/sh")
        chmod(root + "/run.sh", 0o755)
        try FileManager.default.createDirectory(atPath: root + "/dir", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/broken", withDestinationPath: "/nonexistent/x")
        try FileManager.default.createSymbolicLink(atPath: root + "/loop", withDestinationPath: root)

        // DEFAULT_FILTER скрива „..“, затова го показваме, като изпразним списъка с типове
        var showAll = FileFilter(); showAll.types = []
        XCTAssertEqual(try DirectoryListing.read(root).map(\.name), ["a.txt", "b.txt", "broken", "dir", "loop", "run.sh"])
        let all = try DirectoryListing.read(root, filter: showAll)
        XCTAssertEqual(all.map(\.name), ["..", "a.txt", "b.txt", "broken", "dir", "loop", "run.sh"])
        let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
        XCTAssertEqual(byName["broken"]?.type, .brokenLink)
        XCTAssertEqual(byName["loop"]?.type, .recursiveLink)
        XCTAssertEqual(byName["dir"]?.type, .folder)
        XCTAssertEqual(byName["run.sh"]?.type, .executable)
        XCTAssertEqual(byName[".."]?.type, .dotFolder)

        var f = FileFilter(); f.showHidden = true
        XCTAssertTrue(try DirectoryListing.read(root, filter: f).contains { $0.name == ".hidden" })
        f.showHidden = false; f.pattern = "*.txt"
        // шаблонът важи за файловете; папките (и връзката към папка) остават
        XCTAssertEqual(try DirectoryListing.read(root, filter: f).map(\.name), ["a.txt", "b.txt", "dir", "loop"])

        let bySize = try DirectoryListing.read(root, sort: SortSpec(order: .size, direction: .descending))
        XCTAssertEqual(bySize.filter { $0.name.hasSuffix(".txt") }.map(\.name), ["b.txt", "a.txt"])
        let byDate = try DirectoryListing.read(root, filter: showAll, sort: SortSpec(order: .date, direction: .ascending))
        XCTAssertEqual(byDate.filter { $0.name.hasSuffix(".txt") }.map(\.name), ["b.txt", "a.txt"])
        XCTAssertEqual(byDate.first?.name, "..")   // „..“ остава винаги първо
    }

    func testRootHasNoParentEntry() throws {
        var showAll = FileFilter(); showAll.types = []
        XCTAssertFalse(try DirectoryListing.read("/", filter: showAll).contains { $0.name == ".." })
        XCTAssertFalse(try DirectoryListing.read(root, filter: showAll, restrictedRoot: root).contains { $0.name == ".." })
        XCTAssertTrue(try DirectoryListing.read(root, filter: showAll).contains { $0.name == ".." })
    }

    func testFilterMatchFlagFalseShowsOnlyListedTypes() throws {
        write("a.txt"); try FileManager.default.createDirectory(atPath: root + "/d", withIntermediateDirectories: true)
        var f = FileFilter(); f.matchFlag = false; f.types = [.folder]
        XCTAssertEqual(try DirectoryListing.read(root, filter: f).map(\.name), ["d"])
    }

    func testAttributesLine() throws {
        write("f.txt", "abc")
        chmod(root + "/f.txt", 0o640)
        let e = FileClassifier.entry(atPath: root + "/f.txt")!
        XCTAssertEqual(AttributeFormatter.modeString(e), "-rw-r-----")
        XCTAssertTrue(AttributeFormatter.line(e).contains(" 3 "))
    }

    func testIconicPath() {
        XCTAssertEqual(IconicPath.components(of: "/home/ivan").map(\.label), ["/", "home", "ivan"])
        XCTAssertEqual(IconicPath.components(of: "/home/ivan/src", restrictedRoot: "/home/ivan").map(\.label), ["ivan", "src"])
        XCTAssertNil(IconicPath.parent(of: "/"))
        XCTAssertEqual(IconicPath.parent(of: "/a"), "/")
        XCTAssertNil(IconicPath.parent(of: "/home/ivan", restrictedRoot: "/home/ivan"))
    }

    func testPermissionsRoundTripAndFind() throws {
        let p = Permissions(mode: 0o4755)
        XCTAssertTrue(p.setUID); XCTAssertTrue(p.ownerExecute); XCTAssertFalse(p.groupWrite)
        XCTAssertEqual(p.mode, 0o4755)
        write("s/one.txt", "needle here"); write("s/two.log", "nothing"); write("s/deep/three.txt", "NEEDLE")
        var q = FindEngine.Query(root: root); q.namePattern = "*.txt"
        XCTAssertEqual(FindEngine.find(q).map { ($0 as NSString).lastPathComponent }, ["three.txt", "one.txt"])
        q.contains = "needle"
        XCTAssertEqual(FindEngine.find(q).count, 1)
        q.caseInsensitive = true
        XCTAssertEqual(FindEngine.find(q).count, 2)
    }
}

final class TrashTests: TempTestCase {
    func testEncodeDecodeFormat() {
        let items = [TrashCan.Item(external: "/tmp/abc", internalName: "abcd"),
                     TrashCan.Item(external: "/tmp/с кирилица", internalName: "x y")]
        let text = TrashCan.encode(items)
        XCTAssertTrue(text.hasPrefix("8 4 /tmp/abc abcd\n"))
        XCTAssertEqual(TrashCan.decode(text) { _ in true }, items)
        XCTAssertEqual(TrashCan.decode(text) { $0 == "abcd" }, [items[0]])
        XCTAssertEqual(TrashCan.decode("garbage\n9 9 short\n") { _ in true }, [])
    }

    func testTrashAndRestoreWithUniqueNames() throws {
        let trash = TrashCan(home: root + "/home")
        write("w/a.txt", "one"); write("w2/a.txt", "two")
        try trash.trash([root + "/w/a.txt"])
        try trash.trash([root + "/w2/a.txt"])
        XCTAssertFalse(exists("w/a.txt"))
        let items = try trash.items()
        XCTAssertEqual(items.map(\.internalName), ["a.txt", "a_1.txt"])
        XCTAssertEqual(items[1].external, root + "/w2/a.txt")

        try trash.restore(items[1])
        XCTAssertEqual(read("w2/a.txt"), "two")
        XCTAssertEqual(try trash.items().count, 1)

        // елемент, който вече е в кошчето, не се добавя пак
        XCTAssertEqual(try trash.trash([trash.directory + "/a.txt"]).count, 0)
        try trash.empty()
        XCTAssertEqual(try trash.items(), [])
    }
}

final class SyncTests: TempTestCase {
    func testGenerateNewPath() {
        write("a.txt"); write("a_1.txt"); write(".profile"); write("arc")
        XCTAssertEqual(SyncEngine.generateNewPath(root + "/a.txt"), root + "/a_2.txt")
        XCTAssertEqual(SyncEngine.generateNewPath(root + "/.profile"), root + "/.profile_1")
        XCTAssertEqual(SyncEngine.generateNewPath(root + "/arc"), root + "/arc_1")
        XCTAssertEqual(SyncEngine.generateNewPath(root + "/new.tar.gz"), root + "/new.tar_1.gz")
    }

    func testCopyTopAndReplaceDeletesExtras() {
        write("src/f1", "1"); write("src/sub/f2", "2")
        write("dst/src/old", "old")
        var o = SyncOptions(); o.copyTop = true
        let r = SyncEngine(options: o).run(from: root + "/src", to: root + "/dst")
        XCTAssertTrue(r.ok, "\(r.errors)")
        XCTAssertEqual(read("dst/src/sub/f2"), "2")
        XCTAssertFalse(exists("dst/src/old"))
        XCTAssertEqual(r.files, 2)
        XCTAssertEqual(r.deleted, 1)
    }

    func testMergeKeepsExtras() {
        write("src/f1", "new"); write("dst/src/f1", "old"); write("dst/src/extra", "e")
        var o = SyncOptions(); o.copyTop = true; o.dontDelete = true
        XCTAssertTrue(SyncEngine(options: o).run(from: root + "/src", to: root + "/dst").ok)
        XCTAssertEqual(read("dst/src/f1"), "new")
        XCTAssertTrue(exists("dst/src/extra"))
    }

    func testPoliciesSkipRenameKeepNewDryRun() {
        write("s/a.txt", "S", mtime: 5000); write("d/a.txt", "D", mtime: 9000)
        var o = SyncOptions(); o.dontDelete = true; o.keepNew = true
        var r = SyncEngine(options: o).run(from: root + "/s", to: root + "/d")
        XCTAssertEqual(read("d/a.txt"), "D"); XCTAssertEqual(r.skipped, 1)

        o.keepNew = false; o.defaultOverwrite = .skip
        r = SyncEngine(options: o).run(from: root + "/s", to: root + "/d")
        XCTAssertEqual(read("d/a.txt"), "D")

        o.defaultOverwrite = .rename
        r = SyncEngine(options: o).run(from: root + "/s", to: root + "/d")
        XCTAssertEqual(read("d/a.txt"), "S")
        XCTAssertEqual(read("d/a_1.txt"), "D")      // старата цел е преместена

        o.defaultOverwrite = .overwrite; o.dryRun = true; o.dontDelete = false
        write("s/new.txt", "N")
        r = SyncEngine(options: o).run(from: root + "/s", to: root + "/d")
        XCTAssertFalse(exists("d/new.txt")); XCTAssertTrue(exists("d/a_1.txt")); XCTAssertEqual(r.files, 2 /* a.txt, new.txt */)
    }

    func testMoveAndSafety() {
        write("m/x.txt", "x")
        var o = SyncOptions(); o.move = true; o.copyTop = true
        try? FileManager.default.createDirectory(atPath: root + "/target", withIntermediateDirectories: true)
        XCTAssertTrue(SyncEngine(options: o).run(from: root + "/m", to: root + "/target").ok)
        XCTAssertFalse(exists("m")); XCTAssertEqual(read("target/m/x.txt"), "x")

        // цел вътре в източника и еднакви пътища се отхвърлят
        write("p/q/z")
        XCTAssertFalse(SyncEngine().run(from: root + "/p", to: root + "/p/q").ok)
        XCTAssertFalse(SyncEngine().run(from: root + "/p", to: root + "/p").ok)
        XCTAssertFalse(SyncEngine().run(from: root + "/missing", to: root + "/t").ok)
    }

    func testConfirmCallbackAndSymlinks() throws {
        write("s/a", "S"); write("d/a", "D")
        try FileManager.default.createSymbolicLink(atPath: root + "/s/ln", withDestinationPath: "a")
        var o = SyncOptions(); o.dontDelete = true
        let e = SyncEngine(options: o)
        var asked: [String] = []
        e.confirmReplace = { s, t, _ in asked.append((t as NSString).lastPathComponent); return .skip }
        let r = e.run(from: root + "/s", to: root + "/d")
        XCTAssertEqual(asked, ["a"]); XCTAssertEqual(read("d/a"), "D")
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: root + "/d/ln"), "a")
        XCTAssertEqual(r.skipped, 1)
    }

    func testFileOps() throws {
        write("f.txt")
        let new = try FileOps.rename(root + "/f.txt", to: "g.txt")
        XCTAssertTrue(new.hasSuffix("g.txt"))
        XCTAssertThrowsError(try FileOps.rename(new, to: "a/b"))
        try FileOps.makeDirectory(root + "/nd")
        XCTAssertThrowsError(try FileOps.makeDirectory(root + "/nd"))
        var p = Permissions(mode: 0o644); p.ownerExecute = true
        try FileOps.setPermissions(p, at: new)
        XCTAssertEqual(FileClassifier.entry(atPath: new)?.mode, 0o744)
    }
}
