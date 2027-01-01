@testable import DtSvcCore
import XCTest

final class DtSvcCoreTests: XCTestCase {
    private var directory = ""

    override func setUpWithError() throws {
        directory = NSTemporaryDirectory() + "dtsvc-tests-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        directory = URL(fileURLWithPath: directory).resolvingSymlinksInPath().path
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: directory) }

    private func database(_ text: String, _ environment: Environment = ["HOME": "/home/me"]) -> DesktopDatabase {
        var reader = DatabaseReader(kinds: DesktopDatabase.kinds, environment: environment)
        reader.read(text, file: "test.dt")
        return DesktopDatabase(reader)
    }

    @discardableResult
    private func write(_ name: String, _ contents: String = "", mode: Int = 0o644) throws -> String {
        let path = directory + "/" + name
        try Data(contents.utf8).write(to: URL(fileURLWithPath: path))
        chmod(path, mode_t(mode))
        return path
    }

    // MARK: reader

    private func read(_ text: String, _ environment: Environment = [:]) -> DatabaseReader {
        var reader = DatabaseReader(kinds: DesktopDatabase.kinds, environment: environment)
        reader.read(text, file: "t.dt")
        return reader
    }

    func testReaderExpandsVariablesAndContinuations() {
        let reader = read("""
        set DtDbVersion=1.0
        set TOP=/usr/dt
        set BIN=${TOP}/bin
        # comment
        ACTION One
        {
            LABEL        Edit it\u{20}\u{20}
            EXEC_STRING  $BIN/a \\
                         $HOME \\$HOME $NONE. $1 \\\\x
        }
        """.replacingOccurrences(of: "\n", with: "\r\n"), ["HOME": "/h"])
        XCTAssertEqual(reader.diagnostics, [])
        XCTAssertEqual(reader.records.first?["LABEL"], "Edit it")
        XCTAssertEqual(reader.records.first?["EXEC_STRING"], "/usr/dt/bin/a /h $HOME . $1 \\x")
    }

    func testReaderRejectsBrokenRecordsAndKeepsOthers() {
        let reader = read("""
        ACTION NoBrace
            LABEL x
        ACTION Twice
        {
        {
        }
        ACTION Cut
        {
            LABEL a \\
        }
        ACTION Good
        {
            LABEL good
        }
        ACTION Open
        {
        """)
        XCTAssertEqual(reader.records.map(\.name), ["Good"])
        XCTAssertEqual(reader.diagnostics.count, 4)
    }

    func testReaderChecksVersion() {
        XCTAssertEqual(read("set DtDbVersion=2.0\nACTION A\n{\n}\n").records, [])
        XCTAssertEqual(read("set A=1\nset DtDbVersion=1.0\nACTION A\n{\n}\n").records, [])
    }

    // MARK: actions

    func testActionChecks() {
        let db = database("""
        ACTION Good
        {
            EXEC_STRING x
            WINDOW_TYPE wrong
            NONSENSE y
        }
        ACTION Mixed
        {
            EXEC_STRING x
            MAP_ACTION y
        }
        ACTION Relative
        {
            EXEC_STRING x
            CWD tmp
        }
        ACTION NoType
        {
            TYPE TT_MSG
            TT_CLASS TT_REQUEST
            TT_SCOPE TT_SESSION
            TT_OPERATION Op
            TT_ARG0_MODE TT_IN
        }
        """)
        XCTAssertEqual(db.actionNames, ["Good"])
        XCTAssertEqual(db.diagnostics.count, 5)
        XCTAssertEqual(db.label(of: "Good"), "Good")
        XCTAssertEqual(db.icon(of: "Good"), "Dtactn")
    }

    func testChoosesByArguments() throws {
        func action(_ label: String, _ fields: String) -> String { "ACTION Open\n{\nLABEL \(label)\n\(fields)\nEXEC_STRING x\n}\n" }
        let db = database(action("any", "") + action("text", "ARG_TYPE TEXT,MAIL") + action("two", "ARG_COUNT 2")
            + action("many", "ARG_COUNT >2") + action("buffer", "ARG_CLASS BUFFER") + action("readonly", "ARG_TYPE TEXT\nARG_MODE !w")
            + action("again", ""))
        func label(_ objectClass: String? = "FILE", _ type: String? = nil, _ writable: Bool = true, _ count: Int = 1) -> String? {
            db.action("Open", for: .init(objectClass: objectClass, type: type, isWritable: writable, count: count))?.label
        }
        XCTAssertEqual(label(), "any")
        XCTAssertEqual(label(nil, nil, true, 0), "any")
        XCTAssertEqual(label("FILE", "MAIL"), "text")
        XCTAssertEqual(label("FILE", "TEXT", false), "readonly")
        XCTAssertEqual(label("FILE", nil, true, 2), "two")
        XCTAssertEqual(label("FILE", nil, true, 5), "many")
        XCTAssertEqual(label("BUFFER", "TEXT"), "buffer")
        XCTAssertEqual(db.label(of: "Open"), "any")
    }

    func testMaps() throws {
        let db = database("""
        ACTION A
        {
            LABEL First
            TYPE MAP
            MAP_ACTION B
        }
        ACTION B
        {
            EXEC_STRING x
        }
        ACTION Loop
        {
            TYPE MAP
            MAP_ACTION Loop
        }
        ACTION Lost
        {
            TYPE MAP
            MAP_ACTION Nowhere
        }
        """)
        let resolved = try db.resolve("A", objects: [])
        XCTAssertEqual(resolved.label, "First")
        XCTAssertEqual(resolved.action.name, "B")
        XCTAssertThrowsError(try db.resolve("Loop", objects: [])) { XCTAssertEqual($0 as? ActionError, .tooManyMaps("Loop")) }
        XCTAssertThrowsError(try db.resolve("Lost", objects: [])) { XCTAssertEqual($0 as? ActionError, .noSuchAction("Nowhere")) }
    }

    // MARK: templates and plans

    func testTemplates() {
        let keyword = ActionKeyword(subject: .argument(2), isFile: false, prompt: "Name:")
        XCTAssertEqual(ActionTemplate("a %(String)Arg_2\"Name:\"% 100%% b").pieces,
                       [.text("a "), .keyword(keyword), .text(" 100% b")])
        XCTAssertEqual(ActionTemplate("%no%LocalHost%").pieces,
                       [.text("%no"), .keyword(ActionKeyword(subject: .localHost, isFile: false, prompt: nil))])
        XCTAssertEqual(ActionTemplate("%Arg_0%").pieces, [.text("%Arg_0%")])
        XCTAssertEqual(ActionTemplate("%\"Which?\"%").keywords, [ActionKeyword(subject: .answer, isFile: false, prompt: "Which?")])
    }

    private func command(_ exec: String, _ files: [String], answers: [String] = [], raw: Bool = false) throws -> [String] {
        let db = database("ACTION A\n{\nEXEC_STRING \(exec)\n}\n")
        var objects = files.map { db.type(.file($0), directory: "/d") }
        for index in objects.indices { objects[index].isRawText = raw }
        let planner = ActionPlanner(dataTypes: db.dataTypes, hosts: ActionHosts(local: "here"))
        let plan = planner.plan(try db.resolve("A", objects: objects), objects: objects, answers: answers, directory: "/d")
        guard case .command(let command)? = plan else { XCTFail("not a command"); return [] }
        return command.arguments
    }

    func testArgumentsStayWhole() throws {
        XCTAssertEqual(try command("edit -x %Arg_1% end", ["a b'c"]), ["edit", "-x", "/d/a b'c", "end"])
        XCTAssertEqual(try command("edit \"%(String)Arg_1%\" %Args%", ["a b", "c", "d e"]), ["edit", "a b", "/d/c", "/d/d e"])
        XCTAssertEqual(try command("edit %Arg_1% --on=%LocalHost%", []), ["edit", "--on=here"])
        XCTAssertEqual(try command("run %\"Options:\"% x", [], answers: ["-a 'b c'"]), ["run", "-a", "b c", "x"])
        XCTAssertEqual(try command("man %(String)Arg_1%", ["3 printf"], raw: true), ["man", "3", "printf"])
    }

    func testArgumentsInShellCodeAreQuoted() throws {
        let name = "a';$(touch x)\"`b"
        for exec in ["sh -c 'printf %%s %(String)Arg_1%'", "/bin/sh -c 'printf %%s \"%(String)Arg_1%\"'",
                     "/bin/sh -c \"printf %%s '%(String)Arg_1%'\""] {
            let words = try command(exec, [name])
            XCTAssertEqual(words.count, 3, exec)
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = Array(words.dropFirst())
            process.standardOutput = pipe
            try process.run()
            process.waitUntilExit()
            XCTAssertEqual(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), name, exec)
        }
    }

    func testQuestionsAndUnusedArguments() {
        let db = database("""
        ACTION One
        {
            EXEC_STRING x %Arg_1"File:"% %"Options:"% %Arg_1"Again:"%
        }
        ACTION Two
        {
            EXEC_STRING x %Arg_2% %Arg_1%
        }
        ACTION All
        {
            EXEC_STRING x %Args%
        }
        """)
        let one = db.actions(named: "One")[0], two = db.actions(named: "Two")[0], all = db.actions(named: "All")[0]
        XCTAssertEqual(one.questions(for: 0).map(\.prompt), ["File:", "Options:"])
        XCTAssertEqual(one.questions(for: 1).map(\.prompt), ["Options:"])
        XCTAssertEqual([one.arity, two.arity, all.arity], [.single, .multiple, .multiple])
        XCTAssertEqual([one, two, all].map { $0.unusedArguments(of: 3) }, [2, 1, 0])
    }

    func testMessagePlan() throws {
        let path = try write("note.txt")
        let db = database("""
        DATA_CRITERIA T
        {
            DATA_ATTRIBUTES_NAME TEXT
            NAME_PATTERN *.txt
        }
        DATA_ATTRIBUTES TEXT
        {
            MEDIA ISO_Latin_1
        }
        ACTION Edit
        {
            TYPE TT_MSG
            TT_CLASS TT_REQUEST
            TT_SCOPE TT_SESSION
            TT_OPERATION Edit
            TT_FILE %Arg_1%
            TT_ARG0_MODE TT_INOUT
            TT_ARG0_VTYPE %Arg_1%
            TT_ARG1_MODE TT_IN
            TT_ARG1_VTYPE number
            TT_ARG1_REP_TYPE TT_REP_INTEGER
            TT_ARG1_VALUE 0x10
            TT_ARG2_MODE TT_IN
            TT_ARG2_VTYPE string
            TT_ARG2_VALUE %Arg_2%
        }
        """)
        let objects = [db.type(.file("note.txt"), directory: directory), db.type(.file("word"), directory: directory)]
        let planner = ActionPlanner(dataTypes: db.dataTypes, hosts: ActionHosts(local: "here"))
        guard case .message(let plan)? = planner.plan(try db.resolve("Edit", objects: objects), objects: objects,
                                                      directory: "/") else { return XCTFail("not a message") }
        XCTAssertEqual(plan.file, path)
        XCTAssertEqual(plan.arguments.map(\.type), ["ISO_Latin_1", "number", "string"])
        XCTAssertEqual(plan.arguments.map(\.value), [.none, .integer(16), .text("word")])
    }

    func testWordSplitting() {
        XCTAssertEqual(WordBuilder.split(#"a  "b c"d 'e "f' g\ h "i\"j\k" '' "#), ["a", "b cd", "e \"f", "g h", "i\"j\\k", ""])
    }

    // MARK: data types

    func testGlob() {
        for (pattern, text, expected) in [
            ("*.txt", "a.txt", true), ("*.txt", "a.txt.gz", false), ("a?c", "aжc", true), ("*.[1-9]*", "ls.1x", true),
            ("[!a]*", "abc", false), ("*/man/man*/*", "/usr/man/man1/ls", true), ("*a*b", "xaab", true), ("", "", true),
        ] { XCTAssertEqual(Glob(pattern).matches(text), expected, "\(pattern) \(text)") }
    }

    func testDataTypes() throws {
        let db = database("""
        DATA_CRITERIA Any
        {
            DATA_ATTRIBUTES_NAME DATA
            MODE f
        }
        DATA_CRITERIA Exec
        {
            DATA_ATTRIBUTES_NAME EXECUTABLE
            MODE f&x
        }
        DATA_CRITERIA Dir
        {
            DATA_ATTRIBUTES_NAME FOLDER
            MODE d
        }
        DATA_CRITERIA Txt
        {
            DATA_ATTRIBUTES_NAME TEXT
            NAME_PATTERN *.txt
        }
        DATA_CRITERIA Core
        {
            DATA_ATTRIBUTES_NAME CORE
            NAME_PATTERN core
        }
        DATA_CRITERIA CoreTxt
        {
            DATA_ATTRIBUTES_NAME CORETEXT
            NAME_PATTERN core*.txt
        }
        DATA_CRITERIA Gif
        {
            DATA_ATTRIBUTES_NAME GIF
            CONTENT 0 string GIF8
        }
        DATA_CRITERIA Jpeg
        {
            DATA_ATTRIBUTES_NAME JPEG
            CONTENT 0 byte 0377 0330
        }
        DATA_CRITERIA Hidden
        {
            DATA_ATTRIBUTES_NAME HIDDEN
            NAME_PATTERN .\\!*
        }
        DATA_ATTRIBUTES TEXT
        {
            ACTIONS Open,Print
            LABEL %base%-%suffix%-`echo %name%`
        }
        ACTION Dtcalc
        {
            LABEL Calculator
            EXEC_STRING dtcalc
        }
        """)
        func type(_ name: String, _ contents: String = "x", mode: Int = 0o644) throws -> String {
            db.dataTypes.type(ofFile: try write(name, contents, mode: mode))
        }
        XCTAssertEqual(try type("plain"), "DATA")
        XCTAssertEqual(try type("run", mode: 0o755), "EXECUTABLE")
        XCTAssertEqual(try type("a.txt"), "TEXT")
        XCTAssertEqual(try type("core"), "CORE")
        XCTAssertEqual(try type("core1.txt"), "CORETEXT")
        XCTAssertEqual(try type("pic", "GIF89a"), "GIF")
        XCTAssertEqual(try type(".!x"), "HIDDEN")
        XCTAssertEqual(try type("Dtcalc", mode: 0o755), "Dtcalc")
        XCTAssertEqual(try type("Dtcalc"), "DATA")
        XCTAssertEqual(db.dataTypes.type(ofFile: directory), "FOLDER")
        try "DIR_INFO\n{\n\tDATA_ATTRIBUTES_NAME\tSPECIAL\n}\n"
            .write(toFile: directory + "/.DtDirDataType", atomically: true, encoding: .utf8)
        XCTAssertEqual(db.dataTypes.type(ofFile: directory), "SPECIAL")
        XCTAssertEqual(db.dataTypes.type(ofFile: directory + "/absent"), "UNKNOWN")
        symlink("nowhere", directory + "/broken")
        symlink("round", directory + "/round")
        XCTAssertEqual(db.dataTypes.type(ofFile: directory + "/broken"), "BROKEN_LINK")
        XCTAssertEqual(db.dataTypes.type(ofFile: directory + "/round"), "RECURSIVE_LINK")
        XCTAssertEqual(db.dataTypes.type(ofBuffer: [0xFF, 0xD8, 1]), "JPEG")
        XCTAssertEqual(db.dataTypes.type(ofBuffer: [1], name: "b.txt"), "TEXT")
        XCTAssertEqual(db.dataTypes.actions(of: "TEXT"), ["Open", "Print"])
        XCTAssertEqual(db.dataTypes.attribute("LABEL", of: "TEXT", file: "/x/a'$(b).c.txt"), "a'$(b).c-txt-a'$(b).c.txt")
        XCTAssertEqual(db.dataTypes.attribute("LABEL", of: "Dtcalc"), "Calculator")
    }

    func testConditions() {
        func value(_ text: String, _ yes: Set<String>) -> Bool { Condition(text) { $0 }.evaluate(yes.contains) }
        XCTAssertTrue(value("d|l", ["l"]))
        XCTAssertFalse(value("d&!w", ["d", "w"]))
        XCTAssertTrue(value("d & !w", ["d"]))
        XCTAssertTrue(value("!d", []))
    }

    // MARK: paths, environment, log

    func testSearchPath() throws {
        for path in ["/home/.dt/types", "/etc/appconfig/types/C", "/dt/appconfig/types/bg_BG.UTF-8"] {
            try FileManager.default.createDirectory(atPath: directory + path, withIntermediateDirectories: true)
        }
        var environment = ["HOME": directory + "/home", "EDS_CONFIGURATION_TOP": directory + "/etc",
                           "EDS_INSTALLATION_TOP": directory + "/dt", "LANG": "bg_BG.UTF-8"]
        XCTAssertEqual(DatabasePath.directories(environment).map { $0.dropFirst(directory.count) },
                       ["/home/.dt/types", "/etc/appconfig/types/C", "/etc/appconfig/types", "/dt/appconfig/types/bg_BG.UTF-8", "/dt/appconfig/types"])
        environment["DTDATABASESEARCHPATH"] = "relative,\(directory)/home,/absent-directory"
        XCTAssertEqual(DatabasePath.directories(environment), [directory + "/home"])
        XCTAssertEqual(LocaleParts("bg_BG.UTF-8").expand("%L|%l|%t|%c|%%"), "bg_BG.UTF-8|bg|BG|UTF-8|%")
    }

    func testEnvironment() {
        var environment = ["PATH": "/bin:/usr/bin", "HOME": "/h", "NLSPATH": "/mine", "EDS_INSTALLATION_TOP": "/usr/dt"]
        var desktop = DesktopEnvironment()
        desktop.prepare(&environment, sessionManager: "local/x")
        XCTAssertEqual(environment["PATH"], "/bin:/usr/dt/bin:/usr/bin")
        XCTAssertEqual(environment["NLSPATH"], "/mine:/usr/dt/lib/nls/msg/%L/%N.cat:/usr/dt/lib/nls/msg/C/%N.cat")
        XCTAssertEqual(environment["SESSION_MANAGER"], "local/x")
        XCTAssertTrue(environment["XMICONSEARCHPATH"]!.hasPrefix("/h/.dt/icons/%B%M.pm:"))
        let once = environment
        desktop.restore(&environment)
        XCTAssertEqual(environment["NLSPATH"], "/mine")
        XCTAssertNil(environment["XMICONSEARCHPATH"])
        var again = once
        desktop.prepare(&again)
        XCTAssertEqual(again, once)
    }

    func testSessionDirectories() {
        func create(_ restore: String?) -> String? {
            SessionDirectories.create(home: directory, displayName: "host.dom:0.0", restoreDirectory: restore)
                .map { String($0.dropFirst(directory.count)) }
        }
        XCTAssertEqual(create(nil), "/.dt/sessions")
        XCTAssertEqual(create("display"), "/.dt/host:0")
        XCTAssertEqual(create(nil), "/.dt/host:0")
        XCTAssertEqual(create("sessions"), "/.dt/sessions")
        XCTAssertEqual(SessionDirectories.displayDirectory("averylonghostname:10"), "averylongho:10")
    }

    func testLog() throws {
        let log = MessageLog(program: "dttest", environment: ["HOME": directory])
        try FileManager.default.createDirectory(atPath: directory + "/.dt", withIntermediateDirectories: true)
        log.log(.warning, "one")
        log.log(.error, "two\n")
        let text = try String(contentsOfFile: directory + "/.dt/errorlog", encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("*** WARNING(3): dttest: PID \(getpid()): "), text)
        XCTAssertTrue(text.hasSuffix("\ntwo\n\n"), text)
    }

    /// The databases of this repository, as they are before installation.
    func testRepositoryDatabases() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../config/types").standardizedFileURL.path
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: sources) else { throw XCTSkip("no sources") }
        var reader = DatabaseReader(kinds: DesktopDatabase.kinds, environment: ["HOME": "/h"])
        for name in names.sorted() where name.hasSuffix(".dt") || name.hasSuffix(".dt.src") {
            let text = String(decoding: FileManager.default.contents(atPath: sources + "/" + name) ?? Data(), as: UTF8.self)
            reader.read(text.replacingOccurrences(of: "XCOMM", with: "#"), file: name)
        }
        let db = DesktopDatabase(reader)
        for diagnostic in db.diagnostics { print(diagnostic) }
        print("actions \(db.actionNames.count), types \(db.dataTypes.typeNames.count)")
        XCTAssertGreaterThan(db.actionNames.count, 100)
        XCTAssertEqual(try db.dataTypes.type(ofFile: write("a.c", "int x;")), "C_SRC")
    }
}
