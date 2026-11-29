import SwiftUI
import UIKit
import WidgetKit

enum Route: Hashable {
    case taskEditor(TodoTask)
    case taskDetail(String)
    case memoEditor(Memo)
    case memoDetail(String)
    case settings
    case trash
    case calendarDay(String)
    case history(String)
    case ledgerEditor(LedgerEntry)
    case courseEditor(Course)
    case timetableImport
    case timetableSettings

    var isEditor: Bool {
        switch self {
        case .taskEditor, .memoEditor, .ledgerEditor, .courseEditor, .timetableSettings: return true
        default: return false
        }
    }
}

/// One undoable action; only one kind is set.
struct UndoAction: Equatable {
    var completion: Completion?
    var deleted: TodoTask?
    var memoRemoval: MemoRemoval?
    var ledgerRemoval: LedgerRemoval?
    var courseRemoval: CourseRemoval?
    var courseChange: CourseChange?
    var expiresAt: Int = 0

    static func completed(_ operation: Completion) -> UndoAction { UndoAction(completion: operation, expiresAt: operation.createdAt + 5000) }
    static func removed(_ task: TodoTask) -> UndoAction { UndoAction(deleted: task, expiresAt: task.deletedAt + 5000) }
    static func removedMemo(_ removal: MemoRemoval) -> UndoAction { UndoAction(memoRemoval: removal, expiresAt: removal.expiresAt) }
    static func removedLedger(_ removal: LedgerRemoval) -> UndoAction { UndoAction(ledgerRemoval: removal, expiresAt: removal.expiresAt) }
    static func removedCourse(_ removal: CourseRemoval) -> UndoAction { UndoAction(courseRemoval: removal, expiresAt: removal.expiresAt) }
    static func changedCourse(_ change: CourseChange) -> UndoAction { UndoAction(courseChange: change, expiresAt: change.expiresAt) }

    func active(_ now: Int = nowMs()) -> Bool { now < expiresAt }
    func secondsLeft(_ now: Int = nowMs()) -> Int { max(0, ceilDiv(expiresAt - now, 1000)) }

    var verb: String {
        if courseChange != nil { return "已停课" }
        if deleted != nil || memoRemoval != nil || ledgerRemoval != nil || courseRemoval != nil { return "已删除" }
        return "已完成"
    }
}

