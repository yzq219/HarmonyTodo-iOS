import Foundation

struct CourseColor: Hashable {
    var band: String
    var fill: String
    var text: String
}

enum TimetablePlan {
    static let periodCount = 12
    static let weekLimit = 30
    private static let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private static let bands = ["#2E8FD0", "#E07A2F", "#2FA37A", "#D2557A", "#7B61D1", "#C49A12", "#1E9AA6", "#D9534F", "#5C7FB8", "#8A9B2E"]

    static let prompt = "你是课程表识别助手。请识别图片中的课程表，逐个格子输出课程。要求：\n" +
        "1. 表格的列是星期（星期一=1 … 星期日=7），行是节次（第一节=1 … 第十二节=12）。合并单元格要给出真实的起止节次，例如从第九节一直到第十二节就是 startPeriod 9、endPeriod 12。\n" +
        "2. 单元格格式通常为“教师 课程名称(课程编号)(周次,教室)”。一门课可能有多组“(周次,教室)”，每组单独放进 slots。\n" +
        "3. 同一个格子里有多门课时，拆成多条。\n" +
        "4. weeks 和 location 逐字照抄原文（例如“连1-3 连5-16”“2 双6-14”“15”），不要换算、不要补全；没有教室时 location 为空字符串。\n" +
        "5. name 保留完整课程名称，包括全角括号里的标签；code 是课程编号（不含括号）；teachers 照抄教师姓名，多位教师用英文逗号分隔。\n" +
        "6. 看不清或不确定的地方，在 uncertain 里用一句话说明，否则为空字符串。\n" +
        "7. 只输出 JSON，不要输出其他任何文字。格式：{\"courses\":[{\"day\":2,\"startPeriod\":9,\"endPeriod\":10,\"teachers\":\"张三\",\"name\":\"课程名\",\"code\":\"A0000000.01\",\"slots\":[{\"weeks\":\"连1-16\",\"location\":\"教学楼101\"}],\"uncertain\":\"\"}]}"

    static func color(_ index: Int) -> CourseColor {
        let band = bands[floorMod(index, bands.count)]
        // Opaque pastel block with a darker label, so the page background never shows through the text.
        return CourseColor(band: band, fill: mix(band, 255, 0.18), text: mix(band, 0, 0.82))
    }

    private static func mix(_ hex: String, _ base: Int, _ weight: Double) -> String {
        var result = "#"
        let chars = Array(hex)
        for offset in [1, 3, 5] {
            let channel = Int(String(chars[offset...offset + 1]), radix: 16) ?? 0
            let mixed = Int((Double(channel) * weight + Double(base) * (1 - weight)).rounded())
            result += String(format: "%02X", mixed)
        }
        return result
    }

    static func defaultPeriods() -> [PeriodTime] {
        var result: [PeriodTime] = []
        for start in [510, 620, 870, 980, 1170, 1280] {
            for offset in [0, 50] {
                result.append(PeriodTime(start: clock(start + offset), end: clock(start + offset + 45)))
            }
        }
        return result
    }

    static func clock(_ minutes: Int) -> String { "\(pad2(minutes / 60)):\(pad2(minutes % 60))" }

    static func minutes(_ text: String) -> Int {
        guard let m = Regex.match("^(\\d{1,2}):(\\d{2})$", text.trimmed),
              let hour = Int(m[1] ?? ""), let minute = Int(m[2] ?? "") else { return -1 }
        if hour > 23 || minute > 59 { return -1 }
        return hour * 60 + minute
    }

    static func validatePeriods(_ periods: [PeriodTime]) throws {
        if periods.count != periodCount { throw AppError("作息时间须为 12 节") }
        var previous = -1
        for (i, period) in periods.enumerated() {
            let start = minutes(period.start), end = minutes(period.end)
            if start < 0 || end < 0 { throw AppError("第 \(i + 1) 节时间格式应为 08:30") }
            if start >= end { throw AppError("第 \(i + 1) 节的下课时间须晚于上课时间") }
            if start < previous { throw AppError("第 \(i + 1) 节不能早于上一节下课") }
            previous = end
        }
    }

