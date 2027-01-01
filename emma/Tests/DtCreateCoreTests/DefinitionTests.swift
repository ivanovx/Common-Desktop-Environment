import XCTest
@testable import DtCreateCore

final class ExecStringTests: XCTestCase {
    func testVariablesBecomeArguments() {
        XCTAssertEqual(ExecString.make("xv $1"), "xv %Arg_1%")
        XCTAssertEqual(ExecString.make("cat $* | lp"), "cat %Args% | lp")
        XCTAssertEqual(ExecString.make("diff $1 $2", prompt: "File:"), "diff %Arg_1\"File:\"% %Arg_2%")
        XCTAssertEqual(ExecString.make("echo $HOME $"), "echo $HOME $")
    }

    func testSplitIsTheReverse() {
        for (command, prompt) in [("xv $1", ""), ("diff $1 $2", "File:"), ("cat $* | lp", "Files"), ("echo 100%", ""), ("a \"$1\"", "")] {
            let split = ExecString.split(ExecString.make(command, prompt: prompt))
            XCTAssertEqual(split.command, command)
            XCTAssertEqual(split.prompt, prompt)
        }
        XCTAssertEqual(ExecString.split("acroread \"%Arg_1%\"").command, "acroread \"$1\"")
        XCTAssertEqual(ExecString.split("echo %Argument%").command, "echo %Argument%")
    }
}

final class CookieTests: XCTestCase {
    /// The number of `CalculateMagicCookie` in C for this text.
    func testSameNumberAsC() {
        let text = "ACTION Foo\n{\n     LABEL         My Foo\n     EXEC_STRING   xterm -e %Arg_1\"File:\"% # tail\n}\n\n"
            + "DATA_ATTRIBUTES X\n{\n\tICON x\n}\n"
        XCTAssertEqual(MagicCookie.compute(Array(text.utf8)), 4251)
    }

    func testStampAndCheck() {
        let text = DefinitionFile.text(sample)
        XCTAssertFalse(text.contains("nnnnn"))
        XCTAssertEqual(MagicCookie.check(text), .good)
        XCTAssertEqual(MagicCookie.check(text.replacingOccurrences(of: "imageviewer", with: "imageviewr")), .altered)
        XCTAssertEqual(MagicCookie.check("ACTION x\n{\n}\n"), .missing)
        // Comments do not count.
        XCTAssertEqual(MagicCookie.check(text + "# more\n"), .good)
    }
}

let sample: ActionDefinition = {
    var action = ActionDefinition()
    action.name = "Image Viewer"
    action.command = "imageviewer $1"
    action.prompt = "Picture:"
    action.help = "Shows pictures."
    action.windowType = .graphical
    var datatype = Datatype(name: "Image_Viewer_FILE_1")
    datatype.pattern = "*.gif"
    datatype.printCommand = "lp $1"
    datatype.help = "A GIF picture"
    var raw = Datatype(name: "RAW_PICTURE", icon: "Dtimage")
    raw.permissions = PermissionPattern(isFolder: false, checksPermissions: true, read: .on, write: .off)
    raw.contents = "RAW1"
    raw.contentStart = 4
    action.datatypes = [datatype, raw]
    action.onlyListedDatatypes = true
    return action
}()

final class DefinitionFileTests: XCTestCase {
    func testText() {
        let text = DefinitionFile.text(sample)
        XCTAssertTrue(text.contains("""
            ACTION Image_Viewer
            {
                 LABEL         Image Viewer
                 TYPE          COMMAND
                 EXEC_STRING   imageviewer %Arg_1"Picture:"%
                 ICON          Dtactn
                 WINDOW_TYPE   NO_STDIO
                 ARG_TYPE      Image_Viewer_FILE_1,RAW_PICTURE
                 DESCRIPTION   Shows pictures.
            }
            """))
        XCTAssertTrue(text.contains("""
            DATA_CRITERIA Image_Viewer_FILE_1A
            {
                 DATA_ATTRIBUTES_NAME Image_Viewer_FILE_1
                 MODE          !d
                 PATH_PATTERN  *.gif
            }
            """))
        XCTAssertTrue(text.contains("     ACTIONS       Open,Print\n"))
        XCTAssertTrue(text.contains("ACTION Image_Viewer_FILE_1_PRINT\n{\n     TYPE          COMMAND\n     EXEC_STRING   lp %Arg_1%\n"))
        XCTAssertTrue(text.contains("     MODE          !d&r&!w\n     CONTENT       4 string RAW1\n"))
        XCTAssertTrue(text.contains("     MAP_ACTION    Image_Viewer\n"))
    }