struct ShareFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    private let repo = Repository.shared

    @Published var tasks: [TodoTask] = []
    @Published var trash: [TodoTask] = []
    @Published var memos: [Memo] = []
    @Published var ledgerEntries: [LedgerEntry] = []
    @Published var courses: [Course] = []
    @Published var timetableSettings = TimetableSettings()
    @Published var hasAiKey = false
    @Published var settings = AppSettings()
    @Published var showCompleted = false
    @Published var now = nowMs()
    @Published var rows: [TaskListRow] = []
    @Published var search = "" { didSet { regroup() } }
    @Published var searchOpen = false
    @Published var tab = 0 { willSet { if newValue != tab { previousTab = tab } } }
    /// The tab being left, kept visible while it slides out.
    @Published var previousTab = 0
    @Published var path: [Route] = []
    @Published var busy = false
    @Published var error = ""
    @Published var reminderWarning = ""
    @Published var ready = false
    @Published var undoable: UndoAction?
    @Published var undoCaption = ""
    @Published var highlightId = ""
    @Published var pendingCompleteId = ""
    @Published var restoredHidden = false
    @Published var scrollTarget: String?
    @Published var historyRevision = 0
    @Published var timetableOpenSignal = 0
    @Published var toast: String?
    @Published var editorDirty = false
    @Published var pendingLink: URL?
    /// A full-screen message for long operations such as importing a backup.
    @Published var progress = ""

    private var widgetUndoable: Completion?
    private var dismissedUndoUntil = 0
    private var latestUndoUntil = 0
    private var memoUndoOwner = ""
    private var pendingCompleteTask: TodoTask?
    private var refreshTimer: Timer?
    private var undoTimer: Timer?
    private var pendingTimer: Timer?
    private var highlightTimer: Timer?
    private var toastTimer: Timer?

    var colorScheme: ColorScheme? {
        settings.themeMode == "dark" ? .dark : settings.themeMode == "light" ? .light : nil
    }

    var pendingCount: Int { tasks.filter { $0.status == 0 }.count }

    // MARK: Lifecycle

    func initialize() {
        do {
            try repo.open()
            repo.cleanupTrash()
            settings = SettingsStore.load()
            showCompleted = settings.showCompleted
            try reload()
            error = ""
            ready = true
            syncExternal()
            Attachments.cleanup()
        } catch {
            self.error = "无法打开数据，请重试"
        }
    }

    func foreground() {
        expireUndo()
        guard ready, !busy else { if !ready { initialize() }; return }
        do {
            repo.cleanupTrash()
            try reload()
            syncExternal()
            Attachments.cleanup()
        } catch {
            self.error = "刷新失败，请重试"
        }
    }

    func background() {
        refreshTimer?.invalidate()
        flushPendingComplete()
        // Reloads requested while the app was open can be deferred; leaving for the home screen is the
        // moment the widgets are about to be seen.
        WidgetCenter.shared.reloadAllTimelines()
    }

    func reload() throws {
        tasks = try repo.tasks()
        trash = try repo.trash()
        memos = try repo.memos()
        ledgerEntries = try repo.ledgerEntries()
        courses = try repo.courses()
        timetableSettings = TimetableStore.load()
        hasAiKey = !TimetableStore.loadApiKey().isEmpty
        widgetUndoable = try repo.recentWidgetCompletion()
        // Invalidate stale handles after history deletion, task edits or a concurrent widget write.
        if let action = undoable {
            if !action.active() ||
                (action.deleted.map { deleted in !trash.contains { $0.id == deleted.id && $0.version == deleted.version } } ?? false) ||
                (action.completion.map { done in !tasks.contains { $0.id == done.taskId && $0.version == done.afterVersion } } ?? false) {
                undoable = nil
            }
        }
        presentUndo()
        now = nowMs()
        regroup()
        historyRevision += 1
        schedule()
    }

    func regroup() {
        rows = TaskListPlan.build(tasks, showCompleted: showCompleted, search: search, now: now,
                                  highlightId: highlightId, pendingId: pendingCompleteId)
    }

    private func schedule() {
        refreshTimer?.invalidate()
        let delay = Double(DateUtil.nextRefresh(tasks, now) - now) / 1000
        refreshTimer = Timer.scheduledTimer(withTimeInterval: max(1, delay), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        let previous = now
        now = nowMs()
        regroup()
        schedule()
        if tasks.contains(where: { $0.status == 0 && $0.startAt > previous && $0.startAt <= now }) { syncExternal() }
    }

    /// Widgets and notifications follow the saved data; failures never undo a save.
    func syncExternal() {
        WidgetCenter.shared.reloadAllTimelines()
        let snapshot = tasks
        Task { @MainActor in
            let warning = await ReminderService.reconcile(snapshot)
            self.reminderWarning = warning
        }
    }

    func retryReminders() {
        Task { @MainActor in
            _ = await ReminderService.requestPermission()
            self.syncExternal()
        }
    }

    func showToast(_ message: String) {
        toast = message
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            Task { @MainActor in withAnimation { self?.toast = nil } }
        }
    }

    @discardableResult
    func mutate(_ action: () throws -> Void) -> Bool {
        if busy { return false }
        busy = true
        defer { busy = false }
        var saved = false
        do {
            try action()
            saved = true
            try reload()
            syncExternal()
            error = ""
            return true
        } catch {
            if saved { self.error = "操作已保存，列表读取失败，请重试"; syncExternal() }
            else { self.error = errorText(error); try? reload() }
            return false
        }
    }

    // MARK: Navigation

    func open(_ route: Route) {
        error = ""
        path.append(route)
    }

    func back() { if !path.isEmpty { path.removeLast() } }

    func returnHome() { path.removeAll() }

    func switchTab(_ index: Int) {
        if tab == index { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.92)) { tab = index }
        // Reloading a page mid-slide drops frames; refresh it once the slide has settled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.tab == index else { return }
            if index == 4 { self.timetableOpenSignal += 1 }
            if index == 1 { self.historyRevision += 1 }
        }
    }

    func handle(_ url: URL) {
        guard url.scheme == DeepLink.scheme else { return }
        if let top = path.last, top.isEditor, editorDirty { pendingLink = url; return }
        accept(url)
    }

    func accept(_ url: URL) {
        pendingLink = nil
        editorDirty = false
        search = ""; searchOpen = false; restoredHidden = false
        switch url.host ?? "" {
        case "memos":
            path = []; tab = 2
        case "calendar":
            path = []; tab = 1; historyRevision += 1
        case "ledger":
            path = []; tab = 3
        case "settings":
            path = [.settings]
        case "timetable":
            path = []; tab = 4; timetableOpenSignal += 1
        case "task":
            let id = url.lastPathComponent
            tab = 0
            if tasks.contains(where: { $0.id == id }) { path = [.taskDetail(id)] }
            else { path = []; showToast("任务已移入回收箱或不存在") }
        default:
            path = []; tab = 0
        }
    }

    func openTask(_ id: String) { handle(DeepLink.task(id)) }

    // MARK: Undo

    func expireUndo() {
        if let action = undoable, !action.active() { undoable = nil }
        if let widget = widgetUndoable, nowMs() >= widget.createdAt + 5000 { widgetUndoable = nil }
        presentUndo()
    }

    private func presentUndo() {
        undoTimer?.invalidate()
        let current = nowMs()
        var result = undoable
        if let action = result, !action.active(current) || action.expiresAt <= dismissedUndoUntil || action.expiresAt < latestUndoUntil { result = nil }
        if let widget = widgetUndoable {
            let candidate = UndoAction.completed(widget)
            if candidate.active(current) && candidate.expiresAt > dismissedUndoUntil && candidate.expiresAt >= latestUndoUntil &&
                (result == nil || candidate.expiresAt > result!.expiresAt) { result = candidate }
        }
        if result?.memoRemoval == nil && !memoUndoOwner.isEmpty { Attachments.release(memoUndoOwner); memoUndoOwner = "" }
        withAnimation(.easeOut(duration: 0.25)) { undoable = result }
        guard let action = result else { return }
        latestUndoUntil = max(latestUndoUntil, action.expiresAt)
        let seconds = action.secondsLeft(current)
        undoCaption = "\(action.verb)，\(seconds) 秒内可撤销"
        let remaining = action.expiresAt - current
        let next = max(1, remaining - (seconds - 1) * 1000)
        undoTimer = Timer.scheduledTimer(withTimeInterval: Double(next) / 1000, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.expireUndo() }
        }
    }

    private func offerUndo(_ action: UndoAction) {
        undoTimer?.invalidate()
        undoable = action
        presentUndo()
    }

    func dismissUndo() {
        guard undoable != nil else { return }
        dismissedUndoUntil = max(latestUndoUntil, undoable?.expiresAt ?? 0, (widgetUndoable?.createdAt ?? 0) + 5000)
        undoTimer?.invalidate()
        undoable = nil
        widgetUndoable = nil
        presentUndo()
    }

    func undo() {
        guard let action = undoable, action.active() else { expireUndo(); return }
        if action.courseRemoval != nil || action.courseChange != nil {
            if mutate({
                if let removal = action.courseRemoval { try repo.undoCourse(removal) }
                else if let change = action.courseChange { try repo.undoCourseChange(change) }
                undoable = nil
            }) {
                presentUndo(); returnHome(); tab = 4
                showToast(action.courseRemoval != nil ? "已恢复课程" : "已恢复这节课")
            }
            return
        }
        if let removal = action.ledgerRemoval {
            if mutate({ try repo.undoLedgerEntry(removal); undoable = nil }) {
                presentUndo(); returnHome(); tab = 3; showToast("已恢复记账")
            }
            return
        }
        if let removal = action.memoRemoval {
            if mutate({ try repo.undoMemo(removal); undoable = nil }) {
                presentUndo(); returnHome(); tab = 2; showToast("已恢复备忘")
            }
            return
        }
        guard action.completion != nil || action.deleted != nil else { return }
        let taskId = action.deleted?.id ?? action.completion?.taskId ?? ""
        let success = mutate {
            if let deleted = action.deleted { try repo.restoreAll([deleted], undoOnly: true) }
            else if let completion = action.completion { try repo.undo(completion) }
            undoable = nil
        }
        if success {
            presentUndo(); returnHome(); tab = 0
            highlight(taskId)
            restoredHidden = !rows.contains { $0.task.id == taskId && $0.heading.isEmpty }
            showToast("已恢复任务")
        }
    }

    private func highlight(_ id: String) {
        highlightId = id
        regroup()
        scrollTarget = id
        highlightTimer?.invalidate()
        highlightTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.highlightId = ""; self?.regroup() }
        }
    }

    // MARK: Tasks

    // List taps show the checked state first; a second tap during the pause cancels before anything is written.
    func beginComplete(_ task: TodoTask) {
        if task.status != 0 { return }
        if pendingCompleteId == task.id { cancelPendingComplete(); return }
        flushPendingComplete()
        pendingCompleteTask = task
        pendingCompleteId = task.id
        regroup()
        pendingTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.flushPendingComplete() }
        }
    }

    func cancelPendingComplete() {
        pendingTimer?.invalidate()
        pendingCompleteTask = nil
        pendingCompleteId = ""
        regroup()
    }

    func flushPendingComplete() {
        pendingTimer?.invalidate()
        guard let pending = pendingCompleteTask else { return }
        pendingCompleteTask = nil
        pendingCompleteId = ""
        if let latest = tasks.first(where: { $0.id == pending.id && $0.status == 0 }) { complete(latest, leaveDetail: false) }
        else { regroup() }
    }

    func complete(_ task: TodoTask, leaveDetail: Bool = true) {
        if task.status != 0 { return }
        mutate {
            let operation = try repo.complete(task, source: 0)
            offerUndo(.completed(operation))
            if leaveDetail { returnHome() }
        }
    }

    func saveTask(_ task: TodoTask) async {
        if task.reminderEnabled && (!task.reminderOffsets.isEmpty || task.startReminderEnabled) {
            _ = await ReminderService.requestPermission()
        }
        if mutate({ try repo.save(task) }) { editorDirty = false; back() }
    }

    func remove(_ task: TodoTask) {
        if pendingCompleteId == task.id { cancelPendingComplete() }
        mutate {
            let deleted = try repo.remove(task)
            offerUndo(.removed(deleted))
            returnHome()
        }
    }

    func reopen(_ task: TodoTask) {
        if mutate({
            try repo.reopen(task)
            if undoable?.completion?.taskId == task.id { undoable = nil }
        }) {
            returnHome(); tab = 0; search = ""; searchOpen = false; restoredHidden = false
            highlight(task.id)
            showToast("已取消完成，日历记录保留")
        }
    }

    @discardableResult
    func deleteHistory(_ ids: [String]) -> Bool {
        mutate {
            try repo.deleteHistories(ids)
            if let completion = undoable?.completion, ids.contains(completion.operationId) { undoable = nil }
        }
    }

    func openTrash() {
        repo.cleanupTrash()
        try? reload()
        open(.trash)
    }

    func restore(_ tasks: [TodoTask]) { mutate { try repo.restoreAll(tasks) } }
    func purge(_ tasks: [TodoTask]) { mutate { try repo.purgeAll(tasks) } }

    func toggleShowCompleted() {
        showCompleted.toggle()
        regroup()
    }

    // MARK: Memos

    func saveMemo(_ memo: Memo) {
        if mutate({ try repo.saveMemo(memo) }) { editorDirty = false; back() }
    }

    func removeMemo(_ memo: Memo) {
        // Hold images before removing their database references, including the undo window.
        let owner = Attachments.pin(memo.noteImages.map { $0.id })
        let success = mutate {
            let removal = try repo.removeMemo(memo)
            offerUndo(.removedMemo(removal))
            returnHome()
        }
        if success {
            if !memoUndoOwner.isEmpty { Attachments.release(memoUndoOwner) }
            memoUndoOwner = owner
        } else {
            Attachments.release(owner)
        }
    }

    // MARK: Ledger

    @discardableResult
    func saveLedgerEntry(_ entry: LedgerEntry) -> Bool { mutate { try repo.saveLedgerEntry(entry) } }

    @discardableResult
    func removeLedgerEntry(_ entry: LedgerEntry) -> Bool {
        mutate { offerUndo(.removedLedger(try repo.removeLedgerEntry(entry))) }
    }

    // MARK: Timetable

    @discardableResult
    func saveCourse(_ course: Course) -> Bool {
        var copy = course
        if copy.id.isEmpty { copy.color = TimetablePlan.nextColor(courses, TimetablePlan.normalizeCourse(copy).shortName) }
        return mutate { try repo.saveCourse(copy, maxWeeks: timetableSettings.maxWeeks) }
    }

    @discardableResult
    func removeCourse(_ course: Course) -> Bool {
        mutate { offerUndo(.removedCourse(try repo.removeCourse(course))) }
    }

    @discardableResult
    func cancelCourseWeek(_ course: Course, slotId: String, week: Int) -> Bool {
        mutate { offerUndo(.changedCourse(try repo.cancelCourseWeek(course, slotId: slotId, week: week))) }
    }

    @discardableResult
    func replaceCourses(_ courses: [Course]) -> Bool {
        mutate { try repo.replaceCourses(courses, maxWeeks: timetableSettings.maxWeeks) }
    }

    @discardableResult
    func saveTimetableSettings(_ settings: TimetableSettings, key: String) -> Bool {
        do {
            try TimetableStore.save(settings)
            if !key.isEmpty { try TimetableStore.saveApiKey(key) }
            timetableSettings = TimetableStore.load()
            hasAiKey = !TimetableStore.loadApiKey().isEmpty
            error = ""
            syncExternal()
            timetableOpenSignal += 1
            return true
        } catch {
            self.error = errorText(error, "课表设置保存失败")
            return false
        }
    }

    // MARK: Settings, export and import

    func saveSettings(_ next: AppSettings) {
        do {
            try SettingsStore.save(next)
            settings = next
            showCompleted = next.showCompleted
            regroup()
            editorDirty = false
            back()
            historyRevision += 1
            syncExternal()
        } catch {
            self.error = errorText(error, "设置保存失败")
        }
    }

    func export(_ format: String) -> ShareFile? {
        do {
            return ShareFile(url: try ExportService.write(format: format))
        } catch {
            self.error = "导出失败，请重试"
            return nil
        }
    }

    /// Writing images and records can take a few seconds for a large backup, so it runs off the main thread.
    func importBackup(_ backup: Backup) {
        if busy { return }
        busy = true
        progress = "正在导入备份…"
        Task.detached(priority: .userInitiated) {
            var failure: Error?
            do { try ImportService.apply(backup) } catch { failure = error }
            await MainActor.run {
                self.busy = false
                self.progress = ""
                if let failure { self.error = errorText(failure, "导入失败"); return }
                self.settings = SettingsStore.load()
                self.showCompleted = self.settings.showCompleted
                self.undoable = nil
                try? self.reload()
                self.syncExternal()
                self.returnHome()
                self.tab = 0
                self.showToast("导入完成：\(backup.tasks.count) 项任务、\(backup.memos.count) 条备忘、\(backup.ledgerEntries.count) 笔记账、\(backup.courses.count) 门课")
            }
        }
    }
}
