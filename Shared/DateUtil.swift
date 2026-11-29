import Foundation

enum DateUtil {
    static let weekdayNames = ["日", "一", "二", "三", "四", "五", "六"]

    // Explicit local 24-hour display avoids locale-dependent midnight/midday labels.
    static func formatTime(_ value: Int) -> String {
        let p = Clock.parts(value)
        return "\(pad2(p.hour)):\(pad2(p.minute))"
    }

    static func formatDateTime(_ value: Int) -> String { "\(formatDate(value)) \(formatTime(value))" }

    static func formatDate(_ value: Int) -> String {
        let p = Clock.parts(value)
        return "\(p.year)年\(p.month)月\(p.day)日 周\(weekdayNames[p.weekday])"
    }

    static func formatStart(_ start: Int, _ now: Int) -> String {
        let delta = start - now
        if delta <= 0 { return "" }
        return delta >= 86_400_000 ? "\(ceilDiv(delta, 86_400_000))d内开始" : "\(ceilDiv(delta, 3_600_000))h内开始"
    }

    static func repeatLabel(_ rule: RepeatRule) -> String {
        var frequency = "每 \(rule.interval) 天"
        if rule.freq == "weekly" {
            let names = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
            frequency = "每 \(rule.interval) 周 · " + rule.byWeekday.map { $0 >= 1 && $0 <= 7 ? names[$0 - 1] : "" }.joined(separator: "、")
        }
        if rule.freq == "monthly" { frequency = "每 \(rule.interval) 月 \(rule.byMonthDay) 日" }
        let end = rule.endType == "count" ? "共 \(rule.count) 次" : rule.endType == "date" ? "截至 \(dayKey(rule.endDate))" : "不设结束日期"
        return "\(frequency)\n\(rule.base == "ddl" ? "按截止时间推进" : "按完成时间推进") · \(end)"
    }

    static func dayKey(_ value: Int) -> String {
        let p = Clock.parts(value)
        return "\(p.year)-\(pad2(p.month))-\(pad2(p.day))"
    }

    static func dayStart(_ value: Int) -> Int {
        let p = Clock.parts(value)
        return Clock.make(p.year, p.month, p.day)
    }

    static func dayEnd(_ value: Int) -> Int {
        let p = Clock.parts(value)
        return Clock.make(p.year, p.month, p.day, 23, 59, 59, 999)
    }

    static func addDays(_ value: Int, _ days: Int) -> Int {
        let p = Clock.parts(value)
        return Clock.make(p.year, p.month, p.day + days, p.hour, p.minute, p.second, p.millisecond)
    }

    static func dayDistance(_ from: Int, _ to: Int) -> Int {
        let a = Clock.parts(from), b = Clock.parts(to)
        let cal = Clock.calendar
        guard let da = cal.date(from: DateComponents(year: a.year, month: a.month, day: a.day, hour: 12)),
              let db = cal.date(from: DateComponents(year: b.year, month: b.month, day: b.day, hour: 12)) else { return 0 }
        return cal.dateComponents([.day], from: da, to: db).day ?? 0
    }

    static func formatRemainTime(_ ddl: Int, _ isAllDay: Bool, _ now: Int) -> String {
        if ddl <= 0 { return "无截止日期" }
        let effective = isAllDay ? dayEnd(ddl) : ddl
        let delta = effective - now
        if delta < 0 {
            if -delta < 60_000 { return "刚刚逾期" }
            let minutes = (-delta) / 60_000
            if minutes < 60 { return "逾期 \(minutes)min" }
            if minutes < 1440 { return "逾期 \(minutes / 60)h" }
            let hours = minutes / 60
            return "逾期 \(hours / 24)d" + (hours % 24 != 0 ? " \(hours % 24)h" : "")
        }
        if isAllDay {
            let days = dayDistance(now, ddl)
            if days == 0 { return "今天截止" }
            if days == 1 { return "明天截止" }
            return "还有 \(days)d"
        }
        if delta == 0 { return "现在截止" }
        if delta < 60_000 { return "即将到期" }
        if delta < 3_600_000 { return "剩余 \(ceilDiv(delta, 60_000))min" }
        if delta < 86_400_000 {
            let minutes = ceilDiv(delta, 60_000)
            return "剩余 \(minutes / 60)h \(minutes % 60)min"
        }
        if delta == 86_400_000 { return "剩余 24h" }
        let hours = delta / 3_600_000
        return "剩余 \(hours / 24)d" + (hours % 24 != 0 ? " \(hours % 24)h" : "")
    }

