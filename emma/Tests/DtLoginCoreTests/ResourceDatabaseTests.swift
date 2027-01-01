import XCTest
@testable import DtLoginCore

final class ResourceDatabaseTests: XCTestCase {
    func testPrecedence() {
        let db = ResourceDatabase(string: """
        *background: red
        Dtlogin*background: blue
        Dtlogin.greet.background: green
        """)
        XCTAssertEqual(db.get(name: "Dtlogin.greet.background",
                              class: "Dtlogin.Greet.Background"), "green")
        XCTAssertEqual(db.get(name: "Dtlogin.other.background",
                              class: "Dtlogin.Other.Background"), "blue")
        XCTAssertEqual(db.get(name: "Xterm.x.background",
                              class: "XTerm.X.Background"), "red")
    }

    func testNameBeatsClassBeatsQuestionMark() {
        let db = ResourceDatabase(string: """
        Dtlogin.Greet.x: class
        Dtlogin.greet.x: name
        Dtlogin.?.x: any
        Dtlogin*x: loose
        """)
        XCTAssertEqual(db.get(name: "Dtlogin.greet.x", class: "Dtlogin.Greet.X"), "name")
        XCTAssertEqual(db.get(name: "Dtlogin.zzz.x", class: "Dtlogin.Greet.X"), "class")
        XCTAssertEqual(db.get(name: "Dtlogin.zzz.x", class: "Dtlogin.Other.X"), "any")
    }

    func testTightBindingNeedsExactDepth() {
        let db = ResourceDatabase(string: "Dtlogin.x: v")
        XCTAssertEqual(db.get(name: "Dtlogin.x", class: "Dtlogin.X"), "v")
        XCTAssertNil(db.get(name: "Dtlogin.greet.x", class: "Dtlogin.Greet.X"))
        XCTAssertNil(db.get(name: "Other.x", class: "Other.X"))
    }

    func testFileSyntax() {
        let db = ResourceDatabase(string: #"""
        ! comment
        # another comment
        Dtlogin.servers:   Xservers
        Dtlogin*session:\ /bin/x\ y
        Dtlogin.long: abc\
        def
        Dtlogin.esc: a\\b\n\101
        no colon line
        Dtlogin.trail:value  
        """#)
        func get(_ n: String) -> String? { db.get(name: "Dtlogin.\(n)", class: "Dtlogin.\(n)") }
        XCTAssertEqual(get("servers"), "Xservers")
        XCTAssertEqual(get("session"), " /bin/x y")
        XCTAssertEqual(get("long"), "abcdef")
        XCTAssertEqual(get("esc"), "a\\b\nA")
        XCTAssertEqual(get("trail"), "value  ")
    }

    func testPutReplaces() {
        var db = ResourceDatabase()
        db.put(specifier: "Dtlogin.a", value: "1")
        db.put(specifier: "Dtlogin.a", value: "2")
        XCTAssertEqual(db.get(name: "Dtlogin.a", class: "Dtlogin.A"), "2")
        XCTAssertEqual(db.entries.count, 1)
    }

    func testParseCommand() {
        var db = ResourceDatabase()
        let rest = db.parseCommand(
            options: ResourceLoader.optionTable, appName: "Dtlogin",
            argv: ["dtlogin", "-udpPort", "1234", "-nodaemon", "-xrm", "Dtlogin*foo: bar",
                   "-session", "/s", "stray"])
        XCTAssertEqual(rest, ["dtlogin", "stray"])
        XCTAssertEqual(db.get(name: "Dtlogin.requestPort", class: "Dtlogin.RequestPort"), "1234")
        XCTAssertEqual(db.get(name: "Dtlogin.daemonMode", class: "Dtlogin.DaemonMode"), "false")
        XCTAssertEqual(db.get(name: "Dtlogin.x.foo", class: "Dtlogin.X.Foo"), "bar")
        XCTAssertEqual(db.get(name: "Dtlogin.x.session", class: "Dtlogin.X.Session"), "/s")
    }

    func testSkipArgKeepsOptionAndValue() {
        var db = ResourceDatabase()
        let rest = db.parseCommand(
            options: ResourceLoader.configTable, appName: "Dtlogin",
            argv: ["dtlogin", "-server", ":1 local X", "-config", "/c"])
        XCTAssertEqual(rest, ["dtlogin", "-server", ":1 local X"])
        XCTAssertEqual(db.get(name: "Dtlogin.configFile", class: "Dtlogin.ConfigFile"), "/c")
    }
}