    // Accepts the timetable's own notation (连1-3 单1-9 双2-16 15) and this app's display form (第6-14周(双周)).
    static func parseWeeks(_ text: String, maxWeek: Int = weekLimit) throws -> [Int] {
        let source = text.trimmed
        if source.isEmpty { throw AppError("周次为空") }
        let tokens = Regex.split("[\\s,，、;；]+", source).filter { !$0.isEmpty }
        var weeks = Set<Int>()
        for token in tokens {
            guard let m = Regex.match("^第?(连|单|双)?(\\d{1,2})(?:[-–~至](\\d{1,2}))?周?(?:[(（](单|双)周?[)）])?$", token) else {
                throw AppError("周次“\(source)”无法识别")
            }
            let prefix = m[1] ?? "", suffix = m[4] ?? ""
            let parity = prefix == "单" || suffix == "单" ? 1 : prefix == "双" || suffix == "双" ? 2 : 0
            let first = Int(m[2] ?? "") ?? 0
            let last = m[3].flatMap { Int($0) } ?? first
            if first < 1 || first > last || last > maxWeek { throw AppError("周次“\(source)”超出第 1–\(maxWeek) 周") }
            var added = 0
            for week in first...last {
                if (parity == 1 && week % 2 == 0) || (parity == 2 && week % 2 == 1) { continue }
                weeks.insert(week); added += 1
            }
            if added == 0 { throw AppError("周次“\(source)”无法识别") }
        }
        return weeks.sorted()
    }

    static func formatWeeks(_ input: [Int]) -> String {
        let list = Array(Set(input)).sorted()
        if list.isEmpty { return "未选择周次" }
        let set = Set(list)
        var used = Set<Int>()
        var parts: [String] = []
        for week in list {
            if used.contains(week) { continue }
            var end = week
            while set.contains(end + 1) && !used.contains(end + 1) { end += 1 }
            if end > week {
                for item in week...end { used.insert(item) }
                parts.append("第\(week)-\(end)周"); continue
            }
            var last = week, count = 1
            while set.contains(last + 2) && !set.contains(last + 1) && !used.contains(last + 2) { last += 2; count += 1 }
            if count >= 3 {
                var item = week
                while item <= last { used.insert(item); item += 2 }
                parts.append("第\(week)-\(last)周(\(week % 2 == 1 ? "单" : "双")周)")
            } else {
                used.insert(week); parts.append("第\(week)周")
            }
        }
        return parts.joined(separator: " ")
    }

    static func shortName(_ name: String) -> String {
        let short = Regex.replace("\\s+", Regex.replace("（[^（）]*）", name, ""), " ").trimmed
        return short.isEmpty ? name.trimmed : short
    }

    static func splitTeachers(_ text: String) -> [String] {
        Regex.split("[,，、;；/\\s]+", text).map { $0.trimmed }.filter { !$0.isEmpty }
    }

    static func mergeTeachers(_ current: String, _ added: String) -> String {
        var result = splitTeachers(current)
        for name in splitTeachers(added) where !result.contains(name) { result.append(name) }
        return result.joined(separator: ", ")
    }

    static func weekdayName(_ day: Int) -> String { "周\(weekdays[min(7, max(1, day)) - 1])" }

    static func periodLabel(_ slot: CourseSlot) -> String {
        slot.startPeriod == slot.endPeriod ? "第\(slot.startPeriod)节" : "第\(slot.startPeriod)-\(slot.endPeriod)节"
    }

    static func timeRange(_ periods: [PeriodTime], _ slot: CourseSlot) -> String {
        guard slot.startPeriod >= 1, slot.endPeriod <= periods.count, slot.startPeriod <= slot.endPeriod else { return "" }
        return "\(periods[slot.startPeriod - 1].start)-\(periods[slot.endPeriod - 1].end)"
    }