    // UI wake-up time, separate from business versions. Boundaries take precedence over cadence.
    static func nextRefresh(_ tasks: [TodoTask], _ now: Int) -> Int {
        var next = dayEnd(now) + 1
        for task in tasks {
            if task.status != 0 || task.ddl <= 0 { continue }
            if task.startAt > now {
                let deltaStart = task.startAt - now
                let unit = deltaStart > 86_400_000 ? 86_400_000 : 3_600_000
                next = min(next, task.startAt, now + deltaStart - (ceilDiv(deltaStart, unit) - 1) * unit)
            }
            let due = task.isAllDay ? dayEnd(task.ddl) : task.ddl
            if task.isAllDay && due > now { next = min(next, due + 1); continue }
            let delta = due - now
            var delay = 600_000
            if delta >= 86_400_000 || delta <= -3_600_000 {
                delay = delta > 0 ? delta % 3_600_000 + 1 : 3_600_000 - ((-delta) % 3_600_000)
            }
            next = min(next, now + max(1000, delay))
            if delta >= 0 {
                next = min(next, due + 1)
                if delta >= 86_400_000 { next = min(next, due - 86_400_000 + 1) }
            }
        }
        return max(now + 1000, next)
    }

    static func validateRepeat(_ rule: RepeatRule) throws {
        if !["daily", "weekly", "monthly", "custom"].contains(rule.freq) || rule.interval < 1 || rule.interval > 999 {
            throw AppError("重复间隔必须是 1–999 的整数")
        }
        if rule.base != "ddl" && rule.base != "complete" { throw AppError("重复基准无效") }
        if !["never", "date", "count"].contains(rule.endType) { throw AppError("重复结束方式无效") }
        if rule.doneCount < 0 { throw AppError("完成次数无效") }
        if rule.freq == "weekly" && (rule.byWeekday.isEmpty || rule.byWeekday.contains { $0 < 1 || $0 > 7 }) {
            throw AppError("请选择有效的重复星期")
        }
        if rule.freq == "monthly" && (rule.byMonthDay < 1 || rule.byMonthDay > 31) { throw AppError("月重复日无效") }
        if rule.endType == "count" && rule.count < 1 { throw AppError("总次数必须为正整数") }
        if rule.endType == "date" && rule.endDate <= 0 { throw AppError("重复结束日期无效") }
    }

    /// doneCount is the number BEFORE this completion; count includes the first occurrence.
    static func calcNextRepeatDdl(_ rule: RepeatRule, _ baseDdl: Int, _ completed: Int) throws -> Int? {
        try validateRepeat(rule)
        if baseDdl <= 0 || completed <= 0 { throw AppError("重复任务需要有效截止日期") }
        if rule.endType == "count" && rule.doneCount + 1 >= rule.count { return nil }
        let original = Clock.parts(baseDdl)
        let b = Clock.parts(rule.base == "complete" ? completed : baseDdl)
        let base = Clock.make(b.year, b.month, b.day, original.hour, original.minute, original.second, original.millisecond)
        var next = base
        if rule.freq == "daily" || rule.freq == "custom" {
            next = addDays(base, rule.interval)
        } else if rule.freq == "monthly" {
            let lastDay = Clock.daysInMonth(b.year + floorDiv(b.month - 1 + rule.interval, 12), floorMod(b.month - 1 + rule.interval, 12) + 1)
            next = Clock.make(b.year, b.month + rule.interval, min(rule.byMonthDay, lastDay),
                              original.hour, original.minute, original.second, original.millisecond)
        } else {
            let weekday = (Clock.parts(base).weekday + 6) % 7 + 1
            let weekdays = rule.byWeekday.sorted()
            if let later = weekdays.first(where: { $0 > weekday }) {
                next = addDays(base, later - weekday)
            } else {
                next = addDays(base, rule.interval * 7 - weekday + (weekdays.first ?? weekday))
            }
        }
        if rule.endType == "date" && next > dayEnd(rule.endDate) { return nil }
        return next
    }

