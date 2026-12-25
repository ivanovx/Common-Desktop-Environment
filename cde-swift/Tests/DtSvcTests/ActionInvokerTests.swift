import DtSvcCore
@testable import DtSvc
import ToolTalkSwift
import XCTest

/// Answers what a user would.
private final class Answers: ActionInterface {
    var replies: [[String]?] = []
    var goOn = true
    var asked: [[String]] = []
    var extra: [Int] = []
    var errors: [String] = []

    func ask(_ questions: [ActionQuestion], action: String, summary: String?, completion: @escaping ([String]?) -> Void) {
        asked.append(questions.map(\.prompt))
        completion(replies.isEmpty ? nil : replies.removeFirst())
    }
    func confirmExtraArguments(_ count: Int, action: String, completion: @escaping (Bool) -> Void) {
        extra.append(count)
        completion(goOn)
    }
    func report(_ error: String, action: String) { errors.append(error) }
}

final class ActionInvokerTests: XCTestCase {
    private var home = ""
    private let answers = Answers()

    override func setUpWithError() throws {
        home = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path + "/dtsvc-run-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: home + "/.dt/tmp", withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(atPath: home) }

    private var out: String { (try? String(contentsOfFile: home + "/out", encoding: .utf8)) ?? "" }

    private func run(_ records: String, _ name: String, _ objects: [ActionObject] = [],
                     messages: MessageSender = .shared) -> ActionResult {
        let environment = ["HOME": home, "PATH": home + ":/usr/bin:/bin"]
        var reader = DatabaseReader(kinds: DesktopDatabase.kinds, environment: environment)
        reader.read(records, file: "t.dt")
        let database = DesktopDatabase(reader)
        XCTAssertEqual(database.diagnostics, [])
        let log = MessageLog(program: "test", environment: environment)
        let invoker = ActionInvoker(database: database, environment: environment, interface: answers, messages: messages, log: log)
        var options = ActionInvoker.Options()
        options.directory = home
        let done = expectation(description: name)
        var result = ActionResult()
        invoker.invoke(name, objects, options: options, completion: { result = $0; done.fulfill() })
        wait(for: [done], timeout: 20)
        return result
    }

    private func action(_ exec: String, _ fields: String = "WINDOW_TYPE NO_STDIO") -> String {
        "ACTION A\n{\n\(fields)\nEXEC_STRING \(exec)\n}\n"
    }

    func testCommandGetsWholeArgumentsItsDirectoryAndTheLog() throws {
        try FileManager.default.createDirectory(atPath: home + "/a dir", withIntermediateDirectories: true)
        try Data().write(to: URL(fileURLWithPath: home + "/a dir/it's"))
        let result = run(action("sh -c 'pwd > $HOME/out; echo \"%(File)Arg_1%\" >> $HOME/out; echo oops >&2; exit 3'"),
                         "A", [.file("a dir/it's")])
        XCTAssertEqual(out, "\(home)/a dir\n\(home)/a dir/it's\n")
        XCTAssertEqual(result.started, 1)
        XCTAssertEqual(result.exitStatus, 3)
        XCTAssertEqual(try String(contentsOfFile: home + "/.dt/errorlog", encoding: .utf8), "oops\n")
    }

    func testErrors() {
        XCTAssertEqual(run(action("nosuchprogram"), "A").errors, [.cannotExecute("nosuchprogram")])
        XCTAssertEqual(run(action("true"), "B").errors, [.noSuchAction("B")])
        XCTAssertEqual(run(action("true", "EXEC_HOST faraway"), "A").errors, [.remoteHost(action: "A", host: "faraway")])
        XCTAssertEqual(answers.errors.count, 3)
    }

    func testOneRunForEachExtraFile() {
        let result = run(action("sh -c 'echo \"%(String)Arg_1%\" >> $HOME/out; echo >> $HOME/out'"), "A", [.file("a"), .file("b"), .file("c")])
        XCTAssertEqual(result.started, 3)
        XCTAssertEqual(Set(out.split(separator: "\n").map(String.init)), ["a", "b", "c"])
        XCTAssertEqual(answers.extra, [])
    }

    func testConfirmsExtraFiles() {
        let two = action("sh -c 'echo %(String)Arg_1% %(String)Arg_2% > $HOME/out'")
        XCTAssertEqual(run(two, "A", [.file("a"), .file("b"), .file("c")]).started, 1)
        XCTAssertEqual(out, "a b\n")
        answers.goOn = false
        XCTAssertTrue(run(two, "A", [.file("a"), .file("b"), .file("c")]).isCanceled)
        XCTAssertEqual(answers.extra, [1, 1])
    }

    func testQuestions() {
        let exec = action("sh -c 'echo \"$1|$2|$3\" > $HOME/out' sh %(String)Arg_1\"Name:\"% %\"Options:\"%")
        answers.replies = [["x", "-a 'b c'"], nil]
        XCTAssertEqual(run(exec, "A").started, 1)
        XCTAssertEqual(out, "x|-a|b c\n")
        XCTAssertEqual(answers.asked, [["Name:", "Options:"]])
        let canceled = run(exec, "A")
        XCTAssertTrue(canceled.isCanceled)
        XCTAssertEqual(canceled.started, 0)
    }

    func testBuffers() throws {
        let edit = action("sh -c 'basename \"%Arg_1%\" > $HOME/out; echo more >> \"%Arg_1%\"'")
        let writable = ActionBuffer(contents: Array("one\n".utf8), name: "my notes.txt", isWritable: true)
        XCTAssertEqual(run(edit, "A", [.buffer(writable)]).buffers, [0: Array("one\nmore\n".utf8)])
        XCTAssertEqual(out, "my notes.txt\n")
        XCTAssertEqual(run(edit, "A", [.buffer(ActionBuffer(contents: [1]))]).buffers, [:])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: home + "/.dt/tmp"), [])
    }

    /// A stand-in for the terminal shows what it was told and runs it.
    func testTerminals() throws {
        let terminal = "#!/bin/sh\necho \"$1 $2 $3\" > $HOME/out\nwhile [ \"$1\" != -e ]; do shift; done; shift\nexec \"$@\"\n"
        try terminal.write(toFile: home + "/dtterm", atomically: true, encoding: .utf8)
        chmod(home + "/dtterm", 0o755)
        let start = Date()
        let result = run(action("sh -c 'echo ran >> $HOME/out; exit 4'", "WINDOW_TYPE TERMINAL\nLABEL My Label\nTERM_OPTS -fn"), "A")
        XCTAssertEqual(out, "-title My Label -fn\nran\n")
        XCTAssertEqual(result.exitStatus, 4)
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 1.5)
    }

    /// Needs ttsession: `TT_SESSION` or a display with one. Run it under
    /// `ttsession-swift -c`.
    func testToolTalk() throws {
        guard ProcessInfo.processInfo.environment["DTSVC_TEST_TOOLTALK"] != nil else { throw XCTSkip("no ToolTalk session") }
        let handler = ToolTalkClient()
        try handler.open()
        let pattern = try handler.createPattern()
        pattern.setCategory(.handle)
        pattern.add(class: .request)
        pattern.add(scope: .session)
        try pattern.add(session: handler.defaultSession())
        for op in ["DtSvcTest_Edit", "DtSvcTest_Fail"] { pattern.add(op: op) }
        nonisolated(unsafe) var file: String?
        pattern.addCallback { message, _ in
            guard message.state == .sent else { return .proceed }
            file = message.localFile
            if message.op == "DtSvcTest_Fail" {
                message.setStatusText("not today")
                _ = try? message.fail()
            } else {
                try? message.setArg(0, .bytes(Array("changed".utf8)))
                _ = try? message.reply()
            }
            message.destroy()
            return .processed
        }
        try pattern.register()
        let source = DispatchSource.makeReadSource(fileDescriptor: try handler.fileDescriptor(), queue: DispatchQueue(label: "handler"))
        source.setEventHandler { _ = try? handler.receive() }
        source.resume()
        defer { source.cancel() }

        func record(_ name: String, _ op: String) -> String {
            """
            ACTION \(name)
            {
                TYPE TT_MSG
                TT_CLASS TT_REQUEST
                TT_SCOPE TT_SESSION
                TT_OPERATION \(op)
                TT_FILE %Arg_2%
                TT_ARG0_MODE TT_INOUT
                TT_ARG0_VTYPE %Arg_1%
                TT_ARG0_VALUE %Arg_1%
            }

            """
        }
        let records = record("Edit", "DtSvcTest_Edit") + record("Fail", "DtSvcTest_Fail") + record("Nobody", "DtSvcTest_Nobody")
        let objects: [ActionObject] = [.buffer(ActionBuffer(contents: [65], type: "T", isWritable: true)), .file("f")]
        let sender = MessageSender(client: ToolTalkClient())
        XCTAssertEqual(run(records, "Edit", objects, messages: sender).buffers, [0: Array("changed".utf8)])
        XCTAssertEqual(file, home + "/f")
        XCTAssertEqual(run(records, "Fail", objects, messages: sender).errors, [.message("not today")])
        XCTAssertEqual(run(records, "Nobody", objects, messages: sender).errors.count, 1)
        sender.close()
        // It connects again when it has to.
        XCTAssertEqual(run(records, "Edit", objects, messages: sender).errors, [])
        sender.close()
    }
}
