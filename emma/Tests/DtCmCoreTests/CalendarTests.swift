import XCTest
@testable import DtCmCore

final class CalendarTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Sofia")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func starts(_ e: CalendarEntry, _ from: Date, _ to: Date) -> [Int] {
        e.occurrences(from: from, to: to, calendar: cal).map { cal.component(.day, from: $0) }
    }

    func testDailyWithCountAndExceptions() {
        var e = CalendarEntry(summary: "Standup", start: date(2026, 12, 1), repeats: .daily, count: 5)
        XCTAssertEqual(starts(e, date(2026, 12, 1, 0), date(2026, 12, 31)), [1, 2, 3, 4, 5])
        XCTAssertTrue(e.exclude(date(2026, 12, 3)))
        XCTAssertEqual(starts(e, date(2026, 12, 1, 0), date(2026, 12, 31)), [1, 2, 4, 5])
        XCTAssertEqual(e.ordinal(of: date(2026, 12, 4), calendar: cal), 3)
        XCTAssertTrue(e.end(before: date(2026, 12, 4), calendar: cal))
        XCTAssertEqual(starts(e, date(2026, 12, 1, 0), date(2026, 12, 31)), [1, 2])
    }

    func testMonthlySkipsShortMonthsAndLastWeekday() {
        let e = CalendarEntry(summary: "Pay", start: date(2026, 1, 31), repeats: .monthlyByDate)
        let months = e.occurrences(from: date(2026, 1, 1), to: date(2026, 8, 1), calendar: cal)
            .map { cal.component(.month, from: $0) }
        XCTAssertEqual(months, [1, 3, 5, 7])
        // 29 Dec 2026 is the last Tuesday; the next ones are 26 Jan and 23 Feb 2027.
        let last = CalendarEntry(summary: "Review", start: date(2026, 12, 29), repeats: .monthlyByWeekday(last: true))
        XCTAssertEqual(last.occurrences(from: date(2026, 12, 1), to: date(2027, 3, 1), calendar: cal)
            .map { cal.component(.day, from: $0) }, [29, 26, 23])
        // 2nd Thursday: 10 Dec 2026, 14 Jan 2027.
        let second = CalendarEntry(summary: "Club", start: date(2026, 12, 10), repeats: .monthlyByWeekday(last: false))
        XCTAssertEqual(second.occurrences(from: date(2026, 12, 1), to: date(2027, 2, 1), calendar: cal)
            .map { cal.component(.day, from: $0) }, [10, 14])
    }

    func testWeekdaySetsAndJumping() {
        let e = CalendarEntry(summary: "Gym", start: date(2026, 12, 1), repeats: .monWedFri)
        // December 2030: Mondays, Wednesdays and Fridays of its first week.
        let days = e.occurrences(from: date(2030, 12, 1, 0), to: date(2030, 12, 8, 0), calendar: cal)
            .map { cal.component(.weekday, from: $0) }
        XCTAssertEqual(days, [2, 4, 6])
        let yearly = CalendarEntry(summary: "Leap", start: date(2024, 2, 29), repeats: .yearly)
        XCTAssertEqual(yearly.occurrences(from: date(2024, 1, 1), to: date(2033, 1, 1), calendar: cal)
            .map { cal.component(.year, from: $0) }, [2024, 2028, 2032])
    }

    func testICalendarRoundTrip() {
        var e = CalendarEntry(uid: "a1", summary: "Team; meeting, room 2\nsecond line", details: "notes",
                              start: date(2026, 12, 24), end: date(2026, 12, 24, 10, 30),
                              privacy: .timeOnly, repeats: .monthlyByWeekday(last: false), count: 6,
                              reminders: [.init(.popup, lead: 900), .init(.mail, lead: 86400, mailTo: "me@host")])
        _ = e.exclude(date(2027, 1, 28))
        let text = ICalendar.text([e], calendar: cal, now: date(2026, 1, 1))
        XCTAssertTrue(text.contains("RRULE:FREQ=MONTHLY;BYDAY=4TH;COUNT=6\r\n"))
        XCTAssertTrue(text.contains("SUMMARY:Team\\; meeting\\, room 2\\nsecond line\r\n"))
        XCTAssertTrue(text.contains("TRIGGER:-PT15M\r\n"))
        XCTAssertTrue(text.contains("TRIGGER:-P1D\r\n"))
        let back = ICalendar.entries(text, calendar: cal)
        XCTAssertEqual(back, [e])
    }

    func testICalendarFromOtherPrograms() {
        let text = """
        BEGIN:VCALENDAR\r
        BEGIN:VTIMEZONE\r
        TZID:Europe/Sofia\r
        BEGIN:STANDARD\r
        DTSTART:19701025T040000\r
        END:STANDARD\r
        END:VTIMEZONE\r
        BEGIN:VEVENT\r
        UID:x@y\r
        DTSTART:20261224T070000Z\r
        DURATION:PT2H\r
        SUMMARY:Long summary that is folded over\r
          two lines\r
        RRULE:FREQ=WEEKLY;BYDAY=TU,TH;UNTIL=20270131T000000Z\r
        EXDATE;TZID=Europe/Sofia:20261229T090000\r
        BEGIN:VALARM\r
        ACTION:AUDIO\r
        TRIGGER:-PT5M\r
        END:VALARM\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:holiday\r
        DTSTART;VALUE=DATE:20261225\r
        DTEND;VALUE=DATE:20261226\r
        SUMMARY:Christmas\r
        END:VEVENT\r
        END:VCALENDAR\r
        """
        let entries = ICalendar.entries(text, calendar: cal)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].start, date(2026, 12, 24))
        XCTAssertEqual(entries[0].end, date(2026, 12, 24, 11))
        XCTAssertEqual(entries[0].summary, "Long summary that is folded over two lines")
        XCTAssertEqual(entries[0].repeats, .tueThu)
        XCTAssertEqual(entries[0].exceptions, [date(2026, 12, 29)])
        XCTAssertEqual(entries[0].reminders, [.init(.beep, lead: 300)])
        XCTAssertFalse(entries[1].showsTime)
        XCTAssertNil(entries[1].end)
    }

    func testFolding() {
        let line = "DESCRIPTION:" + String(repeating: "ж", count: 60)
        let parts = ICalendar.fold(line)
        XCTAssertTrue(parts.allSatisfy { $0.utf8.count <= 75 })
        XCTAssertEqual(ICalendar.unfold(parts.joined(separator: "\r\n")), [line])
    }

    func testCallogVersion4() {
        let text = """
        Version: 4
        **** start of log on Thu Dec 24 08:00:00 2026 ****

        (add "Thu Dec 24 09:00:00 2026" key: 7 what: "Lunch\\nwith Ann" details: "" duration: 3600 period: weekly ntimes: 4 exceptions: (2 ) author: "ivan@host" attributes: (("bp","300",""),("ml","600","ivan@host"),) tags: ((appointment , 1)) apptstat: active privacy: semiprivate )
        (add "Fri Dec 25 00:00:00 2026" key: 8 what: "Buy milk" details: "" duration: 0 period: single ntimes: 0 author: "ivan@host" tags: ((toDo , 0)) apptstat: completed privacy: public )
        (add "Sat Dec 26 10:00:00 2026" key: 9 what: "Gone" details: "" duration: 0 period: single ntimes: 0 author: "ivan@host" tags: ((appointment , 1)) apptstat: active privacy: public )
        (remove "Sat Dec 26 10:00:00 2026" key: 9)
        """
        let entries = Callog.entries(text, calendar: cal)
        XCTAssertEqual(entries.count, 2)
        let lunch = entries[0]
        XCTAssertEqual(lunch.summary, "Lunch\nwith Ann")
        XCTAssertEqual(lunch.end, date(2026, 12, 24, 10))
        XCTAssertEqual(lunch.repeats, .weekly)
        XCTAssertEqual(lunch.count, 4)
        XCTAssertEqual(lunch.exceptions, [date(2026, 12, 31)])
        XCTAssertEqual(lunch.privacy, .timeOnly)
        XCTAssertEqual(lunch.reminders, [.init(.beep, lead: 300), .init(.mail, lead: 600, mailTo: "ivan@host")])
        XCTAssertEqual(entries[1].kind, .todo)
        XCTAssertEqual(entries[1].status, .completed)
        XCTAssertFalse(entries[1].showsTime)
    }

    func testCallogVersion5() {
        let p = "-//XAPIA/CSA/ENTRYATTR//NONSGML "
        let text = """
        Version: 5
        **** start of log on Thu Dec 24 08:00:00 2026 ****

        (entrytable (1 "\(p)Start Date//EN" "7:date_time")
        (2 "\(p)Summary//EN" "5:string")
        (3 "\(p)Recurrence Rule//EN" "5:string")
        (4 "\(p)Popup Reminder//EN" "13:reminder")
        (5 "\(p)End Date//EN" "7:date_time")
        (6 "\(p)Classification//EN" "1:enum")
        (7 "-//CDE_XAPIA_PRIVATE/CSA/ENTRYATTR//NONSGML Show Time//EN" "3:sint32")
        )
        (add "20261231T070000Z" key: 3
        hashedattributes: ((1 "20261231T070000Z")
        (2 "Review")
        (3 "MP1 1- TH #0 ")
        (4 "-PT900S:0:")
        (5 "20261231T080000Z")
        (6 "1")
        (7 "1")
        ))
        """
        let entries = Callog.entries(text, calendar: cal)
        XCTAssertEqual(entries.count, 1)
        let e = entries[0]
        XCTAssertEqual(e.start, date(2026, 12, 31))
        XCTAssertEqual(e.end, date(2026, 12, 31, 10))
        XCTAssertEqual(e.summary, "Review")
        XCTAssertEqual(e.repeats, .monthlyByWeekday(last: true))
        XCTAssertNil(e.count)
        XCTAssertEqual(e.privacy, .nothing)
        XCTAssertEqual(e.reminders, [.init(.popup, lead: 900)])
        // The last Thursday of January 2027 is the 28th.
        XCTAssertEqual(e.occurrence(1, calendar: cal), date(2027, 1, 28))
    }

    func testDateText() {
        let t = DateText(calendar: cal)
        XCTAssertEqual(t.day("12/24/26"), cal.date(from: DateComponents(year: 2026, month: 12, day: 24)))
        XCTAssertEqual(t.day("2026-12-24"), cal.date(from: DateComponents(year: 2026, month: 12, day: 24)))
        XCTAssertNil(t.day("02/30/26"))
        XCTAssertEqual(t.time("9:30am"), 9 * 3600 + 1800)
        XCTAssertEqual(t.time("12am"), 0)
        XCTAssertEqual(t.time("12:15pm"), 12 * 3600 + 900)
        XCTAssertEqual(t.time("21:05"), 21 * 3600 + 300)
        XCTAssertNil(t.time("13pm"))
        XCTAssertEqual(t.time(of: date(2026, 1, 1, 13, 5)), "1:05pm")
        XCTAssertEqual(t.long(date(2026, 12, 24)), "Thursday December 24, 2026")
        XCTAssertEqual(t.repeatKind("every 3 weeks"), .everyNthWeek(3))
        XCTAssertEqual(t.repeatKind("Monday Thru Friday"), .monThruFri)
    }

    func testInsertAndLookupText() throws {
        let t = DateText(calendar: cal)
        let e = try Insert.entry(date: "12/24/26", start: "9:00am", end: nil, repeats: "Daily", count: "3",
                                 what: "Write\\nreport", text: t)
        XCTAssertEqual(e.end, date(2026, 12, 24, 10))
        XCTAssertEqual(e.count, 3)
        XCTAssertThrowsError(try Insert.entry(date: "12/24/26", start: "25:00", end: nil, repeats: nil,
                                              count: nil, what: "x", text: t))
        let dir = NSTemporaryDirectory() + "dtcm-test-\(getpid())"
        let store = CalendarStore(path: dir + "/me.ics", name: "me", calendar: cal)
        try store.load()
        store.put(e)
        try store.save()
        let again = CalendarStore(path: dir + "/me.ics", name: "me", calendar: cal)
        try again.load()
        XCTAssertEqual(again.entries, [e])
        let listing = TerminalListing(text: t)
        let items = listing.items(again, view: "week", date: date(2026, 12, 24))
        XCTAssertEqual(items.count, 3)
        let out = listing.lookup(Array(items.prefix(1)), view: "day", date: date(2026, 12, 24))
        XCTAssertEqual(out, "\nAppointments for Thursday December 24, 2026:\n\t  1) 9:00am-10:00am Write\n\t"
                       + String(repeating: " ", count: 21) + "report\n\n")
        again.remove(uid: e.uid, occurrence: date(2026, 12, 25))
        XCTAssertEqual(again.items(onDay: date(2026, 12, 25)).count, 0)
        try? FileManager.default.removeItem(atPath: dir)
    }

    func testEntryOfAppointmentFile() throws {
        let t = DateText(calendar: cal)
        let fields = "\n   Date: 12/24/26\n   Start: 9:00am\n   End: 10:30am\n   Repeat: One Time\n   What: Write\n         report\n"
        let e = try Insert.entry(ofAppointment: "\n\n\t** Calendar Appointment **\n" + fields, text: t)
        XCTAssertEqual(e.kind, .appointment)
        XCTAssertEqual(e.start, date(2026, 12, 24, 9))
        XCTAssertEqual(e.end, date(2026, 12, 24, 10, 30))
        XCTAssertEqual(e.summary, "Write\nreport")
        XCTAssertEqual(try Insert.entry(ofAppointment: "\n\n\t** Calendar To Do Item **\n" + fields, text: t).kind, .todo)
        XCTAssertThrowsError(try Insert.entry(ofAppointment: "nothing", text: t))
    }

    func testImportOnFirstLoad() throws {
        let dir = NSTemporaryDirectory() + "dtcm-import-\(getpid())"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let log = dir + "/callog.me"
        try """
        Version: 4
        (add "Thu Dec 24 09:00:00 2026" key: 1 what: "Old" details: "" duration: 0 period: single ntimes: 0 author: "me" tags: ((appointment , 1)) apptstat: active privacy: public )
        """.write(toFile: log, atomically: true, encoding: .utf8)
        let store = CalendarStore(path: dir + "/cal/me.ics", name: "me", calendar: cal)
        XCTAssertEqual(try store.load(importing: log), 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir + "/cal/me.ics"))
        XCTAssertEqual(try store.load(importing: log), 0)
        XCTAssertEqual(store.entries.map(\.summary), ["Old"])
        try? FileManager.default.removeItem(atPath: dir)
    }
}
