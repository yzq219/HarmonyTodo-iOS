import Foundation

/// All records are stored as `id + version + payload(JSON)`; every update checks `version` so a stale
/// screen (or the widget) can never overwrite newer data. Writes run inside one transaction each.
final class Repository {
    static let shared = Repository()
    static let schemaVersion = 10
    static let retentionMs = 604_800_000

    private var database: SQLiteDatabase?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let lock = NSRecursiveLock()

    private init() {}

    private func db() throws -> SQLiteDatabase {
        lock.lock(); defer { lock.unlock() }
        if let database { return database }
        let url = AppGroup.container.appendingPathComponent("todo.db")
        let opened = try SQLiteDatabase(path: url.path)
        if opened.userVersion > Repository.schemaVersion { throw AppError("数据由较新版本创建，请更新应用") }
        try Repository.createSchema(opened)
        Repository.adoptLocalData(into: opened)
        database = opened
        return opened
    }

    static let tables = ["task", "task_log", "completion_day", "category", "memo", "ledger_entry", "course"]

    static func createSchema(_ opened: SQLiteDatabase) throws {
        try opened.execute("CREATE TABLE IF NOT EXISTS task (id TEXT PRIMARY KEY, title TEXT NOT NULL, status INTEGER NOT NULL DEFAULT 0, ddl INTEGER, version INTEGER NOT NULL, payload TEXT NOT NULL)")
        try opened.execute("CREATE INDEX IF NOT EXISTS idx_task_status_ddl ON task(status, ddl)")
        try opened.execute("CREATE TABLE IF NOT EXISTS task_log (id TEXT PRIMARY KEY, task_id TEXT NOT NULL, completed_at INTEGER NOT NULL, ddl_at INTEGER, after_version INTEGER NOT NULL, snapshot TEXT NOT NULL)")
        try opened.execute("CREATE INDEX IF NOT EXISTS idx_log_task_time ON task_log(task_id, completed_at)")
        try opened.execute("CREATE TABLE IF NOT EXISTS completion_day (log_id TEXT PRIMARY KEY, day TEXT NOT NULL)")
        try opened.execute("CREATE INDEX IF NOT EXISTS idx_completion_day ON completion_day(day)")
        try opened.execute("CREATE TABLE IF NOT EXISTS category (id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE, color TEXT NOT NULL, sort_order INTEGER NOT NULL, created_at INTEGER NOT NULL)")
        try opened.execute("CREATE TABLE IF NOT EXISTS memo (id TEXT PRIMARY KEY, version INTEGER NOT NULL, updated_at INTEGER NOT NULL, payload TEXT NOT NULL)")
        try opened.execute("CREATE TABLE IF NOT EXISTS ledger_entry (id TEXT PRIMARY KEY, version INTEGER NOT NULL, day TEXT NOT NULL, type TEXT NOT NULL, payload TEXT NOT NULL)")
        try opened.execute("CREATE INDEX IF NOT EXISTS idx_ledger_day ON ledger_entry(day)")
        try opened.execute("CREATE TABLE IF NOT EXISTS course (id TEXT PRIMARY KEY, version INTEGER NOT NULL, payload TEXT NOT NULL)")
        try opened.setUserVersion(Repository.schemaVersion)
    }

    static func recordCount(_ database: SQLiteDatabase, schema: String = "main") -> Int {
        tables.reduce(0) { total, table in
            total + ((try? database.query("SELECT COUNT(*) FROM \(schema).\(table)"))?.first?.first?.int ?? 0)
        }
    }

    /// Copies every record from another database file with the same schema; returns false when nothing was copied.
    @discardableResult
    static func merge(from path: String, into database: SQLiteDatabase) throws -> Bool {
        try database.execute("ATTACH DATABASE ? AS legacy", [.text(path)])
        var copied = false
        do {
            if recordCount(database, schema: "legacy") > 0 {
                try database.execute("BEGIN IMMEDIATE")
                do {
                    for table in tables { try database.execute("INSERT OR IGNORE INTO main.\(table) SELECT * FROM legacy.\(table)") }
                    try database.execute("COMMIT")
                    copied = true
                } catch {
                    try? database.execute("ROLLBACK")
                    throw error
                }
            }
        } catch {
            try? database.execute("DETACH DATABASE legacy")
            throw error
        }
        try? database.execute("DETACH DATABASE legacy")
        return copied
    }