    static let groupNames = ["逾期", "今天", "明天", "更晚", "无截止日期", "未开始", "已完成"]

    static func sortKey(_ task: TodoTask) -> Int { task.ddl > 0 ? task.ddl : Int.max }

    static func groups(_ tasks: [TodoTask], _ now: Int) -> [TaskGroup] {
        var groups = groupNames.map { TaskGroup(name: $0, tasks: []) }
        let sorted = tasks.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            if a.startAt > now && b.startAt > now && a.startAt != b.startAt { return a.startAt < b.startAt }
            if sortKey(a) != sortKey(b) { return sortKey(a) < sortKey(b) }
            if a.priority != b.priority { return a.priority > b.priority }
            if a.sortOrder != b.sortOrder { return a.sortOrder < b.sortOrder }
            return a.createdAt < b.createdAt
        }
        for task in sorted {
            var index = 4
            if task.status == 1 { index = 6 }
            else if task.startAt > now { index = 5 }
            else if task.ddl > 0 {
                let due = task.isAllDay ? dayEnd(task.ddl) : task.ddl
                let days = dayDistance(now, due)
                index = due < now ? 0 : days == 0 ? 1 : days == 1 ? 2 : 3
            }
            groups[index].tasks.append(task)
        }
        return groups.filter { !$0.tasks.isEmpty }
    }
}

enum ReminderPlan {
    static func normalize(_ offsets: [Int]) throws -> [Int] {
        if offsets.count > 10 || offsets.contains(where: { $0 < 0 || $0 > 525_600 }) {
            throw AppError("提醒最多 10 个，提前分钟数须为 0–525600 的整数")
        }
        return Array(Set(offsets)).sorted()
    }

    static func label(_ offset: Int) -> String {
        if offset == 0 { return "到期时" }
        if offset % 1440 == 0 { return "提前 \(offset / 1440) 天" }
        if offset % 60 == 0 { return "提前 \(offset / 60) 小时" }
        return "提前 \(offset) 分钟"
    }

    static func build(_ tasks: [TodoTask]) -> [PlannedReminder] {
        var result: [PlannedReminder] = []
        for task in tasks {
            if task.status != 0 || task.ddl <= 0 || !task.reminderEnabled { continue }
            let due = task.isAllDay ? DateUtil.dayEnd(task.ddl) : task.ddl
            let start = task.startAt
            let notifyStart = task.startReminderEnabled && start > 0
            let startTrigger = floorDiv(start, 1000) * 1000
            if notifyStart {
                result.append(PlannedReminder(key: "\(task.id):\(task.version):start", taskId: task.id, title: task.title,
                                              trigger: startTrigger, offset: -1))
            }
            let offsets = (try? normalize(task.reminderOffsets)) ?? []
            for offset in offsets {
                let raw = due - offset * 60_000
                let trigger = floorDiv(raw, 1000) * 1000
                if raw < start { continue }
                if notifyStart && trigger == startTrigger { continue }
                result.append(PlannedReminder(key: "\(task.id):\(task.version):\(offset)", taskId: task.id, title: task.title,
                                              trigger: trigger, offset: offset))
            }
        }
        return result.sorted { $0.trigger < $1.trigger }
    }

    static func body(_ item: PlannedReminder) -> String {
        item.offset == -1 ? "任务开始了" : item.offset == 0 ? "任务到期了" : "距离截止还有 \(item.offset) 分钟"
    }
}

struct TaskListRow: Identifiable, Hashable {
    var key: String = ""
    var heading: String = ""
    var task = TodoTask()
    var remaining: String = ""
    var starting: String = ""
    var id: String { key }
}

