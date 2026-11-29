import Foundation

// Field names match the HarmonyOS JSON payloads and backups exactly, so data moves between both versions.

struct NoteImage: Codable, Hashable, Identifiable {
    var id: String = ""
    var mimeType: String = "image/jpeg"
    var size: Int = 0
    var width: Int = 0
    var height: Int = 0
}

extension NoteImage {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); mimeType = c.value(.mimeType, "image/jpeg")
        size = c.value(.size, 0); width = c.value(.width, 0); height = c.value(.height, 0)
    }
}

struct RepeatRule: Codable, Hashable {
    var freq: String = "daily"
    var interval: Int = 1
    var byWeekday: [Int] = []
    var byMonthDay: Int = 1
    var base: String = "ddl"
    var endType: String = "never"
    var endDate: Int = 0
    var count: Int = 10
    var doneCount: Int = 0
}

extension RepeatRule {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        freq = c.value(.freq, "daily"); interval = c.value(.interval, 1); byWeekday = c.value(.byWeekday, [])
        byMonthDay = c.value(.byMonthDay, 1); base = c.value(.base, "ddl"); endType = c.value(.endType, "never")
        endDate = c.value(.endDate, 0); count = c.value(.count, 10); doneCount = c.value(.doneCount, 0)
    }
}

/// A to-do item. status: 0 pending, 1 completed, 2 in trash.
struct TodoTask: Codable, Hashable, Identifiable {
    var id: String = ""
    var title: String = ""
    var note: String = ""
    var noteImages: [NoteImage] = []
    var ddl: Int = 0
    var startAt: Int = 0
    var reminderEnabled: Bool = false
    var startReminderEnabled: Bool = false
    var isAllDay: Bool = false
    var priority: Int = 0
    var status: Int = 0
    var categoryId: String = ""
    var repeatRule: RepeatRule? = nil
    var reminderOffsets: [Int] = []
    var reminderIds: [Int] = []
    var pinned: Bool = false
    var sortOrder: Int = 0
    var completeSource: Int = 0
    var createdAt: Int = 0
    var updatedAt: Int = 0
    var completedAt: Int = 0
    var version: Int = 0
    var deletedAt: Int = 0
    var previousStatus: Int = 0

    var hasNote: Bool { !note.trimmed.isEmpty || !noteImages.isEmpty }
}

extension TodoTask {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); title = c.value(.title, ""); note = c.value(.note, "")
        noteImages = c.value(.noteImages, []); ddl = c.value(.ddl, 0); startAt = c.value(.startAt, 0)
        reminderOffsets = c.value(.reminderOffsets, [])
        // Older payloads have no switch; offsets alone meant reminders were on.
        reminderEnabled = c.value(.reminderEnabled, !reminderOffsets.isEmpty)
        startReminderEnabled = c.value(.startReminderEnabled, false)
        isAllDay = c.value(.isAllDay, false); priority = c.value(.priority, 0); status = c.value(.status, 0)
        categoryId = c.value(.categoryId, ""); repeatRule = c.value(.repeatRule, nil)
        reminderIds = c.value(.reminderIds, []); pinned = c.value(.pinned, false); sortOrder = c.value(.sortOrder, 0)
        completeSource = c.value(.completeSource, 0); createdAt = c.value(.createdAt, 0); updatedAt = c.value(.updatedAt, 0)
        completedAt = c.value(.completedAt, 0); version = c.value(.version, 0); deletedAt = c.value(.deletedAt, 0)
        previousStatus = c.value(.previousStatus, 0)
    }
}

struct TaskGroup {
    var name: String
    var tasks: [TodoTask]
}

/// A completion that can be undone for five seconds.
struct Completion: Codable, Hashable {
    var operationId: String = ""
    var taskId: String = ""
    var afterVersion: Int = 0
    var createdAt: Int = 0
}

struct Memo: Codable, Hashable, Identifiable {
    var id: String = ""
    var title: String = ""
    var content: String = ""
    var noteImages: [NoteImage] = []
    var createdAt: Int = 0
    var updatedAt: Int = 0
    var version: Int = 0
}

extension Memo {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); title = c.value(.title, ""); content = c.value(.content, "")
        noteImages = c.value(.noteImages, []); createdAt = c.value(.createdAt, 0)
        updatedAt = c.value(.updatedAt, 0); version = c.value(.version, 0)
    }
}