    /// When the app first ran without an App Group (signed without the entitlement) and is later signed with one,
    /// its data sits in the app's own storage. The first launch with the group moves it into the shared store,
    /// but only while the shared store is still empty, so nothing is ever overwritten.
    static func adoptLocalData(into database: SQLiteDatabase) {
        guard AppGroup.isShared else { return }
        let manager = FileManager.default
        let local = AppGroup.localContainer
        let legacy = local.appendingPathComponent("todo.db")
        guard manager.fileExists(atPath: legacy.path), recordCount(database) == 0 else { return }
        guard (try? merge(from: legacy.path, into: database)) == true else { return }
        let oldImages = local.appendingPathComponent("note-images", isDirectory: true)
        if let names = try? manager.contentsOfDirectory(atPath: oldImages.path) {
            let target = Attachments.directory
            for name in names where !manager.fileExists(atPath: target.appendingPathComponent(name).path) {
                try? manager.copyItem(at: oldImages.appendingPathComponent(name), to: target.appendingPathComponent(name))
            }
        }
        let shared = AppGroup.defaults
        for key in ["show_completed", "theme_mode", "week_start_day", "widget_task_count", "default_reminder_offsets",
                    "timetable_first_monday", "timetable_max_weeks", "timetable_periods", "timetable_ai_base_url", "timetable_ai_model"] {
            if shared.object(forKey: key) == nil, let value = UserDefaults.standard.object(forKey: key) { shared.set(value, forKey: key) }
        }
        // The old file stays as a backup under a new name, so it is never imported twice.
        let stamp = nowMs()
        for suffix in ["", "-wal", "-shm"] {
            let source = local.appendingPathComponent("todo.db" + suffix)
            if manager.fileExists(atPath: source.path) {
                try? manager.moveItem(at: source, to: local.appendingPathComponent("todo.db.migrated-\(stamp)" + suffix))
            }
        }
    }

    func open() throws { _ = try db() }

    // MARK: Helpers

    private func json<T: Encodable>(_ value: T) throws -> String {
        String(data: try encoder.encode(value), encoding: .utf8) ?? "{}"
    }