enum TaskListPlan {
    static func build(_ tasks: [TodoTask], showCompleted: Bool, search: String, now: Int, highlightId: String = "", pendingId: String = "") -> [TaskListRow] {
        let query = search.trimmed.lowercased()
        let visible = tasks.filter { task in
            (showCompleted || task.status == 0) && task.status != 2 &&
                (query.isEmpty || task.title.lowercased().contains(query) || task.note.lowercased().contains(query))
        }
        var rows: [TaskListRow] = []
        for group in DateUtil.groups(visible, now) {
            var heading = TaskListRow()
            heading.heading = "\(group.name)  \(group.tasks.count)"
            heading.key = "heading:\(group.name)"
            rows.append(heading)
            for task in group.tasks {
                var row = TaskListRow()
                row.task = task
                row.remaining = task.status == 1 ? "已完成" : DateUtil.formatRemainTime(task.ddl, task.isAllDay, now)
                row.starting = task.status == 0 ? DateUtil.formatStart(task.startAt, now) : ""
                row.key = task.id
                rows.append(row)
            }
        }
        return rows
    }
}

enum WidgetPlan {
    static func build(_ tasks: [TodoTask], maximum: Int, now: Int) -> WidgetData {
        let allPending = tasks.filter { $0.status == 0 }
        let pending = allPending.filter { !($0.startAt > now) }.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            if DateUtil.sortKey(a) != DateUtil.sortKey(b) { return DateUtil.sortKey(a) < DateUtil.sortKey(b) }
            if a.priority != b.priority { return a.priority > b.priority }
            return a.createdAt < b.createdAt
        }
        var data = WidgetData()
        data.total = pending.count
        data.updated = now
        data.canRefresh = allPending.contains { $0.startAt > now } ||
            pending.contains { $0.ddl > 0 && !$0.isAllDay && $0.ddl - now < 86_400_000 && $0.ddl - now > -3_600_000 }
        data.nextRefreshAt = DateUtil.nextRefresh(allPending, now)
        data.rows = pending.prefix(max(1, maximum)).map { task in
            let group = DateUtil.groups([task], now).first?.name ?? ""
            return WidgetRow(id: task.id, version: task.version, title: String(task.title.prefix(80)),
                             remaining: DateUtil.formatRemainTime(task.ddl, task.isAllDay, now),
                             group: task.pinned ? "置顶" : group,
                             overdue: task.ddl > 0 && (task.isAllDay ? DateUtil.dayEnd(task.ddl) : task.ddl) < now,
                             hasNote: task.hasNote, hasImages: !task.noteImages.isEmpty)
        }
        return data
    }
}

struct CalendarDay: Hashable, Identifiable {
    var key: String = ""
    var number: Int = 1
    var inMonth: Bool = true
    var logs: [CompletionLog] = []
    var id: String { key }
}

enum CalendarPlan {
    /// Noon on the first day of the month containing `value`.
    static func monthStart(_ value: Int) -> Int {
        let p = Clock.parts(value)
        return Clock.make(p.year, p.month, 1, 12)
    }

    static func month(_ value: Int, _ offset: Int) -> Int {
        let p = Clock.parts(value)
        return Clock.make(p.year, p.month + offset, 1, 12)
    }

    static func defaultSelection(_ month: Int, _ today: Int) -> String {
        let target = Clock.parts(month), current = Clock.parts(today)
        let day = target.year == current.year && target.month == current.month ? current.day : 1
        return DateUtil.dayKey(Clock.make(target.year, target.month, day, 12))
    }

    static func rowCount(_ month: Int, _ weekStart: Int) -> Int { days(month, weekStart, []).count / 7 }