struct MemoRemoval: Hashable {
    var memo = Memo()
    var expiresAt: Int = 0
}

struct LedgerEntry: Codable, Hashable, Identifiable {
    var id: String = ""
    var type: String = "expense"
    var category: String = "饮食"
    var amountCents: Int = 0
    var day: String = ""
    var note: String = ""
    var createdAt: Int = 0
    var updatedAt: Int = 0
    var version: Int = 0
}

extension LedgerEntry {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); type = c.value(.type, "expense"); category = c.value(.category, "饮食")
        amountCents = c.value(.amountCents, 0); day = c.value(.day, ""); note = c.value(.note, "")
        createdAt = c.value(.createdAt, 0); updatedAt = c.value(.updatedAt, 0); version = c.value(.version, 0)
    }
}

struct LedgerRemoval: Hashable {
    var entry = LedgerEntry()
    var expiresAt: Int = 0
}

struct Category: Codable, Hashable, Identifiable {
    var id: String = ""
    var name: String = ""
    var color: String = "#376BFA"
    var sortOrder: Int = 0
    var createdAt: Int = 0
}

extension Category {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); name = c.value(.name, ""); color = c.value(.color, "#376BFA")
        sortOrder = c.value(.sortOrder, 0); createdAt = c.value(.createdAt, 0)
    }
}

struct AppSettings: Codable, Hashable {
    var weekStartDay: Int = 1
    var defaultReminderOffsets: [Int] = []
    var showCompleted: Bool = false
    var widgetTaskCount: Int = 20
    var themeMode: String = "auto"
}

extension AppSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weekStartDay = c.value(.weekStartDay, 1); defaultReminderOffsets = c.value(.defaultReminderOffsets, [])
        showCompleted = c.value(.showCompleted, false); widgetTaskCount = c.value(.widgetTaskCount, 20)
        themeMode = c.value(.themeMode, "auto")
    }
}

/// One scheduled time of a course: a weekday (1 = Monday), a period range, the weeks it runs and where.
struct CourseSlot: Codable, Hashable, Identifiable {
    var id: String = ""
    var day: Int = 1
    var startPeriod: Int = 1
    var endPeriod: Int = 2
    var weeks: [Int] = []
    var location: String = ""
}

extension CourseSlot {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); day = c.value(.day, 1); startPeriod = c.value(.startPeriod, 1)
        endPeriod = c.value(.endPeriod, 2); weeks = c.value(.weeks, []); location = c.value(.location, "")
    }
}

struct Course: Codable, Hashable, Identifiable {
    var id: String = ""
    var name: String = ""
    var shortName: String = ""
    var code: String = ""
    var teachers: String = ""
    var note: String = ""
    var color: Int = 0
    var slots: [CourseSlot] = []
    var createdAt: Int = 0
    var updatedAt: Int = 0
    var version: Int = 0
}

extension Course {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); name = c.value(.name, ""); shortName = c.value(.shortName, "")
        code = c.value(.code, ""); teachers = c.value(.teachers, ""); note = c.value(.note, "")
        color = c.value(.color, 0); slots = c.value(.slots, []); createdAt = c.value(.createdAt, 0)
        updatedAt = c.value(.updatedAt, 0); version = c.value(.version, 0)
    }
}

struct CourseRemoval: Hashable {
    var course = Course()
    var expiresAt: Int = 0
}

/// A course before and after a one-week cancellation, kept for the five-second undo.
struct CourseChange: Hashable {
    var before = Course()
    var afterVersion: Int = 0
    var week: Int = 0
    var expiresAt: Int = 0
}

struct PeriodTime: Codable, Hashable {
    var start: String = "08:30"
    var end: String = "09:15"
}

extension PeriodTime {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.value(.start, "08:30"); end = c.value(.end, "09:15")
    }
}

struct TimetableSettings: Codable, Hashable {
    /// Local date of the Monday of week 1 as YYYY-MM-DD; empty until the user sets it.
    var firstMonday: String = ""
    var maxWeeks: Int = 18
    var periods: [PeriodTime] = []
    var aiBaseUrl: String = ""
    var aiModel: String = ""
}

extension TimetableSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        firstMonday = c.value(.firstMonday, ""); maxWeeks = c.value(.maxWeeks, 18); periods = c.value(.periods, [])
        aiBaseUrl = c.value(.aiBaseUrl, ""); aiModel = c.value(.aiModel, "")
    }
}