    static func normalizeCourse(_ input: Course) -> Course {
        var course = input
        course.name = course.name.trimmed
        course.shortName = course.shortName.trimmed.isEmpty ? shortName(course.name) : course.shortName.trimmed
        course.code = course.code.trimmed
        course.teachers = splitTeachers(course.teachers).joined(separator: ", ")
        course.note = course.note.trimmed
        course.slots = course.slots.map { slot in
            var copy = slot
            copy.location = copy.location.trimmed
            copy.weeks = Array(Set(copy.weeks)).sorted()
            return copy
        }
        return course
    }

    static func validateCourse(_ input: Course, maxWeeks: Int) throws {
        let course = normalizeCourse(input)
        if course.name.isEmpty || course.name.jsLength > 100 { throw AppError("课程名称需为 1–100 个字符") }
        if course.shortName.jsLength > 40 { throw AppError("显示名称最多 40 个字符") }
        if course.teachers.jsLength > 200 { throw AppError("任课老师最多 200 个字符") }
        if course.note.jsLength > 500 { throw AppError("备注最多 500 个字符") }
        if course.slots.isEmpty { throw AppError("至少需要一个上课时间") }
        if course.slots.count > 20 { throw AppError("上课时间最多 20 个") }
        for (i, slot) in course.slots.enumerated() {
            let label = course.slots.count > 1 ? "第 \(i + 1) 个上课时间" : "上课时间"
            if slot.day < 1 || slot.day > 7 { throw AppError("\(label)的星期无效") }
            if slot.startPeriod < 1 || slot.startPeriod > slot.endPeriod || slot.endPeriod > periodCount { throw AppError("\(label)的节次无效") }
            if slot.weeks.isEmpty { throw AppError("\(label)还没有选择周次") }
            if slot.weeks.contains(where: { $0 < 1 || $0 > maxWeeks }) { throw AppError("\(label)的周次超出第 1–\(maxWeeks) 周") }
            if slot.location.jsLength > 100 { throw AppError("\(label)的教室最多 100 个字符") }
        }
    }

    // One warning per side of every overlap, naming the other course and exactly where they collide.
    static func overlaps(_ courses: [Course]) -> [ReviewIssue] {
        var all: [CourseOccurrence] = []
        for course in courses { for slot in course.slots { all.append(CourseOccurrence(course: course, slot: slot)) } }
        var result: [ReviewIssue] = []
        func add(_ me: CourseOccurrence, _ other: CourseOccurrence, _ place: String) {
            let name = other.course.shortName.isEmpty ? (other.course.name.isEmpty ? "未命名课程" : other.course.name) : other.course.shortName
            let message = me.course.id == other.course.id ? "与本课程另一组上课时间重叠：\(place)" : "与“\(name)”时间重叠：\(place)"
            result.append(ReviewIssue(courseId: me.course.id, slotId: me.slot.id, message: message, kind: "overlap"))
        }
        if all.count < 2 { return result }
        for i in 0..<all.count {
            for j in (i + 1)..<all.count {
                let a = all[i], b = all[j]
                if a.slot.day != b.slot.day || a.slot.endPeriod < b.slot.startPeriod || b.slot.endPeriod < a.slot.startPeriod { continue }
                let weeks = a.slot.weeks.filter { b.slot.weeks.contains($0) }
                if weeks.isEmpty { continue }
                let start = max(a.slot.startPeriod, b.slot.startPeriod), end = min(a.slot.endPeriod, b.slot.endPeriod)
                let place = "\(formatWeeks(weeks)) \(weekdayName(a.slot.day)) \(start == end ? "第\(start)节" : "第\(start)-\(end)节")"
                add(a, b, place); add(b, a, place)
            }
        }
        return result
    }

    static func nextColor(_ courses: [Course], _ shortName: String) -> Int {
        if let same = courses.first(where: { $0.shortName == shortName }) { return same.color }
        let used = Set(courses.map { $0.color })
        for index in 0..<bands.count where !used.contains(index) { return index }
        return courses.count % bands.count
    }