    func testReadsWhatItWrote() throws {
        XCTAssertEqual(try DefinitionFile.read(DefinitionFile.text(sample)), sample)
        var other = sample
        other.windowType = .permanentTerminal
        other.onlyListedDatatypes = false
        other.datatypes = []
        other.prompt = ""
        other.command = "xterm"
        XCTAssertEqual(try DefinitionFile.read(DefinitionFile.text(other)), other)
    }

    func testRefusesOtherFiles() {
        XCTAssertThrowsError(try DefinitionFile.read("ACTION x\n{\n}\n")) { XCTAssertEqual($0 as? DefinitionFile.ReadError, .notCreateAction) }
        let changed = DefinitionFile.text(sample).replacingOccurrences(of: "*.gif", with: "*.png")
        XCTAssertThrowsError(try DefinitionFile.read(changed)) { XCTAssertEqual($0 as? DefinitionFile.ReadError, .altered) }
    }

    func testLongHelpContinues() throws {
        var action = sample
        action.help = "First line\nsecond line"
        let text = DefinitionFile.text(action)
        XCTAssertTrue(text.contains("DESCRIPTION   First line \\\n"))
        XCTAssertEqual(try DefinitionFile.read(text).help, "First line second line")
    }
}

final class CharacteristicsTests: XCTestCase {
    func testPermissions() {
        XCTAssertEqual(PermissionPattern().text, "!d")
        XCTAssertEqual(PermissionPattern(isFolder: true).text, "d")
        let pattern = PermissionPattern(checksPermissions: true, read: .on, write: .either, execute: .off)
        XCTAssertEqual(pattern.text, "!d&r&!x")
        XCTAssertEqual(PermissionPattern(pattern.text), pattern)
        XCTAssertEqual(PermissionPattern("d"), PermissionPattern(isFolder: true))
    }

    func testDescription() {
        var datatype = Datatype(name: "X")
        datatype.pattern = "*.txt"
        datatype.contents = "abc"
        XCTAssertEqual(datatype.characteristics, "Name Pattern: *.txt\nPermission Pattern: !d\nContents: abc")
    }

    func testChecks() {
        var action = ActionDefinition()
        XCTAssertEqual(Validation.check(action), .missingName)
        action.name = "A;b"
        XCTAssertEqual(Validation.check(action), .illegalName)
        action.name = "Ab"
        XCTAssertEqual(Validation.check(action), .missingCommand)
        action.command = "ab"
        action.prompt = "File:"
        XCTAssertEqual(Validation.check(action), .missingVariable)
        action.command = "ab $1"
        action.onlyListedDatatypes = true
        XCTAssertEqual(Validation.check(action), .emptyDatatypeList)
        action.onlyListedDatatypes = false
        XCTAssertNil(Validation.check(action))
        XCTAssertEqual(action.nextDatatypeName, "Ab_FILE_1")

        XCTAssertEqual(Validation.check(Datatype(name: " "), others: []), .missingDatatypeName)
        XCTAssertEqual(Validation.check(Datatype(name: "a b"), others: []), .illegalDatatypeName)
        XCTAssertEqual(Validation.check(Datatype(name: "ab"), others: ["ab"]), .duplicateDatatypeName)
        XCTAssertEqual(Validation.checkCharacteristics(usesName: false, pattern: "", usesPermissions: false, usesContents: false, contents: ""),
                       .noCharacteristic)
        XCTAssertEqual(Validation.checkCharacteristics(usesName: true, pattern: "", usesPermissions: false, usesContents: false, contents: ""),
                       .missingNamePattern)
    }
}

