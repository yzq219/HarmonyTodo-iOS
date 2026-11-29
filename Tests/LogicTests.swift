import XCTest

final class DateUtilTests: XCTestCase {
    func testRemainTime() {
        let now = Clock.make(2026, 3, 10, 9, 0)
        XCTAssertEqual(DateUtil.formatRemainTime(0, false, now), "无截止日期")
        XCTAssertEqual(DateUtil.formatRemainTime(now + 30 * 60_000, false, now), "剩余 30min")
        XCTAssertEqual(DateUtil.formatRemainTime(now + 90 * 60_000, false, now), "剩余 1h 30min")
        XCTAssertEqual(DateUtil.formatRemainTime(now + 86_400_000, false, now), "剩余 24h")
        XCTAssertEqual(DateUtil.formatRemainTime(now + 50 * 3_600_000, false, now), "剩余 2d 2h")
        XCTAssertEqual(DateUtil.formatRemainTime(now - 30_000, false, now), "刚刚逾期")
        XCTAssertEqual(DateUtil.formatRemainTime(now - 5 * 60_000, false, now), "逾期 5min")
        XCTAssertEqual(DateUtil.formatRemainTime(now - 26 * 3_600_000, false, now), "逾期 1d 2h")
        XCTAssertEqual(DateUtil.formatRemainTime(Clock.make(2026, 3, 10, 12), true, now), "今天截止")
        XCTAssertEqual(DateUtil.formatRemainTime(Clock.make(2026, 3, 11, 12), true, now), "明天截止")
        XCTAssertEqual(DateUtil.formatRemainTime(Clock.make(2026, 3, 14, 12), true, now), "还有 4d")
    }

    func testClockOverflow() {
        XCTAssertEqual(DateUtil.dayKey(Clock.make(2026, 13, 1)), "2027-01-01")
        XCTAssertEqual(DateUtil.dayKey(Clock.make(2026, 3, 0)), "2026-02-28")
        XCTAssertEqual(DateUtil.dayKey(Clock.make(2026, 1, 32)), "2026-02-01")
        XCTAssertEqual(DateUtil.dayKey(Clock.make(2026, 0, 1)), "2025-12-01")
        XCTAssertEqual(Clock.daysInMonth(2024, 2), 29)
        XCTAssertEqual(DateUtil.dayDistance(Clock.make(2026, 2, 27, 23), Clock.make(2026, 3, 1, 1)), 2)
    }

    func testRepeatRules() throws {
        var rule = RepeatRule()
        rule.freq = "monthly"; rule.interval = 1; rule.byMonthDay = 31
        let jan31 = Clock.make(2026, 1, 31, 18, 30)
        let next = try DateUtil.calcNextRepeatDdl(rule, jan31, jan31)
        XCTAssertEqual(DateUtil.dayKey(next!), "2026-02-28")
        XCTAssertEqual(DateUtil.formatTime(next!), "18:30")

        rule = RepeatRule(); rule.freq = "weekly"; rule.interval = 1; rule.byWeekday = [1, 3]
        let monday = Clock.make(2026, 3, 9, 8) // a Monday
        XCTAssertEqual(DateUtil.dayKey(try DateUtil.calcNextRepeatDdl(rule, monday, monday)!), "2026-03-11")
        let wednesday = Clock.make(2026, 3, 11, 8)
        XCTAssertEqual(DateUtil.dayKey(try DateUtil.calcNextRepeatDdl(rule, wednesday, wednesday)!), "2026-03-16")

        rule = RepeatRule(); rule.endType = "count"; rule.count = 2; rule.doneCount = 1
        XCTAssertNil(try DateUtil.calcNextRepeatDdl(rule, monday, monday))
    }

    func testGroups() {
        let now = Clock.make(2026, 3, 10, 9)
        var overdue = TodoTask(); overdue.id = "a"; overdue.ddl = now - 3_600_000
        var today = TodoTask(); today.id = "b"; today.ddl = now + 3_600_000
        var later = TodoTask(); later.id = "c"; later.ddl = now + 5 * 86_400_000
        var none = TodoTask(); none.id = "d"
        var pinned = TodoTask(); pinned.id = "e"; pinned.ddl = now + 5 * 86_400_000; pinned.pinned = true
        let groups = DateUtil.groups([none, later, today, overdue, pinned], now)
        XCTAssertEqual(groups.map { $0.name }, ["逾期", "今天", "更晚", "无截止日期"])
        XCTAssertEqual(groups[2].tasks.map { $0.id }, ["e", "c"])
    }