    // Turns recognized cells into courses: same display name → one course, teachers merged, one slot per (weeks, room).
    static func buildDrafts(_ items: [RecognizedCourse], maxWeeks: Int) -> ImportDraft {
        var draft = ImportDraft()
        for item in items {
            let fullName = item.name.trimmed
            let short = shortName(fullName)
            var index = draft.courses.firstIndex { $0.shortName == short }
            if index == nil {
                var course = Course()
                course.id = newId(); course.name = fullName; course.shortName = short
                course.color = nextColor(draft.courses, short)
                draft.courses.append(course)
                index = draft.courses.count - 1
            }
            let target = index!
            if draft.courses[target].code.isEmpty && !item.code.trimmed.isEmpty { draft.courses[target].code = item.code.trimmed }
            draft.courses[target].teachers = mergeTeachers(draft.courses[target].teachers, item.teachers)
            let validDay = item.day >= 1 && item.day <= 7
            let validPeriods = item.startPeriod >= 1 && item.startPeriod <= item.endPeriod && item.endPeriod <= periodCount
            let sources = item.slots.isEmpty ? [RecognizedSlot()] : item.slots
            for source in sources {
                var slot = CourseSlot()
                slot.id = newId()
                slot.day = validDay ? item.day : 1
                slot.startPeriod = validPeriods ? item.startPeriod : 1
                slot.endPeriod = validPeriods ? item.endPeriod : 2
                slot.location = source.location.trimmed
                var messages: [String] = []
                if fullName.isEmpty { messages.append("没有识别到课程名称") }
                if !validDay { messages.append("星期无法识别，请选择") }
                if !validPeriods { messages.append("节次无法识别，请选择") }
                if source.weeks.trimmed.isEmpty { messages.append("没有识别到周次，请选择") }
                else {
                    do { slot.weeks = try parseWeeks(source.weeks, maxWeek: maxWeeks) }
                    catch { messages.append(errorText(error) + "，请重新选择") }
                }
                if !item.uncertain.trimmed.isEmpty { messages.append("识别提示：\(item.uncertain.trimmed)") }
                draft.courses[target].slots.append(slot)
                for message in messages {
                    draft.issues.append(ReviewIssue(courseId: draft.courses[target].id, slotId: slot.id, message: message, kind: ""))
                }
            }
        }
        draft.issues += overlaps(draft.courses)
        return draft
    }

    static func endpoint(_ baseUrl: String) -> String {
        let base = Regex.replace("/+$", baseUrl.trimmed, "")
        return Regex.test("/chat/completions$", base) ? base : "\(base)/chat/completions"
    }

    static func httpError(_ code: Int, _ body: String) -> String {
        var detail = ""
        if let data = body.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = object["error"] as? [String: Any], let message = error["message"] as? String {
            detail = message
        }
        let suffix = detail.isEmpty ? "" : "（\(String(detail.prefix(80)))）"
        if code == 401 || code == 403 { return "密钥无效或没有权限\(suffix)" }
        if code == 404 { return "服务地址或模型名不对\(suffix)" }
        if code == 429 { return "请求太频繁或额度不足，请稍后重试\(suffix)" }
        if code == 400 || code == 413 || code == 422 { return "请求被拒绝，可能是模型不支持看图或图片太大\(suffix)" }
        if code >= 500 { return "AI 服务暂时不可用，请稍后重试\(suffix)" }
        return "AI 服务返回错误 \(code)\(suffix)"
    }

    static func extractContent(_ responseText: String) throws -> String {
        guard let data = responseText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else { throw AppError("AI 服务返回的不是 JSON") }
        guard let root = object as? [String: Any], let choices = root["choices"] as? [Any], let first = choices.first as? [String: Any],
              let message = first["message"] as? [String: Any] else { throw AppError("AI 服务没有返回识别内容") }
        if let text = message["content"] as? String { return text }
        if let parts = message["content"] as? [Any] {
            return parts.map { ($0 as? [String: Any])?["text"] as? String ?? "" }.joined()
        }
        throw AppError("AI 服务没有返回识别内容")
    }