    static func days(_ month: Int, _ weekStart: Int, _ logs: [CompletionLog]) -> [CalendarDay] {
        let p = Clock.parts(month)
        let first = Clock.make(p.year, p.month, 1, 12)
        let offset = (Clock.parts(first).weekday - weekStart + 7) % 7
        let last = Clock.daysInMonth(p.year, p.month)
        let length = ceilDiv(offset + last, 7) * 7
        var byDay: [String: [CompletionLog]] = [:]
        for log in logs { byDay[log.completedDay, default: []].append(log) }
        var result: [CalendarDay] = []
        for i in 0..<length {
            let date = Clock.make(p.year, p.month, 1 - offset + i, 12)
            let dp = Clock.parts(date)
            var day = CalendarDay()
            day.key = DateUtil.dayKey(date)
            day.number = dp.day
            day.inMonth = dp.month == p.month
            day.logs = (byDay[day.key] ?? []).sorted { a, b in
                a.completedAt != b.completedAt ? a.completedAt > b.completedAt : a.id < b.id
            }
            result.append(day)
        }
        return result
    }
}

/// Day cells for the date picker, with lunar dates and solar terms.
struct PickerDay: Hashable, Identifiable {
    var value: Int = 0
    var number: Int = 0
    var inMonth: Bool = false
    var label: String = ""
    var term: Bool = false
    var id: Int { value }
}

enum DatePickerPlan {
    private static var years: [String] = []
    private static var cachedYear = 0
    private static var cachedDays: [String] = []

    static func loadIfNeeded() {
        if ready() { return }
        guard let url = Bundle.main.url(forResource: "lunar", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([String].self, from: data) else { return }
        years = list; cachedYear = 0
    }

    static func ready() -> Bool { years.count == 131 }

    static func annotation(_ value: Int) -> [String] {
        let p = Clock.parts(value)
        if p.year < 1970 || p.year > 2100 || !ready() { return ["", ""] }
        if cachedYear != p.year {
            cachedYear = p.year
            cachedDays = years[p.year - 1970].components(separatedBy: ",")
        }
        let index = Clock.calendar.ordinality(of: .day, in: .year, for: Clock.date(value)).map { $0 - 1 } ?? 0
        guard index >= 0 && index < cachedDays.count else { return ["", ""] }
        let parts = cachedDays[index].components(separatedBy: "|")
        return [parts.first ?? "", parts.count > 1 ? parts[1] : ""]
    }

    static func days(_ month: Int, _ weekStart: Int) -> [PickerDay] {
        let p = Clock.parts(month)
        let first = Clock.make(p.year, p.month, 1, 12)
        let offset = (Clock.parts(first).weekday - weekStart + 7) % 7
        var result: [PickerDay] = []
        for i in 0..<42 {
            let value = Clock.make(p.year, p.month, 1 - offset + i, 12)
            let dp = Clock.parts(value)
            let annotation = self.annotation(value)
            result.append(PickerDay(value: value, number: dp.day, inMonth: dp.month == p.month,
                                    label: annotation[1].isEmpty ? annotation[0] : annotation[1], term: !annotation[1].isEmpty))
        }
        return result
    }

    static func selectDay(_ original: Int, _ day: Int) -> Int {
        let o = Clock.parts(original), d = Clock.parts(day)
        return Clock.make(d.year, d.month, d.day, o.hour, o.minute, o.second, o.millisecond)
    }

    static func defaultSelection(_ original: Int, _ targetMonth: Int, _ today: Int) -> Int {
        let target = Clock.parts(targetMonth), current = Clock.parts(today), o = Clock.parts(original)
        let day = target.year == current.year && target.month == current.month ? current.day : 1
        return Clock.make(target.year, target.month, day, o.hour, o.minute, o.second, o.millisecond)
    }

    /// Hours 0–24; 24:00 means the end of that day (the next day's 00:00).
    static func time(_ original: Int, hour: Int, minute: Int) throws -> Int {
        if hour < 0 || hour > 24 || minute < 0 || minute > 59 { throw AppError("请输入 00–24 小时和 00–59 分钟") }
        if hour == 24 && minute != 0 { throw AppError("24 点只允许 00 分钟，表示当天结束") }
        let o = Clock.parts(original)
        if hour == 24 { return Clock.make(o.year, o.month, o.day + 1, 0, 0) }
        return Clock.make(o.year, o.month, o.day, hour, minute)
    }

    static func oneHourLater(_ now: Int) -> Int { ceilDiv(now + 3_600_000, 60_000) * 60_000 }
}