    func testReminderPlan() {
        var task = TodoTask()
        task.id = "t"; task.version = 3; task.title = "交报告"
        task.ddl = Clock.make(2026, 3, 10, 18); task.reminderEnabled = true; task.reminderOffsets = [60, 0, 60]
        let plan = ReminderPlan.build([task])
        XCTAssertEqual(plan.map { $0.key }, ["t:3:60", "t:3:0"])
        XCTAssertEqual(ReminderPlan.label(1440), "提前 1 天")
    }
}

final class TimetablePlanTests: XCTestCase {
    func testParseWeeks() throws {
        XCTAssertEqual(try TimetablePlan.parseWeeks("连1-3 连5-6"), [1, 2, 3, 5, 6])
        XCTAssertEqual(try TimetablePlan.parseWeeks("单1-9"), [1, 3, 5, 7, 9])
        XCTAssertEqual(try TimetablePlan.parseWeeks("2 双6-10"), [2, 6, 8, 10])
        XCTAssertEqual(try TimetablePlan.parseWeeks("第6-14周(双周)"), [6, 8, 10, 12, 14])
        XCTAssertThrowsError(try TimetablePlan.parseWeeks("abc"))
        XCTAssertThrowsError(try TimetablePlan.parseWeeks("1-40", maxWeek: 18))
    }

    func testFormatWeeks() {
        XCTAssertEqual(TimetablePlan.formatWeeks([1, 2, 3, 4]), "第1-4周")
        XCTAssertEqual(TimetablePlan.formatWeeks([1, 3, 5, 7]), "第1-7周(单周)")
        XCTAssertEqual(TimetablePlan.formatWeeks([2, 4]), "第2周 第4周")
        XCTAssertEqual(TimetablePlan.formatWeeks([]), "未选择周次")
    }

    func testNamesAndWeeks() {
        XCTAssertEqual(TimetablePlan.shortName("高等数学（A）（重修）"), "高等数学")
        XCTAssertEqual(TimetablePlan.mergeTeachers("张三", "李四，张三"), "张三, 李四")
        let monday = "2026-08-31"
        XCTAssertEqual(TimetablePlan.weekOf(Clock.make(2026, 8, 31, 10), monday), 1)
        XCTAssertEqual(TimetablePlan.weekOf(Clock.make(2026, 9, 7, 0, 1), monday), 2)
        XCTAssertEqual(TimetablePlan.weekOf(Clock.make(2026, 8, 30, 10), monday), 0)
        XCTAssertEqual(TimetablePlan.firstMondayFor(2, Clock.make(2026, 9, 9, 10)), monday)
        XCTAssertEqual(TimetablePlan.defaultPeriods().count, 12)
        XCTAssertEqual(TimetablePlan.defaultPeriods()[0], PeriodTime(start: "08:30", end: "09:15"))
        XCTAssertNoThrow(try TimetablePlan.validatePeriods(TimetablePlan.defaultPeriods()))
    }

    func testRecognitionParsing() throws {
        let reply = "{\"choices\":[{\"message\":{\"content\":\"```json\\n{\\\"courses\\\":[{\\\"day\\\":2,\\\"startPeriod\\\":\\\"9\\\",\\\"endPeriod\\\":10,\\\"teachers\\\":\\\"张三\\\",\\\"name\\\":\\\"课程（实验）\\\",\\\"code\\\":\\\"A1\\\",\\\"slots\\\":[{\\\"weeks\\\":\\\"连1-16\\\",\\\"location\\\":\\\"101\\\"}],\\\"uncertain\\\":\\\"\\\"}]}\\n```\"}}]}"
        let items = try TimetablePlan.parseRecognition(try TimetablePlan.extractContent(reply))
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].startPeriod, 9)
        let draft = TimetablePlan.buildDrafts(items, maxWeeks: 18)
        XCTAssertEqual(draft.courses.first?.shortName, "课程")
        XCTAssertEqual(draft.courses.first?.slots.first?.weeks.count, 16)
        XCTAssertTrue(draft.issues.isEmpty)
    }

    func testWithoutWeek() throws {
        var course = Course()
        course.slots = [CourseSlot(id: "s", day: 1, startPeriod: 1, endPeriod: 2, weeks: [3, 4], location: "")]
        let changed = try TimetablePlan.withoutWeek(course, "s", 3)
        XCTAssertEqual(changed.slots[0].weeks, [4])
        XCTAssertThrowsError(try TimetablePlan.withoutWeek(changed, "s", 4))
    }
}