final class IconTests: XCTestCase {
    func testNames() {
        XCTAssertEqual(IconFiles.baseName("/x/Dtactn.m.pm"), "Dtactn")
        XCTAssertEqual(IconFiles.baseName("Dtactn.t_m.bm"), "Dtactn")
        XCTAssertEqual(IconFiles.baseName("web-browser.svg"), "web-browser")
        XCTAssertEqual(IconFiles.names(in: ["a.m.pm", "a.t.pm", "a.m.bm", "b.svg", "README"]), ["a", "b"])
        XCTAssertEqual(IconFiles.directories(searchPath: "/h/.dt/icons/%B%M.pm:/etc/dt/appconfig/icons/%L/%B%M.pm:/h/.dt/icons/%B",
                                             defaults: ["x"]), ["/h/.dt/icons", "/etc/dt/appconfig/icons/C"])
        XCTAssertEqual(IconFiles.directories(searchPath: nil, defaults: ["x"]), ["x"])
        XCTAssertEqual(IconFiles.iconName(for: "/usr/dt/appconfig/icons/C/Dtactn.m.pm", directories: ["/usr/dt/appconfig/icons/C"]), "Dtactn")
        XCTAssertNil(IconFiles.iconName(for: "/tmp/mine.m.pm", directories: ["/usr/dt/appconfig/icons/C"]))
        XCTAssertEqual(IconFiles.iconName(for: "Dtactn", directories: []), "Dtactn")
    }

    func testFoldersIncludeTheContexts() throws {
        let root = NSTemporaryDirectory() + "folders-\(UUID().uuidString)", files = FileManager.default
        defer { try? files.removeItem(atPath: root) }
        for name in ["apps", "empty"] { try files.createDirectory(atPath: root + "/" + name, withIntermediateDirectories: true) }
        files.createFile(atPath: root + "/apps/calc.svg", contents: Data())
        XCTAssertEqual(IconFiles.folders(in: [root]), [root, root + "/apps"])
        XCTAssertEqual(IconFiles.iconName(for: root + "/apps/calc.svg", directories: IconFiles.folders(in: [root])), "calc")
    }

    func testCopies() {
        let files: Set = ["/t/mine.l.pm", "/t/mine.m.pm", "/t/mine.m.bm", "/t/mine.m_m.bm", "/t/mine.t.pm"]
        let copies = IconFiles.copies(of: "/t/mine.m.pm", as: "My_Act", into: "/h/.dt/icons", sizes: IconFiles.actionSizes) { files.contains($0) }
        XCTAssertEqual(copies.map(\.to), ["/h/.dt/icons/My_Act.l.pm", "/h/.dt/icons/My_Act.m.pm", "/h/.dt/icons/My_Act.m.bm",
                                          "/h/.dt/icons/My_Act.m_m.bm", "/h/.dt/icons/My_Act.t.pm"])
    }
}

final class StoreTests: XCTestCase {
    func testSaveWritesTheFiles() throws {
        let home = NSTemporaryDirectory() + "dtcreate-\(UUID().uuidString)"
        let pictures = home + "/pictures"
        try FileManager.default.createDirectory(atPath: pictures, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: home) }
        FileManager.default.createFile(atPath: pictures + "/cam.m.pm", contents: Data("m".utf8))
        FileManager.default.createFile(atPath: pictures + "/cam.t.pm", contents: Data("t".utf8))
        var action = sample
        action.icon = pictures + "/cam.m.pm"
        let store = ActionStore(home: home, iconDirectories: [home + "/.dt/icons"])
        let path = try store.save(action)
        XCTAssertEqual(path, home + "/.dt/types/Image_Viewer.dt")
        let text = try String(contentsOfFile: path, encoding: .utf8)
        XCTAssertTrue(text.contains("     ICON          Image_Viewer\n"))
        XCTAssertTrue(text.contains("     ICON          Dtimage\n"))
        XCTAssertEqual(try String(contentsOfFile: home + "/.dt/icons/Image_Viewer.t.pm", encoding: .utf8), "t")
        let script = try FileManager.default.attributesOfItem(atPath: home + "/Image_Viewer")
        XCTAssertEqual((script[.posixPermissions] as? NSNumber)?.intValue, 0o755)
        XCTAssertEqual(MagicCookie.check(text), .good)
    }
}