/// One course placed on a given day, with the slot that puts it there.
struct CourseOccurrence: Hashable {
    var course: Course
    var slot: CourseSlot
}

/// A raw cell entry as returned by the recognizer, before week text is parsed.
struct RecognizedSlot: Hashable {
    var weeks: String = ""
    var location: String = ""
}

struct RecognizedCourse: Hashable {
    var day: Int = 0
    var startPeriod: Int = 0
    var endPeriod: Int = 0
    var teachers: String = ""
    var name: String = ""
    var code: String = ""
    var slots: [RecognizedSlot] = []
    var uncertain: String = ""
}

struct ReviewIssue: Hashable {
    var courseId: String = ""
    var slotId: String = ""
    var message: String = ""
    /// "overlap" issues are recomputed whenever a draft changes; others clear when that course is edited.
    var kind: String = ""
}

struct ImportDraft {
    var courses: [Course] = []
    var issues: [ReviewIssue] = []
}

struct CompletionLog: Codable, Hashable, Identifiable {
    var id: String = ""
    var taskId: String = ""
    var completedAt: Int = 0
    var completedDay: String = ""
    var ddlAt: Int = 0
    var afterVersion: Int = 0
    var snapshot = TodoTask()
}

extension CompletionLog {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); taskId = c.value(.taskId, ""); completedAt = c.value(.completedAt, 0)
        completedDay = c.value(.completedDay, ""); ddlAt = c.value(.ddlAt, 0); afterVersion = c.value(.afterVersion, 0)
        snapshot = c.value(.snapshot, TodoTask())
    }
}

struct BackupImage: Codable, Hashable {
    var id: String = ""
    var mimeType: String = "image/jpeg"
    /// Base64 of the original image bytes, without a data-URL prefix.
    var data: String = ""
}

extension BackupImage {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, ""); mimeType = c.value(.mimeType, "image/jpeg"); data = c.value(.data, "")
    }
}

/// The JSON backup shared with the HarmonyOS version (format "HarmonyTodo", schema 5).
struct Backup: Codable {
    var format: String = "HarmonyTodo"
    var schemaVersion: Int = 5
    var exportedAt: Int = 0
    var tasks: [TodoTask] = []
    var memos: [Memo] = []
    var ledgerEntries: [LedgerEntry] = []
    var categories: [Category] = []
    var completionHistory: [CompletionLog] = []
    var images: [BackupImage] = []
    var settings = AppSettings()
    var courses: [Course] = []
    /// Semester start, week count and bell schedule; the AI service address and key are never exported.
    var timetable = TimetableSettings()
}

extension Backup {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = c.value(.format, ""); schemaVersion = c.value(.schemaVersion, 0); exportedAt = c.value(.exportedAt, 0)
        tasks = c.value(.tasks, []); memos = c.value(.memos, []); ledgerEntries = c.value(.ledgerEntries, [])
        categories = c.value(.categories, []); completionHistory = c.value(.completionHistory, [])
        images = c.value(.images, []); settings = c.value(.settings, AppSettings()); courses = c.value(.courses, [])
        timetable = c.value(.timetable, TimetableSettings())
    }
}

/// A notification derived from a task; offset -1 means "when the task starts".
struct PlannedReminder: Hashable {
    var key: String
    var taskId: String
    var title: String
    var trigger: Int
    var offset: Int
}

// MARK: - Widget data

struct WidgetRow: Hashable, Identifiable {
    var id: String = ""
    var version: Int = 0
    var title: String = ""
    var remaining: String = ""
    var group: String = ""
    var overdue: Bool = false
    var hasNote: Bool = false
    var hasImages: Bool = false
}

struct WidgetData: Hashable {
    var canRefresh: Bool = false
    var nextRefreshAt: Int = 0
    var rows: [WidgetRow] = []
    var total: Int = 0
    var updated: Int = 0
    var notice: String = ""
}

struct TimetableWidgetRow: Hashable, Identifiable {
    var id: String { key }
    var key: String = ""
    var periods: String = ""
    var start: String = ""
    var end: String = ""
    var name: String = ""
    var location: String = ""
    var teachers: String = ""
    var color: String = ""
}

struct TimetableWidgetData: Hashable {
    var ready: Bool = false
    var title: String = ""
    var rows: [TimetableWidgetRow] = []
    var message: String = ""
    var nextRefreshAt: Int = 0
}