final class LedgerPlanTests: XCTestCase {
    func testAmounts() throws {
        XCTAssertEqual(try LedgerPlan.parseAmount("12.5"), 1250)
        XCTAssertEqual(try LedgerPlan.parseAmount("0.01"), 1)
        XCTAssertThrowsError(try LedgerPlan.parseAmount("0"))
        XCTAssertThrowsError(try LedgerPlan.parseAmount("1.234"))
        XCTAssertEqual(LedgerPlan.money(123456789), "1,234,567.89")
    }

    func testFilters() {
        XCTAssertEqual(LedgerPlan.selectionFilter(["expense:饮食"]), "multi:expense:饮食")
        XCTAssertEqual(LedgerPlan.selectionFilter(["income:工资"], mode: "exclude"), "exclude:income:工资")
        XCTAssertEqual(LedgerPlan.filterExclusions("exclude:income:工资"), ["income:工资"])
        XCTAssertEqual(LedgerPlan.toggleExclusion(LedgerPlan.categoryKeys(), "expense:交通"), ["expense:交通"])
        var food = LedgerEntry(); food.day = "2026-03-01"; food.amountCents = 500
        var pay = LedgerEntry(); pay.day = "2026-03-02"; pay.type = "income"; pay.category = "工资"; pay.amountCents = 10000
        let totals = LedgerPlan.totals([food, pay], "2026-03", "exclude:income:工资")
        XCTAssertEqual(totals.expense, 500)
        XCTAssertEqual(totals.income, 0)
    }
}

final class MigrationTests: XCTestCase {
    func testMergeCopiesRecordsWithoutOverwriting() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("merge-\(newId())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let oldPath = folder.appendingPathComponent("old.db").path
        let old = try SQLiteDatabase(path: oldPath)
        try Repository.createSchema(old)
        try old.execute("INSERT INTO task(id, title, status, ddl, version, payload) VALUES ('a', '旧任务', 0, NULL, 1, '{}')")
        try old.execute("INSERT INTO memo(id, version, updated_at, payload) VALUES ('m', 1, 0, '{}')")
        let fresh = try SQLiteDatabase(path: folder.appendingPathComponent("new.db").path)
        try Repository.createSchema(fresh)
        XCTAssertEqual(Repository.recordCount(fresh), 0)
        XCTAssertTrue(try Repository.merge(from: oldPath, into: fresh))
        XCTAssertEqual(Repository.recordCount(fresh), 2)
        XCTAssertEqual(try fresh.query("SELECT title FROM task WHERE id = 'a'").first?.first?.text, "旧任务")
        // A second merge changes nothing and the database stays usable.
        XCTAssertTrue(try Repository.merge(from: oldPath, into: fresh))
        XCTAssertEqual(Repository.recordCount(fresh), 2)
        try fresh.execute("INSERT INTO course(id, version, payload) VALUES ('c', 1, '{}')")
        XCTAssertEqual(Repository.recordCount(fresh), 3)
    }

    func testMergeOfEmptyDatabaseCopiesNothing() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("merge-\(newId())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let oldPath = folder.appendingPathComponent("old.db").path
        try Repository.createSchema(try SQLiteDatabase(path: oldPath))
        let fresh = try SQLiteDatabase(path: folder.appendingPathComponent("new.db").path)
        try Repository.createSchema(fresh)
        XCTAssertFalse(try Repository.merge(from: oldPath, into: fresh))
    }
}

final class BackupTests: XCTestCase {
    func testDecodesOlderPayloads() throws {
        let json = "{\"format\":\"HarmonyTodo\",\"schemaVersion\":5,\"tasks\":[{\"id\":\"x\",\"title\":\"旧任务\",\"ddl\":1700000000000,\"reminderOffsets\":[0],\"repeatRule\":null}],\"images\":[]}"
        let backup = try JSONDecoder().decode(Backup.self, from: Data(json.utf8))
        XCTAssertEqual(backup.tasks.first?.title, "旧任务")
        XCTAssertEqual(backup.tasks.first?.reminderEnabled, true)
        XCTAssertNil(backup.tasks.first?.repeatRule)
        XCTAssertEqual(backup.timetable.maxWeeks, 18)
    }
}
