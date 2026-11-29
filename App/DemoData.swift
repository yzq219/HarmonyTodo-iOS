#if DEBUG
import Foundation

/// Sample records for simulator screenshots in CI. Debug builds only; launched with `-seedDemo`.
enum DemoData {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("-seedDemo") }

    /// `-page memos` opens that page on launch, like the deep link xixitodo://memos.
    static var startPage: URL? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-page"), index + 1 < arguments.count else { return nil }
        return URL(string: "\(DeepLink.scheme)://\(arguments[index + 1])")
    }

    static func seedIfEmpty() {
        let repo = Repository.shared
        guard (try? repo.open()) != nil, (try? repo.tasks())?.isEmpty ?? false else { return }
        let now = nowMs()
        func task(_ title: String, _ ddl: Int, configure: (inout TodoTask) -> Void = { _ in }) {
            var item = TodoTask()
            item.title = title
            item.ddl = ddl
            configure(&item)
            try? repo.save(item)
        }
        task("交课程设计报告", now - 2 * 3_600_000)
        task("取快递", now + 3 * 3_600_000) { $0.note = "驿站 3 号柜" }
        task("组会汇报", now + 26 * 3_600_000) { $0.priority = 3 }
        task("背单词", now + 4 * 3_600_000) {
            var rule = RepeatRule(); rule.freq = "daily"; rule.interval = 1
            $0.repeatRule = rule
        }
        task("准备期末复习", now + 9 * 86_400_000) { $0.pinned = true }
        task("周末大扫除", now + 3 * 86_400_000) { $0.startAt = now + 2 * 86_400_000 }
        task("整理照片", 0)
        if let done = try? repo.tasks().first(where: { $0.title == "取快递" }) { try? repo.complete(done, source: 0) }

        var memo = Memo(); memo.title = "图书馆借书"; memo.content = "《算法导论》第 3 版，12 月 20 日前归还。"
        try? repo.saveMemo(memo)
        memo = Memo(); memo.title = "宿舍 Wi-Fi"; memo.content = "路由器在书桌下面，重启后等两分钟。"
        try? repo.saveMemo(memo)

        let today = DateUtil.dayKey(now)
        let yesterday = DateUtil.dayKey(DateUtil.addDays(now, -1))
        for (type, category, cents, day, note) in [("expense", "饮食", 1850, today, "午饭"), ("expense", "交通", 400, today, ""),
                                                  ("income", "兼职", 20000, yesterday, "家教"), ("expense", "购物", 5990, yesterday, "台灯")] {
            var entry = LedgerEntry()
            entry.type = type; entry.category = category; entry.amountCents = cents; entry.day = day; entry.note = note
            try? repo.saveLedgerEntry(entry)
        }

        var settings = TimetableStore.load()
        settings.firstMonday = TimetablePlan.firstMondayFor(5, now)
        try? TimetableStore.save(settings)
        let all = Array(1...18)
        let samples: [(String, String, Int, Int, Int, String)] = [
            ("高等数学（A）", "王老师", 1, 1, 2, "教一 201"), ("大学英语", "李老师", 1, 3, 4, "外语楼 305"),
            ("数据结构", "张老师", 2, 1, 2, "信息楼 101"), ("线性代数", "赵老师", 3, 3, 4, "教二 110"),
            ("体育", "孙老师", 4, 5, 6, "操场"), ("数据结构实验", "张老师", 5, 7, 8, "信息楼 402")
        ]
        let courses = samples.enumerated().map { index, sample -> Course in
            var course = Course()
            course.name = sample.0; course.teachers = sample.1; course.color = index
            course.slots = [CourseSlot(id: newId(), day: sample.2, startPeriod: sample.3, endPeriod: sample.4, weeks: all, location: sample.5)]
            return course
        }
        try? repo.replaceCourses(courses, maxWeeks: 18)
    }
}
#endif