    private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try decoder.decode(type, from: Data(text.utf8))
    }

    private func write<T>(_ action: (SQLiteDatabase) throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        let database = try db()
        try database.execute("BEGIN IMMEDIATE")
        do {
            let result = try action(database)
            try database.execute("COMMIT")
            return result
        } catch {
            try? database.execute("ROLLBACK")
            throw error
        }
    }

    private func read<T>(_ action: (SQLiteDatabase) throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        return try action(try db())
    }

    private func taskArgs(_ task: TodoTask) throws -> [SQLValue] {
        [.text(task.id), .text(task.title), .int(task.status), task.ddl > 0 ? .int(task.ddl) : .null, .int(task.version), .text(try json(task))]
    }

    private func insertTask(_ database: SQLiteDatabase, _ task: TodoTask) throws {
        try database.execute("INSERT INTO task(id, title, status, ddl, version, payload) VALUES (?, ?, ?, ?, ?, ?)", try taskArgs(task))
    }

    private func replaceTask(_ database: SQLiteDatabase, _ task: TodoTask, expected: Int) throws {
        try database.execute("UPDATE task SET title = ?, status = ?, ddl = ?, version = ?, payload = ? WHERE id = ? AND version = ?",
                             [.text(task.title), .int(task.status), task.ddl > 0 ? .int(task.ddl) : .null, .int(task.version),
                              .text(try json(task)), .text(task.id), .int(expected)])
        if database.changes != 1 { throw AppError("任务已变化，请刷新后重试") }
    }

    private func readTask(_ database: SQLiteDatabase, _ id: String) throws -> TodoTask {
        guard let row = try database.query("SELECT payload FROM task WHERE id = ?", [.text(id)]).first else { throw AppError("任务已被删除") }
        return try decode(TodoTask.self, row[0].text)
    }

    private func hasCategory(_ database: SQLiteDatabase, _ id: String) throws -> Bool {
        !(try database.query("SELECT id FROM category WHERE id = ?", [.text(id)])).isEmpty
    }

    // MARK: Tasks

    func tasks() throws -> [TodoTask] {
        try read { database in
            try database.query("SELECT payload FROM task WHERE status != 2").compactMap { try? self.decode(TodoTask.self, $0[0].text) }
        }
    }

    func trash() throws -> [TodoTask] {
        try read { database in
            try database.query("SELECT payload FROM task WHERE status = 2").compactMap { try? self.decode(TodoTask.self, $0[0].text) }
        }.sorted { $0.deletedAt > $1.deletedAt }
    }

    func save(_ input: TodoTask) throws {
        if input.ddl < 0 { throw AppError("截止日期无效") }
        let offsets = try ReminderPlan.normalize(input.reminderOffsets)
        var task = input
        try Attachments.validate(task.noteImages)
        task.reminderEnabled = task.ddl > 0 && task.reminderEnabled
        task.reminderOffsets = task.reminderEnabled ? offsets : []
        if task.ddl <= 0 { task.startAt = 0 }
        if task.startAt < 0 || (task.startAt > 0 && task.startAt >= task.ddl) { throw AppError("开始时间必须早于截止时间") }
        task.startReminderEnabled = task.reminderEnabled && task.startReminderEnabled && task.startAt > nowMs()
        task.title = task.title.trimmed
        if task.title.isEmpty || task.title.jsLength > 200 { throw AppError("标题需为 1–200 个字符") }
        if let rule = task.repeatRule {
            try DateUtil.validateRepeat(rule)
            if task.ddl <= 0 { throw AppError("重复任务需要截止日期") }
        }
        if task.isAllDay && task.ddl > 0 { task.ddl = DateUtil.dayEnd(task.ddl) }
        try write { database in
            let now = nowMs()
            if !task.categoryId.isEmpty, try !self.hasCategory(database, task.categoryId) { throw AppError("分类已删除，请重新选择") }
            task.updatedAt = now
            if task.id.isEmpty {
                task.id = newId(); task.createdAt = now; task.version = 1
                try self.insertTask(database, task)
            } else {
                let before = try self.readTask(database, task.id)
                if before.status == 2 { throw AppError("任务在回收箱中，请先恢复") }
                if before.version != task.version { throw AppError("任务已变化，请刷新后重试") }
                task.version += 1
                try self.replaceTask(database, task, expected: before.version)
            }
        }
    }

    /// source: 0 in the app, 1 from the widget.
    @discardableResult
    func complete(_ input: TodoTask, source: Int) throws -> Completion {
        let operation = Completion(operationId: newId(), taskId: input.id, afterVersion: input.version + 1, createdAt: nowMs())
        try write { database in
            var task = try self.readTask(database, input.id)
            if task.version != input.version || task.status != 0 { throw AppError("任务已变化，请刷新后重试") }
            let snapshot = try self.json(task)
            let previousDdl = task.ddl
            task.status = 1
            task.completedAt = operation.createdAt
            task.completeSource = source
            if var rule = task.repeatRule {
                let next = try DateUtil.calcNextRepeatDdl(rule, task.ddl, operation.createdAt)
                rule.doneCount += 1
                task.repeatRule = rule
                if let next {
                    task.ddl = task.isAllDay ? DateUtil.dayEnd(next) : next
                    if task.startAt > 0 { task.startAt += task.ddl - previousDdl }
                    task.status = 0
                    task.completedAt = 0
                }
            }
            task.updatedAt = operation.createdAt
            task.version += 1
            try self.replaceTask(database, task, expected: input.version)
            try database.execute("INSERT INTO task_log(id, task_id, completed_at, ddl_at, after_version, snapshot) VALUES (?, ?, ?, ?, ?, ?)",
                                 [.text(operation.operationId), .text(task.id), .int(operation.createdAt),
                                  previousDdl > 0 ? .int(previousDdl) : .null, .int(task.version), .text(snapshot)])
            try database.execute("INSERT INTO completion_day(log_id, day) VALUES (?, ?)",
                                 [.text(operation.operationId), .text(DateUtil.dayKey(operation.createdAt))])
        }
        return operation
    }

    func reopen(_ input: TodoTask) throws {
        if input.status != 1 { throw AppError("仅已完成任务可以重新打开") }
        try write { database in
            var task = try self.readTask(database, input.id)
            if task.version != input.version || task.status != 1 { throw AppError("任务已变化，请刷新后重试") }
            // Reopen the current task, preserving later edits and scheduling independently of history.
            task.status = 0; task.completedAt = 0; task.completeSource = 0
            if var rule = task.repeatRule { rule.doneCount = max(0, rule.doneCount - 1); task.repeatRule = rule }
            task.updatedAt = nowMs(); task.version += 1
            try self.replaceTask(database, task, expected: input.version)
        }
    }

    func undo(_ operation: Completion) throws {
        try write { database in
            guard let row = try database.query("SELECT snapshot, completed_at FROM task_log WHERE id = ? AND task_id = ? AND after_version = ?",
                                               [.text(operation.operationId), .text(operation.taskId), .int(operation.afterVersion)]).first else {
                throw AppError("本次操作已撤销或不存在")
            }
            if nowMs() >= row[1].int + 5000 { throw AppError("已超过五秒撤销期限") }
            let current = try self.readTask(database, operation.taskId)
            if current.version != operation.afterVersion { throw AppError("任务随后已变化，无法撤销此操作") }
            var restored = try self.decode(TodoTask.self, row[0].text)
            if !restored.categoryId.isEmpty, try !self.hasCategory(database, restored.categoryId) { restored.categoryId = "" }
            restored.version = current.version + 1
            restored.updatedAt = nowMs()
            try self.replaceTask(database, restored, expected: current.version)
            try database.execute("DELETE FROM task_log WHERE id = ?", [.text(operation.operationId)])
            try database.execute("DELETE FROM completion_day WHERE log_id = ?", [.text(operation.operationId)])
        }
    }

    func remove(_ input: TodoTask) throws -> TodoTask {
        try write { database in
            var task = try self.readTask(database, input.id)
            if task.version != input.version || task.status == 2 { throw AppError("任务已变化，请刷新后重试") }
            task.previousStatus = task.status; task.status = 2; task.deletedAt = nowMs()
            task.updatedAt = task.deletedAt; task.version += 1
            try self.replaceTask(database, task, expected: input.version)
            return task
        }
    }

    func restoreAll(_ inputs: [TodoTask], undoOnly: Bool = false) throws {
        try write { database in
            var seen = Set<String>()
            for input in inputs where !seen.contains(input.id) {
                seen.insert(input.id)
                if input.status != 2 { throw AppError("回收箱内容已变化") }
                var task = try self.readTask(database, input.id)
                if task.version != input.version || task.status != 2 { throw AppError("回收箱内容已变化") }
                if undoOnly && nowMs() >= task.deletedAt + 5000 { throw AppError("已超过五秒撤销期限") }
                if nowMs() - task.deletedAt >= Repository.retentionMs { throw AppError("已超过七天保留期，请刷新回收箱") }
                task.status = task.previousStatus == 1 ? 1 : 0; task.deletedAt = 0
                task.updatedAt = nowMs(); task.version += 1
                try self.replaceTask(database, task, expected: input.version)
            }
        }
    }

    func purgeAll(_ inputs: [TodoTask]) throws {
        try write { database in
            var seen = Set<String>()
            for input in inputs where !seen.contains(input.id) {
                seen.insert(input.id)
                if input.status != 2 { throw AppError("回收箱内容已变化") }
                try database.execute("DELETE FROM task WHERE id = ? AND version = ? AND status = 2", [.text(input.id), .int(input.version)])
                if database.changes != 1 { throw AppError("回收箱内容已变化") }
            }
        }
    }

    func cleanupTrash(now: Int = nowMs()) {
        guard let items = try? trash() else { return }
        for task in items where task.deletedAt > 0 && now - task.deletedAt >= Repository.retentionMs {
            try? purgeAll([task]) // A concurrent restore wins.
        }
    }

    // MARK: Completion history

    private func logs(_ database: SQLiteDatabase, _ whereClause: String, _ args: [SQLValue]) throws -> [CompletionLog] {
        let sql = "SELECT l.id, l.task_id, l.completed_at, COALESCE(l.ddl_at, 0), l.after_version, l.snapshot, d.day " +
            "FROM task_log l JOIN completion_day d ON d.log_id = l.id \(whereClause)"
        return try database.query(sql, args).compactMap { row in
            guard let snapshot = try? self.decode(TodoTask.self, row[5].text) else { return nil }
            return CompletionLog(id: row[0].text, taskId: row[1].text, completedAt: row[2].int, completedDay: row[6].text,
                                 ddlAt: row[3].int, afterVersion: row[4].int, snapshot: snapshot)
        }
    }

    func history(from: String, to: String) throws -> [CompletionLog] {
        try read { try self.logs($0, "WHERE d.day >= ? AND d.day <= ? ORDER BY l.completed_at DESC, l.id", [.text(from), .text(to)]) }
    }

    func historyDetail(_ id: String) throws -> CompletionLog? {
        try read { try self.logs($0, "WHERE l.id = ?", [.text(id)]).first }
    }

    func deleteHistories(_ ids: [String]) throws {
        try write { database in
            for id in Set(ids) {
                try database.execute("DELETE FROM task_log WHERE id = ?", [.text(id)])
                try database.execute("DELETE FROM completion_day WHERE log_id = ?", [.text(id)])
            }
        }
    }

    /// The newest completion made on the widget within the last five seconds, offered for undo in the app.
    func recentWidgetCompletion() throws -> Completion? {
        try read { database in
            let rows = try database.query("SELECT l.id, l.task_id, l.after_version, l.completed_at, t.payload FROM task_log l " +
                "JOIN task t ON t.id = l.task_id AND t.version = l.after_version WHERE l.completed_at > ? ORDER BY l.completed_at DESC LIMIT 20",
                [.int(nowMs() - 5000)])
            for row in rows {
                if let task = try? self.decode(TodoTask.self, row[4].text), task.completeSource == 1 {
                    return Completion(operationId: row[0].text, taskId: row[1].text, afterVersion: row[2].int, createdAt: row[3].int)
                }
            }
            return nil
        }
    }

    // MARK: Memos

    func memos() throws -> [Memo] {
        try read { database in
            try database.query("SELECT payload FROM memo ORDER BY updated_at DESC, id ASC").compactMap { try? self.decode(Memo.self, $0[0].text) }
        }
    }

    func memoCount() throws -> Int {
        try read { try $0.query("SELECT COUNT(*) FROM memo").first?.first?.int ?? 0 }
    }

    private func memoArgs(_ memo: Memo) throws -> [SQLValue] {
        [.text(memo.id), .int(memo.version), .int(memo.updatedAt), .text(try json(memo))]
    }

    func saveMemo(_ input: Memo) throws {
        var memo = input
        memo.title = memo.title.trimmed
        if memo.title.isEmpty || memo.title.jsLength > 200 { throw AppError("标题需为 1–200 个字符") }
        if memo.content.jsLength > 20000 { throw AppError("正文最多 20000 个字符") }
        try Attachments.validate(memo.noteImages)
        try write { database in
            memo.updatedAt = nowMs()
            if memo.id.isEmpty {
                memo.id = newId(); memo.createdAt = memo.updatedAt; memo.version = 1
                try database.execute("INSERT INTO memo(id, version, updated_at, payload) VALUES (?, ?, ?, ?)", try self.memoArgs(memo))
            } else {
                let expected = memo.version
                memo.version += 1
                try database.execute("UPDATE memo SET version = ?, updated_at = ?, payload = ? WHERE id = ? AND version = ?",
                                     [.int(memo.version), .int(memo.updatedAt), .text(try self.json(memo)), .text(memo.id), .int(expected)])
                if database.changes != 1 { throw AppError("备忘已变化或已删除，请返回后重试") }
            }
        }
    }

    func removeMemo(_ input: Memo) throws -> MemoRemoval {
        var removal = try write { database -> MemoRemoval in
            guard let row = try database.query("SELECT payload FROM memo WHERE id = ? AND version = ?", [.text(input.id), .int(input.version)]).first else {
                throw AppError("备忘已变化或已删除，请刷新后重试")
            }
            let memo = try self.decode(Memo.self, row[0].text)
            try database.execute("DELETE FROM memo WHERE id = ? AND version = ?", [.text(input.id), .int(input.version)])
            if database.changes != 1 { throw AppError("备忘已变化或已删除，请刷新后重试") }
            return MemoRemoval(memo: memo, expiresAt: 0)
        }
        removal.expiresAt = nowMs() + 5000
        return removal
    }

    func undoMemo(_ removal: MemoRemoval) throws {
        try write { database in
            if nowMs() >= removal.expiresAt { throw AppError("撤销时间已过，备忘已删除") }
            var memo = removal.memo
            // Incrementing prevents a stale editor from overwriting a restored memo.
            memo.version += 1
            try database.execute("INSERT INTO memo(id, version, updated_at, payload) VALUES (?, ?, ?, ?)", try self.memoArgs(memo))
        }
    }

    // MARK: Ledger

    func ledgerEntries() throws -> [LedgerEntry] {
        try read { database in
            try database.query("SELECT payload FROM ledger_entry ORDER BY day DESC, id ASC").compactMap { try? self.decode(LedgerEntry.self, $0[0].text) }
        }
    }

    private func ledgerArgs(_ entry: LedgerEntry) throws -> [SQLValue] {
        [.text(entry.id), .int(entry.version), .text(entry.day), .text(entry.type), .text(try json(entry))]
    }

    func saveLedgerEntry(_ input: LedgerEntry) throws {
        var entry = input
        if entry.type != "expense" && entry.type != "income" { throw AppError("收支类型无效") }
        if !LedgerPlan.categories(entry.type).contains(where: { $0.name == entry.category }) { throw AppError("分类无效") }
        if entry.amountCents < 1 || entry.amountCents > 999_999_999 { throw AppError("金额无效") }
        if !LedgerPlan.validDay(entry.day) { throw AppError("日期无效") }
        entry.note = entry.note.trimmed
        if entry.note.jsLength > 200 { throw AppError("备注最多 200 个字符") }
        try write { database in
            entry.updatedAt = nowMs()
            if entry.id.isEmpty {
                entry.id = newId(); entry.createdAt = entry.updatedAt; entry.version = 1
                try database.execute("INSERT INTO ledger_entry(id, version, day, type, payload) VALUES (?, ?, ?, ?, ?)", try self.ledgerArgs(entry))
            } else {
                let expected = entry.version
                entry.version += 1
                try database.execute("UPDATE ledger_entry SET version = ?, day = ?, type = ?, payload = ? WHERE id = ? AND version = ?",
                                     [.int(entry.version), .text(entry.day), .text(entry.type), .text(try self.json(entry)), .text(entry.id), .int(expected)])
                if database.changes != 1 { throw AppError("该笔记账已变化或已删除，请刷新后重试") }
            }
        }
    }

    func removeLedgerEntry(_ input: LedgerEntry) throws -> LedgerRemoval {
        var removal = try write { database -> LedgerRemoval in
            guard let row = try database.query("SELECT payload FROM ledger_entry WHERE id = ? AND version = ?", [.text(input.id), .int(input.version)]).first else {
                throw AppError("该笔记账已变化或已删除，请刷新后重试")
            }
            let entry = try self.decode(LedgerEntry.self, row[0].text)
            try database.execute("DELETE FROM ledger_entry WHERE id = ? AND version = ?", [.text(input.id), .int(input.version)])
            if database.changes != 1 { throw AppError("该笔记账已变化或已删除，请刷新后重试") }
            return LedgerRemoval(entry: entry, expiresAt: 0)
        }
        removal.expiresAt = nowMs() + 5000
        return removal
    }

    func undoLedgerEntry(_ removal: LedgerRemoval) throws {
        try write { database in
            if nowMs() >= removal.expiresAt { throw AppError("撤销时间已过，记账已删除") }
            var entry = removal.entry
            entry.version += 1
            try database.execute("INSERT INTO ledger_entry(id, version, day, type, payload) VALUES (?, ?, ?, ?, ?)", try self.ledgerArgs(entry))
        }
    }

    // MARK: Courses

    func courses() throws -> [Course] {
        try read { database in
            try database.query("SELECT payload FROM course ORDER BY id ASC").compactMap { try? self.decode(Course.self, $0[0].text) }
        }
    }

    private func readCourse(_ database: SQLiteDatabase, _ id: String, _ version: Int) throws -> Course {
        guard let row = try database.query("SELECT payload FROM course WHERE id = ? AND version = ?", [.text(id), .int(version)]).first else {
            throw AppError("课程已变化或已删除，请刷新后重试")
        }
        return try decode(Course.self, row[0].text)
    }

    private func prepareCourse(_ input: Course, maxWeeks: Int) throws -> Course {
        try TimetablePlan.validateCourse(input, maxWeeks: maxWeeks)
        var course = TimetablePlan.normalizeCourse(input)
        for index in course.slots.indices where course.slots[index].id.isEmpty { course.slots[index].id = newId() }
        return course
    }

    private func updateCourse(_ database: SQLiteDatabase, _ course: Course, expected: Int, message: String) throws {
        try database.execute("UPDATE course SET version = ?, payload = ? WHERE id = ? AND version = ?",
                             [.int(course.version), .text(try json(course)), .text(course.id), .int(expected)])
        if database.changes != 1 { throw AppError(message) }
    }

    private func insertCourse(_ database: SQLiteDatabase, _ course: Course) throws {
        try database.execute("INSERT INTO course(id, version, payload) VALUES (?, ?, ?)", [.text(course.id), .int(course.version), .text(try json(course))])
    }

    func saveCourse(_ input: Course, maxWeeks: Int) throws {
        var course = try prepareCourse(input, maxWeeks: maxWeeks)
        try write { database in
            course.updatedAt = nowMs()
            if course.id.isEmpty {
                course.id = newId(); course.createdAt = course.updatedAt; course.version = 1
                try self.insertCourse(database, course)
            } else {
                let expected = course.version
                course.version += 1
                try self.updateCourse(database, course, expected: expected, message: "课程已变化或已删除，请返回后重试")
            }
        }
    }

    // A new semester replaces the whole timetable in one transaction.
    func replaceCourses(_ inputs: [Course], maxWeeks: Int) throws {
        let courses = try inputs.map { try prepareCourse($0, maxWeeks: maxWeeks) }
        try write { database in
            try database.execute("DELETE FROM course")
            let now = nowMs()
            for var course in courses {
                course.id = newId(); course.createdAt = now; course.updatedAt = now; course.version = 1
                try self.insertCourse(database, course)
            }
        }
    }

    func removeCourse(_ input: Course) throws -> CourseRemoval {
        var removal = try write { database -> CourseRemoval in
            let course = try self.readCourse(database, input.id, input.version)
            try database.execute("DELETE FROM course WHERE id = ? AND version = ?", [.text(input.id), .int(input.version)])
            if database.changes != 1 { throw AppError("课程已变化或已删除，请刷新后重试") }
            return CourseRemoval(course: course, expiresAt: 0)
        }
        removal.expiresAt = nowMs() + 5000
        return removal
    }

    func undoCourse(_ removal: CourseRemoval) throws {
        try write { database in
            if nowMs() >= removal.expiresAt { throw AppError("撤销时间已过，课程已删除") }
            var course = removal.course
            course.version += 1
            try self.insertCourse(database, course)
        }
    }

    func cancelCourseWeek(_ input: Course, slotId: String, week: Int) throws -> CourseChange {
        var change = try write { database -> CourseChange in
            let current = try self.readCourse(database, input.id, input.version)
            var course = try TimetablePlan.withoutWeek(current, slotId, week)
            course.version = current.version + 1
            course.updatedAt = nowMs()
            try self.updateCourse(database, course, expected: current.version, message: "课程已变化或已删除，请刷新后重试")
            return CourseChange(before: current, afterVersion: course.version, week: week, expiresAt: 0)
        }
        change.expiresAt = nowMs() + 5000
        return change
    }

    func undoCourseChange(_ change: CourseChange) throws {
        try write { database in
            if nowMs() >= change.expiresAt { throw AppError("撤销时间已过") }
            var restored = change.before
            restored.version = change.afterVersion + 1
            restored.updatedAt = nowMs()
            try self.updateCourse(database, restored, expected: change.afterVersion, message: "课程已再次修改，无法撤销")
        }
    }

    // MARK: Categories (kept for backup compatibility)

    func categories() throws -> [Category] {
        try read { database in
            try database.query("SELECT id, name, color, sort_order, created_at FROM category ORDER BY sort_order, created_at").map {
                Category(id: $0[0].text, name: $0[1].text, color: $0[2].text, sortOrder: $0[3].int, createdAt: $0[4].int)
            }
        }
    }

    // MARK: Backup

    /// Everything except images and preferences, which the export service adds.
    func backup() throws -> Backup {
        var result = Backup()
        result.exportedAt = nowMs()
        result.categories = try categories()
        result.memos = try memos()
        result.ledgerEntries = try ledgerEntries()
        result.courses = try courses()
        try read { database in
            result.tasks = try database.query("SELECT payload FROM task").compactMap { row in
                guard var task = try? self.decode(TodoTask.self, row[0].text) else { return nil }
                task.reminderIds = []
                return task
            }
            result.completionHistory = try self.logs(database, "", []).map { log in
                var copy = log
                copy.snapshot.reminderIds = []
                return copy
            }
        }
        return result
    }

    /// Replaces all records with the contents of a backup, in one transaction.
    func replaceAll(with backup: Backup) throws {
        try write { database in
            for table in ["task", "task_log", "completion_day", "category", "memo", "ledger_entry", "course"] {
                try database.execute("DELETE FROM \(table)")
            }
            for category in backup.categories where !category.id.isEmpty && !category.name.isEmpty {
                try database.execute("INSERT OR IGNORE INTO category(id, name, color, sort_order, created_at) VALUES (?, ?, ?, ?, ?)",
                                     [.text(category.id), .text(category.name), .text(category.color), .int(category.sortOrder), .int(category.createdAt)])
            }
            for var task in backup.tasks where !task.id.isEmpty {
                task.reminderIds = []
                if task.version < 1 { task.version = 1 }
                try database.execute("INSERT OR REPLACE INTO task(id, title, status, ddl, version, payload) VALUES (?, ?, ?, ?, ?, ?)", try self.taskArgs(task))
            }
            for log in backup.completionHistory where !log.id.isEmpty {
                let day = log.completedDay.isEmpty ? DateUtil.dayKey(log.completedAt) : log.completedDay
                try database.execute("INSERT OR REPLACE INTO task_log(id, task_id, completed_at, ddl_at, after_version, snapshot) VALUES (?, ?, ?, ?, ?, ?)",
                                     [.text(log.id), .text(log.taskId), .int(log.completedAt), log.ddlAt > 0 ? .int(log.ddlAt) : .null,
                                      .int(log.afterVersion), .text(try self.json(log.snapshot))])
                try database.execute("INSERT OR REPLACE INTO completion_day(log_id, day) VALUES (?, ?)", [.text(log.id), .text(day)])
            }
            for var memo in backup.memos where !memo.id.isEmpty {
                if memo.version < 1 { memo.version = 1 }
                try database.execute("INSERT OR REPLACE INTO memo(id, version, updated_at, payload) VALUES (?, ?, ?, ?)", try self.memoArgs(memo))
            }
            for var entry in backup.ledgerEntries where !entry.id.isEmpty && LedgerPlan.validDay(entry.day) {
                if entry.type != "income" { entry.type = "expense" }
                if !LedgerPlan.categories(entry.type).contains(where: { $0.name == entry.category }) {
                    entry.category = entry.type == "expense" && entry.category == "奶茶" ? "饮食" : "其他"
                }
                if entry.version < 1 { entry.version = 1 }
                try database.execute("INSERT OR REPLACE INTO ledger_entry(id, version, day, type, payload) VALUES (?, ?, ?, ?, ?)", try self.ledgerArgs(entry))
            }
            for var course in backup.courses where !course.id.isEmpty {
                if course.version < 1 { course.version = 1 }
                try database.execute("INSERT OR REPLACE INTO course(id, version, payload) VALUES (?, ?, ?)",
                                     [.text(course.id), .int(course.version), .text(try self.json(course))])
            }
        }
    }
}