    static func parseRecognition(_ content: String) throws -> [RecognizedCourse] {
        guard let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), start < end else {
            throw AppError("识别结果不是 JSON，可能是模型不支持看图或未按要求输出")
        }
        guard let data = String(content[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else { throw AppError("识别结果不是有效的 JSON，请重试") }
        guard let envelope = object as? [String: Any], let courses = envelope["courses"] as? [Any] else {
            throw AppError("识别结果里没有课程列表")
        }
        func text(_ value: Any?) -> String {
            if let string = value as? String { return string }
            if let number = value as? NSNumber { return number.stringValue }
            return ""
        }
        func integer(_ value: Any?) -> Int {
            if let number = value as? NSNumber {
                let double = number.doubleValue
                return double == double.rounded() ? Int(double) : 0
            }
            if let string = value as? String, let parsed = Int(string.trimmed) { return parsed }
            return 0
        }
        return courses.compactMap { $0 as? [String: Any] }.map { raw in
            var course = RecognizedCourse()
            course.day = integer(raw["day"]); course.startPeriod = integer(raw["startPeriod"]); course.endPeriod = integer(raw["endPeriod"])
            course.teachers = text(raw["teachers"]); course.name = text(raw["name"]); course.code = text(raw["code"])
            course.uncertain = text(raw["uncertain"])
            course.slots = ((raw["slots"] as? [Any]) ?? []).compactMap { $0 as? [String: Any] }.map {
                RecognizedSlot(weeks: text($0["weeks"]), location: text($0["location"]))
            }
            return course
        }
    }

    /// Midnight of a YYYY-MM-DD local date, or nil when the text is not a real date.
    static func parseDay(_ key: String) -> Int? {
        guard let m = Regex.match("^(\\d{4})-(\\d{2})-(\\d{2})$", key),
              let year = Int(m[1] ?? ""), let month = Int(m[2] ?? ""), let day = Int(m[3] ?? "") else { return nil }
        if month < 1 || month > 12 || day < 1 || day > Clock.daysInMonth(year, month) { return nil }
        return Clock.make(year, month, day)
    }

    static func dayKey(_ time: Int) -> String { DateUtil.dayKey(time) }

    static func weekdayOf(_ time: Int) -> Int { (Clock.parts(time).weekday + 6) % 7 + 1 }

    // 0 when the semester start is not set; also 0 or below in the days before the semester begins.
    static func weekOf(_ time: Int, _ firstMonday: String) -> Int {
        guard let first = parseDay(firstMonday) else { return 0 }
        let days = DateUtil.dayDistance(first, time)
        return floorDiv(days, 7) + 1
    }

    static func daysUntil(_ time: Int, _ firstMonday: String) -> Int {
        guard let first = parseDay(firstMonday) else { return 0 }
        return DateUtil.dayDistance(time, first)
    }

    static func firstMondayFor(_ week: Int, _ time: Int) -> String {
        let p = Clock.parts(time)
        return dayKey(Clock.make(p.year, p.month, p.day - weekdayOf(time) + 1 - (week - 1) * 7, 12))
    }

    static func weekDates(_ firstMonday: String, _ week: Int) -> [Int] {
        let first = parseDay(firstMonday) ?? Clock.make(2000, 1, 3)
        let p = Clock.parts(first)
        return (0..<7).map { Clock.make(p.year, p.month, p.day + (week - 1) * 7 + $0, 12) }
    }

    // The week shown when the tab opens: the current week, kept inside the semester.
    static func viewWeek(_ current: Int, _ maxWeeks: Int) -> Int { min(maxWeeks, max(1, current == 0 ? 1 : current)) }

    static func initialScrollPeriod(_ time: Int) -> Int { Clock.parts(time).hour >= 17 ? 9 : 1 }

    static func occurrences(_ courses: [Course], _ week: Int, _ day: Int) -> [CourseOccurrence] {
        var result: [CourseOccurrence] = []
        for course in courses {
            for slot in course.slots where slot.day == day && slot.weeks.contains(week) {
                result.append(CourseOccurrence(course: course, slot: slot))
            }
        }
        return result.sorted { a, b in
            if a.slot.startPeriod != b.slot.startPeriod { return a.slot.startPeriod < b.slot.startPeriod }
            if a.slot.endPeriod != b.slot.endPeriod { return a.slot.endPeriod < b.slot.endPeriod }
            return a.course.shortName < b.course.shortName
        }
    }

    // Removes one week from one slot; a slot left without weeks disappears unless it is the course's only slot.
    static func withoutWeek(_ input: Course, _ slotId: String, _ week: Int) throws -> Course {
        var course = input
        guard let index = course.slots.firstIndex(where: { $0.id == slotId }), course.slots[index].weeks.contains(week) else {
            throw AppError("这节课本周不上，无需停课")
        }
        course.slots[index].weeks.removeAll { $0 == week }
        if course.slots[index].weeks.isEmpty {
            if course.slots.count == 1 { throw AppError("这是这门课仅剩的一次课，请改为删除课程") }
            course.slots.remove(at: index)
        }
        return course
    }

    static func weekTitle(_ time: Int, _ settings: TimetableSettings) -> String {
        let p = Clock.parts(time)
        let week = weekOf(time, settings.firstMonday)
        let head = "\(p.month)月\(p.day)日 \(weekdayName(weekdayOf(time)))"
        return week >= 1 && week <= settings.maxWeeks ? "\(head) · 第\(week)周" : head
    }

    static func nextMidnight(_ time: Int) -> Int {
        let p = Clock.parts(time)
        return Clock.make(p.year, p.month, p.day + 1, 0, 1)
    }

    static func periodsOrDefault(_ settings: TimetableSettings) -> [PeriodTime] {
        settings.periods.count == periodCount ? settings.periods : defaultPeriods()
    }

    static func widgetData(_ courses: [Course], _ settings: TimetableSettings, _ time: Int) -> TimetableWidgetData {
        var data = TimetableWidgetData()
        data.ready = true
        data.title = weekTitle(time, settings)
        data.nextRefreshAt = nextMidnight(time)
        if courses.isEmpty { data.message = "打开汐汐Todo导入课表"; return data }
        if parseDay(settings.firstMonday) == nil { data.message = "请在汐汐Todo里设置当前周"; return data }
        let week = weekOf(time, settings.firstMonday)
        if week < 1 { data.message = "还有 \(daysUntil(time, settings.firstMonday)) 天开学"; return data }
        if week > settings.maxWeeks { data.message = "本学期已结束"; return data }
        let periods = periodsOrDefault(settings)
        let today = occurrences(courses, week, weekdayOf(time))
        let p = Clock.parts(time)
        func endOf(_ item: CourseOccurrence) -> Int {
            let index = item.slot.endPeriod - 1
            let value = index >= 0 && index < periods.count ? minutes(periods[index].end) : -1
            let total = max(0, value)
            return Clock.make(p.year, p.month, p.day, total / 60, total % 60)
        }
        // Finished classes leave the card; it refreshes again when the next listed class ends.
        let remaining = today.filter { endOf($0) > time }
        for item in remaining { data.nextRefreshAt = min(data.nextRefreshAt, endOf(item) + 30_000) }
        data.rows = remaining.map { item in
            var row = TimetableWidgetRow()
            row.key = "\(item.course.id):\(item.slot.id):\(item.course.version)"
            row.periods = item.slot.startPeriod == item.slot.endPeriod ? "\(item.slot.startPeriod)节" : "\(item.slot.startPeriod)-\(item.slot.endPeriod)节"
            row.start = item.slot.startPeriod - 1 < periods.count ? periods[item.slot.startPeriod - 1].start : ""
            row.end = item.slot.endPeriod - 1 < periods.count ? periods[item.slot.endPeriod - 1].end : ""
            row.name = item.course.shortName.isEmpty ? item.course.name : item.course.shortName
            row.location = item.slot.location.isEmpty ? "未填写" : item.slot.location
            row.teachers = item.course.teachers.isEmpty ? "未填写" : item.course.teachers
            row.color = color(item.course.color).band
            return row
        }
        if data.rows.isEmpty { data.message = today.isEmpty ? "今天没有课" : "今天的课已上完" }
        return data
    }
}
